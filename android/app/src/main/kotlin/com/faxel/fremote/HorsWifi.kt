package com.faxel.fremote

import android.Manifest
import android.annotation.SuppressLint
import android.annotation.TargetApi
import android.app.Activity
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothHidDevice
import android.bluetooth.BluetoothHidDeviceAppSdpSettings
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.hardware.ConsumerIrManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/**
 * Commander la TV sans Wi‑Fi : infrarouge quand le téléphone a un émetteur,
 * sinon Bluetooth (le téléphone se présente comme une télécommande).
 */
class HorsWifi(private val activity: Activity, messenger: BinaryMessenger) {

    companion object {
        const val DEMANDE = 7301
    }

    private val canal = MethodChannel(messenger, "fremote/horswifi")
    private val principal = Handler(Looper.getMainLooper())
    private val emission = Executors.newSingleThreadExecutor()
    private val infrarouge = activity.getSystemService(Context.CONSUMER_IR_SERVICE) as? ConsumerIrManager
    private val radio: BluetoothAdapter? =
        (activity.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager)?.adapter
    private val bluetooth: TelecommandeBluetooth? =
        if (Build.VERSION.SDK_INT >= 28 && radio != null) {
            TelecommandeBluetooth(activity.applicationContext, radio) { etat, nom, adresse ->
                canal.invokeMethod("bluetooth", mapOf("etat" to etat, "nom" to nom, "adresse" to adresse))
            }
        } else null

    private var bascule = false
    private var enCours = 0
    private var attente: MethodChannel.Result? = null

