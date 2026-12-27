package com.ibo.ilac_takip

import android.Manifest
import android.annotation.SuppressLint
import android.app.AlarmManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelName = "com.ibo.ilac_takip/voice"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "speakNow" -> {
                        val text = call.argument<String>("text") ?: ""
                        val gender = call.argument<String>("gender") ?: "female"
                        VoiceSpeaker.speakPreview(applicationContext, text, gender)
                        result.success(true)
                    }
                    "stopSpeaking" -> {
                        VoiceSpeaker.stopPreview()
                        result.success(true)
                    }
                    "scheduleVoiceAlarms" -> {
                        val rawList = call.argument<List<Map<String, Any>>>("alarms") ?: emptyList()
                        val alarms = rawList.mapNotNull { item ->
                            val id = (item["id"] as? Number)?.toInt() ?: return@mapNotNull null
                            val weekday = (item["weekday"] as? Number)?.toInt() ?: return@mapNotNull null
                            val hour = (item["hour"] as? Number)?.toInt() ?: return@mapNotNull null
                            val minute = (item["minute"] as? Number)?.toInt() ?: return@mapNotNull null
                            val text = item["text"] as? String ?: return@mapNotNull null
                            val gender = item["gender"] as? String ?: "female"
                            VoiceAlarm(id, weekday, hour, minute, text, gender)
                        }
                        VoiceAlarmScheduler.scheduleAll(applicationContext, alarms)
                        result.success(true)
                    }
                    "cancelAllVoiceAlarms" -> {
                        VoiceAlarmScheduler.cancelAll(applicationContext)
                        result.success(true)
                    }
                    "getPermissionStatus" -> {
                        result.success(getPermissionStatus())
                    }
                    "requestBatteryOptimization" -> {
                        requestBatteryOptimization()
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun getPermissionStatus(): Map<String, Boolean> {
        val notificationsGranted = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) ==
                PackageManager.PERMISSION_GRANTED &&
                NotificationManagerCompat.from(this).areNotificationsEnabled()
        } else {
            NotificationManagerCompat.from(this).areNotificationsEnabled()
        }

        val alarmManager = getSystemService(Context.ALARM_SERVICE) as? AlarmManager
        val exactAlarmGranted = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            alarmManager?.canScheduleExactAlarms() == true
        } else {
            true
        }

        val powerManager = getSystemService(Context.POWER_SERVICE) as? PowerManager
        val batteryIgnored = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            powerManager?.isIgnoringBatteryOptimizations(packageName) == true
        } else {
            true
        }

        return mapOf(
            "notifications" to notificationsGranted,
            "exactAlarm" to exactAlarmGranted,
            "batteryOptimizationIgnored" to batteryIgnored,
        )
    }

    @SuppressLint("BatteryLife")
    private fun requestBatteryOptimization() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        val powerManager = getSystemService(Context.POWER_SERVICE) as? PowerManager
        if (powerManager?.isIgnoringBatteryOptimizations(packageName) == true) return
        try {
            val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                data = Uri.parse("package:$packageName")
            }
            startActivity(intent)
        } catch (_: Exception) {
            try {
                startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
            } catch (_: Exception) {
            }
        }
    }

    override fun onDestroy() {
        VoiceSpeaker.stopPreview()
        super.onDestroy()
    }
}
