import 'package:flutter/foundation.dart';

import 'clients.dart';
import 'directory.dart';
import 'remembered.dart';
import 'tasks.dart';
import 'your_day.dart';

class LeaveBy {
  LeaveBy._();

  static const double averageMph = 30;
  static const int bufferMinutes = 10;
  static const int roundTo = 5;

  static int driveMinutes(double miles) => (miles / averageMph * 60).ceil();

  static ClockTime? of(ClockTime arrive, double miles) {
    final at = arrive.hour * 60 + arrive.minute;
    var leave = at - driveMinutes(miles) - bufferMinutes;
    leave -= leave % roundTo;
    if (leave < 0) return null;
    return ClockTime(leave ~/ 60, leave % 60);
  }
}

class Driving {
  Driving._();

  static double? miles({MapSpot? start, required List<MapSpot?> stops}) {
    final spots = [?start, for (final s in stops) ?s];
    if (spots.length < 2) return null;
    var total = 0.0;
    for (var i = 1; i < spots.length; i++) {
      total += spots[i - 1].milesTo(spots[i]);
    }
    return total;
  }
}

const List<String> _numberWords = [
  'no', 'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight',
  'nine', 'ten',
];

String countWords(int n, String one, String many, {bool capital = false}) {
  final word = n < _numberWords.length ? _numberWords[n] : '$n';
  final text = '$word ${n == 1 ? one : many}';
  return capital ? text[0].toUpperCase() + text.substring(1) : text;
}

String joinAnd(List<String> parts) => switch (parts.length) {
      0 => '',
      1 => parts.single,
      _ =>
        '${parts.sublist(0, parts.length - 1).join(', ')} and ${parts.last}',
    };

String dateTimeLine(DateTime at) =>
    '${longDay(at)} · ${clockText(ClockTime(at.hour, at.minute))}';

enum LineKind { order, place, overdue, open, idea, timing, visit, call, message }

LineKind lineKindOf(PulledTask t) => switch (t.kind) {
      TaskKind.visit => LineKind.visit,
      TaskKind.call => LineKind.call,
      TaskKind.message => LineKind.message,
      TaskKind.order => LineKind.order,
      TaskKind.other => LineKind.open,
    };

@immutable
class BriefLine {
  const BriefLine({
    required this.kind,
    required this.title,
    required this.detail,
    this.taskId,
  });

  final LineKind kind;
  final String title;
  final String detail;
  final int? taskId;
}

@immutable
class FirstStop {
  const FirstStop({
    required this.task,
    required this.name,
    this.leaveBy,
    required this.prepReady,
  });

  final PulledTask task;
  final String name;
  final ClockTime? leaveBy;
  final bool prepReady;

  String get line => [
        if (leaveBy != null) 'Leave by ${clockText(leaveBy!).replaceAll(RegExp(r' [AP]M$'), '')}',
        if (task.at == null) 'Anytime today',
        if (prepReady) 'prep is ready',
      ].join(' · ').replaceFirstMapped(
            RegExp(r'^[a-z]'),
            (m) => m[0]!.toUpperCase(),
          );
}

@immutable
class Coverage {
  const Coverage(this.covered, this.total);

  static const Coverage none = Coverage(0, 0);

  final int covered;
  final int total;

  int get percent => total == 0 ? 0 : (covered * 100 / total).round();

  Coverage operator +(Coverage other) =>
      Coverage(covered + other.covered, total + other.total);
}

class MorningBrief {
  MorningBrief._({
    required this.at,
    required this.greeting,
    required this.lead,
    required this.visits,
    required this.reachOuts,
    required this.miles,
    required this.firstStop,
    required this.dontForget,
    required this.yesterday,
  });

  static const int overdueVisitDays = 30;
  static const int keepRolling = 80;
  static const int maxDontForget = 3;

  final DateTime at;
  final String greeting;
  final String lead;
  final int visits;
  final int reachOuts;
  final double? miles;
  final FirstStop? firstStop;
  final List<BriefLine> dontForget;
  final Coverage yesterday;

