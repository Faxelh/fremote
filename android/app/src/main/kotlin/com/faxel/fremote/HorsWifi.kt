package com.faxel.fremote

import android.Manifest
import android.annotation.SuppressLint
import android.annotation.TargetApi
import android.app.Activity
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothClass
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
        const val DEMANDE_BLE = 7302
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

    /** Comme la télécommande d'origine : c'est la TV qui l'ajoute et qui se reconnecte. */
    private val ble: TelecommandeBle? =
        (activity.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager)
            ?.takeIf { radio != null && activity.packageManager.hasSystemFeature(PackageManager.FEATURE_BLUETOOTH_LE) }
            ?.let { g ->
                TelecommandeBle(activity.applicationContext, g) { etat, detail, adresse ->
                    canal.invokeMethod("ble", mapOf("etat" to etat, "detail" to detail, "adresse" to adresse))
                }
            }
    private var attenteBle: MethodChannel.Result? = null

    private var bascule = false
    private var enCours = 0
    private var attente: MethodChannel.Result? = null

    init {
        canal.setMethodCallHandler { call, result ->
            when (call.method) {
                "etat" -> result.success(
                    mapOf("infrarouge" to aInfrarouge(), "bluetooth" to (bluetooth != null), "ble" to (ble != null))
                )
                "infrarouge" -> emettre(call.arguments as? String ?: "", result)
                "associer" -> demander(result)
                "bleAssocier" -> demanderBle(result)
                "blePreparer" -> protegeBle(result) { ble?.preparer(call.arguments as String); it(true) }
                "blePause" -> protegeBle(result) { ble?.pause(); it(true) }
                "bleOublier" -> protegeBle(result) { ble?.oublier(); it(true) }
                "bleTouche" -> protegeBle(result) {
                    ble?.touche(
                        call.argument<String>("adresse") ?: "",
                        call.argument<Int>("page") ?: 0,
                        call.argument<Int>("usage") ?: 0,
                        it,
                    ) ?: it(false)
                }
                "jumeler" -> protege(result) {
                    bluetooth?.jumeler(call.arguments as String)
                    it(bluetooth != null)
                }
                "arreterRecherche" -> protege(result) { bluetooth?.arreterRecherche(); it(true) }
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
            arrayOf(Manifest.permission.BLUETOOTH_CONNECT, Manifest.permission.BLUETOOTH_SCAN)
        } else {
            // Avant Android 12, chercher des appareils Bluetooth demande la position.
            arrayOf(Manifest.permission.ACCESS_FINE_LOCATION)
        }

    private fun accorde(p: String) = activity.checkSelfPermission(p) == PackageManager.PERMISSION_GRANTED

    /** Pour commander une TV déjà associée. */
    private fun autorise() = Build.VERSION.SDK_INT < 31 || accorde(Manifest.permission.BLUETOOTH_CONNECT)

    /** Pour chercher la TV. */
    private fun rechercheAutorisee() = permissions().all { accorde(it) }

    private fun demander(result: MethodChannel.Result) {
        if (bluetooth == null) {
            result.success("absent")
            return
        }
        attente?.success("annule")
        attente = result
        if (rechercheAutorisee()) chercher() else activity.requestPermissions(permissions(), DEMANDE)
    }

    // ---------- Télécommande basse énergie ----------

    private fun permissionsBle() =
        if (Build.VERSION.SDK_INT >= 31) {
            arrayOf(Manifest.permission.BLUETOOTH_CONNECT, Manifest.permission.BLUETOOTH_ADVERTISE)
        } else emptyArray()

    private fun protegeBle(result: MethodChannel.Result, action: ((Boolean) -> Unit) -> Unit) {
        if (radio?.isEnabled != true || !permissionsBle().all { accorde(it) }) {
            result.success(false)
            return
        }
        try {
            action { ok -> result.success(ok) }
        } catch (e: SecurityException) {
            result.success(false)
        }
    }

    private fun demanderBle(result: MethodChannel.Result) {
        if (ble == null) {
            result.success("absent")
            return
        }
        attenteBle?.success("annule")
        attenteBle = result
        if (permissionsBle().all { accorde(it) }) annoncerBle() else activity.requestPermissions(permissionsBle(), DEMANDE_BLE)
    }

    private fun annoncerBle() {
        val r = attenteBle ?: return
        attenteBle = null
        try {
            if (radio?.isEnabled != true) {
                activity.startActivity(Intent(BluetoothAdapter.ACTION_REQUEST_ENABLE))
                r.success("eteint")
                return
            }
            ble?.associer()
            r.success("recherche")
        } catch (e: RuntimeException) {
            r.success("erreur")
        }
    }

    fun permissionBleRepondue() {
        if (attenteBle == null) return
        if (permissionsBle().all { accorde(it) }) {
            annoncerBle()
        } else {
            attenteBle?.success("refuse")
            attenteBle = null
        }
    }

    fun permissionRepondue() {
        if (attente == null) return
        if (rechercheAutorisee()) chercher() else repondre("refuse")
    }

    private fun repondre(etat: String) {
        val r = attente
        attente = null
        r?.success(etat)
    }

    /**
     * C'est le téléphone qui cherche la TV : dans sa propre recherche, une Google TV
     * n'affiche que les claviers et télécommandes, jamais un téléphone.
     */
    private fun chercher() {
        val r = radio
        val b = bluetooth
        if (r == null || b == null) {
            repondre("absent")
            return
        }
        try {
            if (!r.isEnabled) {
                activity.startActivity(Intent(BluetoothAdapter.ACTION_REQUEST_ENABLE))
                repondre("eteint")
                return
            }
            repondre(if (b.chercher()) "recherche" else "erreur")
        } catch (e: RuntimeException) {
            repondre("erreur")
        }
    }

    fun fermer() {
        canal.setMethodCallHandler(null)
        attente = null
        attenteBle = null
        bluetooth?.fermer()
        ble?.fermer()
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

    /** TV en cours d'association, et tentatives de liaison restantes. */
    private var aJumeler: String? = null
    private var essais = 0
    private var ferme = false

    private val rappel = object : BluetoothHidDevice.Callback() {
        override fun onAppStatusChanged(pluggedDevice: BluetoothDevice?, registered: Boolean) {
            principal.post {
                inscrit = registered
                demande = false
                if (!registered) connecte = null
                else if (aJumeler != null) lierOuJoindre()
                else joindre()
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

    /** Appareils trouvés, et suite de l'association. */
    private val ecouteur = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (intent.action == BluetoothAdapter.ACTION_DISCOVERY_FINISHED) {
                prevenir("finRecherche", "", "")
                return
            }
            @Suppress("DEPRECATION")
            val appareil = intent.getParcelableExtra<BluetoothDevice>(BluetoothDevice.EXTRA_DEVICE) ?: return
            when (intent.action) {
                BluetoothDevice.ACTION_FOUND, BluetoothDevice.ACTION_NAME_CHANGED -> signaler(appareil)
                BluetoothDevice.ACTION_BOND_STATE_CHANGED -> {
                    if (appareil.address != aJumeler) return
                    when (intent.getIntExtra(BluetoothDevice.EXTRA_BOND_STATE, BluetoothDevice.BOND_NONE)) {
                        // La TV lit d'abord ce que sait faire le téléphone.
                        BluetoothDevice.BOND_BONDED -> principal.postDelayed({ tenter() }, 1500)
                        BluetoothDevice.BOND_NONE -> echouer("refus")
                    }
                }
            }
        }
    }
    private var ecouteActive = false

    private fun ecouter() {
        if (ecouteActive) return
        ecouteActive = true
        val filtre = IntentFilter(BluetoothDevice.ACTION_FOUND).apply {
            addAction(BluetoothDevice.ACTION_NAME_CHANGED)
            addAction(BluetoothDevice.ACTION_BOND_STATE_CHANGED)
            addAction(BluetoothAdapter.ACTION_DISCOVERY_FINISHED)
        }
        contexte.registerReceiver(ecouteur, filtre)
    }

    private fun signaler(d: BluetoothDevice) {
        // Une télécommande passe par le Bluetooth classique, pas par le « basse énergie » seul.
        if (d.type == BluetoothDevice.DEVICE_TYPE_LE) return
        val nom = d.name ?: return
        val famille = d.bluetoothClass?.majorDeviceClass
        val tele = famille == BluetoothClass.Device.Major.AUDIO_VIDEO ||
            Regex("tv|bravia|smart|android|box|chromecast|stick", RegexOption.IGNORE_CASE).containsMatchIn(nom)
        prevenir(if (tele) "tv" else "autre", nom, d.address)
    }

    fun chercher(): Boolean {
        ecouter()
        aJumeler = null
        radio.bondedDevices.orEmpty().forEach { signaler(it) }
        // L'inscription se prépare pendant la recherche : la TV doit voir une télécommande dès l'association.
        assurer()
        radio.cancelDiscovery()
        return radio.startDiscovery()
    }

    fun arreterRecherche() {
        radio.cancelDiscovery()
    }

    fun jumeler(adresse: String) {
        ecouter()
        radio.cancelDiscovery()
        aJumeler = adresse
        cible = adresse
        essais = 4
        if (inscrit) lierOuJoindre() else {
            assurer()
            principal.postDelayed({ if (aJumeler == adresse && !inscrit) echouer("service") }, 8000)
        }
    }

    private fun lierOuJoindre() {
        val adresse = aJumeler ?: return
        try {
            val d = radio.getRemoteDevice(adresse)
            if (d.bondState == BluetoothDevice.BOND_BONDED) tenter()
            else if (d.bondState == BluetoothDevice.BOND_NONE && !d.createBond()) echouer("refus")
        } catch (e: RuntimeException) {
            echouer("refus")
        }
    }

    /** Ouvre la liaison des touches ; la TV refuse parfois les premières secondes. */
    private fun tenter() {
        val adresse = aJumeler ?: return
        connecte?.let {
            if (it.address == adresse) {
                aJumeler = null
                prevenir("connecte", nomDe(it), adresse)
                return
            }
        }
        if (essais-- <= 0) {
            echouer("liaison")
            return
        }
        joindre()
        principal.postDelayed({ if (aJumeler == adresse) tenter() }, 4000)
    }

    private fun echouer(raison: String) {
        val adresse = aJumeler ?: return
        aJumeler = null
        prevenir("echec", raison, adresse)
    }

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
            if (device.address != cible) return
            connecte = device
            aJumeler = null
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

    /** Envoie les appuis qui attendaient la liaison. */
    private fun finir(ok: Boolean) {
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

    private fun ouvrir(adresse: String) {
        aJumeler = null
        cible = adresse
        if (inscrit) joindre() else assurer()
    }

    fun fermer() {
        ferme = true
        principal.removeCallbacksAndMessages(null)
        if (ecouteActive) {
            ecouteActive = false
            contexte.unregisterReceiver(ecouteur)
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
