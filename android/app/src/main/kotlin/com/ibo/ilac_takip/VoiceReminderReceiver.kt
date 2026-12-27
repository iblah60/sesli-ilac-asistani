package com.ibo.ilac_takip

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.PowerManager

class VoiceReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val id = intent.getIntExtra(VoiceAlarmScheduler.EXTRA_ID, -1)
        val weekday = intent.getIntExtra(VoiceAlarmScheduler.EXTRA_WEEKDAY, -1)
        val hour = intent.getIntExtra(VoiceAlarmScheduler.EXTRA_HOUR, -1)
        val minute = intent.getIntExtra(VoiceAlarmScheduler.EXTRA_MINUTE, -1)
        val text = intent.getStringExtra(VoiceAlarmScheduler.EXTRA_TEXT) ?: ""
        val gender = intent.getStringExtra(VoiceAlarmScheduler.EXTRA_GENDER) ?: "female"

        if (id >= 0 && weekday in 1..7 && hour in 0..23 && minute in 0..59 && text.isNotBlank()) {
            // Bir sonraki hafta için alarmı hemen yeniden kur
            VoiceAlarmScheduler.scheduleSingle(
                context.applicationContext,
                VoiceAlarm(
                    id = id,
                    weekday = weekday,
                    hour = hour,
                    minute = minute,
                    text = text,
                    gender = gender,
                ),
                forceNextWeek = true,
            )
        }

        if (text.isBlank()) return

        val pendingResult = goAsync()
        val powerManager = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
        val wakeLock = powerManager?.newWakeLock(
            PowerManager.PARTIAL_WAKE_LOCK,
            "ilac_takip:voice_reminder"
        )
        try {
            wakeLock?.acquire(15_000L)
        } catch (_: Exception) {
        }

        VoiceSpeaker.speakForAlarm(context.applicationContext, text, gender) {
            try {
                if (wakeLock?.isHeld == true) {
                    wakeLock.release()
                }
            } catch (_: Exception) {
            }
            pendingResult.finish()
        }
    }
}

class VoiceBootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action ?: return
        if (action == Intent.ACTION_BOOT_COMPLETED ||
            action == Intent.ACTION_MY_PACKAGE_REPLACED ||
            action == "android.intent.action.QUICKBOOT_POWERON" ||
            action == "com.htc.intent.action.QUICKBOOT_POWERON"
        ) {
            VoiceAlarmScheduler.rescheduleSaved(context.applicationContext)
        }
    }
}