  String? get yesterdayLine => yesterday.total == 0
      ? null
      : 'Yesterday you covered ${yesterday.percent}% of your talking points. '
          '${yesterday.percent >= keepRolling ? 'Keep it rolling.' : 'Today’s a fresh start.'}';

  String get notificationTitle => greeting.replaceAll(RegExp(r'\.$'), '');

  String get notificationBody {
    final stop = firstStop;
    return [
      lead,
      if (stop != null)
        'First stop ${stop.name}'
            '${stop.task.at == null ? '' : ' at ${clockText(stop.task.at!)}'}'
            '${stop.leaveBy == null ? '' : ', leave by ${clockText(stop.leaveBy!)}'}.',
    ].join(' ');
  }

  factory MorningBrief.build({
    required DateTime now,
    required String rep,
    required List<PulledTask> today,
    required List<PulledTask> overdue,
    required ClientIndex clients,
    StartPlace? start,
    Map<int, DateTime> lastVisits = const {},
    Set<int> prepReady = const {},
    Coverage yesterday = Coverage.none,
  }) {
    final open = [
      for (final t in today)
        if (t.status == TaskStatus.open && sameDay(t.day, now)) t,
    ];
    final visits = [
      for (final t in open)
        if (t.kind == TaskKind.visit) t,
    ]..sort(_byClock);
    final reach = [
      for (final t in open)
        if (t.kind == TaskKind.call || t.kind == TaskKind.message) t,
    ];
    final people = {
      for (final t in reach) t.personId?.toString() ?? t.person ?? 'task-${t.id}',
    };
    final orders = open.where((t) => t.kind == TaskKind.order).length;
    final others = open.where((t) => t.kind == TaskKind.other).length;
    final startSpot = start == null
        ? null
        : MapSpot(lat: start.lat, lng: start.lng, source: SpotSource.pin);
    final name = rep.trim().split(RegExp(r'\s+')).first;
    final first = visits.firstOrNull;
    FirstStop? firstStop;
    if (first != null) {
      final business = clients.businessOf(first);
      final spot = business?.spot;
      firstStop = FirstStop(
        task: first,
        name: TaskText.title(first, company: clients.clientName(first)),
        leaveBy: first.at == null || spot == null || startSpot == null
            ? null
            : LeaveBy.of(first.at!, startSpot.milesTo(spot)),
        prepReady: business != null && prepReady.contains(business.id),
      );
    }
    final mood = switch (open.length) {
      0 => 'Nothing on the plan yet.',
      <= 3 => 'A light one.',
      <= 7 => 'A steady one.',
      _ => 'A full one, but very doable.',
    };
    final parts = [
      if (visits.isNotEmpty) countWords(visits.length, 'visit', 'visits'),
      if (people.isNotEmpty)
        countWords(people.length, 'person to reach', 'people to reach'),
      if (orders > 0) countWords(orders, 'order', 'orders'),
      if (others > 0) countWords(others, 'other thing', 'other things'),
    ];
    final counts = joinAnd(parts);
    final lead = counts.isEmpty
        ? '$mood Add a visit or a reach-out to get going.'
        : '$mood ${counts[0].toUpperCase()}${counts.substring(1)}.';
    return MorningBrief._(
      at: now,
      greeting: name.isEmpty ? 'Good morning.' : 'Good morning, $name.',
      lead: lead,
      visits: visits.length,
      reachOuts: reach.length,
      miles: Driving.miles(
        start: startSpot,
        stops: [for (final v in visits) clients.businessOf(v)?.spot],
      ),
      firstStop: firstStop,
      dontForget: _dontForget(
        now: now,
        open: open,
        visits: visits,
        overdue: overdue,
        clients: clients,
        lastVisits: lastVisits,
      ),
      yesterday: yesterday,
    );
  }

