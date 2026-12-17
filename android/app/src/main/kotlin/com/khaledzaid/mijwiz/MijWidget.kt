package com.khaledzaid.mijwiz

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Shader
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.support.v4.media.MediaBrowserCompat
import android.support.v4.media.MediaMetadataCompat
import android.support.v4.media.session.MediaControllerCompat
import android.support.v4.media.session.PlaybackStateCompat
import android.widget.RemoteViews
import com.ryanheise.audioservice.AudioService
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin

/**
 * The home-screen widget: what's playing, in the song picture's colours
 * (like the Android Auto media card), with play/pause, previous, next and
 * like. Dart sends the song (see [update]); the buttons talk to the playback
 * service through its media session, which also starts MijWiz if needed.
 */
open class MijWidget : AppWidgetProvider() {

    companion object {
        private const val PREFS = "mw_widget"
        private const val ACT_TOGGLE = "com.khaledzaid.mijwiz.widget.TOGGLE"
        private const val ACT_NEXT = "com.khaledzaid.mijwiz.widget.NEXT"
        private const val ACT_PREV = "com.khaledzaid.mijwiz.widget.PREV"
        private const val ACT_LIKE = "com.khaledzaid.mijwiz.widget.LIKE"
        private val io = Executors.newSingleThreadExecutor()

        /** New song or state from Dart: title, singer, playing, liked, radio, art, headers. */
        fun update(ctx: Context, data: Map<*, *>) {
            val app = ctx.applicationContext
            val p = app.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val url = data["art"] as String?
            val oldUrl = p.getString("art", null)
            p.edit()
                .putString("title", data["title"] as String? ?: "")
                .putString("singer", data["singer"] as String? ?: "")
                .putBoolean("playing", data["playing"] == true)
                .putBoolean("liked", data["liked"] == true)
                .putBoolean("radio", data["radio"] == true)
                .putString("art", url)
                .apply()
            if (url != oldUrl) {
                @Suppress("UNCHECKED_CAST")
                val headers = (data["headers"] as Map<String, String>?) ?: emptyMap()
                io.execute {
                    fetchArt(app, url, headers)
                    Handler(Looper.getMainLooper()).post { refresh(app) }
                }
            } else {
                refresh(app)
            }
        }

        private fun artFile(ctx: Context) = File(ctx.filesDir, "widget_art.img")

        /** Downloads the picture and keeps its main colour (hue, saturation). */
        private fun fetchArt(ctx: Context, url: String?, headers: Map<String, String>) {
            val f = artFile(ctx)
            val p = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            var ok = false
            if (url != null && (url.startsWith("http://") || url.startsWith("https://"))) {
                try {
                    val c = URL(url).openConnection() as HttpURLConnection
                    c.connectTimeout = 8000
                    c.readTimeout = 12000
                    headers.forEach { (k, v) -> c.setRequestProperty(k, v) }
                    c.inputStream.use { input -> f.outputStream().use { input.copyTo(it) } }
                    c.disconnect()
                    ok = true
                } catch (_: Exception) {
                }
            }
            if (!ok) f.delete()
            val hs = if (ok) dominant(f) else null
            p.edit()
                .putFloat("hue", hs?.first ?: 18f)
                .putFloat("sat", hs?.second ?: 0.7f)
                .putBoolean("hasArt", ok)
                .apply()
        }

        /** The most common colourful hue, weighted by colourfulness and brightness. */
        private fun dominant(f: File): Pair<Float, Float>? {
            val opts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(f.path, opts)
            var sample = 1
            while (max(opts.outWidth, opts.outHeight) / sample > 64) sample *= 2
            val bmp = BitmapFactory.decodeFile(f.path, BitmapFactory.Options().apply { inSampleSize = sample })
                ?: return null
            val small = Bitmap.createScaledBitmap(bmp, 24, 24, true)
            val bins = DoubleArray(24)
            val hx = DoubleArray(24)
            val hy = DoubleArray(24)
            var satSum = 0.0
            var wSum = 0.0
            val hsv = FloatArray(3)
            for (y in 0 until 24) for (x in 0 until 24) {
                val c = small.getPixel(x, y)
                Color.colorToHSV(c, hsv)
                val w = if (hsv[2] > 0.12f) (hsv[1] * hsv[2]).toDouble() else 0.0
                if (w <= 0) continue
                val b = (hsv[0] / 15).toInt() % 24
                val a = Math.toRadians(hsv[0].toDouble())
                bins[b] += w
                hx[b] += cos(a) * w
                hy[b] += sin(a) * w
                // HSL saturation of this pixel.
                val r = Color.red(c) / 255.0
                val g = Color.green(c) / 255.0
                val bl = Color.blue(c) / 255.0
                val mx = maxOf(r, g, bl)
                val mn = minOf(r, g, bl)
                val l = (mx + mn) / 2
                val s = if (mx == mn) 0.0 else (mx - mn) / (1 - kotlin.math.abs(2 * l - 1))
                satSum += s * w
                wSum += w
            }
            if (small != bmp) small.recycle()
            bmp.recycle()
            if (wSum < 24 * 24 * 0.02) return Pair(220f, 0.1f)
            fun around(i: Int) = bins[i] + 0.5 * bins[(i + 23) % 24] + 0.5 * bins[(i + 1) % 24]
            var best = 0
            for (b in 1 until 24) if (around(b) > around(best)) best = b
            var x = 0.0
            var y = 0.0
            for (b in intArrayOf((best + 23) % 24, best, (best + 1) % 24)) {
                x += hx[b]; y += hy[b]
            }
            val hue = ((Math.toDegrees(atan2(y, x)) + 360) % 360).toFloat()
            return Pair(hue, (satSum / wSum).coerceIn(0.25, 0.85).toFloat())
        }

        private fun hsl(h: Float, s: Float, l: Float, a: Float = 1f): Int {
            val sat = s.coerceIn(0f, 1f)
            val lig = l.coerceIn(0f, 1f)
            val c = (1 - kotlin.math.abs(2 * lig - 1)) * sat
            val hp = ((h % 360) + 360) % 360 / 60f
            val x = c * (1 - kotlin.math.abs(hp % 2 - 1))
            val (r1, g1, b1) = when {
                hp < 1 -> Triple(c, x, 0f)
                hp < 2 -> Triple(x, c, 0f)
                hp < 3 -> Triple(0f, c, x)
                hp < 4 -> Triple(0f, x, c)
                hp < 5 -> Triple(x, 0f, c)
                else -> Triple(c, 0f, x)
            }
            val m = lig - c / 2
            return Color.argb(
                (a * 255).roundToInt(),
                ((r1 + m) * 255).roundToInt().coerceIn(0, 255),
                ((g1 + m) * 255).roundToInt().coerceIn(0, 255),
                ((b1 + m) * 255).roundToInt().coerceIn(0, 255),
            )
        }

        /** 0: the 4×2 card, 1: a 2×2 square, 2: a 4×1 strip. */
        private val kinds = listOf(
            MijWidget::class.java to 0,
            MijWidgetSmall::class.java to 1,
            MijWidgetStrip::class.java to 2,
        )

        fun refresh(ctx: Context) {
            val mgr = AppWidgetManager.getInstance(ctx)
            for ((cls, kind) in kinds) {
                for (id in mgr.getAppWidgetIds(ComponentName(ctx, cls))) {
                    try {
                        mgr.updateAppWidget(id, views(ctx, mgr, id, kind))
                    } catch (_: Exception) {
                    }
                }
            }
            MijTile.poke(ctx)
        }

        private fun pending(ctx: Context, action: String, code: Int): PendingIntent =
            PendingIntent.getBroadcast(
                ctx, code,
                Intent(ctx, MijWidget::class.java).setAction(action),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )

        internal fun views(ctx: Context, mgr: AppWidgetManager, id: Int, kind: Int): RemoteViews {
            val p = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val h = p.getFloat("hue", 18f)
            val s = p.getFloat("sat", 0.7f)
            val title = p.getString("title", "") ?: ""
            val playing = p.getBoolean("playing", false)
            val liked = p.getBoolean("liked", false)
            val radio = p.getBoolean("radio", false)
            val v = RemoteViews(
                ctx.packageName,
                when (kind) {
                    1 -> R.layout.mw_widget_small
                    2 -> R.layout.mw_widget_strip
                    else -> R.layout.mw_widget
                },
            )

            val opts: Bundle = mgr.getAppWidgetOptions(id)
            val dm = ctx.resources.displayMetrics
            val wDp = max(opts.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, if (kind == 1) 150 else 300), 100)
            val hDp = max(opts.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, if (kind == 2) 64 else 150), 48)
            val scale = min(1f, 700f / (wDp * dm.density))
            val w = (wDp * dm.density * scale).roundToInt().coerceAtLeast(100)
            val hh = (hDp * dm.density * scale).roundToInt().coerceAtLeast(60)
            v.setImageViewBitmap(R.id.mw_bg, background(ctx, w, hh, h, s, 24 * dm.density * scale, p.getBoolean("hasArt", false)))

