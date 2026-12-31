package com.khaledzaid.mijwiz

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import java.io.File
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// AudioServiceActivity shares the Flutter engine with the playback service,
// which keeps music going in the background and in Android Auto.
class MainActivity : AudioServiceActivity() {
    private var shareChannel: MethodChannel? = null
    private var appChannel: MethodChannel? = null
    private var pendingAction: String? = null
    private var pickResult: MethodChannel.Result? = null
    private var fileResult: MethodChannel.Result? = null
    private var fileText: String? = null
    private var video: VideoExporter? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Videos for social media (see VideoExporter).
        video = VideoExporter(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        // The home-screen widget (see MijWidget). Uses only the app context, so
        // it keeps working after this screen closes while music plays on.
        val appCtx = applicationContext
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mijwiz/widget").setMethodCallHandler { call, result ->
            if (call.method == "update") {
                (call.arguments as? Map<*, *>)?.let { MijWidget.update(appCtx, it) }
                result.success(null)
            } else {
                result.notImplemented()
            }
        }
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
                    // Opens Android's installer for a downloaded update (our own
                    // code: the open_filex plugin wasn't reachable from the
                    // shared playback engine).
                    "installApk" -> {
                        try {
                            if (call.argument<Boolean>("dryRun") == true) {
                                // Tests: only check that the file can be handed over.
                                val f = File(call.argument<String>("path")!!)
                                result.success(FileProvider.getUriForFile(this, "$packageName.updatefiles", f).toString())
                            } else if (Build.VERSION.SDK_INT >= 26 && !packageManager.canRequestPackageInstalls()) {
                                startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName"))
                                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                                result.success("permission")
                            } else {
                                val file = File(call.argument<String>("path")!!)
                                val uri = FileProvider.getUriForFile(this, "$packageName.updatefiles", file)
                                startActivity(Intent(Intent.ACTION_VIEW)
                                    .setDataAndType(uri, "application/vnd.android.package-archive")
                                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK))
                                result.success("ok")
                            }
                        } catch (e: Exception) {
                            result.error("install", e.message, null)
                        }
                    }
                    "notify" -> {
                        MijNotify.show(
                            this,
                            call.argument<Int>("id") ?: 1,
                            call.argument<String>("title") ?: "MijWiz",
                            call.argument<String>("text") ?: "",
                            call.argument<String>("do"),
                        )
                        result.success(null)
                    }
                    "getAlarm" -> result.success(MijAlarm.get(this))
                    "setAlarm" -> {
                        (call.arguments as? Map<*, *>)?.let { MijAlarm.set(this, it) }
                        result.success(MijAlarm.get(this))
                    }
                    "isTablet" -> result.success(resources.configuration.smallestScreenWidthDp >= 600)
                    // Keeps the screen on while a video is being made.
                    "keepScreenOn" -> {
                        if (call.arguments == true) {
                            window.addFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        } else {
                            window.clearFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        }
                        result.success(null)
                    }
                    "setUpdateNotifications" -> {
                        UpdateNotifier.setEnabled(this, call.arguments == true)
                        result.success(null)
                    }
                    // Backups: save a file where the person chooses, or open one.
                    "saveFile" -> {
                        fileResult?.success(null)
                        fileResult = result
                        fileText = call.argument<String>("text")
                        val i = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "application/octet-stream"
                            putExtra(Intent.EXTRA_TITLE, call.argument<String>("name") ?: "MijWiz.mijwiz")
                        }
                        @Suppress("DEPRECATION")
                        startActivityForResult(i, REQ_SAVE)
                    }
                    "openFile" -> {
                        fileResult?.success(null)
                        fileResult = result
                        val i = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "*/*"
                        }
                        @Suppress("DEPRECATION")
                        startActivityForResult(i, REQ_OPEN)
                    }
                    // «أغانيي»: songs from the phone, a picture from the gallery.
                    "pickAudio" -> {
                        pickResult?.success(null)
                        pickResult = result
                        @Suppress("DEPRECATION")
                        startActivityForResult(MijPick.audioIntent(), MijPick.REQ_AUDIO)
                    }
                    "pickImage" -> {
                        pickResult?.success(null)
                        pickResult = result
                        @Suppress("DEPRECATION")
                        startActivityForResult(MijPick.imageIntent(), MijPick.REQ_IMAGE)
                    }
                    "saveImage" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        val name = call.argument<String>("name") ?: "MijWiz"
                        if (bytes == null) {
                            result.success(false)
                        } else {
                            Thread {
                                val ok = MijPick.saveImage(this, bytes, name)
                                runOnUiThread { result.success(ok) }
                            }.start()
                        }
                    }
                    "pickVideo" -> {
                        pickResult?.success(null)
                        pickResult = result
                        @Suppress("DEPRECATION")
                        startActivityForResult(MijPick.videoIntent(), MijPick.REQ_VIDEO)
                    }
                    else -> result.notImplemented()
                }
            }
        }
        intent?.let { actionOf(it) }?.let { pendingAction = it }
        UpdateNotifier.schedule(this)
        MijAlarm.schedule(this)
    }

    @Deprecated("Activity results for the backup file pickers")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == MijPick.REQ_AUDIO || requestCode == MijPick.REQ_IMAGE || requestCode == MijPick.REQ_VIDEO) {
            val r = pickResult ?: return
            pickResult = null
            if (resultCode != RESULT_OK) {
                r.success(null)
                return
            }
            // Reading tags and pictures can take a moment: off the main thread.
            Thread {
                val value: Any? = try {
                    when (requestCode) {
                        MijPick.REQ_AUDIO -> MijPick.readAudio(this, data)
                        MijPick.REQ_VIDEO -> MijPick.readVideo(this, data)
                        else -> MijPick.readImage(this, data)
                    }
                } catch (_: Exception) {
                    null
                }
                runOnUiThread { r.success(value) }
            }.start()
            return
        }
        if (requestCode != REQ_SAVE && requestCode != REQ_OPEN) return
        val r = fileResult ?: return
        fileResult = null
        val uri = data?.data
        if (resultCode != RESULT_OK || uri == null) {
            r.success(null)
            return
        }
        try {
            if (requestCode == REQ_SAVE) {
                contentResolver.openOutputStream(uri, "wt")?.use { it.write((fileText ?: "").toByteArray(Charsets.UTF_8)) }
                r.success(true)
            } else {
                val text = contentResolver.openInputStream(uri)?.use { it.readBytes().toString(Charsets.UTF_8) }
                r.success(text)
            }
        } catch (e: Exception) {
            r.error("io", e.message, null)
        } finally {
            fileText = null
        }
    }

    /** What to open: an update notification, a shortcut or a notice. */
    private fun actionOf(i: Intent): String? = when (i.action) {
        UpdateNotifier.ACTION_UPDATE -> "update"
        MijNotify.ACTION_DO -> i.getStringExtra("do")?.takeIf { it.isNotEmpty() }
        else -> null
    }

    companion object {
        private const val REQ_SAVE = 4801
        private const val REQ_OPEN = 4802
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (SharedText.pending != null) shareChannel?.invokeMethod("shared", null)
        actionOf(intent)?.let {
            pendingAction = it
            appChannel?.invokeMethod("action", null)
        }
    }

    override fun onResume() {
        super.onResume()
        if (SharedText.pending != null) shareChannel?.invokeMethod("shared", null)
        if (pendingAction != null) appChannel?.invokeMethod("action", null)
    }
}
