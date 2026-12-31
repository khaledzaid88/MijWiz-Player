package com.khaledzaid.mijwiz

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL

/** Android runs this every few hours, even when MijWiz is closed. */
class UpdateCheckJob : JobService() {
    override fun onStartJob(params: JobParameters?): Boolean {
        Thread {
            try {
                UpdateNotifier.check(applicationContext)
            } catch (_: Throwable) {
            }
            jobFinished(params, false)
        }.start()
        return true
    }

    override fun onStopJob(params: JobParameters?): Boolean = true
}

/** Looks for a newer MijWiz release and shows a phone notification for it. */
object UpdateNotifier {
    const val ACTION_UPDATE = "com.khaledzaid.mijwiz.UPDATE"
    const val WHATS_NEW = "https://khaledzaid88.github.io/MijWiz-Player/whats-new/"
    private const val REPO = "khaledzaid88/MijWiz-Player"
    private const val JOB_ID = 4701
    private const val NOTIFICATION_ID = 4702
    private const val CHANNEL = "mijwiz_updates"
    private const val PREFS = "mijwiz_native"
    private const val KEY_ON = "update_notifications"
    private const val KEY_NOTIFIED = "notified_build"
    private const val EVERY_MS = 6L * 60 * 60 * 1000

    private fun prefs(c: Context) = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun enabled(c: Context) = prefs(c).getBoolean(KEY_ON, true)

    fun setEnabled(c: Context, on: Boolean) {
        prefs(c).edit().putBoolean(KEY_ON, on).apply()
        if (on) schedule(c, force = true) else cancel(c)
    }

    fun schedule(c: Context, force: Boolean = false) {
        if (!enabled(c)) return
        val js = c.getSystemService(Context.JOB_SCHEDULER_SERVICE) as JobScheduler
        if (!force && js.allPendingJobs.any { it.id == JOB_ID }) return
        val job = JobInfo.Builder(JOB_ID, ComponentName(c, UpdateCheckJob::class.java))
            .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
            .setPeriodic(EVERY_MS)
            .setPersisted(true) // survives restarting the phone
            .build()
        try {
            js.schedule(job)
        } catch (_: Throwable) {
        }
    }

    private fun cancel(c: Context) {
        (c.getSystemService(Context.JOB_SCHEDULER_SERVICE) as JobScheduler).cancel(JOB_ID)
    }

    /** The internal build number; arm64 builds add 2000 to it. */
    private fun installedBuild(c: Context): Int {
        val info = c.packageManager.getPackageInfo(c.packageName, 0)
        val code = if (Build.VERSION.SDK_INT >= 28) info.longVersionCode else {
            @Suppress("DEPRECATION")
            info.versionCode.toLong()
        }
        return (code % 1000).toInt()
    }

    fun check(c: Context) {
        if (!enabled(c)) return
        val conn = URL("https://api.github.com/repos/$REPO/releases/latest").openConnection() as HttpURLConnection
        conn.connectTimeout = 20000
        conn.readTimeout = 20000
        conn.setRequestProperty("Accept", "application/vnd.github+json")
        conn.setRequestProperty("User-Agent", "MijWiz")
        try {
            if (conn.responseCode != 200) return
            val release = JSONObject(conn.inputStream.bufferedReader().use { it.readText() })
            val tag = release.optString("tag_name")
            val build = Regex("build-(\\d+)").find(tag)?.groupValues?.get(1)?.toIntOrNull() ?: return
            if (build <= installedBuild(c) || prefs(c).getInt(KEY_NOTIFIED, 0) >= build) return
            val version = Regex("^v(\\d+(?:\\.\\d+)+)").find(tag)?.groupValues?.get(1)
            val notes = release.optString("body").lines()
                .map { it.trim() }
                .filter { it.startsWith("- ") }
                .map { it.removePrefix("- ") }
                .take(1)
            if (notify(c, version, notes)) prefs(c).edit().putInt(KEY_NOTIFIED, build).apply()
        } finally {
            conn.disconnect()
        }
    }

    private fun notify(c: Context, version: String?, notes: List<String>): Boolean {
        val nm = c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(
                NotificationChannel(CHANNEL, "تحديثات MijWiz", NotificationManager.IMPORTANCE_DEFAULT)
            )
        }
        if (Build.VERSION.SDK_INT >= 24 && !nm.areNotificationsEnabled()) return false

        val flags = PendingIntent.FLAG_UPDATE_CURRENT or
            (if (Build.VERSION.SDK_INT >= 23) PendingIntent.FLAG_IMMUTABLE else 0)
        val open = Intent(c, MainActivity::class.java).apply {
            action = ACTION_UPDATE
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        }
        val openPi = PendingIntent.getActivity(c, 1, open, flags)
        val page = WHATS_NEW + (version?.let { "#v$it" } ?: "")
        val newsPi = PendingIntent.getActivity(c, 2, Intent(Intent.ACTION_VIEW, Uri.parse(page)), flags)

        // Short: the update's number and one line on what it touches. The
        // details are on the «ما الجديد؟» page.
        val title = if (version != null) "تحديث رقم $version جاهز" else "تحديث جديد جاهز"
        val short = notes.firstOrNull() ?: "اضغط للتحديث. أغانيك وقوائمك تبقى كما هي."
        val long = short

        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(c, CHANNEL) else {
            @Suppress("DEPRECATION")
            Notification.Builder(c)
        }
        @Suppress("DEPRECATION")
        b.setSmallIcon(R.drawable.ic_stat_mijwiz)
            .setColor(0xFFC6F432.toInt())
            .setContentTitle(title)
            .setContentText(short)
            .setStyle(Notification.BigTextStyle().bigText(long))
            .setContentIntent(openPi)
            .setAutoCancel(true)
            .addAction(Notification.Action.Builder(0, "تحديث الآن", openPi).build())
            .addAction(Notification.Action.Builder(0, "ما الجديد؟", newsPi).build())
        nm.notify(NOTIFICATION_ID, b.build())
        return true
    }
}
