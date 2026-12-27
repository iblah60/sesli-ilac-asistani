import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import 'models.dart';

class PermissionStatus {
  final bool notifications;
  final bool exactAlarm;
  final bool batteryOptimizationIgnored;

  const PermissionStatus({
    required this.notifications,
    required this.exactAlarm,
    required this.batteryOptimizationIgnored,
  });

  bool get coreGranted => notifications && exactAlarm;
  bool get allGranted =>
      notifications && exactAlarm && batteryOptimizationIgnored;
}

class ReminderService {
  ReminderService._();

  static final instance = ReminderService._();

  static const MethodChannel _voiceChannel =
      MethodChannel('com.ibo.ilac_takip/voice');

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;
  Future<void> _rescheduleQueue = Future.value();

  static const _channelId = 'ilac_hatirlatici';
  static const _voiceChannelId = 'ilac_hatirlatici_sesli';

  static const NotificationDetails _soundDetails = NotificationDetails(
    android: AndroidNotificationDetails(
      _channelId,
      'İlaç Hatırlatıcı',
      channelDescription: 'Planlanan ilaç içme saatleri',
      importance: Importance.high,
      priority: Priority.high,
      icon: '@mipmap/ic_launcher',
    ),
  );

  static const NotificationDetails _silentForVoiceDetails = NotificationDetails(
    android: AndroidNotificationDetails(
      _voiceChannelId,
      'İlaç Hatırlatıcı (Sesli Okuma)',
      channelDescription:
          'Sesli okuma açıkken zil sesi yerine Türkçe konuşma çalar',
      importance: Importance.high,
      priority: Priority.high,
      playSound: false,
      icon: '@mipmap/ic_launcher',
    ),
  );

