package com.khaledzaid.mijwiz

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build

/** Small notices from the app (new songs from singers you follow). */
object MijNotify {
    const val ACTION_DO = "com.khaledzaid.mijwiz.DO"
    private const val CHANNEL = "mijwiz_news"

    fun show(c: Context, id: Int, title: String, text: String, todo: String?) {
        val nm = c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(NotificationChannel(CHANNEL, "جديد من مطربينك", NotificationManager.IMPORTANCE_DEFAULT))
        }
        if (Build.VERSION.SDK_INT >= 24 && !nm.areNotificationsEnabled()) return
        val open = Intent(c, MainActivity::class.java).apply {
            action = ACTION_DO
            putExtra("do", todo ?: "")
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        }
        val pi = PendingIntent.getActivity(c, 7400 + id, open, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(c, CHANNEL) else {
            @Suppress("DEPRECATION") Notification.Builder(c)
        }
        b.setSmallIcon(R.drawable.ic_stat_mijwiz)
            .setColor(0xFFC6F432.toInt())
            .setContentTitle(title)
            .setContentText(text)
            .setStyle(Notification.BigTextStyle().bigText(text))
            .setContentIntent(pi)
            .setAutoCancel(true)
        nm.notify(7400 + id, b.build())
    }
}
