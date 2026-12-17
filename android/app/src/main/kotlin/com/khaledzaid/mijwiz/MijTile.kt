package com.khaledzaid.mijwiz

import android.content.ComponentName
import android.content.Context
import android.graphics.drawable.Icon
import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService
import android.support.v4.media.session.PlaybackStateCompat

/** A quick-settings button: play/pause MijWiz, or carry on from last time. */
class MijTile : TileService() {

    companion object {
        /** Asks the system to redraw the tile (when the song or state changes). */
        fun poke(ctx: Context) {
            try {
                TileService.requestListeningState(ctx, ComponentName(ctx, MijTile::class.java))
            } catch (_: Exception) {
            }
        }
    }

    override fun onStartListening() {
        super.onStartListening()
        show()
    }

    override fun onClick() {
        super.onClick()
        val tile = qsTile
        if (tile != null) {
            // Show the change at once; the real state follows.
            tile.state = if (tile.state == Tile.STATE_ACTIVE) Tile.STATE_INACTIVE else Tile.STATE_ACTIVE
            tile.updateTile()
        }
        MijSession.send(this, "mw_widget_toggle") { c ->
            val st = c?.playbackState?.state
            val playing = st == PlaybackStateCompat.STATE_PLAYING || st == PlaybackStateCompat.STATE_BUFFERING
            getSharedPreferences("mw_widget", MODE_PRIVATE).edit().putBoolean("playing", playing).apply()
            show()
        }
    }

    private fun show() {
        val tile = qsTile ?: return
        val p = getSharedPreferences("mw_widget", MODE_PRIVATE)
        val playing = p.getBoolean("playing", false)
        val title = p.getString("title", "") ?: ""
        tile.icon = Icon.createWithResource(this, R.drawable.mw_logo)
        tile.label = "MijWiz"
        if (Build.VERSION.SDK_INT >= 29) {
            tile.subtitle = when {
                title.isEmpty() -> "تشغيل"
                playing -> title
                else -> "متوقف · $title"
            }
        }
        tile.contentDescription = if (playing) "إيقاف MijWiz" else "تشغيل MijWiz"
        tile.state = if (playing) Tile.STATE_ACTIVE else Tile.STATE_INACTIVE
        tile.updateTile()
    }
}
