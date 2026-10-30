import 'package:flutter/foundation.dart';

@immutable
class DayPick {
  const DayPick(this.date, {this.mismatch = false, this.fromWeekdayOnly = false});

  static const DayPick none = DayPick(null);

  final DateTime? date;
  final bool mismatch;
  final bool fromWeekdayOnly;
}

class TaskCalendar {
  TaskCalendar(DateTime now, {this.length = 14})
      : today = DateTime(now.year, now.month, now.day);

  final DateTime today;
  final int length;

  static const List<String> weekdays = [
    'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun',
  ];

  static const List<String> months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  List<DateTime> get dates => [
        for (var i = 0; i < length; i++)
          DateTime(today.year, today.month, today.day + i),
      ];

  static String label(DateTime d) =>
      '${weekdays[d.weekday - 1]} ${months[d.month - 1]} ${d.day}';

  static String iso(DateTime d) => '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static DateTime parseIso(String s) {
    final p = s.split('-').map(int.parse).toList();
    return DateTime(p[0], p[1], p[2]);
  }

  String get block => [
        for (final (i, d) in dates.indexed)
          '${label(d)} (${i == 0 ? 'today' : i == 1 ? 'tomorrow' : i < 8 ? 'this coming ${weekdayName(d)}' : 'a week later'})',
      ].join('\n');

  static const List<String> _weekdayNames = [
    'monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday',
    'sunday',
  ];

  static String weekdayName(DateTime d) => _weekdayNames[d.weekday - 1];

  static final RegExp _weekday =
      RegExp(r'\b(mon|tue|wed|thu|fri|sat|sun)[a-z]*\b');

  static final RegExp _monthDay = RegExp(
      r'\b(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\.?\s+(\d{1,2})\b');

  DayPick pick(String said) {
    final w = said.trim().toLowerCase();
    if (w.isEmpty) return DayPick.none;
    final monthDay = _monthDay.firstMatch(w);
    if (monthDay == null) {
      if (w == 'today' || w.startsWith('today ')) return DayPick(today);
      if (w == 'tomorrow' || w.startsWith('tomorrow ')) {
        return DayPick(dates[1]);
      }
      final weekday = _weekday.firstMatch(w);
      if (weekday != null) {
        final next = dates.skip(1).where(
            (d) => weekdays[d.weekday - 1].toLowerCase() == weekday.group(1));
        return DayPick(next.first, fromWeekdayOnly: true);
      }
      return const DayPick(null, mismatch: true);
    }
    final month = months
            .indexWhere((m) => m.toLowerCase() == monthDay.group(1)) +
        1;
    final day = int.parse(monthDay.group(2)!);
    final date =
        dates.where((d) => d.month == month && d.day == day).firstOrNull;
    if (date == null) return const DayPick(null, mismatch: true);
    final weekday = _weekday.firstMatch(w.substring(0, monthDay.start));
    if (weekday != null &&
        weekdays[date.weekday - 1].toLowerCase() != weekday.group(1)) {
      return const DayPick(null, mismatch: true);
    }
    return DayPick(date);
  }
}
