package com.khaledzaid.mijwiz

import android.content.Intent
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// AudioServiceActivity shares the Flutter engine with the playback service,
// which keeps music going in the background and in Android Auto.
class MainActivity : AudioServiceActivity() {
    private var shareChannel: MethodChannel? = null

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
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (SharedText.pending != null) shareChannel?.invokeMethod("shared", null)
    }

    override fun onResume() {
        super.onResume()
        if (SharedText.pending != null) shareChannel?.invokeMethod("shared", null)
    }
}
