import 'dart:io';

import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import 'calendar_sync.dart';
import 'visit_calendar.dart';

class ChannelPhoneCalendar implements PhoneCalendar {
  const ChannelPhoneCalendar();

  static const MethodChannel _channel = MethodChannel('fieldr/calendar');

  static bool get supported => Platform.isAndroid || Platform.isIOS;

  @override
  Future<bool> allowed() async =>
      supported && await Permission.calendarFullAccess.isGranted;

  @override
  Future<bool> ask() async =>
      supported && await Permission.calendarFullAccess.request().isGranted;

  @override
  Future<List<PhoneCalendarInfo>> calendars() async {
    if (!await allowed()) return const [];
    final rows = await _channel.invokeListMethod<Map>('calendars') ?? const [];
    return [
      for (final r in rows)
        PhoneCalendarInfo(
          id: r['id']! as String,
          name: r['name'] as String? ?? '',
          account: r['account'] as String? ?? '',
          color: r['color'] as int?,
        ),
    ];
  }

  static Map<String, Object> _args(EventDraft draft) => {
        'title': draft.title,
        'notes': draft.notes,
        'place': draft.place,
        'startMs': draft.time.startMs,
        'endMs': draft.time.endMs,
        'allDay': draft.time.allDay,
      };

  @override
  Future<String> create(String calendarId, EventDraft draft) async =>
      (await _channel.invokeMethod<String>(
        'create',
        {'calendarId': calendarId, ..._args(draft)},
      ))!;

  @override
  Future<void> update(String eventId, EventDraft draft) =>
      _channel.invokeMethod<void>('update', {'eventId': eventId, ..._args(draft)});

  @override
  Future<void> delete(String eventId) =>
      _channel.invokeMethod<void>('delete', {'eventId': eventId});

  @override
  Future<Map<String, PhoneEvent>> read(List<String> eventIds) async {
    if (eventIds.isEmpty) return const {};
    final rows = await _channel
            .invokeListMethod<Map>('read', {'eventIds': eventIds}) ??
        const [];
    return {for (final r in rows) r['id']! as String: _event(r)};
  }

  @override
  Future<List<PhoneEvent>> startingAt(String calendarId, EventTime time) async {
    final rows = await _channel.invokeListMethod<Map>('startingAt', {
          'calendarId': calendarId,
          'startMs': time.startMs,
          'allDay': time.allDay,
        }) ??
        const [];
    return [for (final r in rows) _event(r)];
  }

  static PhoneEvent _event(Map r) => PhoneEvent(
        id: r['id']! as String,
        calendarId: r['calendarId']! as String,
        title: r['title'] as String? ?? '',
        notes: r['notes'] as String? ?? '',
        time: EventTime.fromMs(
          (r['startMs']! as num).toInt(),
          (r['endMs']! as num).toInt(),
          allDay: r['allDay'] == true,
        ),
      );
}
