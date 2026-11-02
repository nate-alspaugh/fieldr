import 'task_calendar.dart';
import 'tasks.dart';

DateTime dayOf(DateTime at) => DateTime(at.year, at.month, at.day);

bool sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

int daysBetween(DateTime from, DateTime to) => DateTime.utc(
  to.year,
  to.month,
  to.day,
).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

DateTime weekStart(DateTime day) =>
    DateTime(day.year, day.month, day.day - (day.weekday - 1));

enum DayWhen { past, today, ahead }

class DayPlan {
  DayPlan._({
    required this.day,
    required this.when,
    required this.upNext,
    required this.timed,
    required this.anytime,
    required this.done,
    required this.overdue,
  });

  factory DayPlan.of({
    required DateTime day,
    required DateTime now,
    required List<PulledTask> tasks,
    List<PulledTask> overdue = const [],
  }) {
    final today = dayOf(now);
    final gap = daysBetween(today, day);
    final when = gap < 0
        ? DayWhen.past
        : gap == 0
        ? DayWhen.today
        : DayWhen.ahead;
    final open = [
      for (final t in tasks)
        if (t.status == TaskStatus.open && sameDay(t.day, day)) t,
    ];
    final upNext = when == DayWhen.today ? nextVisit(open, now) : null;
    final timed = [
      for (final t in open)
        if (t.at != null && t != upNext) t,
    ]..sort(_byClock);
    return DayPlan._(
      day: dayOf(day),
      when: when,
      upNext: upNext,
      timed: timed,
      anytime: [
        for (final t in open)
          if (t.at == null && t != upNext) t,
      ],
      done: [
        for (final t in tasks)
          if (t.done && sameDay(t.day, day)) t,
      ]..sort(_byClock),
      overdue: when == DayWhen.today
          ? [
              for (final t in overdue)
                if (t.status == TaskStatus.open && t.day.isBefore(today)) t,
            ]
          : const [],
    );
  }

  final DateTime day;
  final DayWhen when;
  final PulledTask? upNext;
  final List<PulledTask> timed;
  final List<PulledTask> anytime;
  final List<PulledTask> done;
  final List<PulledTask> overdue;

  List<PulledTask> get all => [?upNext, ...timed, ...anytime, ...done];

  int get total => all.length;

  bool get isEmpty => all.isEmpty && overdue.isEmpty;

  String get counts {
    final visits = all.where((t) => t.kind == TaskKind.visit).length;
    final reach = all
        .where((t) => t.kind == TaskKind.call || t.kind == TaskKind.message)
        .length;
    final orders = all.where((t) => t.kind == TaskKind.order).length;
    return [
      if (visits > 0) _count(visits, 'visit'),
      if (reach > 0) _count(reach, 'reach-out'),
      if (orders > 0) _count(orders, 'order'),
    ].join(' · ');
  }

  static String _count(int n, String what) => '$n $what${n == 1 ? '' : 's'}';

  static int _byClock(PulledTask a, PulledTask b) {
    final x = a.at, y = b.at;
    if (x == null || y == null) {
      return x == null && y == null ? 0 : (x == null ? 1 : -1);
    }
    return (x.hour * 60 + x.minute).compareTo(y.hour * 60 + y.minute);
  }

  static PulledTask? nextVisit(List<PulledTask> open, DateTime now) {
    final visits = [
      for (final t in open)
        if (t.kind == TaskKind.visit) t,
    ];
    final minute = now.hour * 60 + now.minute;
    final ahead = [
      for (final t in visits)
        if (t.at != null && t.at!.hour * 60 + t.at!.minute >= minute) t,
    ]..sort(_byClock);
    if (ahead.isNotEmpty) return ahead.first;
    return visits.where((t) => t.at == null).firstOrNull;
  }