            v.setTextViewText(R.id.mw_title, if (title.isEmpty()) "MijWiz" else title)
            v.setTextViewText(R.id.mw_singer, if (title.isEmpty()) "اضغط ▶ لتكمل آخر ما سمعت" else (p.getString("singer", "") ?: ""))
            v.setInt(R.id.mw_logo, "setColorFilter", hsl(h, s + 0.1f, 0.8f))
            v.setImageViewBitmap(R.id.mw_play, pill(dm.density, h, s, playing, if (kind == 2) 0.82f else 1f))
            v.setImageViewResource(R.id.mw_like, if (liked) R.drawable.mw_like_on else R.drawable.mw_like)
            v.setViewVisibility(R.id.mw_like, if (radio || kind != 0) android.view.View.GONE else android.view.View.VISIBLE)

            v.setOnClickPendingIntent(R.id.mw_play, pending(ctx, ACT_TOGGLE, 1))
            v.setOnClickPendingIntent(R.id.mw_next, pending(ctx, ACT_NEXT, 2))
            v.setOnClickPendingIntent(R.id.mw_prev, pending(ctx, ACT_PREV, 3))
            v.setOnClickPendingIntent(R.id.mw_like, pending(ctx, ACT_LIKE, 4))
            val open = Intent(ctx, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            v.setOnClickPendingIntent(
                R.id.mw_bg,
                PendingIntent.getActivity(ctx, 5, open, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT),
            )
            return v
        }

