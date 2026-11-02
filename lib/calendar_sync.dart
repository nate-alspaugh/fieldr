import 'dart:async';

import 'package:flutter/foundation.dart';

import 'calendar_store.dart';
import 'diag_log.dart';
import 'note_book.dart';
import 'tasks.dart';
import 'visit_calendar.dart';
import 'your_day.dart';

abstract class PhoneCalendar {
  Future<bool> allowed();

  Future<bool> ask();

  Future<List<PhoneCalendarInfo>> calendars();

  Future<String> create(String calendarId, EventDraft draft);

  Future<void> update(String eventId, EventDraft draft);

  Future<void> delete(String eventId);

  Future<Map<String, PhoneEvent>> read(List<String> eventIds);

  Future<List<PhoneEvent>> startingAt(String calendarId, EventTime time);
}

class NoPhoneCalendar implements PhoneCalendar {
  const NoPhoneCalendar();

  @override
  Future<bool> allowed() async => false;

  @override
  Future<bool> ask() async => false;

  @override
  Future<List<PhoneCalendarInfo>> calendars() async => const [];

  @override
  Future<String> create(String calendarId, EventDraft draft) =>
      throw UnsupportedError('no phone calendar');

  @override
  Future<void> update(String eventId, EventDraft draft) async {}

  @override
  Future<void> delete(String eventId) async {}

  @override
  Future<Map<String, PhoneEvent>> read(List<String> eventIds) async =>
      const {};

  @override
  Future<List<PhoneEvent>> startingAt(String calendarId, EventTime time) async =>
      const [];
}

@immutable
class RemovedVisit {
  const RemovedVisit({required this.task, required this.title});

  final PulledTask task;
  final String title;
}

@immutable
class SyncResult {
  const SyncResult({
    this.created = const [],
    this.pushed = const [],
    this.moved = const [],
    this.removed = const [],
    this.deleted = const [],
  });

  static const SyncResult none = SyncResult();

  final List<int> created;
  final List<int> pushed;
  final List<int> moved;
  final List<RemovedVisit> removed;
  final List<int> deleted;

  bool get changed =>
      created.isNotEmpty ||
      pushed.isNotEmpty ||
      moved.isNotEmpty ||
      removed.isNotEmpty ||
      deleted.isNotEmpty;

  @override
  String toString() => 'created=$created pushed=$pushed moved=$moved '
      'removed=${[for (final r in removed) r.task.id]} deleted=$deleted';
}

class CalendarSync extends ChangeNotifier {
  CalendarSync({
    required this.book,
    required this.phone,
    DateTime Function()? now,
  }) : now = now ?? DateTime.now;

  final NoteBook book;
  final PhoneCalendar phone;
  final DateTime Function() now;

  CalendarStore get _store => book.archive.calendar;

  Future<SyncResult>? _running;
  bool _again = false;
  Timer? _soon;
  final List<RemovedVisit> _removed = [];

  List<RemovedVisit> takeRemoved() {
    final out = List.of(_removed);
    _removed.clear();
    return out;
  }

  void watch() => book.addListener(_onBookChanged);

  @override
  void dispose() {
    book.removeListener(_onBookChanged);
    _soon?.cancel();
    super.dispose();
  }

  void _onBookChanged() {
    _soon?.cancel();
    _soon = Timer(const Duration(milliseconds: 300), () => unawaited(run()));
  }

  Future<ChosenCalendar?> chosen() => _store.chosen();

  Future<void> choose(ChosenCalendar? calendar) async {
    await _store.choose(calendar);
    notifyListeners();
    await run();
  }

  Future<SyncResult> run() async {
    if (_running != null) {
      _again = true;
      return _running!;
    }
    final pending = _runOnce();
    _running = pending;
    try {
      final result = await pending;
      if (result.changed) {
        DiagLog.line('FNCALSYNC $result');
        _removed.addAll(result.removed);
        notifyListeners();
      }
      return result;
    } catch (e) {
      DiagLog.line('FNCALSYNC failed: $e');
      return SyncResult.none;
    } finally {
      _running = null;
      if (_again) {
        _again = false;
        unawaited(run());
      }
    }
  }

