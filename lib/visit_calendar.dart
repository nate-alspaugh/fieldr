import 'package:flutter/foundation.dart';

@immutable
class PhoneCalendarInfo {
  const PhoneCalendarInfo({
    required this.id,
    required this.name,
    this.account = '',
    this.color,
  });

  final String id;
  final String name;
  final String account;
  final int? color;
}

@immutable
class ChosenCalendar {
  const ChosenCalendar({required this.id, required this.name});

  final String id;
  final String name;
}

@immutable
class EventTime {
  const EventTime({required this.start, required this.end, required this.allDay});

  final DateTime start;
  final DateTime end;
  final bool allDay;

  static const Duration visitLength = Duration(hours: 1);

  factory EventTime.ofVisit(DateTime day, int? minuteOfDay,
      {Duration length = visitLength}) {
    if (minuteOfDay == null) {
      final start = DateTime.utc(day.year, day.month, day.day);
      return EventTime(
        start: start,
        end: DateTime.utc(day.year, day.month, day.day + 1),
        allDay: true,
      );
    }
    final start = DateTime(
        day.year, day.month, day.day, minuteOfDay ~/ 60, minuteOfDay % 60);
    return EventTime(start: start, end: start.add(length), allDay: false);
  }

  factory EventTime.fromMs(int startMs, int endMs, {required bool allDay}) =>
      EventTime(
        start: DateTime.fromMillisecondsSinceEpoch(startMs, isUtc: allDay),
        end: DateTime.fromMillisecondsSinceEpoch(endMs, isUtc: allDay),
        allDay: allDay,
      );

  int get startMs => start.millisecondsSinceEpoch;

  int get endMs => end.millisecondsSinceEpoch;

  Duration get length => end.difference(start);

  DateTime get day => DateTime(start.year, start.month, start.day);

  int? get minuteOfDay => allDay ? null : start.hour * 60 + start.minute;

  bool sameAs(EventTime other) =>
      other.allDay == allDay && other.startMs == startMs && other.endMs == endMs;

  @override
  String toString() =>
      allDay ? 'all day ${start.toIso8601String()}' : '$start–$end';
}

@immutable
class PhoneEvent {
  const PhoneEvent({
    required this.id,
    required this.calendarId,
    required this.time,
    this.title = '',
    this.notes = '',
  });

  final String id;
  final String calendarId;
  final EventTime time;
  final String title;
  final String notes;
}

@immutable
class EventDraft {
  const EventDraft({
    required this.title,
    required this.time,
    this.notes = '',
    this.place = '',
  });

  final String title;
  final EventTime time;
  final String notes;
  final String place;
}

@immutable
class CalendarLink {
  const CalendarLink({
    required this.taskId,
    required this.eventId,
    required this.calendarId,
    required this.seen,
    required this.seenAt,
  });

  final int taskId;
  final String eventId;
  final String calendarId;
  final EventTime seen;
  final DateTime seenAt;
}