        /** The picture (centre-cropped) under a shade of its own colour, with rounded corners. */
        private fun background(ctx: Context, w: Int, h: Int, hue: Float, s: Float, radius: Float, hasArt: Boolean): Bitmap {
            val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
            val c = Canvas(bmp)
            val clip = Path().apply { addRoundRect(RectF(0f, 0f, w.toFloat(), h.toFloat()), radius, radius, Path.Direction.CW) }
            c.clipPath(clip)
            c.drawColor(hsl(hue, s * 0.35f, 0.07f))
            val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
            val art = if (hasArt) {
                val opts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                BitmapFactory.decodeFile(artFile(ctx).path, opts)
                var sample = 1
                while (min(opts.outWidth, opts.outHeight) / (sample * 2) >= max(w, h)) sample *= 2
                BitmapFactory.decodeFile(artFile(ctx).path, BitmapFactory.Options().apply { inSampleSize = sample })
            } else null
            if (art != null) {
                // Centre-crop.
                val k = max(w / art.width.toFloat(), h / art.height.toFloat())
                val sw = (w / k).roundToInt()
                val sh = (h / k).roundToInt()
                val sx = (art.width - sw) / 2
                val sy = (art.height - sh) / 2
                c.drawBitmap(art, Rect(sx, sy, sx + sw, sy + sh), Rect(0, 0, w, h), paint)
                art.recycle()
            } else {
                paint.shader = LinearGradient(0f, 0f, w.toFloat(), h.toFloat(), hsl(hue, s, 0.46f), hsl(hue, s * 0.6f, 0.18f), Shader.TileMode.CLAMP)
                c.drawRect(0f, 0f, w.toFloat(), h.toFloat(), paint)
            }
            val shade = Paint()
            shade.shader = LinearGradient(
                0f, h.toFloat(), 0f, 0f,
                intArrayOf(hsl(hue, s * 0.5f, 0.09f, 0.94f), hsl(hue, s * 0.45f, 0.12f, 0.62f), hsl(hue, s * 0.4f, 0.2f, 0.18f)),
                floatArrayOf(0f, 0.55f, 1f),
                Shader.TileMode.CLAMP,
            )
            c.drawRect(0f, 0f, w.toFloat(), h.toFloat(), shade)
            return bmp
        }