  static List<BriefLine> _dontForget({
    required DateTime now,
    required List<PulledTask> open,
    required List<PulledTask> visits,
    required List<PulledTask> overdue,
    required ClientIndex clients,
    required Map<int, DateTime> lastVisits,
  }) {
    final lines = <BriefLine>[
      for (final t in open)
        if (t.checkOnIt)
          BriefLine(
            kind: lineKindOf(t),
            title: _sentence(t.what),
            detail: t.why.trim().isNotEmpty
                ? _sentence(t.why)
                : t.yours
                    ? 'Added by you'
                    : 'From your ${monthDay(t.createdAt)} note',
            taskId: t.id,
          ),
    ];
    final seen = <int>{};
    for (final v in visits) {
      final b = clients.businessOf(v);
      if (b?.id == null || !seen.add(b!.id!)) continue;
      final last = lastVisits[b.id];
      if (last == null) continue;
      final days = daysBetween(last, now);
      if (days < overdueVisitDays) continue;
      lines.add(BriefLine(
        kind: LineKind.place,
        title: '${b.name} is overdue for a visit',
        detail: '$days days since you were there · '
            '${v.at == null ? 'anytime' : clockText(v.at!)} today',
        taskId: v.id,
      ));
    }
    final late = overdue.where((t) => t.status == TaskStatus.open).length;
    if (late > 0) {
      lines.add(BriefLine(
        kind: LineKind.overdue,
        title: '${countWords(late, 'thing', 'things', capital: true)} still '
            'open from earlier days',
        detail: '${late == 1 ? 'It shows' : 'They show'} under Overdue on Your day',
      ));
    }
    return lines.take(maxDontForget).toList();
  }
}

String _sentence(String s) {
  final t = s.trim();
  if (t.isEmpty) return t;
  return t[0].toUpperCase() + t.substring(1);
}

int _byClock(PulledTask a, PulledTask b) {
  final x = a.at, y = b.at;
  if (x == null || y == null) {
    return x == null && y == null ? 0 : (x == null ? 1 : -1);
  }
  return (x.hour * 60 + x.minute).compareTo(y.hour * 60 + y.minute);
}

@immutable
class SkippedTopic {
  const SkippedTopic({required this.name, required this.places});

  final String name;
  final List<String> places;
}

class EndOfDayBrief {
  EndOfDayBrief._({
    required this.at,
    required this.headline,
    required this.done,
    required this.total,
    required this.topics,
    required this.bestWeekday,
    required this.wins,
    required this.tryTomorrow,
    required this.stillOpen,
  });

  static const String stillOpenLine = 'Still open · shows under Overdue';
  static const int maxWins = 4;

  final DateTime at;
  final String headline;
  final int done;
  final int total;
  final Coverage topics;
  final String? bestWeekday;
  final List<BriefLine> wins;
  final List<BriefLine> tryTomorrow;
  final List<PulledTask> stillOpen;

  String get doneLine =>
      total == 0 ? 'Nothing was planned today' : '$done of $total done';

  String? get topicsLine => topics.total == 0
      ? null
      : '${topics.covered} of ${topics.total} talking points covered.';

  String? get bestLine =>
      bestWeekday == null ? null : 'Your best $bestWeekday this month.';

  String get notificationTitle => headline;

  String get notificationBody => [
        if (total > 0) '$doneLine.',
        if (stillOpen.isNotEmpty)
          '${countWords(stillOpen.length, 'thing', 'things', capital: true)} '
              'still open ${stillOpen.length == 1 ? 'shows' : 'show'} under Overdue.',
        if (total == 0) 'See what got done and what’s next.',
      ].join(' ');

  static String actionFor(PulledTask t) => switch (t.kind) {
        TaskKind.call => 'Call now',
        TaskKind.message || TaskKind.order => 'Send now',
        TaskKind.visit => 'Prep',
        TaskKind.other => 'Open',
      };

