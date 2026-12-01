package com.sobh.tasbeeh

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import java.util.Calendar

/** مؤقت «صلِّ على النبي ﷺ»: تنبيه متكرر كل N دقيقة داخل نافذة زمنية. */
object SalawatScheduler {
    private const val PREFS = "salawat"

    private fun flags(): Int {
        var f = PendingIntent.FLAG_UPDATE_CURRENT
        if (Build.VERSION.SDK_INT >= 23) f = f or PendingIntent.FLAG_IMMUTABLE
        return f
    }

    private fun pending(ctx: Context): PendingIntent =
        PendingIntent.getBroadcast(ctx, 8100, Intent(ctx, SalawatReceiver::class.java), flags())

    fun start(ctx: Context, intervalMin: Int, fromMin: Int, toMin: Int, sound: Boolean) {
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putBoolean("on", true)
            .putInt("interval", intervalMin.coerceAtLeast(1))
            .putInt("from", fromMin)
            .putInt("to", toMin)
            .putBoolean("sound", sound)
            .apply()
        scheduleNext(ctx)
    }

    fun stop(ctx: Context) {
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putBoolean("on", false).apply()
        val am = ctx.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        am.cancel(pending(ctx))
    }

    fun rescheduleIfEnabled(ctx: Context) {
        if (ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getBoolean("on", false)) {
            scheduleNext(ctx)
        }
    }

    private fun scheduleNext(ctx: Context) {
        val p = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (!p.getBoolean("on", false)) return
        val at = System.currentTimeMillis() + p.getInt("interval", 15) * 60_000L
        val am = ctx.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val pi = pending(ctx)
        am.cancel(pi)
        try {
            if (Build.VERSION.SDK_INT >= 23) {
                am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pi)
            } else {
                am.setExact(AlarmManager.RTC_WAKEUP, at, pi)
            }
        } catch (e: SecurityException) {
            if (Build.VERSION.SDK_INT >= 23) {
                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pi)
            } else {
                am.set(AlarmManager.RTC_WAKEUP, at, pi)
            }
        }
    }

    private fun inWindow(from: Int, to: Int): Boolean {
        val c = Calendar.getInstance()
        val now = c.get(Calendar.HOUR_OF_DAY) * 60 + c.get(Calendar.MINUTE)
        return if (from <= to) now in from..to else (now >= from || now <= to)
    }

    @Suppress("DEPRECATION")
    fun fire(ctx: Context) {
        val p = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (!p.getBoolean("on", false)) return
        scheduleNext(ctx)
        if (!inWindow(p.getInt("from", 360), p.getInt("to", 1380))) return

        val sound = p.getBoolean("sound", false)
        val chId = if (sound) "salawat_sound" else "salawat_quiet"
        val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val b: Notification.Builder
        if (Build.VERSION.SDK_INT >= 26) {
            val ch = NotificationChannel(
                chId,
                if (sound) "الصلاة على النبي ﷺ (بصوت)" else "الصلاة على النبي ﷺ (صامت)",
                if (sound) NotificationManager.IMPORTANCE_DEFAULT else NotificationManager.IMPORTANCE_LOW
            )
            if (!sound) {
                ch.setSound(null, null)
            }
            ch.enableVibration(true)
            nm.createNotificationChannel(ch)
            b = Notification.Builder(ctx, chId)
        } else {
            b = Notification.Builder(ctx)
        }
        val open = ctx.packageManager.getLaunchIntentForPackage(ctx.packageName)
        val pi = PendingIntent.getActivity(ctx, 4, open, flags())
        b.setSmallIcon(ctx.applicationInfo.icon)
            .setContentTitle("صلِّ على النبي ﷺ")
            .setContentText("اللهم صلِّ وسلِّم على نبينا محمد ﷺ")
            .setAutoCancel(true)
            .setContentIntent(pi)
        nm.notify(6000, b.build())
    }
}
