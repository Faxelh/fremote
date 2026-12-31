package com.faxel.fremote

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.view.KeyEvent
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private var actions: MethodChannel? = null
    private var system: MethodChannel? = null
    private var initialAction: String? = null
    private var horsWifi: HorsWifi? = null
    private var notificationsDemandees: MethodChannel.Result? = null

    /** Les boutons de volume du téléphone pilotent la TV (réglé depuis Fremote). */
    private var volumeKeysToTv = false

    /**
     * La TV est sur le Wi-Fi. Quand Android préfère un autre réseau (Wi-Fi sans Internet, VPN), les
     * connexions de Fremote sont ramenées vers le Wi-Fi ; sinon Android garde le choix.
     */
    @Suppress("DEPRECATION")
    private fun parWifi(voulu: Boolean): Boolean = try {
        val cm = getSystemService(android.content.Context.CONNECTIVITY_SERVICE) as android.net.ConnectivityManager
        fun local(n: android.net.Network?): Boolean {
            val c = n?.let { cm.getNetworkCapabilities(it) } ?: return false
            return !c.hasTransport(android.net.NetworkCapabilities.TRANSPORT_VPN) &&
                (c.hasTransport(android.net.NetworkCapabilities.TRANSPORT_WIFI) ||
                    c.hasTransport(android.net.NetworkCapabilities.TRANSPORT_ETHERNET))
        }
        // null quand il n'y a rien à corriger, ou plus de Wi-Fi : Fremote ne reste jamais sur un réseau disparu.
        val wifi = if (!voulu || local(cm.activeNetwork)) null else cm.allNetworks.firstOrNull { local(it) }
        cm.bindProcessToNetwork(wifi) && wifi != null
    } catch (_: Exception) {
        false
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        initialAction = actionFrom(intent)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        AdbBridge(messenger)
        horsWifi?.fermer()
        horsWifi = HorsWifi(this, messenger)

        // Rappels de programme
        MethodChannel(messenger, "fremote/rappels").setMethodCallHandler { call, result ->
            when (call.method) {
                "autoriser" -> {
                    if (Build.VERSION.SDK_INT < 33 ||
                        checkSelfPermission(NOTIFIER) == android.content.pm.PackageManager.PERMISSION_GRANTED
                    ) {
                        result.success(true)
                    } else {
                        notificationsDemandees?.success(false)
                        notificationsDemandees = result
                        requestPermissions(arrayOf(NOTIFIER), DEMANDE_RAPPELS)
                    }
                }
                "programmer" -> {
                    Rappels.programmer(
                        this, call.argument<Number>("id")!!.toInt(), call.argument<String>("titre")!!,
                        call.argument<String>("texte")!!, call.argument<Number>("quand")!!.toLong(),
                        call.argument<Number>("jours")!!.toInt(),
                    )
                    result.success(null)
                }
                "annuler" -> {
                    Rappels.annuler(this, (call.arguments as Number).toInt())
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        // Raccourcis et widget d'écran d'accueil
        val ch = MethodChannel(messenger, "fremote/actions")
        ch.setMethodCallHandler { call, result ->
            if (call.method == "getInitialAction") {
                result.success(initialAction)
                initialAction = null
            } else {
                result.notImplemented()
            }
        }
        actions = ch

        // Boutons de volume du téléphone
        val sys = MethodChannel(messenger, "fremote/system")
        sys.setMethodCallHandler { call, result ->
            when (call.method) {
                "setVolumeKeys" -> {
                    volumeKeysToTv = call.arguments as? Boolean ?: false
                    result.success(volumeKeysToTv)
                }
                "volumeKeysEnabled" -> result.success(volumeKeysToTv)
                "parWifi" -> result.success(parWifi(call.arguments as? Boolean ?: false))
                else -> result.notImplemented()
            }
        }
        system = sys

        // Mises à jour intégrées : installation de l'APK téléchargé
        MethodChannel(messenger, "fremote/update").setMethodCallHandler { call, result ->
            when (call.method) {
                "cacheDir" -> result.success(cacheDir.absolutePath)
                "canInstall" -> result.success(
                    Build.VERSION.SDK_INT < Build.VERSION_CODES.O || packageManager.canRequestPackageInstalls()
                )
                "openInstallSettings" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        startActivity(
                            Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName"))
                                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        )
                    }
                    result.success(null)
                }
                "installApk" -> {
                    try {
                        val path = call.argument<String>("path")!!
                        val uri = FileProvider.getUriForFile(this, "$packageName.files", File(path))
                        startActivity(
                            Intent(Intent.ACTION_VIEW)
                                .setDataAndType(uri, "application/vnd.android.package-archive")
                                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                        )
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("install", e.message, null)
                    }
                }
                "setIcon" -> {
                    // Icône au choix : on active un alias et on désactive les autres.
                    try {
                        val wanted = call.arguments as String
                        val pm = packageManager
                        for (alias in ICONS) {
                            val comp = android.content.ComponentName(packageName, "$packageName.Icon$alias")
                            val state = if (alias == wanted) {
                                android.content.pm.PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                            } else {
                                android.content.pm.PackageManager.COMPONENT_ENABLED_STATE_DISABLED
                            }
                            pm.setComponentEnabledSetting(
                                comp, state, android.content.pm.PackageManager.DONT_KILL_APP
                            )
                        }
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("icon", e.message, null)
                    }
                }
                "openCastSettings" -> {
                    // Recopie d'écran : réglages « Caster » d'Android, sinon Google Home.
                    val tries = listOf(
                        Intent("android.settings.CAST_SETTINGS"),
                        Intent("android.settings.WIFI_DISPLAY_SETTINGS"),
                        packageManager.getLaunchIntentForPackage("com.google.android.apps.chromecast.app"),
                    )
                    var ok = false
                    for (i in tries) {
                        if (i == null) continue
                        try {
                            startActivity(i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                            ok = true
                            break
                        } catch (e: Exception) {
                        }
                    }
                    result.success(ok)
                }
                else -> result.notImplemented()
            }
        }
    }

    companion object {
        const val NOTIFIER = "android.permission.POST_NOTIFICATIONS"
        const val DEMANDE_RAPPELS = 7841

        /** Suffixes des alias d'icône déclarés dans le manifeste. */
        val ICONS = listOf("Original", "Nuit", "Corail", "Foret", "Violet", "Minimal")
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == HorsWifi.DEMANDE) horsWifi?.permissionRepondue()
        if (requestCode == DEMANDE_RAPPELS) {
            notificationsDemandees?.success(grantResults.firstOrNull() == android.content.pm.PackageManager.PERMISSION_GRANTED)
            notificationsDemandees = null
        }
        if (requestCode == HorsWifi.DEMANDE_BLE) horsWifi?.permissionBleRepondue()
    }

    override fun onDestroy() {
        horsWifi?.fermer()
        horsWifi = null
        super.onDestroy()
    }

    private fun isVolumeKey(code: Int) =
        code == KeyEvent.KEYCODE_VOLUME_UP || code == KeyEvent.KEYCODE_VOLUME_DOWN

    private fun forwardVolume(event: KeyEvent): Boolean {
        if (!volumeKeysToTv || !isVolumeKey(event.keyCode)) return false
        if (event.action == KeyEvent.ACTION_DOWN) {
            // repeatCount > 0 : touche maintenue, la TV reçoit une touche de plus.
            system?.invokeMethod(
                "volumeKey",
                if (event.keyCode == KeyEvent.KEYCODE_VOLUME_UP) "up" else "down",
            )
        }
        return true
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (forwardVolume(event)) return true
        return super.dispatchKeyEvent(event)
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent): Boolean {
        if (volumeKeysToTv && isVolumeKey(keyCode)) return forwardVolume(event)
        return super.onKeyDown(keyCode, event)
    }

    override fun onKeyUp(keyCode: Int, event: KeyEvent): Boolean {
        if (volumeKeysToTv && isVolumeKey(keyCode)) return true
        return super.onKeyUp(keyCode, event)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val action = actionFrom(intent) ?: return
        actions?.invokeMethod("action", action)
    }

    private fun actionFrom(intent: Intent?): String? {
        val data = intent?.data ?: return null
        if (data.scheme != "fremote") return null
        return data.lastPathSegment
    }
}
