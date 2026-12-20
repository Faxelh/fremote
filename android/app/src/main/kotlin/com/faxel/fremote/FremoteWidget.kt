package com.faxel.fremote

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.widget.RemoteViews

/**
 * Widget d'écran d'accueil : chaque bouton ouvre Fremote, qui envoie
 * aussitôt la commande à la TV.
 */
class FremoteWidget : AppWidgetProvider() {

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) {
            val views = RemoteViews(context.packageName, R.layout.fremote_widget)
            bind(context, views, R.id.w_power, "power", 1)
            bind(context, views, R.id.w_vol_down, "vol_down", 2)
            bind(context, views, R.id.w_mute, "mute", 3)
            bind(context, views, R.id.w_vol_up, "vol_up", 4)
            bind(context, views, R.id.w_play, "play_pause", 5)
            bind(context, views, R.id.w_keyboard, "keyboard", 6)
            manager.updateAppWidget(id, views)
        }
    }

    private fun bind(context: Context, views: RemoteViews, viewId: Int, action: String, code: Int) {
        val intent = Intent(context, MainActivity::class.java).apply {
            this.action = Intent.ACTION_VIEW
            data = Uri.parse("fremote://action/$action")
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        val pending = PendingIntent.getActivity(
            context, code, intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        views.setOnClickPendingIntent(viewId, pending)
    }
}
