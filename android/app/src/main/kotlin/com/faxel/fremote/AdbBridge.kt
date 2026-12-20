package com.faxel.fremote

import android.os.Handler
import android.os.Looper
import android.util.Base64
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.github.muntashirakon.adb.AbsAdbConnectionManager
import io.github.muntashirakon.adb.AdbStream
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileInputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.security.KeyFactory
import java.security.PrivateKey
import java.security.cert.Certificate
import java.security.cert.CertificateFactory
import java.security.spec.PKCS8EncodedKeySpec
import java.util.concurrent.Executors
import java.util.concurrent.locks.ReentrantLock
import kotlin.concurrent.withLock
import java.util.concurrent.TimeUnit

/** Connexion ADB gérée par libadb-android : ADB classique (5555) et débogage sans fil (TLS + appairage). */
class FremoteAdbManager(certPem: String, keyPem: String, private val name: String) : AbsAdbConnectionManager() {
    private val key: PrivateKey
    private val cert: Certificate

    init {
        setApi(30)
        setTimeout(60, TimeUnit.SECONDS)
        cert = CertificateFactory.getInstance("X.509")
            .generateCertificate(ByteArrayInputStream(certPem.toByteArray()))
        val body = keyPem.lines().filter { !it.startsWith("-----") }.joinToString("")
        key = KeyFactory.getInstance("RSA")
            .generatePrivate(PKCS8EncodedKeySpec(Base64.decode(body, Base64.DEFAULT)))
    }

    override fun getPrivateKey(): PrivateKey = key
    override fun getCertificate(): Certificate = cert
    override fun getDeviceName(): String = name
}