  Future<void> init() async {
    if (_initialized) return;
    tz_data.initializeTimeZones();
    try {
      final info = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(info.identifier));
    } catch (_) {
      tz.setLocalLocation(tz.getLocation('Europe/Istanbul'));
    }
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
    );
    _initialized = true;
  }

  /// Android 13+ bildirim ve Android 14+ kesin alarm izinlerini ister.
  /// Bildirim izni verildiyse true döner.
  Future<bool> requestPermissions() async {
    final notifications = await requestNotificationPermission();
    await requestExactAlarmPermission();
    return notifications;
  }

  Future<bool> requestNotificationPermission() async {
    try {
      await init();
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (android == null) return true;
      return await android.requestNotificationsPermission() ?? true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> requestExactAlarmPermission() async {
    try {
      await init();
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (android == null) return true;
      return await android.requestExactAlarmsPermission() ?? true;
    } catch (_) {
      return false;
    }
  }

  Future<void> requestBatteryOptimization() async {
    try {
      await _voiceChannel.invokeMethod('requestBatteryOptimization');
    } catch (_) {
      // Desteklenmeyen platformlarda sessizce geç
    }
  }

  Future<PermissionStatus> getPermissionStatus() async {
    try {
      final map = await _voiceChannel
          .invokeMapMethod<String, dynamic>('getPermissionStatus');
      if (map != null) {
        return PermissionStatus(
          notifications: map['notifications'] == true,
          exactAlarm: map['exactAlarm'] == true,
          batteryOptimizationIgnored:
              map['batteryOptimizationIgnored'] == true,
        );
      }
    } catch (_) {
      // Test veya desteklenmeyen platform
    }
    return const PermissionStatus(
      notifications: false,
      exactAlarm: false,
      batteryOptimizationIgnored: false,
    );
  }

  Future<void> speakNow(
    String text, {
    String voiceGender = kVoiceGenderFemale,
  }) async {
    final clean = text.trim();
    if (clean.isEmpty) return;
    try {
      await _voiceChannel.invokeMethod('speakNow', {
        'text': clean,
        'gender': voiceGender,
      });
    } catch (_) {
      // Test veya desteklenmeyen platform
    }
  }

  Future<void> stopSpeaking() async {
    try {
      await _voiceChannel.invokeMethod('stopSpeaking');
    } catch (_) {
      // Test veya desteklenmeyen platform
    }
  }

  /// Tüm hatırlatıcıları (ve sesli alarmları) programdaki ilaçlara göre yeniden kurar.
  /// Eşzamanlı çağrıları sıraya alarak yarış durumlarını önler.
  Future<void> reschedule(AppData data) {
    _rescheduleQueue =
        _rescheduleQueue.then((_) => _doReschedule(data)).catchError((_) {});
    return _rescheduleQueue;
  }

  Future<void> _doReschedule(AppData data) async {
    await init();
    await _plugin.cancelAll();
    if (!data.remindersEnabled) {
      await _cancelVoiceAlarms();
      return;
    }

    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    final canExact = await android?.canScheduleExactNotifications() ?? false;
    final mode = canExact
        ? AndroidScheduleMode.exactAllowWhileIdle
        : AndroidScheduleMode.inexactAllowWhileIdle;
    final details =
        data.voiceEnabled ? _silentForVoiceDetails : _soundDetails;

    final voiceAlarms = <Map<String, dynamic>>[];

    for (final med in data.medications) {
      for (var day = 1; day <= 7; day++) {
        for (final slot in med.slotsForWeekday(day)) {
          final id = _notificationId(med, day, slot);
          final message = buildVoiceMessage(med, slot, data.voiceTemplate);
          try {
            await _plugin.zonedSchedule(
              id: id,
              title: 'İlaç zamanı 💊',
              body: message,
              scheduledDate: _nextOccurrence(day, slot.time),
              notificationDetails: details,
              androidScheduleMode: mode,
              matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
            );
          } catch (_) {
            // Tek bir hatırlatıcı kurulamazsa diğerleri devam etsin
          }

          if (data.voiceEnabled) {
            final parts = slot.time.split(':');
            final hour = int.tryParse(parts.first) ?? 8;
            final minute =
                int.tryParse(parts.length > 1 ? parts[1] : '0') ?? 0;
            voiceAlarms.add({
              'id': id,
              'weekday': day,
              'hour': hour,
              'minute': minute,
              'text': message,
              'gender': data.voiceGender,
            });
          }
        }
      }
    }

    if (data.voiceEnabled && voiceAlarms.isNotEmpty) {
      try {
        await _voiceChannel
            .invokeMethod('scheduleVoiceAlarms', {'alarms': voiceAlarms});
      } catch (_) {
        // Test veya desteklenmeyen platform
      }
    } else {
      await _cancelVoiceAlarms();
    }
  }

  Future<void> _cancelVoiceAlarms() async {
    try {
      await _voiceChannel.invokeMethod('cancelAllVoiceAlarms');
    } catch (_) {
      // Test veya desteklenmeyen platform
    }
  }

  int _notificationId(Medication med, int day, DoseSlot slot) {
    final key = '${med.id}|$day|${slot.time}|${formatDose(slot.dose)}';
    // FNV-1a 32-bit: uygulama yeniden başlatılsa da sabit kalan hash
    var hash = 0x811c9dc5;
    for (final codeUnit in key.codeUnits) {
      hash ^= codeUnit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash & 0x3fffffff;
  }

  tz.TZDateTime _nextOccurrence(int weekday, String time) {
    final now = tz.TZDateTime.now(tz.local);
    final parts = time.split(':');
    final hour = int.tryParse(parts.first) ?? 8;
    final minute = int.tryParse(parts.length > 1 ? parts[1] : '0') ?? 0;
    var date =
        tz.TZDateTime(tz.local, now.year, now.month, now.day, hour, minute);
    var diff = weekday - date.weekday;
    if (diff < 0 || (diff == 0 && !date.isAfter(now))) {
      diff += 7;
    }
    return date.add(Duration(days: diff));
  }
}