  static String place(PulledTask task, DateTime now) {
    final gap = daysBetween(dayOf(now), task.day);
    final day = gap == 0 ? 'Today' : TaskCalendar.label(task.day);
    final section = task.at == null ? 'Anytime' : clockText(task.at!);
    return '$day · $section${task.checkThis ? ' · check the day' : ''}';
  }
}

String clockText(ClockTime at) {
  final h = at.hour % 12 == 0 ? 12 : at.hour % 12;
  return '$h:${at.minute.toString().padLeft(2, '0')} ${at.hour < 12 ? 'AM' : 'PM'}';
}

const List<String> weekdayNames = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

const List<String> monthNames = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

String longDay(DateTime day) =>
    '${weekdayNames[day.weekday - 1]}, ${TaskCalendar.months[day.month - 1]} ${day.day}';

String shortDay(DateTime day) =>
    '${TaskCalendar.weekdays[day.weekday - 1]}, ${TaskCalendar.months[day.month - 1]} ${day.day}';

String monthDay(DateTime day) =>
    '${TaskCalendar.months[day.month - 1]} ${day.day}';

String fromToday(DateTime day, DateTime now) {
  final gap = daysBetween(dayOf(now), day);
  if (gap == 0) return 'today';
  if (gap == 1) return 'tomorrow';
  if (gap == -1) return 'yesterday';
  final n = gap.abs();
  final span = n < 14 ? '$n days' : '${n ~/ 7} weeks';
  return gap > 0 ? 'in $span' : '$span ago';
}

String addLabel(DateTime day, DateTime now) {
  final gap = daysBetween(dayOf(now), day);
  if (gap == 0) return 'today';
  if (gap == 1) return 'tomorrow';
  if (gap > 1 && gap < 7) return weekdayNames[day.weekday - 1];
  return monthDay(day);
}

String _capitalized(String s) {
  final t = s.trim();
  return t.isEmpty ? t : t[0].toUpperCase() + t.substring(1);
}

class TaskText {
  TaskText._();

  static String title(PulledTask t, {String? company}) {
    final who = t.person;
    final base = switch (t.kind) {
      TaskKind.visit => company ?? who ?? _capitalized(t.what),
      TaskKind.call => who == null ? _capitalized(t.what) : 'Call $who',
      TaskKind.message => who == null ? _capitalized(t.what) : 'Message $who',
      TaskKind.order =>
        t.what.toLowerCase().startsWith('order')
            ? _capitalized(t.what)
            : 'Order ${t.what.trim()}',
      TaskKind.other => _capitalized(t.what),
    };
    return t.checkOnIt && t.kind != TaskKind.other ? 'Check on: $base' : base;
  }

  static String subtitle(PulledTask t, {String? company}) {
    final parts = <String>[
      switch (t.kind) {
        TaskKind.visit =>
          company == null && t.person == null
              ? 'Visit'
              : 'Visit · ${t.what.trim()}',
        TaskKind.call => t.person == null ? 'Call' : 'Call · ${t.what.trim()}',
        TaskKind.message =>
          '${t.channel == Channel.email ? 'Email' : 'Text'}'
              '${t.person == null ? '' : ' · ${t.what.trim()}'}',
        TaskKind.order => t.person == null ? 'Order' : 'Draft to ${t.person}',
        TaskKind.other =>
          t.yours
              ? 'Added by you'
              : t.checkOnIt && t.person != null
              ? 'Check on it · ${t.person}'
              : 'From ${monthDay(t.createdAt)} note',
      },
    ];
    return parts.join(' · ');
  }

  static String? action(PulledTask t) => switch (t.kind) {
    TaskKind.visit => 'Prep',
    TaskKind.call => 'Call',
    TaskKind.message || TaskKind.order => 'Draft',
    TaskKind.other => null,
  };

  static String initials(String name) {
    final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    return words.take(2).map((w) => w[0].toUpperCase()).join();
  }
}

enum StartStep {
  added('Add a visit or reach-out'),
  points('Attach talking points'),
  spoken('Speak, and watch them tick off');

  const StartStep(this.label);

  final String label;
}
