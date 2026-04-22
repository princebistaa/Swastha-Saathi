// Local push notifications — 15-min early, at-time, and 15-min late reminder per dose.

import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  static const _androidDetails = AndroidNotificationDetails(
    'dose_reminders',
    'Dose Reminders',
    channelDescription: 'Medication dose reminders from Swastha Saathi',
    importance: Importance.max,
    priority: Priority.high,
    enableLights: true,
    enableVibration: true,
    playSound: true,
    icon: '@mipmap/ic_launcher',
  );

  static const _iosDetails = DarwinNotificationDetails(
    presentAlert: true,
    presentBadge: true,
    presentSound: true,
  );

  static const _details = NotificationDetails(
    android: _androidDetails,
    iOS: _iosDetails,
  );

  Future<void> init() async {
    if (_initialized) return;

    tz.initializeTimeZones();
    try {
      final now = DateTime.now();
      final offset = now.timeZoneOffset;
      final all = tz.timeZoneDatabase.locations.values;
      final match = all.where((loc) {
        final tz0 = tz.TZDateTime.now(loc);
        return tz0.timeZoneOffset == offset;
      });
      if (match.isNotEmpty) {
        tz.setLocalLocation(match.first);
      }
    } catch (e) {
      debugPrint('NotificationService: could not detect timezone: $e');
    }

    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const iosInit = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );

    await _plugin.initialize(
      const InitializationSettings(android: androidInit, iOS: iosInit),
      onDidReceiveNotificationResponse: _onTap,
    );

    if (Platform.isAndroid) {
      final androidPlugin = _plugin
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();
      await androidPlugin?.requestNotificationsPermission();
      await androidPlugin?.requestExactAlarmsPermission();
    }

    _initialized = true;
  }

  void _onTap(NotificationResponse _) {}

  Future<void> scheduleDoseNotification({
    required String logId,
    required String medicineName,
    required String dosage,
    required DateTime scheduledAtUtc,
  }) async {
    if (!_initialized) await init();

    final local = scheduledAtUtc.toLocal();
    final now = DateTime.now();

    if (local.isBefore(now)) return;

    final idBase    = (logId.hashCode.abs() % 33000) * 3;
    final idPrepare = idBase;
    final idTake    = idBase + 1;
    final idOverdue = idBase + 2;

    final prepareTime = local.subtract(const Duration(minutes: 15));
    if (prepareTime.isAfter(now)) {
      await _plugin.zonedSchedule(
        idPrepare,
        '💊 Upcoming Dose in 15 min',
        'Prepare $medicineName ($dosage)',
        tz.TZDateTime.from(prepareTime, tz.local),
        _details,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
      );
    }

    await _plugin.zonedSchedule(
      idTake,
      '🔔 Time to Take Medicine',
      'Take $medicineName ($dosage) now',
      tz.TZDateTime.from(local, tz.local),
      _details,
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
    );

    // 15 min after — last chance warning before dose is marked missed
    final overdueTime = local.add(const Duration(minutes: 15));
    await _plugin.zonedSchedule(
      idOverdue,
      '⚠️ About to Miss Dose!',
      '$medicineName ($dosage) — take it now or it will be marked missed',
      tz.TZDateTime.from(overdueTime, tz.local),
      _details,
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
    );
  }

  Future<void> cancelDoseNotification(String logId) async {
    final idBase = (logId.hashCode.abs() % 33000) * 3;
    await _plugin.cancel(idBase);
    await _plugin.cancel(idBase + 1);
    await _plugin.cancel(idBase + 2);
  }

  /// Uses fixed ID 99998 so repeated loads replace the same notification.
  Future<void> showDoctorAlert({required int missedCount}) async {
    if (!_initialized) await init();
    const androidDetails = AndroidNotificationDetails(
      'doctor_alerts',
      'Doctor Alerts',
      channelDescription: 'Alerts for doctors about missed patient doses',
      importance: Importance.high,
      priority: Priority.high,
      icon: '@mipmap/ic_launcher',
      enableLights: true,
      enableVibration: true,
    );
    const details = NotificationDetails(
      android: androidDetails,
      iOS: DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      ),
    );
    await _plugin.show(
      99998,
      '⚠️ Patients Missed Doses Today',
      '$missedCount patient${missedCount == 1 ? '' : 's'} missed a dose today. '
          'Check the At Risk section.',
      details,
    );
  }

  Future<void> cancelAll() async => _plugin.cancelAll();
}
