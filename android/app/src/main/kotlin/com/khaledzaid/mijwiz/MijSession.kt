package com.khaledzaid.mijwiz

import android.content.ComponentName
import android.content.Context
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.support.v4.media.MediaBrowserCompat
import android.support.v4.media.session.MediaControllerCompat
import com.ryanheise.audioservice.AudioService

/**
 * Reaches the playback service from outside the app (quick-settings tile,
 * alarm, notifications). Connecting starts MijWiz's player if it isn't
 * running, the same way Android Auto does.
 */
object MijSession {
    fun send(
        ctx: Context,
        action: String,
        extras: Bundle? = null,
        holdMs: Long = 1500,
        done: (MediaControllerCompat?) -> Unit = {},
    ) {
        val app = ctx.applicationContext
        val main = Handler(Looper.getMainLooper())
        val holder = arrayOfNulls<MediaBrowserCompat>(1)
        val browser = MediaBrowserCompat(app, ComponentName(app, AudioService::class.java), object : MediaBrowserCompat.ConnectionCallback() {
            override fun onConnected() {
                val b = holder[0] ?: return
                try {
                    val controller = MediaControllerCompat(app, b.sessionToken)
                    controller.transportControls.sendCustomAction(action, extras ?: Bundle())
                    main.postDelayed({
                        try {
                            done(controller)
                        } catch (_: Exception) {
                        }
                        b.disconnect()
                    }, holdMs)
                } catch (_: Exception) {
                    b.disconnect()
                    done(null)
                }
            }

            override fun onConnectionFailed() {
                done(null)
            }
        }, null)
        holder[0] = browser
        browser.connect()
    }
}
