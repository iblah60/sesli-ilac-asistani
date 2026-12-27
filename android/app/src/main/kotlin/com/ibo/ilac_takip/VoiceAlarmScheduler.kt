package com.ibo.ilac_takip

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import org.json.JSONArray
import org.json.JSONObject
import java.util.Calendar

data class VoiceAlarm(
    val id: Int,
    val weekday: Int, // 1=Pazartesi ... 7=Pazar (Dart DateTime.weekday)
    val hour: Int,
    val minute: Int,
    val text: String,
    val gender: String = "female",
)

object VoiceAlarmScheduler {
    private const val PREFS_NAME = "ilac_takip_voice_alarms"
    private const val KEY_ALARMS = "alarms_json"

    const val EXTRA_ID = "voice_alarm_id"
    const val EXTRA_WEEKDAY = "voice_alarm_weekday"
    const val EXTRA_HOUR = "voice_alarm_hour"
    const val EXTRA_MINUTE = "voice_alarm_minute"
    const val EXTRA_TEXT = "voice_alarm_text"
    const val EXTRA_GENDER = "voice_alarm_gender"

    fun scheduleAll(context: Context, alarms: List<VoiceAlarm>) {
        cancelAll(context)
        saveAlarms(context, alarms)
        for (alarm in alarms) {
            scheduleSingle(context, alarm, forceNextWeek = false)
        }
    }

    fun rescheduleSaved(context: Context) {
        val alarms = loadAlarms(context)
        for (alarm in alarms) {
            scheduleSingle(context, alarm, forceNextWeek = false)
        }
    }

    fun cancelAll(context: Context) {
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
        for (alarm in loadAlarms(context)) {
            val pi = buildPendingIntent(context, alarm, PendingIntent.FLAG_NO_CREATE)
            if (pi != null) {
                alarmManager.cancel(pi)
                pi.cancel()
            }
        }
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .remove(KEY_ALARMS)
            .apply()
    }

    fun scheduleSingle(context: Context, alarm: VoiceAlarm, forceNextWeek: Boolean) {
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
        val triggerAtMillis = nextTriggerMillis(alarm.weekday, alarm.hour, alarm.minute, forceNextWeek)
        val pi = buildPendingIntent(context, alarm, PendingIntent.FLAG_UPDATE_CURRENT) ?: return

        val canExact = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            alarmManager.canScheduleExactAlarms()
        } else {
            true
        }

        try {
            if (canExact) {
                alarmManager.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMillis, pi)
            } else {
                alarmManager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMillis, pi)
            }
        } catch (_: SecurityException) {
            alarmManager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMillis, pi)
        }
    }

    private fun buildPendingIntent(context: Context, alarm: VoiceAlarm, baseFlags: Int): PendingIntent? {
        val intent = Intent(context, VoiceReminderReceiver::class.java).apply {
            action = "com.ibo.ilac_takip.VOICE_REMINDER_${alarm.id}"
            putExtra(EXTRA_ID, alarm.id)
            putExtra(EXTRA_WEEKDAY, alarm.weekday)
            putExtra(EXTRA_HOUR, alarm.hour)
            putExtra(EXTRA_MINUTE, alarm.minute)
            putExtra(EXTRA_TEXT, alarm.text)
            putExtra(EXTRA_GENDER, alarm.gender)
        }
        val flags = baseFlags or PendingIntent.FLAG_IMMUTABLE
        return PendingIntent.getBroadcast(context, alarm.id, intent, flags)
    }

    private fun nextTriggerMillis(
        dartWeekday: Int,
        hour: Int,
        minute: Int,
        forceNextWeek: Boolean,
    ): Long {
        val targetCalendarDay = if (dartWeekday == 7) Calendar.SUNDAY else dartWeekday + 1
        val now = Calendar.getInstance()
        val target = Calendar.getInstance().apply {
            set(Calendar.HOUR_OF_DAY, hour)
            set(Calendar.MINUTE, minute)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }

        val currentDay = target.get(Calendar.DAY_OF_WEEK)
        var diff = targetCalendarDay - currentDay
        if (diff < 0) diff += 7
        target.add(Calendar.DAY_OF_YEAR, diff)

        if (forceNextWeek) {
            while (target.timeInMillis <= now.timeInMillis + 60_000L) {
                target.add(Calendar.DAY_OF_YEAR, 7)
            }
        } else if (target.timeInMillis <= now.timeInMillis + 1_000L) {
            target.add(Calendar.DAY_OF_YEAR, 7)
        }
        return target.timeInMillis
    }

    private fun saveAlarms(context: Context, alarms: List<VoiceAlarm>) {
        val arr = JSONArray()
        for (a in alarms) {
            arr.put(
                JSONObject().apply {
                    put("id", a.id)
                    put("weekday", a.weekday)
                    put("hour", a.hour)
                    put("minute", a.minute)
                    put("text", a.text)
                    put("gender", a.gender)
                }
            )
        }
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putString(KEY_ALARMS, arr.toString())
            .apply()
    }

    private fun loadAlarms(context: Context): List<VoiceAlarm> {
        val raw = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .getString(KEY_ALARMS, null) ?: return emptyList()
        val result = mutableListOf<VoiceAlarm>()
        try {
            val arr = JSONArray(raw)
            for (i in 0 until arr.length()) {
                val obj = arr.getJSONObject(i)
                result.add(
                    VoiceAlarm(
                        id = obj.getInt("id"),
                        weekday = obj.getInt("weekday"),
                        hour = obj.getInt("hour"),
                        minute = obj.getInt("minute"),
                        text = obj.getString("text"),
                        gender = obj.optString("gender", "female"),
                    )
                )
            }
        } catch (_: Exception) {
            return emptyList()
        }
        return result
    }
}
