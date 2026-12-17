package com.khaledzaid.mijwiz

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.media.AudioManager
import android.os.Build
import android.os.Bundle
import java.util.Calendar

/**
 * The song alarm. Kept on the Android side so it rings with the app closed:
 * an alarm-clock alarm wakes [MijAlarmReceiver], which raises the media
 * volume to the chosen level, then asks the player to start (quietly, then
 * louder; see the Dart side).
 */
object MijAlarm {
    private const val PREFS = "mw_alarm"
    const val ACTION_RING = "com.khaledzaid.mijwiz.ALARM"

    fun get(c: Context): Map<String, Any?> {
        val p = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        return mapOf(
            "on" to p.getBoolean("on", false),
            "hour" to p.getInt("hour", 7),
            "minute" to p.getInt("minute", 0),
            "days" to p.getInt("days", 0), // bit 0 = Monday … bit 6 = Sunday; 0 = once
            "source" to (p.getString("source", "liked") ?: "liked"),
            "volume" to p.getInt("volume", 60),
            "next" to next(c),
        )
    }

    fun set(c: Context, m: Map<*, *>) {
        val p = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
        (m["on"] as? Boolean)?.let { p.putBoolean("on", it) }
        (m["hour"] as? Number)?.let { p.putInt("hour", it.toInt()) }
        (m["minute"] as? Number)?.let { p.putInt("minute", it.toInt()) }
        (m["days"] as? Number)?.let { p.putInt("days", it.toInt()) }
        (m["source"] as? String)?.let { p.putString("source", it) }
        (m["volume"] as? Number)?.let { p.putInt("volume", it.toInt()) }
        p.apply()
        schedule(c)
    }

    /** Next ring time in ms, or 0 when off. */
    private fun next(c: Context): Long {
        val p = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (!p.getBoolean("on", false)) return 0
        val days = p.getInt("days", 0)
        val cal = Calendar.getInstance().apply {
            set(Calendar.HOUR_OF_DAY, p.getInt("hour", 7))
            set(Calendar.MINUTE, p.getInt("minute", 0))
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }
        val now = System.currentTimeMillis()
        for (i in 0..7) {
            if (cal.timeInMillis > now) {
                // Calendar: Sunday = 1 … Saturday = 7 → Monday-first bit.
                val bit = (cal.get(Calendar.DAY_OF_WEEK) + 5) % 7
                if (days == 0 || (days shr bit) and 1 == 1) return cal.timeInMillis
            }
            cal.add(Calendar.DAY_OF_YEAR, 1)
        }
        return 0
    }

    private fun ringIntent(c: Context) = PendingIntent.getBroadcast(
        c, 7301,
        Intent(c, MijAlarmReceiver::class.java).setAction(ACTION_RING),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )

    fun schedule(c: Context) {
        val am = c.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val pi = ringIntent(c)
        am.cancel(pi)
        val at = next(c)
        if (at == 0L) return
        val show = PendingIntent.getActivity(
            c, 7302,
            Intent(c, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        try {
            am.setAlarmClock(AlarmManager.AlarmClockInfo(at, show), pi)
        } catch (_: SecurityException) {
            // Exact alarms not allowed: ring a little late rather than never.
            am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pi)
        }
    }

    /** It's time: volume up, start the music, plan the next one. */
    fun ring(c: Context, done: () -> Unit) {
        val p = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (!p.getBoolean("on", false)) {
            done(); return
        }
        if (p.getInt("days", 0) == 0) p.edit().putBoolean("on", false).apply()
        schedule(c)
        try {
            val audio = c.getSystemService(Context.AUDIO_SERVICE) as AudioManager
            val max = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
            val want = (max * p.getInt("volume", 60) / 100.0).toInt().coerceIn(1, max)
            if (audio.getStreamVolume(AudioManager.STREAM_MUSIC) < want) {
                audio.setStreamVolume(AudioManager.STREAM_MUSIC, want, 0)
            }
        } catch (_: Exception) {
        }
        val extras = Bundle().apply { putString("source", p.getString("source", "liked")) }
        MijSession.send(c, "mw_alarm", extras, holdMs = 15000) { controller ->
            if (controller == null) notifyFailed(c)
            done()
        }
    }

    private fun notifyFailed(c: Context) {
        val nm = c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(NotificationChannel("mijwiz_alarm", "منبه MijWiz", NotificationManager.IMPORTANCE_HIGH))
        }
        val open = PendingIntent.getActivity(
            c, 7303,
            Intent(c, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(c, "mijwiz_alarm") else {
            @Suppress("DEPRECATION") Notification.Builder(c)
        }
        b.setSmallIcon(R.drawable.ic_stat_mijwiz)
            .setColor(0xFFC6F432.toInt())
            .setContentTitle("صباح الخير ⏰")
            .setContentText("ما قدرنا نشغل المنبه. اضغط لفتح MijWiz")
            .setContentIntent(open)
            .setAutoCancel(true)
        nm.notify(7304, b.build())
    }
}

class MijAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(ctx: Context, intent: Intent) {
        when (intent.action) {
            MijAlarm.ACTION_RING -> {
                val pending = goAsync()
                MijAlarm.ring(ctx.applicationContext) { pending.finish() }
            }
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED,
            "android.intent.action.TIME_SET", "android.intent.action.TIMEZONE_CHANGED",
            -> MijAlarm.schedule(ctx.applicationContext)
        }
    }
}