    init {
        canal.setMethodCallHandler { call, result ->
            when (call.method) {
                "etat" -> result.success(
                    mapOf("infrarouge" to aInfrarouge(), "bluetooth" to (bluetooth != null))
                )
                "infrarouge" -> emettre(call.arguments as? String ?: "", result)
                "associer" -> demander(result)
                "appareils" -> result.success(if (autorise()) bluetooth?.associes() ?: emptyList<Any>() else emptyList<Any>())
                "connecter" -> protege(result) { bluetooth?.connecter(call.arguments as String, it) ?: it(false) }
                "bluetooth" -> protege(result) {
                    val adresse = call.argument<String>("adresse") ?: ""
                    val page = call.argument<Int>("page") ?: 0
                    val usage = call.argument<Int>("usage") ?: 0
                    bluetooth?.touche(adresse, page, usage, it) ?: it(false)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun aInfrarouge() = try {
        infrarouge?.hasIrEmitter() == true
    } catch (e: RuntimeException) {
        false
    }

    /** transmit() bloque le temps du signal : jamais sur le fil de l'écran. */
    private fun emettre(code: String, result: MethodChannel.Result) {
        val ir = infrarouge
        val signal = CodesInfrarouge.signal(code, bascule)
        if (ir == null || signal == null || !aInfrarouge()) {
            result.success(false)
            return
        }
        // Touche tenue : on saute des répétitions plutôt que de prendre du retard.
        if (enCours >= 2) {
            result.success(true)
            return
        }
        enCours++
        bascule = !bascule
        emission.execute {
            val ok = try {
                ir.transmit(signal.porteuse, signal.durees)
                true
            } catch (e: RuntimeException) {
                false
            }
            principal.post {
                enCours--
                result.success(ok)
            }
        }
    }

    private fun protege(result: MethodChannel.Result, action: ((Boolean) -> Unit) -> Unit) {
        if (!autorise()) {
            result.success(false)
            return
        }
        try {
            action { ok -> result.success(ok) }
        } catch (e: SecurityException) {
            result.success(false)
        }
    }

    private fun permissions(): Array<String> =
        if (Build.VERSION.SDK_INT >= 31) {
            arrayOf(Manifest.permission.BLUETOOTH_CONNECT, Manifest.permission.BLUETOOTH_ADVERTISE)
        } else emptyArray()

    private fun autorise() = Build.VERSION.SDK_INT < 31 ||
        permissions().all { activity.checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED }

    private fun demander(result: MethodChannel.Result) {
        if (bluetooth == null) {
            result.success("absent")
            return
        }
        attente?.success("annule")
        attente = result
        if (autorise()) rendreVisible() else activity.requestPermissions(permissions(), DEMANDE)
    }

    fun permissionRepondue() {
        if (attente == null) return
        if (autorise()) rendreVisible() else repondre("refuse")
    }

    private fun repondre(etat: String) {
        val r = attente
        attente = null
        r?.success(etat)
    }

    /** Le téléphone devient visible deux minutes ; Android allume le Bluetooth si besoin. */
    private fun rendreVisible() {
        try {
            activity.startActivity(
                Intent(BluetoothAdapter.ACTION_REQUEST_DISCOVERABLE)
                    .putExtra(BluetoothAdapter.EXTRA_DISCOVERABLE_DURATION, 120)
            )
            bluetooth?.attendreAssociation()
            repondre("visible")
        } catch (e: RuntimeException) {
            repondre("erreur")
        }
    }

    fun fermer() {
        canal.setMethodCallHandler(null)
        attente = null
        bluetooth?.fermer()
        emission.shutdown()
    }
}

/** Le téléphone vu par la TV comme un clavier et une télécommande Bluetooth. */
@TargetApi(28)
@SuppressLint("MissingPermission") // vérifié par HorsWifi avant chaque appel
class TelecommandeBluetooth(
    private val contexte: Context,
    private val radio: BluetoothAdapter,
    private val prevenir: (etat: String, nom: String, adresse: String) -> Unit,
) {
    companion object {
        private const val MULTIMEDIA = 1
        private const val CLAVIER = 2

        /** Rapport 1 : une touche multimédia sur 16 bits. Rapport 2 : un clavier classique. */
        private val DESCRIPTEUR = intArrayOf(
            0x05, 0x0C, 0x09, 0x01, 0xA1, 0x01, 0x85, MULTIMEDIA,
            0x15, 0x00, 0x26, 0xFF, 0x03, 0x19, 0x00, 0x2A, 0xFF, 0x03,
            0x75, 0x10, 0x95, 0x01, 0x81, 0x00, 0xC0,
            0x05, 0x01, 0x09, 0x06, 0xA1, 0x01, 0x85, CLAVIER, 0x05, 0x07,
            0x19, 0xE0, 0x29, 0xE7, 0x15, 0x00, 0x25, 0x01, 0x75, 0x01, 0x95, 0x08, 0x81, 0x02,
            0x95, 0x01, 0x75, 0x08, 0x81, 0x01,
            0x95, 0x06, 0x75, 0x08, 0x15, 0x00, 0x25, 0x65, 0x19, 0x00, 0x29, 0x65, 0x81, 0x00, 0xC0,
        ).map { it.toByte() }.toByteArray()
    }

    private class Appui(val page: Int, val usage: Int, val fin: (Boolean) -> Unit)

    private val principal = Handler(Looper.getMainLooper())
    private var service: BluetoothHidDevice? = null
    private var inscrit = false
    private var demande = false
    private var connecte: BluetoothDevice? = null
    private var cible: String? = null
    private val file = ArrayDeque<Appui>()
    private val attentes = ArrayList<(Boolean) -> Unit>()
    private var association = false
    private var ferme = false

    private val rappel = object : BluetoothHidDevice.Callback() {
        override fun onAppStatusChanged(pluggedDevice: BluetoothDevice?, registered: Boolean) {
            principal.post {
                inscrit = registered
                demande = false
                if (registered) joindre() else connecte = null
            }
        }

        override fun onConnectionStateChanged(device: BluetoothDevice, state: Int) {
            principal.post { change(device, state) }
        }

        override fun onGetReport(device: BluetoothDevice, type: Byte, id: Byte, bufferSize: Int) {
            val taille = if (id.toInt() == CLAVIER) 8 else 2
            service?.replyReport(device, type, id, ByteArray(taille))
        }

        override fun onSetReport(device: BluetoothDevice, type: Byte, id: Byte, data: ByteArray) {
            service?.reportError(device, BluetoothHidDevice.ERROR_RSP_SUCCESS)
        }
    }

    private val ecoute = object : BluetoothProfile.ServiceListener {
        override fun onServiceConnected(profile: Int, proxy: BluetoothProfile) {
            service = proxy as? BluetoothHidDevice
            demande = false
            if (ferme) fermer() else assurer()
        }

        override fun onServiceDisconnected(profile: Int) {
            service = null
            inscrit = false
            demande = false
            connecte = null
        }
    }

    /** Dès que la TV a fini l'association, on ouvre la liaison. */
    private val associations = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (!association) return
            val etat = intent.getIntExtra(BluetoothDevice.EXTRA_BOND_STATE, BluetoothDevice.BOND_NONE)
            @Suppress("DEPRECATION")
            val appareil = intent.getParcelableExtra<BluetoothDevice>(BluetoothDevice.EXTRA_DEVICE) ?: return
            if (etat == BluetoothDevice.BOND_BONDED) {
                cible = appareil.address
                principal.postDelayed({ if (connecte == null) joindre() }, 1500)
            }
        }
    }
    private var ecouteAssociations = false

    /** Met en place le service et l'inscription, si ce n'est pas déjà fait. */
    private fun assurer() {
        if (ferme || inscrit || demande) return
        val s = service
        demande = true
        if (s == null) {
            demande = radio.getProfileProxy(contexte, ecoute, BluetoothProfile.HID_DEVICE)
            return
        }
        val fiche = BluetoothHidDeviceAppSdpSettings(
            "Fremote", "Télécommande TV", "Faxel",
            BluetoothHidDevice.SUBCLASS1_COMBO, DESCRIPTEUR,
        )
        demande = try {
            s.registerApp(fiche, null, null, { it.run() }, rappel)
        } catch (e: SecurityException) {
            false
        }
    }

    private fun joindre() {
        val s = service ?: return
        val adresse = cible ?: return
        if (!inscrit || connecte?.address == adresse) return
        try {
            s.connect(radio.getRemoteDevice(adresse))
        } catch (e: RuntimeException) {
            finir(false)
        }
    }

    private fun change(device: BluetoothDevice, state: Int) {
        if (state == BluetoothProfile.STATE_CONNECTED) {
            // Un autre appareil (ordinateur, voiture…) n'est jamais pris pour la TV.
            if (!association && device.address != cible) return
            connecte = device
            cible = device.address
            association = false
            prevenir("connecte", nomDe(device), device.address)
            // La TV met un instant à ouvrir le canal des touches.
            principal.postDelayed({ if (connecte != null) finir(true) }, 300)
        } else if (state == BluetoothProfile.STATE_DISCONNECTED && device.address == (connecte?.address ?: cible)) {
            connecte = null
            prevenir("deconnecte", nomDe(device), device.address)
        }
    }

    private fun nomDe(d: BluetoothDevice) = try {
        d.name ?: d.address
    } catch (e: SecurityException) {
        d.address
    }

    /** Répond à tout ce qui attendait la liaison et envoie les appuis en file. */
    private fun finir(ok: Boolean) {
        val liaisons = attentes.toList()
        attentes.clear()
        liaisons.forEach { it(ok) }
        while (file.isNotEmpty()) {
            val a = file.removeFirst()
            a.fin(ok && presser(a.page, a.usage))
        }
    }

    private fun presser(page: Int, usage: Int): Boolean {
        val s = service ?: return false
        val d = connecte ?: return false
        val clavier = page == 7
        val id = if (clavier) CLAVIER else MULTIMEDIA
        val appui = if (clavier) {
            ByteArray(8).also { it[2] = usage.toByte() }
        } else {
            byteArrayOf(usage.toByte(), (usage shr 8).toByte())
        }
        val ok = s.sendReport(d, id, appui)
        principal.postDelayed({
            try {
                service?.sendReport(d, id, ByteArray(appui.size))
            } catch (e: SecurityException) {
                // autorisation retirée entre-temps
            }
        }, 40)
        return ok
    }

    fun touche(adresse: String, page: Int, usage: Int, fin: (Boolean) -> Unit) {
        if (adresse.isEmpty() || !radio.isEnabled) {
            fin(false)
            return
        }
        if (connecte?.address == adresse) {
            fin(presser(page, usage))
            return
        }
        // Au-delà de quelques appuis, la TV rejouerait une rafale en se connectant.
        if (file.size >= 4) file.removeFirst().fin(false)
        val a = Appui(page, usage, fin)
        file += a
        ouvrir(adresse)
        principal.postDelayed({ if (file.remove(a)) a.fin(false) }, 8000)
    }

    fun connecter(adresse: String, fin: (Boolean) -> Unit) {
        if (!radio.isEnabled) {
            fin(false)
            return
        }
        if (connecte?.address == adresse) {
            fin(true)
            return
        }
        attentes += fin
        ouvrir(adresse)
        principal.postDelayed({ if (attentes.remove(fin)) fin(false) }, 10_000)
    }

    private fun ouvrir(adresse: String) {
        association = false
        cible = adresse
        if (inscrit) joindre() else assurer()
    }

    fun attendreAssociation() {
        association = true
        cible = null
        if (!ecouteAssociations) {
            ecouteAssociations = true
            contexte.registerReceiver(associations, IntentFilter(BluetoothDevice.ACTION_BOND_STATE_CHANGED))
        }
        // Le Bluetooth vient peut-être d'être allumé : on réessaie quelques fois.
        for (delai in longArrayOf(0, 3000, 8000, 15_000)) {
            principal.postDelayed({ if (association && radio.isEnabled) assurer() }, delai)
        }
    }

    fun associes(): List<Map<String, String>> =
        radio.bondedDevices.orEmpty().map { mapOf("nom" to nomDe(it), "adresse" to it.address) }

    fun fermer() {
        ferme = true
        principal.removeCallbacksAndMessages(null)
        if (ecouteAssociations) {
            ecouteAssociations = false
            contexte.unregisterReceiver(associations)
        }
        val s = service ?: return
        service = null
        try {
            if (inscrit) s.unregisterApp()
        } catch (e: SecurityException) {
            // autorisation retirée
        }
        radio.closeProfileProxy(BluetoothProfile.HID_DEVICE, s)
    }
}
