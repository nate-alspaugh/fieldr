import 'dart:async';

import 'package:flutter/foundation.dart';

import 'briefs.dart';
import 'client_notes.dart';
import 'clients.dart';
import 'diag_log.dart';
import 'note_book.dart';
import 'note_models.dart';
import 'remembered.dart';
import 'tasks.dart';
import 'whereabouts.dart';
import 'your_day.dart';

@immutable
class BriefOpen {
  const BriefOpen(this.kind, this.day);

  final BriefKind kind;
  final DateTime day;

  String get payload => 'brief:${kind.name}:${day.year}-${day.month}-${day.day}';

  static BriefOpen? fromPayload(String? payload) {
    final m = RegExp(r'^brief:(\w+):(\d+)-(\d+)-(\d+)$').firstMatch(payload ?? '');
    if (m == null) return null;
    final kind = BriefKind.values.where((k) => k.name == m.group(1)).firstOrNull;
    if (kind == null) return null;
    return BriefOpen(kind, DateTime(
      int.parse(m.group(2)!),
      int.parse(m.group(3)!),
      int.parse(m.group(4)!),
    ));
  }

  @override
  bool operator ==(Object other) =>
      other is BriefOpen && other.kind == kind && sameDay(other.day, day);

  @override
  int get hashCode => Object.hash(kind, day.year, day.month, day.day);
}

@immutable
class ScheduledBrief {
  const ScheduledBrief({
    required this.open,
    required this.at,
    required this.title,
    required this.body,
  });

  final BriefOpen open;
  final DateTime at;
  final String title;
  final String body;
}

abstract class BriefNotices {
  Future<void> start(void Function(BriefOpen open) onOpen);

  Future<void> replace(List<ScheduledBrief> briefs);
}

class NoBriefNotices implements BriefNotices {
  const NoBriefNotices();

  @override
  Future<void> start(void Function(BriefOpen open) onOpen) async {}

  @override
  Future<void> replace(List<ScheduledBrief> briefs) async {}
}

class BriefDesk {
  BriefDesk({
    required this.book,
    this.notices = const NoBriefNotices(),
    this.whereabouts = const NoWhereabouts(),
    DateTime Function()? now,
    this.settle = const Duration(seconds: 2),
  }) : _now = now ?? DateTime.now;

  final NoteBook book;
  final BriefNotices notices;
  final Whereabouts whereabouts;
  final DateTime Function() _now;
  final Duration settle;

  final ValueNotifier<BriefOpen?> opened = ValueNotifier(null);
  Timer? _pending;
  bool _listening = false;

  Future<void> start() async {
    await notices.start((open) => opened.value = open);
    if (!_listening) {
      _listening = true;
      book.addListener(_soon);
    }
    await reschedule();
  }

  void stop() {
    _pending?.cancel();
    if (_listening) book.removeListener(_soon);
    _listening = false;
  }

  void _soon() {
    _pending?.cancel();
    _pending = Timer(settle, () => unawaited(reschedule()));
  }

  Future<BriefTimes> times() => book.archive.remembered.briefTimes();

  Future<void> setTimes(BriefTimes times) async {
    await book.archive.remembered.setBriefTimes(times);
    await reschedule();
  }

  Future<BriefKind?> dueOnOpen() async {
    final now = _now();
    final remembered = book.archive.remembered;
    return BriefGate.dueOnOpen(
      now: now,
      times: await remembered.briefTimes(),
      seenMorning: await remembered.briefSeen(BriefKind.morning, now),
      seenEndOfDay: await remembered.briefSeen(BriefKind.endOfDay, now),
    );
  }

  Future<void> markSeen(BriefOpen open) =>
      book.archive.remembered.markBriefSeen(open.kind, open.day, _now());

