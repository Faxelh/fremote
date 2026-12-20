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
    private var channel: MethodChannel? = null
    private var initialAction: String? = null
    private var adb: AdbBridge? = null
    private var system: MethodChannel? = null

    /** Boutons de volume du téléphone → volume de la TV (si activé dans Fremote). */
    var volumeKeysToTv = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        initialAction = actionFrom(intent)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        adb = AdbBridge(messenger)
        val sys = MethodChannel(messenger, "fremote/system")
        sys.setMethodCallHandler { call, result ->
            if (call.method == "setVolumeKeys") {
                volumeKeysToTv = call.arguments as? Boolean ?: false
                result.success(null)
            } else {
                result.notImplemented()
            }
        }
        system = sys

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
        channel = ch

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

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (volumeKeysToTv &&
            (event.keyCode == KeyEvent.KEYCODE_VOLUME_UP || event.keyCode == KeyEvent.KEYCODE_VOLUME_DOWN)
        ) {
            if (event.action == KeyEvent.ACTION_DOWN) {
                system?.invokeMethod("volumeKey", if (event.keyCode == KeyEvent.KEYCODE_VOLUME_UP) "up" else "down")
            }
            return true
        }
        return super.dispatchKeyEvent(event)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val action = actionFrom(intent) ?: return
        channel?.invokeMethod("action", action)
    }

    private fun actionFrom(intent: Intent?): String? {
        val data = intent?.data ?: return null
        if (data.scheme != "fremote") return null
        return data.lastPathSegment
    }
}
