import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../engine/daily_summary.dart';
import '../engine/life_event.dart';

/// Nightly local notification. Made and shown on the phone; nothing is sent anywhere.
class NotificationService {
  final _plugin = FlutterLocalNotificationsPlugin();
  static const _id = 1; // one summary at a time
  bool _ready = false;

  Future<void> init() async {
    await _plugin.initialize(const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')));
    _ready = true;
  }

  /// Android 13+ asks the user. Returns true if notifications are allowed.
  Future<bool> requestPermission() async {
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    return await android?.requestNotificationsPermission() ?? false;
  }

  /// Schedule (or replace) tonight's 9 pm summary with the counts as of now.
  /// Called after every scan or rebuild, so it reflects the latest timeline.
  Future<void> scheduleTonight(List<LifeEvent> events) async {
    if (!_ready) return;
    await _plugin.cancel(_id);
    final when = tonightAt(DateTime.now());
    if (when == null) return; // 9 pm has passed; tomorrow's is set when you next open or scan
    await _plugin.zonedSchedule(
      _id,
      'LifeCache',
      dailySummaryText(events, when),
      tz.TZDateTime.from(when, tz.UTC), // the same moment, expressed in UTC
      const NotificationDetails(
        android: AndroidNotificationDetails('daily_summary', 'Daily summary',
            channelDescription: 'One evening note with how many of today\'s events are proven'),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle, // no exact-alarm permission needed
      uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
    );
  }

  Future<void> cancel() async {
    if (_ready) await _plugin.cancel(_id);
  }
}
