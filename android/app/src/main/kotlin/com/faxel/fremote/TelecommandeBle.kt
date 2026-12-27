package com.faxel.fremote

import android.annotation.SuppressLint
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothGattDescriptor
import android.bluetooth.BluetoothGattServer
import android.bluetooth.BluetoothGattServerCallback
import android.bluetooth.BluetoothGattService
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.bluetooth.le.AdvertiseCallback
import android.bluetooth.le.AdvertiseData
import android.bluetooth.le.AdvertiseSettings
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.os.ParcelUuid
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap

/**
 * Le téléphone se présente comme la télécommande d'une Google TV : un accessoire Bluetooth
 * basse énergie avec des touches (« HID over GATT »). C'est la TV qui l'ajoute dans
 * « Télécommandes et accessoires », et c'est elle qui se reconnecte, même en veille.
 */
@SuppressLint("MissingPermission") // vérifié par HorsWifi avant chaque appel
class TelecommandeBle(
    private val contexte: Context,
    private val gestionnaire: BluetoothManager,
    private val prevenir: (etat: String, detail: String, adresse: String) -> Unit,
) {
    companion object {
        private const val MULTIMEDIA = 1
        private const val CLAVIER = 2
        private const val SYSTEME = 3

        private fun court(code: Int): UUID =
            UUID.fromString("0000%04x-0000-1000-8000-00805f9b34fb".format(code))

        private val HID = court(0x1812)
        private val BATTERIE = court(0x180F)
        private val FICHE = court(0x180A)
        private val RAPPORT = court(0x2A4D)
        private val PLAN = court(0x2A4B)
        private val INFORMATION = court(0x2A4A)
        private val CONTROLE = court(0x2A4C)
        private val PROTOCOLE = court(0x2A4E)
        private val NIVEAU = court(0x2A19)
        private val ABONNEMENT = court(0x2902)
        private val REFERENCE = court(0x2908)

        /** Touches multimédia (1), clavier (2), puis éteindre / veille / réveil (3). */
        private val DESCRIPTEUR = octets(
            0x05, 0x0C, 0x09, 0x01, 0xA1, 0x01, 0x85, MULTIMEDIA,
            0x15, 0x00, 0x26, 0xFF, 0x03, 0x19, 0x00, 0x2A, 0xFF, 0x03,
            0x75, 0x10, 0x95, 0x01, 0x81, 0x00, 0xC0,
            0x05, 0x01, 0x09, 0x06, 0xA1, 0x01, 0x85, CLAVIER, 0x05, 0x07,
            0x19, 0xE0, 0x29, 0xE7, 0x15, 0x00, 0x25, 0x01, 0x75, 0x01, 0x95, 0x08, 0x81, 0x02,
            0x95, 0x01, 0x75, 0x08, 0x81, 0x01,
            0x95, 0x06, 0x75, 0x08, 0x15, 0x00, 0x25, 0x65, 0x19, 0x00, 0x29, 0x65, 0x81, 0x00, 0xC0,
            0x05, 0x01, 0x09, 0x80, 0xA1, 0x01, 0x85, SYSTEME, 0x15, 0x00, 0x25, 0x01,
            0x19, 0x81, 0x29, 0x83, 0x75, 0x01, 0x95, 0x03, 0x81, 0x02,
            0x95, 0x05, 0x81, 0x01, 0xC0,
        )

        private fun octets(vararg v: Int) = ByteArray(v.size) { v[it].toByte() }
        private fun taille(rapport: Int) = when (rapport) {
            CLAVIER -> 8
            MULTIMEDIA -> 2
            else -> 1
        }
    }

    private class Appui(val page: Int, val usage: Int, val fin: (Boolean) -> Unit)

    private val principal = Handler(Looper.getMainLooper())
    private var serveur: BluetoothGattServer? = null
    private val aAjouter = ArrayDeque<BluetoothGattService>()
    private val rapports = HashMap<Int, BluetoothGattCharacteristic>()
    private var pret = false
    private var annonce = false
    private var ferme = false

    /** Vrai pendant l'association : la première TV qui s'abonne aux touches est la bonne. */
    private var association = false
    private var connue = ""
    private var tv: BluetoothDevice? = null
    private val abonnements = ConcurrentHashMap<String, ByteArray>()
    private val attente = ArrayDeque<Appui>()

    /** Rapports à envoyer un par un : Android refuse le suivant tant que l'autre n'est pas parti. */
    private val envois = ArrayDeque<Pair<BluetoothGattCharacteristic, ByteArray>>()
    private var occupe = false

    private val rappel = object : BluetoothGattServerCallback() {
        override fun onServiceAdded(status: Int, service: BluetoothGattService) {
            principal.post {
                if (status != BluetoothGatt.GATT_SUCCESS && service.uuid == HID) {
                    echouer("service")
                } else {
                    ajouter()
                }
            }
        }

        override fun onConnectionStateChange(device: BluetoothDevice, status: Int, newState: Int) {
            principal.post {
                if (newState == BluetoothProfile.STATE_CONNECTED) {
                    // Montre, écouteurs… passent aussi par ici : seule la TV connue est retenue.
                    if (!association && device.address == connue) adopter(device)
                } else if (newState == BluetoothProfile.STATE_DISCONNECTED) {
                    abonnements.keys.removeAll { it.startsWith(device.address) }
                    if (tv?.address == device.address) {
                        tv = null
                        envois.clear()
                        occupe = false
                        prevenir("deconnecte", "", device.address)
                        annoncer()
                    }
                }
            }
        }

        override fun onCharacteristicReadRequest(
            device: BluetoothDevice, requestId: Int, offset: Int, characteristic: BluetoothGattCharacteristic,
        ) {
            val valeur = when (characteristic.uuid) {
                PLAN -> DESCRIPTEUR
                // Version 1.11, sait réveiller la TV, reste joignable.
                INFORMATION -> octets(0x11, 0x01, 0x00, 0x03)
                PROTOCOLE -> octets(1)
                NIVEAU -> octets(100)
                RAPPORT -> ByteArray(taille(rapports.entries.firstOrNull { it.value === characteristic }?.key ?: 0))
                court(0x2A29) -> "Faxel".toByteArray()
                court(0x2A24) -> "Fremote".toByteArray()
                court(0x2A50) -> octets(0x01, 0xE0, 0x00, 0x01, 0x00, 0x00, 0x01)
                else -> ByteArray(0)
            }
            repondre(device, requestId, offset, valeur)
        }

        override fun onDescriptorReadRequest(
            device: BluetoothDevice, requestId: Int, offset: Int, descriptor: BluetoothGattDescriptor,
        ) {
            val valeur = if (descriptor.uuid == REFERENCE) {
                val id = rapports.entries.firstOrNull { it.value === descriptor.characteristic }?.key ?: 0
                octets(id, 1)
            } else {
                abonnements[cle(device, descriptor.characteristic)] ?: BluetoothGattDescriptor.DISABLE_NOTIFICATION_VALUE
            }
            repondre(device, requestId, offset, valeur)
        }

        override fun onCharacteristicWriteRequest(
            device: BluetoothDevice, requestId: Int, characteristic: BluetoothGattCharacteristic,
            preparedWrite: Boolean, responseNeeded: Boolean, offset: Int, value: ByteArray?,
        ) {
            if (responseNeeded) repondre(device, requestId, 0, value ?: ByteArray(0))
        }

        override fun onDescriptorWriteRequest(
            device: BluetoothDevice, requestId: Int, descriptor: BluetoothGattDescriptor,
            preparedWrite: Boolean, responseNeeded: Boolean, offset: Int, value: ByteArray?,
        ) {
            val v = value ?: ByteArray(0)
            if (descriptor.uuid == ABONNEMENT) abonnements[cle(device, descriptor.characteristic)] = v
            if (responseNeeded) repondre(device, requestId, 0, v)
            // S'abonner aux touches, c'est se servir de Fremote comme télécommande.
            val touches = descriptor.uuid == ABONNEMENT && descriptor.characteristic.uuid == RAPPORT && v.any { it.toInt() != 0 }
            if (touches) principal.post { if (association || device.address == connue) adopter(device) }
        }

        override fun onNotificationSent(device: BluetoothDevice, status: Int) {
            principal.post { suivant() }
        }
    }

    private fun cle(d: BluetoothDevice, c: BluetoothGattCharacteristic) = "${d.address}/${c.uuid}/${c.instanceId}"

    private fun repondre(device: BluetoothDevice, id: Int, offset: Int, valeur: ByteArray) {
        // Une longue réponse est lue en plusieurs fois, à partir d'un décalage.
        val suite = if (offset >= valeur.size) ByteArray(0) else valeur.copyOfRange(offset, valeur.size)
        try {
            serveur?.sendResponse(device, id, BluetoothGatt.GATT_SUCCESS, offset, suite)
        } catch (e: SecurityException) {
            // autorisation retirée entre-temps
        }
    }

    private val annonceur = object : AdvertiseCallback() {
        override fun onStartSuccess(settingsInEffect: AdvertiseSettings?) {
            principal.post { prevenir("annonce", gestionnaire.adapter?.name ?: "", "") }
        }

        override fun onStartFailure(errorCode: Int) {
            principal.post {
                annonce = false
                if (errorCode == ADVERTISE_FAILED_DATA_TOO_LARGE && avecNom) {
                    avecNom = false     // nom du téléphone trop long : la TV le lira après
                    annoncer()
                } else if (errorCode != ADVERTISE_FAILED_ALREADY_STARTED) {
                    echouer("annonce")
                }
            }
        }
    }
    private var avecNom = true

    // ---------- Mise en place ----------

    fun associer() {
        val deja = tv
        if (deja != null) {     // la TV est déjà liée : rien à refaire
            principal.post { prevenir("connecte", deja.name ?: "", deja.address) }
            return
        }
        association = true
        ouvrir()
    }

    /** TV déjà associée : on se rend visible pour qu'elle se reconnecte toute seule. */
    fun preparer(adresse: String) {
        connue = adresse
        ouvrir()
    }

    /** L'app n'est plus à l'écran : la liaison reste, mais le téléphone ne s'annonce plus. */
    fun pause() {
        association = false
        taire()
    }

    private fun ouvrir() {
        if (ferme) return
        val s = serveur
        if (s != null) {
            if (pret) annoncer()
            return
        }
        val neuf = gestionnaire.openGattServer(contexte, rappel)
        if (neuf == null) {
            echouer("service")
            return
        }
        serveur = neuf
        aAjouter.clear()
        aAjouter += batterie()
        aAjouter += fiche()
        aAjouter += touches()
        ajouter()
    }

    private fun ajouter() {
        val s = aAjouter.removeFirstOrNull()
        if (s != null) {
            if (serveur?.addService(s) != true) echouer("service")
            return
        }
        pret = true
        annoncer()
    }

    private fun lecture(uuid: UUID) = BluetoothGattCharacteristic(
        uuid, BluetoothGattCharacteristic.PROPERTY_READ, BluetoothGattCharacteristic.PERMISSION_READ_ENCRYPTED,
    )

    private fun abonnable(uuid: UUID) = BluetoothGattCharacteristic(
        uuid,
        BluetoothGattCharacteristic.PROPERTY_READ or BluetoothGattCharacteristic.PROPERTY_NOTIFY,
        BluetoothGattCharacteristic.PERMISSION_READ_ENCRYPTED,
    ).apply {
        addDescriptor(
            BluetoothGattDescriptor(
                ABONNEMENT,
                BluetoothGattDescriptor.PERMISSION_READ_ENCRYPTED or BluetoothGattDescriptor.PERMISSION_WRITE_ENCRYPTED,
            )
        )
    }

    private fun batterie() = BluetoothGattService(BATTERIE, BluetoothGattService.SERVICE_TYPE_PRIMARY).apply {
        addCharacteristic(abonnable(NIVEAU))
    }

    private fun fiche() = BluetoothGattService(FICHE, BluetoothGattService.SERVICE_TYPE_PRIMARY).apply {
        for (code in intArrayOf(0x2A29, 0x2A24, 0x2A50)) addCharacteristic(lecture(court(code)))
    }

    private fun touches() = BluetoothGattService(HID, BluetoothGattService.SERVICE_TYPE_PRIMARY).apply {
        addCharacteristic(lecture(INFORMATION))
        addCharacteristic(lecture(PLAN))
        addCharacteristic(
            BluetoothGattCharacteristic(
                CONTROLE, BluetoothGattCharacteristic.PROPERTY_WRITE_NO_RESPONSE,
                BluetoothGattCharacteristic.PERMISSION_WRITE_ENCRYPTED,
            )
        )
        addCharacteristic(
            BluetoothGattCharacteristic(
                PROTOCOLE,
                BluetoothGattCharacteristic.PROPERTY_READ or BluetoothGattCharacteristic.PROPERTY_WRITE_NO_RESPONSE,
                BluetoothGattCharacteristic.PERMISSION_READ_ENCRYPTED or BluetoothGattCharacteristic.PERMISSION_WRITE_ENCRYPTED,
            )
        )
        for (id in intArrayOf(MULTIMEDIA, CLAVIER, SYSTEME)) {
            val c = abonnable(RAPPORT)
            c.addDescriptor(BluetoothGattDescriptor(REFERENCE, BluetoothGattDescriptor.PERMISSION_READ_ENCRYPTED))
            rapports[id] = c
            addCharacteristic(c)
        }
    }

    private fun annoncer() {
        if (annonce || !pret || ferme || tv != null) return
        if (!association && connue.isEmpty()) return
        val diffuseur = gestionnaire.adapter?.bluetoothLeAdvertiser
        if (diffuseur == null) {
            echouer("absent")
            return
        }
        annonce = true
        diffuseur.startAdvertising(
            AdvertiseSettings.Builder()
                .setAdvertiseMode(AdvertiseSettings.ADVERTISE_MODE_LOW_LATENCY)
                .setTxPowerLevel(AdvertiseSettings.ADVERTISE_TX_POWER_HIGH)
                .setConnectable(true)
                .setTimeout(0)
                .build(),
            AdvertiseData.Builder().addServiceUuid(ParcelUuid(HID)).build(),
            AdvertiseData.Builder().setIncludeDeviceName(avecNom).build(),
            annonceur,
        )
    }

    private fun taire() {
        if (!annonce) return
        annonce = false
        try {
            gestionnaire.adapter?.bluetoothLeAdvertiser?.stopAdvertising(annonceur)
        } catch (e: RuntimeException) {
            // Bluetooth éteint ou autorisation retirée
        }
    }

    private fun echouer(raison: String) {
        association = false
        prevenir("echec", raison, "")
        while (attente.isNotEmpty()) attente.removeFirst().fin(false)
        if (raison == "service") {
            serveur?.close()
            serveur = null
            pret = false
        }
    }

    // ---------- TV ----------

    private fun adopter(device: BluetoothDevice) {
        if (tv?.address == device.address) return
        tv = device
        association = false
        connue = device.address
        envois.clear()
        occupe = false
        // Sans cela, Android coupe la liaison dès que la TV n'a plus rien à lire.
        serveur?.connect(device, false)
        taire()
        prevenir("connecte", device.name ?: "", device.address)
        // La TV met un instant à écouter les touches après la liaison.
        principal.postDelayed({
            while (tv != null && attente.isNotEmpty()) {
                val a = attente.removeFirst()
                // La TV vient d'être jointe : « Marche » veut dire « réveille-toi », pas « change d'état ».
                val reveil = a.page == 12 && a.usage == 0x30
                a.fin(if (reveil) presser(1, 0x83) else presser(a.page, a.usage))
            }
        }, 700)
    }

    private fun presser(page: Int, usage: Int): Boolean {
        val id = when (page) {
            7 -> CLAVIER
            1 -> SYSTEME
            else -> MULTIMEDIA
        }
        val c = rapports[id] ?: return false
        if (tv == null) return false
        val appui = when (id) {
            CLAVIER -> ByteArray(8).also { it[2] = usage.toByte() }
            SYSTEME -> octets(1 shl (usage - 0x81))
            else -> octets(usage and 0xFF, usage shr 8)
        }
        envois += c to appui
        envois += c to ByteArray(appui.size)
        if (!occupe) suivant()
        return true
    }

    @Suppress("DEPRECATION")
    private fun suivant() {
        occupe = false
        val d = tv ?: return
        val (c, v) = envois.removeFirstOrNull() ?: return
        occupe = true
        c.value = v
        val parti = try {
            serveur?.notifyCharacteristicChanged(d, c, false) == true
        } catch (e: SecurityException) {
            false
        }
        if (!parti) principal.postDelayed({ if (occupe) suivant() }, 60)
    }

    fun touche(adresse: String, page: Int, usage: Int, fin: (Boolean) -> Unit) {
        connue = adresse
        if (tv != null) {
            fin(presser(page, usage))
            return
        }
        if (attente.size >= 3) attente.removeFirst().fin(false)
        val a = Appui(page, usage, fin)
        attente += a
        ouvrir()
        principal.postDelayed({ if (attente.remove(a)) a.fin(false) }, 10_000)
    }

    fun oublier() {
        connue = ""
        tv?.let { serveur?.cancelConnection(it) }
        tv = null
        taire()
    }

    fun fermer() {
        ferme = true
        principal.removeCallbacksAndMessages(null)
        taire()
        try {
            serveur?.close()
        } catch (e: SecurityException) {
            // autorisation retirée
        }
        serveur = null
    }
}
