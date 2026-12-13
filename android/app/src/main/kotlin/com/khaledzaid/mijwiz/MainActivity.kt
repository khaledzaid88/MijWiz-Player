package com.khaledzaid.mijwiz

import android.content.Intent
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// AudioServiceActivity shares the Flutter engine with the playback service,
// which keeps music going in the background and in Android Auto.
class MainActivity : AudioServiceActivity() {
    private var shareChannel: MethodChannel? = null
    private var appChannel: MethodChannel? = null
    private var pendingAction: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Text shared to MijWiz from other apps (see ShareActivity).
        shareChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mijwiz/share").also {
            it.setMethodCallHandler { call, result ->
                if (call.method == "take") {
                    result.success(SharedText.pending)
                    SharedText.pending = null
                } else {
                    result.notImplemented()
                }
            }
        }
        // Update notifications, and what to open when MijWiz is opened from one.
        appChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mijwiz/app").also {
            it.setMethodCallHandler { call, result ->
                when (call.method) {
                    "takeAction" -> {
                        result.success(pendingAction)
                        pendingAction = null
                    }
                    "updateNotificationsEnabled" -> result.success(UpdateNotifier.enabled(this))
                    "setUpdateNotifications" -> {
                        UpdateNotifier.setEnabled(this, call.arguments == true)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
        if (intent?.action == UpdateNotifier.ACTION_UPDATE) pendingAction = "update"
        UpdateNotifier.schedule(this)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (SharedText.pending != null) shareChannel?.invokeMethod("shared", null)
        if (intent.action == UpdateNotifier.ACTION_UPDATE) {
            pendingAction = "update"
            appChannel?.invokeMethod("action", null)
        }
    }

    override fun onResume() {
        super.onResume()
        if (SharedText.pending != null) shareChannel?.invokeMethod("shared", null)
        if (pendingAction != null) appChannel?.invokeMethod("action", null)
    }
}