  Future<void> reschedule() async {
    try {
      final now = _now();
      final planned = <ScheduledBrief>[];
      for (final slot
          in BriefGate.upcoming(now: now, times: await times())) {
        final open = BriefOpen(slot.kind, dayOf(slot.at));
        if (slot.kind == BriefKind.morning) {
          final brief = await morning(slot.at);
          planned.add(ScheduledBrief(
            open: open,
            at: slot.at,
            title: brief.notificationTitle,
            body: brief.notificationBody,
          ));
        } else {
          final brief = await endOfDay(slot.at);
          planned.add(ScheduledBrief(
            open: open,
            at: slot.at,
            title: brief.notificationTitle,
            body: sameDay(slot.at, now)
                ? brief.notificationBody
                : 'See what got done today and what’s still open.',
          ));
        }
      }
      await notices.replace(planned);
      DiagLog.line('FNBRIEF scheduled=${planned.length} '
          'next=${planned.firstOrNull?.at.toIso8601String() ?? 'none'}');
    } catch (e) {
      DiagLog.line('FNBRIEF schedule failed: $e');
    }
  }

  Future<ClientIndex> _clients() async => ClientIndex(
        people: await book.archive.directory.people(),
        businesses: await book.archive.directory.businesses(),
      );

  static Coverage coverageOf(Iterable<NoteSummary> notes) => notes.fold(
        Coverage.none,
        (sum, n) => sum + Coverage(n.covered, n.total),
      );

  Future<StartPlace?> _start({required bool live}) async {
    final saved = await book.archive.remembered.startPlace();
    if (saved != null || !live) return saved;
    final here = await whereabouts.here();
    return here == null ? null : StartPlace(lat: here.lat, lng: here.lng);
  }

  Future<MorningBrief> morning(DateTime at, {bool live = false}) async {
    final day = dayOf(at);
    final clients = await _clients();
    final notes = await ClientNotes.load(book, clients);
    final yesterday = DateTime(day.year, day.month, day.day - 1);
    final lastVisits = <int, DateTime>{
      for (final b in clients.businesses)
        if (b.id != null)
          if (notes.lastBefore(b.id!, day) case final n?) b.id!: n.createdAt,
    };
    return MorningBrief.build(
      now: at,
      rep: await book.repName() ?? '',
      today: await book.tasks.onDay(day),
      overdue: await book.tasks.overdue(day),
      clients: clients,
      start: await _start(live: live),
      lastVisits: lastVisits,
      prepReady: notes.businessesWithNotes,
      yesterday: coverageOf([
        for (final n in await book.summaries())
          if (sameDay(n.createdAt, yesterday)) n,
      ]),
    );
  }

  Future<EndOfDayBrief> endOfDay(DateTime at) async {
    final day = dayOf(at);
    final clients = await _clients();
    final summaries = await book.summaries();
    final earlier = <int>[];
    for (var d = DateTime(day.year, day.month, day.day - 7);
        d.month == day.month;
        d = DateTime(d.year, d.month, d.day - 7)) {
      earlier.add(
          (await book.tasks.onDay(d)).where((t) => t.done).length);
    }
    final week = weekStart(day);
    final skipped = <String, List<String>>{};
    for (final n in summaries) {
      if (n.createdAt.isBefore(week) || n.createdAt.isAfter(at)) continue;
      if (n.total == 0) continue;
      final detail = await book.detail(n.id);
      if (detail == null) continue;
      final place = detail.pulled
              .where((p) => p.kind == PulledKind.company && !p.undone)
              .map((p) => p.title)
              .firstOrNull ??
          n.title;
      for (final t in detail.topics) {
        if (t.repCovered ?? t.covered) continue;
        skipped.putIfAbsent(t.name, () => []).add(place);
      }
    }
    return EndOfDayBrief.build(
      now: at,
      today: await book.tasks.onDay(day),
      clients: clients,
      topics: coverageOf([
        for (final n in summaries)
          if (sameDay(n.createdAt, day)) n,
      ]),
      earlierSameWeekdayDone: earlier,
      skippedThisWeek: [
        for (final e in skipped.entries)
          SkippedTopic(name: e.key, places: e.value),
      ],
    );
  }

  Future<List<PulledTask>> openToday() async => [
        for (final t in await book.tasks.onDay(_now()))
          if (t.status == TaskStatus.open) t,
      ];
}
