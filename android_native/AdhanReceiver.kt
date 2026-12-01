package com.sobh.tasbeeh

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build

class AdhanReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val id = intent.getIntExtra("id", -1)
        if (id < 0) return
        val data = AdhanScheduler.fire(context, id) ?: return
        if (data.first.isEmpty()) {
            notifyOnly(context, id, data.second, data.third)
            return
        }
        val svc = Intent(context, AdhanService::class.java)
            .putExtra("sound", data.first)
            .putExtra("title", data.second)
            .putExtra("body", data.third)
        if (Build.VERSION.SDK_INT >= 26) {
            context.startForegroundService(svc)
        } else {
            context.startService(svc)
        }
    }

    /** وضع «تنبيه فقط»: إشعار بدون صوت أذان. */
    @Suppress("DEPRECATION")
    private fun notifyOnly(ctx: Context, id: Int, title: String, body: String) {
        val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val b: Notification.Builder
        if (Build.VERSION.SDK_INT >= 26) {
            val ch = NotificationChannel(
                "adhan_silent", "تنبيه الصلاة (بدون أذان)",
                NotificationManager.IMPORTANCE_DEFAULT
            )
            ch.setSound(null, null)
            ch.enableVibration(true)
            nm.createNotificationChannel(ch)
            b = Notification.Builder(ctx, "adhan_silent")
        } else {
            b = Notification.Builder(ctx)
        }
        var f = PendingIntent.FLAG_UPDATE_CURRENT
        if (Build.VERSION.SDK_INT >= 23) f = f or PendingIntent.FLAG_IMMUTABLE
        val open = ctx.packageManager.getLaunchIntentForPackage(ctx.packageName)
        val pi = PendingIntent.getActivity(ctx, 3, open, f)
        b.setSmallIcon(ctx.applicationInfo.icon)
            .setContentTitle(title)
            .setContentText(body)
            .setAutoCancel(true)
            .setContentIntent(pi)
        nm.notify(5000 + id, b.build())
    }
}