  factory EndOfDayBrief.build({
    required DateTime now,
    required List<PulledTask> today,
    required ClientIndex clients,
    Coverage topics = Coverage.none,
    List<int> earlierSameWeekdayDone = const [],
    List<SkippedTopic> skippedThisWeek = const [],
  }) {
    final mine = [
      for (final t in today)
        if (t.status != TaskStatus.dismissed && sameDay(t.day, now)) t,
    ];
    final doneTasks = mine.where((t) => t.done).toList()..sort(_byClock);
    final open = mine.where((t) => t.status == TaskStatus.open).toList()
      ..sort(_byClock);
    final done = doneTasks.length;
    final total = mine.length;
    final headline = total == 0
        ? 'That’s a wrap.'
        : done == total
            ? 'That’s a wrap. Nice work today.'
            : done * 2 >= total
                ? 'That’s a wrap. Good work today.'
                : 'That’s a wrap for today.';
    final best = done > 0 &&
            earlierSameWeekdayDone.isNotEmpty &&
            earlierSameWeekdayDone.every((n) => done > n)
        ? weekdayNames[now.weekday - 1]
        : null;
    final wins = [
      for (final t in doneTasks.take(maxWins))
        BriefLine(
          kind: lineKindOf(t),
          title: TaskText.title(t, company: clients.clientName(t)),
          detail: switch (t.doneHow) {
            DoneHow.visitRecorded => 'Straight from your visit note',
            DoneHow.sent =>
              t.channel == Channel.email ? 'Email sent' : 'Text sent',
            DoneHow.called => 'Called',
            _ => TaskText.subtitle(t, company: clients.clientName(t)),
          },
          taskId: t.id,
        ),
    ];
    final tips = <BriefLine>[];
    final skipped = [
      for (final s in skippedThisWeek)
        if (s.places.toSet().length >= 2) s,
    ]..sort((a, b) => b.places.length.compareTo(a.places.length));
    if (skipped.isNotEmpty) {
      final s = skipped.first;
      final places = s.places.toSet().toList();
      tips.add(BriefLine(
        kind: LineKind.idea,
        title: 'Lead with ${_lowerFirst(s.name)}',
        detail: 'You skipped it at ${joinAnd(places.take(3).toList())} this week.',
      ));
    }
    final unrecorded = doneTasks
        .where((t) =>
            t.kind == TaskKind.visit && t.doneHow != DoneHow.visitRecorded)
        .length;
    if (unrecorded > 0) {
      tips.add(BriefLine(
        kind: LineKind.timing,
        title: 'Record right after you leave',
        detail: '${countWords(unrecorded, 'visit', 'visits', capital: true)} '
            'today had no note, so nothing was caught from '
            '${unrecorded == 1 ? 'it' : 'them'}.',
      ));
    }
    return EndOfDayBrief._(
      at: now,
      headline: headline,
      done: done,
      total: total,
      topics: topics,
      bestWeekday: best,
      wins: wins,
      tryTomorrow: tips,
      stillOpen: open,
    );
  }
}

String _lowerFirst(String s) {
  final t = s.trim();
  if (t.length < 2 || t[1].toUpperCase() == t[1]) return t;
  return t[0].toLowerCase() + t.substring(1);
}

class BriefGate {
  BriefGate._();

  static BriefKind? dueOnOpen({
    required DateTime now,
    required BriefTimes times,
    required bool seenMorning,
    required bool seenEndOfDay,
  }) {
    if (!times.on) return null;
    final minute = now.hour * 60 + now.minute;
    int of(ClockTime c) => c.hour * 60 + c.minute;
    if (minute >= of(BriefTimes.eveningStarts)) {
      return seenEndOfDay ? null : BriefKind.endOfDay;
    }
    if (minute >= morningStarts && minute < of(BriefTimes.morningEnds)) {
      return seenMorning ? null : BriefKind.morning;
    }
    return null;
  }

  static const int morningStarts = 4 * 60;

  static List<({BriefKind kind, DateTime at})> upcoming({
    required DateTime now,
    required BriefTimes times,
    int days = 7,
  }) {
    if (!times.on) return const [];
    final out = <({BriefKind kind, DateTime at})>[];
    for (var i = 0; i < days; i++) {
      for (final kind in BriefKind.values) {
        final c = times.of(kind);
        final at = DateTime(now.year, now.month, now.day + i, c.hour, c.minute);
        if (at.isAfter(now)) out.add((kind: kind, at: at));
      }
    }
    return out..sort((a, b) => a.at.compareTo(b.at));
  }
}