class AdbBridge(messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "fremote/adb")
    // Plusieurs fils : une commande lente ne bloque plus toutes les autres.
    private val worker = Executors.newCachedThreadPool()
    private val timer = Executors.newScheduledThreadPool(1)
    private var connectedTo: String? = null
    private var lastHost: String? = null
    private var lastPort: Int = 5555
    private val main = Handler(Looper.getMainLooper())
    private var manager: FremoteAdbManager? = null

    /** Une seule opération ADB à la fois : deux flux ouverts en même temps
     *  faisaient tomber la connexion (« connect() must be called first »). */
    /** Une seule opération ADB à la fois, et dans l'ordre d'arrivée : sans
     *  équité, une capture d'écran qui revient sans cesse peut faire attendre
     *  un simple « input tap » jusqu'au délai de garde. */
    private val adbLock = ReentrantLock(true)

    init {
        channel.setMethodCallHandler { call, result -> handle(call, result) }
    }

    private fun ok(result: MethodChannel.Result, value: Any?) = main.post { result.success(value) }
    private fun fail(result: MethodChannel.Result, e: Throwable) =
        main.post { result.error("adb", e.message ?: e.javaClass.simpleName, e.javaClass.simpleName) }

    private fun manager(call: MethodCall): FremoteAdbManager {
        val m = manager
        if (m != null) return m
        val created = FremoteAdbManager(
            call.argument<String>("cert")!!,
            call.argument<String>("key")!!,
            call.argument<String>("name") ?: "Fremote",
        )
        manager = created
        return created
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        worker.execute {
            try {
                when (call.method) {
                    "pair" -> adbLock.withLock {
                        val m = manager(call)
                        ok(result, m.pair(call.argument<String>("host")!!, call.argument<Int>("port")!!,
                            call.argument<String>("code")!!))
                    }
                    "connect" -> adbLock.withLock {
                        val m = manager(call)
                        val host = call.argument<String>("host")!!
                        val port = call.argument<Int>("port")!!
                        lastHost = host
                        lastPort = port
                        val target = "$host:$port"
                        if (m.isConnected && connectedTo == target) {
                            ok(result, true)
                        } else {
                            if (m.isConnected) {
                                try {
                                    m.disconnect()
                                } catch (e: Exception) {
                                }
                            }
                            m.connect(host, port)
                            if (m.isConnected) connectedTo = target
                            ok(result, m.isConnected)
                        }
                    }
                    "isConnected" -> ok(result, manager?.isConnected == true)
                    "disconnect" -> adbLock.withLock {
                        try {
                            manager?.disconnect()
                        } catch (e: Exception) {
                        }
                        connectedTo = null
                        ok(result, true)
                    }
                    "shell" -> adbLock.withLock {
                        val cmd = "shell:" + call.argument<String>("cmd")!!
                        val seconds = (call.argument<Int>("timeout") ?: 40).toLong()
                        val stream = openStream(cmd)
                        // Délai de garde : on ferme le flux s'il ne se termine pas.
                        val guard = timer.schedule(Runnable {
                            try {
                                stream.close()
                            } catch (e: Exception) {
                            }
                        }, seconds, TimeUnit.SECONDS)
                        val out = readAll(stream)
                        guard.cancel(false)
                        ok(result, out)
                    }
                    "screencap" -> adbLock.withLock {
                        alive()
                        ok(result, screencap())
                    }
                    "pushExec" -> adbLock.withLock {
                        alive()
                        pushExec(call.argument<String>("local")!!, call.argument<String>("remote")!!,
                            call.argument<Int>("id") ?: 0)
                        ok(result, true)
                    }
                    "installStream" -> adbLock.withLock {
                        alive()
                        ok(result, installStream(call.argument<String>("local")!!,
                            call.argument<Int>("id") ?: 0))
                    }
                    "push" -> adbLock.withLock {
                        val m = alive()
                        push(m, call.argument<String>("local")!!, call.argument<String>("remote")!!,
                            call.argument<Int>("id") ?: 0)
                        ok(result, true)
                    }
                    else -> main.post { result.notImplemented() }
                }
            } catch (e: Throwable) {
                fail(result, e)
            }
        }
    }

    /** Renvoie une connexion vivante : si la TV a coupé, on se reconnecte. */
    private fun alive(): FremoteAdbManager {
        val m = manager ?: throw IllegalStateException("Non connecté")
        if (!m.isConnected) {
            val host = lastHost ?: throw IllegalStateException("Non connecté")
            try {
                m.disconnect()
            } catch (e: Exception) {
            }
            m.connect(host, lastPort)
            if (!m.isConnected) throw IllegalStateException("La TV ne répond plus : reconnecte-toi.")
        }
        return m
    }

    /** Ouvre un flux, avec une reconnexion automatique en cas de coupure. */
    private fun openStream(service: String): AdbStream {
        val m = alive()
        return try {
            m.openStream(service)
        } catch (e: Exception) {
            try {
                m.disconnect()
            } catch (e2: Exception) {
            }
            val host = lastHost ?: throw e
            m.connect(host, lastPort)
            if (!m.isConnected) throw e
            m.openStream(service)
        }
    }

    private fun readAll(stream: AdbStream): String {
        val out = ByteArrayOutputStream()
        val input = stream.openInputStream()
        val buf = ByteArray(8192)
        try {
            while (true) {
                val n = input.read(buf, 0, buf.size)
                if (n < 0) break
                out.write(buf, 0, n)
            }
        } catch (e: Exception) {
        }
        try {
            stream.close()
        } catch (e: Exception) {
        }
        return out.toString("UTF-8")
    }

    private fun header(id: String, value: Int): ByteArray {
        val b = ByteBuffer.allocate(8).order(ByteOrder.LITTLE_ENDIAN)
        b.put(id.toByteArray(Charsets.US_ASCII))
        b.putInt(value)
        return b.array()
    }

    /** Copie un fichier sur la TV avec le protocole « sync ». */
    /**
     * Image de l'écran de la TV, en PNG brut. Le flux « exec » ne touche pas
     * aux octets, contrairement au shell : pas besoin de base64.
     */
    private fun screencap(): ByteArray {
        val stream = openStream("exec:screencap -p")
        val out = ByteArrayOutputStream()
        val input = stream.openInputStream()
        val buf = ByteArray(32 * 1024)
        try {
            while (true) {
                val n = input.read(buf, 0, buf.size)
                if (n < 0) break
                out.write(buf, 0, n)
            }
        } catch (e: Exception) {
        }
        try {
            stream.close()
        } catch (e: Exception) {
        }
        return out.toByteArray()
    }

    /** Recopie le fichier dans le flux, en annonçant la progression. */
    private fun copier(file: File, out: java.io.OutputStream, id: Int) {
        val total = file.length().coerceAtLeast(1)
        val buf = ByteArray(64 * 1024)
        var sent = 0L
        var lastPct = -1
        FileInputStream(file).use { fis ->
            while (true) {
                val n = fis.read(buf)
                if (n <= 0) break
                out.write(buf, 0, n)
                sent += n
                val pct = (sent * 100 / total).toInt()
                if (pct != lastPct) {
                    lastPct = pct
                    main.post {
                        channel.invokeMethod("progress",
                            mapOf("id" to id, "value" to sent.toDouble() / total))
                    }
                }
            }
        }
        out.flush()
    }

    /**
     * Copie sans passer par le protocole « sync », que certaines TV refusent :
     * on ouvre un flux exec et on verse le fichier dans un `cat`.
     */
    private fun pushExec(local: String, remote: String, id: Int) {
        val file = File(local)
        val cible = "'" + remote.replace("'", "'\\''") + "'"
        val stream = openStream("exec:cat > $cible")
        try {
            copier(file, stream.openOutputStream(), id)
        } finally {
            try {
                stream.close()
            } catch (e: Exception) {
            }
        }
    }

    /**
     * Installation en flux : l'APK part directement dans `pm install`, sans
     * être déposé sur la TV. Rien à nettoyer ensuite.
     */
    private fun installStream(local: String, id: Int): String {
        val file = File(local)
        val taille = file.length().coerceAtLeast(1)
        val stream = openStream("exec:pm install -r -S $taille")
        try {
            copier(file, stream.openOutputStream(), id)
            return readAll(stream)
        } finally {
            try {
                stream.close()
            } catch (e: Exception) {
            }
        }
    }

    private fun push(m: FremoteAdbManager, local: String, remote: String, id: Int) {
        val file = File(local)
        val total = file.length().coerceAtLeast(1)
        val stream = openStream("sync:")
        val out = stream.openOutputStream()
        val input = stream.openInputStream()
        val spec = "$remote,33188".toByteArray(Charsets.UTF_8)
        out.write(header("SEND", spec.size) + spec)
        out.flush()
        val buf = ByteArray(64 * 1024)
        var sent = 0L
        var lastPct = -1
        FileInputStream(file).use { fis ->
            while (true) {
                val n = fis.read(buf)
                if (n <= 0) break
                out.write(header("DATA", n) + buf.copyOf(n))
                sent += n
                val pct = (sent * 100 / total).toInt()
                if (pct != lastPct) {
                    lastPct = pct
                    main.post { channel.invokeMethod("progress", mapOf("id" to id, "value" to sent.toDouble() / total)) }
                }
            }
        }
        out.write(header("DONE", (System.currentTimeMillis() / 1000).toInt()))
        out.flush()
        val res = ByteArray(8)
        var got = 0
        while (got < 8) {
            val n = input.read(res, got, 8 - got)
            if (n < 0) break
            got += n
        }
        val tag = String(res, 0, 4, Charsets.US_ASCII)
        if (tag == "FAIL") {
            val len = ByteBuffer.wrap(res, 4, 4).order(ByteOrder.LITTLE_ENDIAN).int
            val msg = ByteArray(len)
            var r = 0
            while (r < len) {
                val n = input.read(msg, r, len - r)
                if (n < 0) break
                r += n
            }
            try {
                stream.close()
            } catch (e: Exception) {
            }
            throw IllegalStateException("Copie refusée : " + String(msg, Charsets.UTF_8))
        }
        out.write(header("QUIT", 0))
        out.flush()
        try {
            stream.close()
        } catch (e: Exception) {
        }
    }
}