        /** The play/pause pill in the picture's light colour. */
        private fun pill(density: Float, hue: Float, s: Float, playing: Boolean, k: Float = 1f): Bitmap {
            val w = (110 * density * k).roundToInt()
            val h = (44 * density * k).roundToInt()
            val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
            val c = Canvas(bmp)
            val p = Paint(Paint.ANTI_ALIAS_FLAG)
            p.color = hsl(hue, min(0.9f, s), 0.86f)
            c.drawRoundRect(RectF(0f, 0f, w.toFloat(), h.toFloat()), h / 2f, h / 2f, p)
            p.color = hsl(hue, 0.45f, 0.14f)
            val cx = w / 2f
            val cy = h / 2f
            val g = h * 0.36f
            if (playing) {
                val bw = g * 0.32f
                c.drawRoundRect(RectF(cx - g * 0.42f, cy - g / 2, cx - g * 0.42f + bw, cy + g / 2), bw / 3, bw / 3, p)
                c.drawRoundRect(RectF(cx + g * 0.42f - bw, cy - g / 2, cx + g * 0.42f, cy + g / 2), bw / 3, bw / 3, p)
            } else {
                val path = Path().apply {
                    moveTo(cx - g * 0.36f, cy - g / 2)
                    lineTo(cx + g * 0.5f, cy)
                    lineTo(cx - g * 0.36f, cy + g / 2)
                    close()
                }
                c.drawPath(path, p)
            }
            return bmp
        }
    }

    protected open val kind = 0

    override fun onUpdate(ctx: Context, mgr: AppWidgetManager, ids: IntArray) {
        for (id in ids) mgr.updateAppWidget(id, views(ctx, mgr, id, kind))
    }

    override fun onAppWidgetOptionsChanged(ctx: Context, mgr: AppWidgetManager, id: Int, newOptions: Bundle) {
        mgr.updateAppWidget(id, views(ctx, mgr, id, kind))
    }

    override fun onReceive(ctx: Context, intent: Intent) {
        super.onReceive(ctx, intent)
        val action = intent.action ?: return
        if (action !in setOf(ACT_TOGGLE, ACT_NEXT, ACT_PREV, ACT_LIKE)) return
        val app = ctx.applicationContext
        val done = goAsync()
        val main = Handler(Looper.getMainLooper())
        val holder = arrayOfNulls<MediaBrowserCompat>(1)
        val browser = MediaBrowserCompat(app, ComponentName(app, AudioService::class.java), object : MediaBrowserCompat.ConnectionCallback() {
            override fun onConnected() {
                val b = holder[0] ?: return
                try {
                    val controller = MediaControllerCompat(app, b.sessionToken)
                    val t = controller.transportControls
                    when (action) {
                        ACT_TOGGLE -> t.sendCustomAction("mw_widget_toggle", null)
                        ACT_NEXT -> t.skipToNext()
                        ACT_PREV -> t.skipToPrevious()
                        ACT_LIKE -> t.sendCustomAction("mw_like", null)
                    }
                    // Show the result even if Dart can't reach the widget itself.
                    main.postDelayed({
                        try {
                            fromSession(app, controller)
                        } catch (_: Exception) {
                        }
                        b.disconnect()
                        done.finish()
                    }, 1500)
                } catch (_: Exception) {
                    b.disconnect()
                    done.finish()
                }
            }

            override fun onConnectionFailed() {
                done.finish()
                val open = Intent(app, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                try {
                    app.startActivity(open)
                } catch (_: Exception) {
                }
            }
        }, null)
        holder[0] = browser
        browser.connect()
    }

    /** Title, singer and play state as the media session has them now. */
    private fun fromSession(ctx: Context, controller: MediaControllerCompat) {
        val md = controller.metadata ?: return
        val p = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val title = md.getString(MediaMetadataCompat.METADATA_KEY_TITLE) ?: return
        val state = controller.playbackState
        val playing = state?.state == PlaybackStateCompat.STATE_PLAYING ||
            state?.state == PlaybackStateCompat.STATE_BUFFERING
        val edit = p.edit().putBoolean("playing", playing)
        if (title != p.getString("title", null)) {
            edit.putString("title", title)
                .putString("singer", md.getString(MediaMetadataCompat.METADATA_KEY_ARTIST) ?: "")
        }
        edit.apply()
        refresh(ctx)
    }
}

/** 2×2: picture, song and a big play button with next. */
class MijWidgetSmall : MijWidget() {
    override val kind = 1
}

/** 4×1: a slim strip with the song and the three buttons. */
class MijWidgetStrip : MijWidget() {
    override val kind = 2
}
