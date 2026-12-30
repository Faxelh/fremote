package com.faxel.fremote

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import org.json.JSONObject
import java.util.Calendar

/** Rappels de programme : une alarme par rappel, gardée pour être reposée au redémarrage du téléphone. */
object Rappels {
    private const val CANAL = "rappels"

    private fun memoire(c: Context) = c.getSharedPreferences("fremote_rappels", Context.MODE_PRIVATE)

    private fun intention(c: Context, id: Int) = PendingIntent.getBroadcast(
        c, id, Intent(c, RappelReceiver::class.java).putExtra("id", id),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )

    fun programmer(c: Context, id: Int, titre: String, texte: String, quand: Long, jours: Int) {
        val o = JSONObject().put("titre", titre).put("texte", texte).put("quand", quand).put("jours", jours)
        memoire(c).edit().putString("$id", o.toString()).apply()
        poser(c, id, o)
    }

    /** Pose l'alarme à la prochaine date ; un rappel unique déjà passé est oublié. */
    private fun poser(c: Context, id: Int, o: JSONObject) {
        val jours = o.getInt("jours")
        val date = Calendar.getInstance().apply { timeInMillis = o.getLong("quand") }
        val maintenant = System.currentTimeMillis()
        if (date.timeInMillis <= maintenant && jours <= 0) {
            memoire(c).edit().remove("$id").apply()
            return
        }
        while (date.timeInMillis <= maintenant) date.add(Calendar.DAY_OF_YEAR, jours)
        val alarmes = c.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        alarmes.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, date.timeInMillis, intention(c, id))
    }

    fun annuler(c: Context, id: Int) {
        memoire(c).edit().remove("$id").apply()
        (c.getSystemService(Context.ALARM_SERVICE) as AlarmManager).cancel(intention(c, id))
    }

    fun reposer(c: Context) {
        for ((cle, v) in memoire(c).all) {
            val id = cle.toIntOrNull() ?: continue
            poser(c, id, JSONObject(v as? String ?: continue))
        }
    }

    fun sonner(c: Context, id: Int) {
        val o = JSONObject(memoire(c).getString("$id", null) ?: return)
        val nm = c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val b = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            nm.createNotificationChannel(NotificationChannel(CANAL, "Fremote", NotificationManager.IMPORTANCE_HIGH))
            Notification.Builder(c, CANAL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(c).setPriority(Notification.PRIORITY_HIGH).setDefaults(Notification.DEFAULT_ALL)
        }
        val ouvrir = PendingIntent.getActivity(
            c, id, Intent(c, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        nm.notify(
            id,
            b.setSmallIcon(android.R.drawable.ic_popup_reminder).setContentTitle(o.getString("titre"))
                .setContentText(o.getString("texte")).setContentIntent(ouvrir).setAutoCancel(true).build(),
        )
        poser(c, id, o)
    }
}

class RappelReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val id = intent.getIntExtra("id", -1)
        if (id >= 0) Rappels.sonner(context, id) else Rappels.reposer(context)
    }
}
