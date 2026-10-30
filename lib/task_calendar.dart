import 'package:flutter/foundation.dart';

@immutable
class DayPick {
  const DayPick(this.date, {this.mismatch = false});

  static const DayPick none = DayPick(null);

  final DateTime? date;
  final bool mismatch;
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

  static const Map<String, int> _weekdayWords = {
    'monday': 1, 'mon': 1,
    'tuesday': 2, 'tues': 2, 'tue': 2,
    'wednesday': 3, 'wed': 3,
    'thursday': 4, 'thurs': 4, 'thur': 4, 'thu': 4,
    'friday': 5, 'fri': 5,
    'saturday': 6, 'sat': 6,
    'sunday': 7, 'sun': 7,
  };

  static const Map<String, int> _monthWords = {
    'january': 1, 'jan': 1,
    'february': 2, 'feb': 2,
    'march': 3, 'mar': 3,
    'april': 4, 'apr': 4,
    'may': 5,
    'june': 6, 'jun': 6,
    'july': 7, 'jul': 7,
    'august': 8, 'aug': 8,
    'september': 9, 'sept': 9, 'sep': 9,
    'october': 10, 'oct': 10,
    'november': 11, 'nov': 11,
    'december': 12, 'dec': 12,
  };

  static final RegExp _weekday =
      RegExp('\\b(${_weekdayWords.keys.join('|')})\\b');

  static final RegExp _monthDay =
      RegExp('\\b(${_monthWords.keys.join('|')})\\.?\\s+(\\d{1,2})\\b');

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
        final day = _weekdayWords[weekday.group(1)];
        return DayPick(dates.skip(1).firstWhere((d) => d.weekday == day));
      }
      return const DayPick(null, mismatch: true);
    }
    final month = _monthWords[monthDay.group(1)];
    final day = int.parse(monthDay.group(2)!);
    final date =
        dates.where((d) => d.month == month && d.day == day).firstOrNull;
    if (date == null) return const DayPick(null, mismatch: true);
    final weekday = _weekday.firstMatch(w.substring(0, monthDay.start));
    if (weekday != null && date.weekday != _weekdayWords[weekday.group(1)]) {
      return const DayPick(null, mismatch: true);
    }
    return DayPick(date);
  }
}