  Future<SyncResult> _runOnce() async {
    if (!await phone.allowed()) return SyncResult.none;
    final created = <int>[];
    final pushed = <int>[];
    final moved = <int>[];
    final removed = <RemovedVisit>[];
    final deleted = <int>[];
    final links = await _store.links();
    final events = await phone.read([for (final l in links) l.eventId]);
    for (final link in links) {
      final task = await book.tasks.task(link.taskId);
      final event = events[link.eventId];
      if (task == null ||
          task.kind != TaskKind.visit ||
          task.status == TaskStatus.dismissed) {
        if (event != null) await phone.delete(link.eventId);
        await _store.forget(link.taskId);
        deleted.add(link.taskId);
        continue;
      }
      if (event == null) {
        await _store.forget(link.taskId);
        if (task.status == TaskStatus.open) {
          await book.dismissTask(task.id!);
          removed.add(RemovedVisit(
            task: task,
            title: (await _draft(task, link.seen)).title,
          ));
        }
        continue;
      }
      if (task.done) continue;
      if (!event.time.sameAs(link.seen)) {
        final minute = event.time.minuteOfDay;
        await book.moveTask(
          task.id!,
          event.time.day,
          bucket: minute == null ? TimeBucket.none : TimeBucket.saidTime,
          at: minute == null ? null : ClockTime(minute ~/ 60, minute % 60),
        );
        await _store.saveLink(_seen(link, event.time));
        moved.add(task.id!);
        continue;
      }
      final want = visitTime(task, length: link.seen.length);
      if (!want.sameAs(link.seen)) {
        await phone.update(link.eventId, await _draft(task, want));
        await _store.saveLink(_seen(link, want));
        pushed.add(task.id!);
      }
    }
    final calendar = await _store.chosen();
    if (calendar != null) {
      final linked = {for (final l in links) l.taskId};
      final taken = {for (final l in links) l.eventId};
      for (final task in await book.tasks.openVisitsFrom(dayOf(now()))) {
        if (linked.contains(task.id)) continue;
        final time = visitTime(task);
        final draft = await _draft(task, time);
        final already = (await phone.startingAt(calendar.id, time))
            .where((e) =>
                e.title == draft.title &&
                e.notes.split('\n').any((l) => l.trim() == madeByApp) &&
                !taken.contains(e.id))
            .firstOrNull;
        final eventId = already?.id ?? await phone.create(calendar.id, draft);
        taken.add(eventId);
        await _store.saveLink(CalendarLink(
          taskId: task.id!,
          eventId: eventId,
          calendarId: calendar.id,
          seen: already?.time ?? time,
          seenAt: now(),
        ));
        if (already == null) created.add(task.id!);
      }
    }
    return SyncResult(
      created: created,
      pushed: pushed,
      moved: moved,
      removed: removed,
      deleted: deleted,
    );
  }

  CalendarLink _seen(CalendarLink link, EventTime time) => CalendarLink(
        taskId: link.taskId,
        eventId: link.eventId,
        calendarId: link.calendarId,
        seen: time,
        seenAt: now(),
      );

  static const String madeByApp = 'Added by fieldr';

  static EventTime visitTime(PulledTask task, {Duration? length}) =>
      EventTime.ofVisit(
        task.day,
        task.at == null ? null : task.at!.hour * 60 + task.at!.minute,
        length: length == null || length.inMinutes <= 0 || length.inDays >= 1
            ? EventTime.visitLength
            : length,
      );

  Future<EventDraft> _draft(PulledTask task, EventTime time) async {
    final business = task.businessId == null
        ? null
        : await book.archive.directory.business(task.businessId!);
    final person = task.personId == null
        ? null
        : await book.archive.directory.person(task.personId!);
    final company = business?.name ??
        (person?.company.isNotEmpty == true ? person!.company : null);
    return EventDraft(
      title: TaskText.title(task, company: company),
      time: time,
      notes: [
        if (task.person != null && company != null) 'With ${task.person}',
        if (task.what.trim().isNotEmpty) task.what.trim(),
        madeByApp,
      ].join('\n'),
      place: business?.address.isNotEmpty == true
          ? business!.address
          : person?.address ?? '',
    );
  }
}
