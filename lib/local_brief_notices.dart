import 'dart:io';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import 'brief_desk.dart';
import 'diag_log.dart';
import 'remembered.dart';

class LocalBriefNotices implements BriefNotices {
  LocalBriefNotices([FlutterLocalNotificationsPlugin? plugin])
      : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;
  bool _started = false;

  static const int _firstId = 9100;
  static const int _slots = 32;

  @override
  Future<void> start(void Function(BriefOpen open) onOpen) async {
    if (_started) return;
    _started = true;
    tz_data.initializeTimeZones();
    try {
      final zone = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(zone.identifier));
    } catch (e) {
      DiagLog.line('FNBRIEF time zone failed, using UTC: $e');
    }
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
        macOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
      onDidReceiveNotificationResponse: (response) {
        final open = BriefOpen.fromPayload(response.payload);
        if (open != null) onOpen(open);
      },
    );
    final launch = await _plugin.getNotificationAppLaunchDetails();
    final open = launch?.didNotificationLaunchApp == true
        ? BriefOpen.fromPayload(launch!.notificationResponse?.payload)
        : null;
    if (open != null) onOpen(open);
  }

  Future<AndroidScheduleMode> _mode() async {
    if (!Platform.isAndroid) return AndroidScheduleMode.exactAllowWhileIdle;
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    final exact = await android?.canScheduleExactNotifications() ?? false;
    return exact
        ? AndroidScheduleMode.exactAllowWhileIdle
        : AndroidScheduleMode.inexactAllowWhileIdle;
  }

  @override
  Future<void> replace(List<ScheduledBrief> briefs) async {
    if (!_started) return;
    for (var i = 0; i < _slots; i++) {
      await _plugin.cancel(id: _firstId + i);
    }
    final mode = await _mode();
    for (final (i, b) in briefs.take(_slots).indexed) {
      await _plugin.zonedSchedule(
        id: _firstId + i,
        scheduledDate: tz.TZDateTime.from(b.at, tz.local),
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            'briefs',
            'Briefs',
            channelDescription: 'Your morning brief and end-of-day wrap-up',
            importance: Importance.high,
            priority: Priority.high,
            styleInformation: BigTextStyleInformation(b.body),
            tag: b.open.kind == BriefKind.morning ? 'morning' : 'end-of-day',
          ),
          iOS: const DarwinNotificationDetails(),
          macOS: const DarwinNotificationDetails(),
        ),
        androidScheduleMode: mode,
        title: b.title,
        body: b.body,
        payload: b.open.payload,
      );
    }
    DiagLog.line('FNBRIEF mode=${mode.name}');
  }
}
