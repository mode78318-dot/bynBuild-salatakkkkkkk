package com.sobh.tasbeeh

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import org.json.JSONArray
import org.json.JSONObject

/**
 * يخزّن لكل صلاة قائمة بأوقات الأيام القادمة (حتى 30 يومًا) ويجدول
 * أقرب موعد قادم. عند كل أذان يجدول الموعد التالي تلقائيًا، فلا
 * يحتاج المستخدم لفتح التطبيق يوميًا.
 */
object AdhanScheduler {
    private const val PREFS = "adhan_alarms2"

    private fun flags(): Int {
        var f = PendingIntent.FLAG_UPDATE_CURRENT
        if (Build.VERSION.SDK_INT >= 23) f = f or PendingIntent.FLAG_IMMUTABLE
        return f
    }

    private fun alarmIntent(ctx: Context, id: Int): PendingIntent {
        val i = Intent(ctx, AdhanReceiver::class.java).putExtra("id", id)
        return PendingIntent.getBroadcast(ctx, 7000 + id, i, flags())
    }

    private fun load(ctx: Context, id: Int): JSONObject? {
        val raw = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getString("a$id", null) ?: return null
        return try {
            JSONObject(raw)
        } catch (e: Exception) {
            null
        }
    }

    /** يجدول أقرب وقت بعد الآن؛ يرجع false إن لم يبقَ أي وقت. */
    private fun setNext(ctx: Context, id: Int): Boolean {
        val o = load(ctx, id) ?: return false
        val arr = o.optJSONArray("times") ?: return false
        val limit = System.currentTimeMillis() + 1000
        var next = Long.MAX_VALUE
        for (i in 0 until arr.length()) {
            val t = arr.optLong(i)
            if (t > limit && t < next) next = t
        }
        if (next == Long.MAX_VALUE) return false
        val am = ctx.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val show = ctx.packageManager.getLaunchIntentForPackage(ctx.packageName)
        val showPi = PendingIntent.getActivity(ctx, 6999, show, flags())
        am.setAlarmClock(AlarmManager.AlarmClockInfo(next, showPi), alarmIntent(ctx, id))
        return true
    }

    fun schedule(
        ctx: Context, id: Int, times: List<Long>,
        sound: String, title: String, body: String
    ) {
        val o = JSONObject()
        o.put("sound", sound)
        o.put("title", title)
        o.put("body", body)
        val arr = JSONArray()
        for (t in times) arr.put(t)
        o.put("times", arr)
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putString("a$id", o.toString()).apply()
        val am = ctx.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        am.cancel(alarmIntent(ctx, id))
        setNext(ctx, id)
    }

    fun cancel(ctx: Context, id: Int) {
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .remove("a$id").apply()
        val am = ctx.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        am.cancel(alarmIntent(ctx, id))
    }

    /** يرجع (sound, title, body) ويجدول الموعد التالي. */
    fun fire(ctx: Context, id: Int): Triple<String, String, String>? {
        val o = load(ctx, id) ?: return null
        setNext(ctx, id)
        return Triple(
            o.optString("sound", ""),
            o.optString("title", "الأذان"),
            o.optString("body", "")
        )
    }

    fun rescheduleAll(ctx: Context) {
        val prefs = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        for (key in prefs.all.keys) {
            if (!key.startsWith("a")) continue
            val id = key.substring(1).toIntOrNull() ?: continue
            setNext(ctx, id)
        }
    }
}
