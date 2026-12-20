package com.faxel.fremote

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null
    private var initialAction: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        initialAction = actionFrom(intent)
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fremote/actions")
        ch.setMethodCallHandler { call, result ->
            if (call.method == "getInitialAction") {
                result.success(initialAction)
                initialAction = null
            } else {
                result.notImplemented()
            }
        }
        channel = ch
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
