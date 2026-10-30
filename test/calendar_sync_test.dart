import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:field_note_capture/calendar_sync.dart';
import 'package:field_note_capture/directory.dart';
import 'package:field_note_capture/entry_archive.dart';
import 'package:field_note_capture/note_book.dart';
import 'package:field_note_capture/note_models.dart';
import 'package:field_note_capture/tasks.dart';
import 'package:field_note_capture/visit_calendar.dart';
import 'package:field_note_capture/your_day.dart';

import 'support/fake_calendar.dart';

void main() {
  late Directory home;
  late EntryArchive archive;
  late NoteBook book;
  late FakePhoneCalendar phone;
  late CalendarSync sync;
  final now = DateTime(2026, 10, 29, 9);
  final thursday = DateTime(2026, 10, 29);

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    home = await Directory.systemTemp.createTemp('fieldr-calendar-sync-');
    archive = await EntryArchive.open(
      factory: databaseFactoryFfi,
      path: '${home.path}/fieldr.db',
      root: Directory('${home.path}/files')..createSync(),
    );
    book = NoteBook(archive);
    phone = FakePhoneCalendar();
    sync = CalendarSync(book: book, phone: phone, now: () => now);
    await archive.calendar.choose(const ChosenCalendar(id: '2', name: 'Work'));
  });

  tearDown(() async {
    sync.dispose();
    await archive.close();
    await home.delete(recursive: true);
  });

  Future<PulledTask> visit({
    String what = 'retread program',
    DateTime? day,
    ClockTime? at = const ClockTime(14, 30),
    TaskKind kind = TaskKind.visit,
    int? businessId,
    NoteBook? on,
  }) async {
    final t = PulledTask(
      ref: 'T0',
      kind: kind,
      checkOnIt: false,
      person: 'Priya Oakes',
      businessId: businessId,
      day: day ?? thursday,
      bucket: at == null ? TimeBucket.none : TimeBucket.saidTime,
      at: at,
      what: what,
      why: '',
      createdAt: now,
      sources: const [],
    );
    await (on ?? book).addTask(t);
    return t;
  }

  group('visits the app made go into the chosen calendar', () {
    test('a timed visit becomes a one-hour event in the chosen calendar',
        () async {
      final biz = await archive.directory.saveBusiness(Business(
        name: 'Oakwood Aggregates',
        address: '88 Oak St',
        createdAt: now,
      ));
      final v = await visit(businessId: biz);

      final result = await sync.run();

      expect(result.created, [v.id]);
      final link = (await archive.calendar.linkOf(v.id!))!;
      final event = phone.events[link.eventId]!;
      expect(event.calendarId, '2');
      expect(event.title, 'Oakwood Aggregates');
      expect(event.time.start, DateTime(2026, 10, 29, 14, 30));
      expect(event.time.end, DateTime(2026, 10, 29, 15, 30));
      expect(phone.drafts[link.eventId]!.place, '88 Oak St');
      expect(phone.drafts[link.eventId]!.notes, contains('Added by fieldr'));
    });

    test('an Anytime visit is an all-day event', () async {
      final v = await visit(at: null, day: DateTime(2026, 10, 30));
      await sync.run();
      final event =
          phone.events[(await archive.calendar.linkOf(v.id!))!.eventId]!;
      expect(event.time.allDay, isTrue);
      expect(event.time.day, DateTime(2026, 10, 30));
    });

    test('calls, messages, orders and Other items never go in', () async {
      await visit(kind: TaskKind.call);
      await visit(kind: TaskKind.message);
      await visit(kind: TaskKind.order);
      await visit(kind: TaskKind.other);
      await sync.run();
      expect(phone.events, isEmpty);
    });

    test('past and done visits are not added', () async {
      await visit(day: DateTime(2026, 10, 28));
      final done = await visit();
      await book.tickTask(done.id!);
      await sync.run();
      expect(phone.events, isEmpty);
    });

    test('with no calendar chosen nothing is added', () async {
      await archive.calendar.choose(null);
      await visit();
      expect((await sync.run()).created, isEmpty);
      expect(phone.events, isEmpty);
    });

    test('without calendar access nothing is read or written', () async {
      phone.granted = false;
      await visit();
      expect((await sync.run()).changed, isFalse);
      expect(phone.events, isEmpty);
    });

    test('a restored visit whose event the app already made is linked, '
        'not added twice', () async {
      final oldPhone = await EntryArchive.open(
        factory: databaseFactoryFfi,
        path: '${home.path}/old-phone.db',
        root: Directory('${home.path}/old-phone')..createSync(),
      );
      final oldBook = NoteBook(oldPhone);
      await oldPhone.calendar.choose(const ChosenCalendar(id: '2', name: 'Work'));
      await visit(on: oldBook);
      final oldSync = CalendarSync(book: oldBook, phone: phone, now: () => now);
      await oldSync.run();
      oldSync.dispose();
      await oldPhone.close();
      final made = phone.events.keys.single;
      final restored = await visit();
      final later = await visit(at: const ClockTime(16, 0));

      final result = await sync.run();

      expect((await archive.calendar.linkOf(restored.id!))!.eventId, made);
      expect(result.created, [later.id]);
      expect(phone.events, hasLength(2));
    });

    test('a same-title event the rep made at that time is never linked, '
        'changed or deleted', () async {
      final mine = await visit();
      final theirs = phone.addForeign(
        '2',
        EventTime.ofVisit(thursday, 14 * 60 + 30),
        TaskText.title(mine),
      );
      final before = phone.events[theirs]!;

      await sync.run();
      expect(
        (await archive.calendar.linkOf(mine.id!))!.eventId,
        isNot(theirs),
      );
      await book.moveTask(
        mine.id!,
        thursday,
        bucket: TimeBucket.saidTime,
        at: const ClockTime(16, 0),
      );
      await sync.run();
      await book.dismissTask(mine.id!);
      await sync.run();

      expect(phone.events[theirs], same(before));
      expect(phone.updates, isNot(contains(theirs)));
      expect(phone.deletes, isNot(contains(theirs)));
    });

    test('a second run adds nothing twice', () async {
      await visit();
      await sync.run();
      final again = await sync.run();
      expect(again.changed, isFalse);
      expect(phone.events, hasLength(1));
    });
  });

  group('two-way for app-made visits', () {
    test('moving the event in the phone moves the visit in the app', () async {
      final v = await visit();
      await sync.run();
      final link = (await archive.calendar.linkOf(v.id!))!;

      phone.moveInPhone(
        link.eventId,
        EventTime.ofVisit(DateTime(2026, 10, 30), 9 * 60 + 15),
      );
      final result = await sync.run();

      expect(result.moved, [v.id]);
      final moved = (await archive.tasks.task(v.id!))!;
      expect(moved.day, DateTime(2026, 10, 30));
      expect(moved.at, const ClockTime(9, 15));
      expect(phone.updates, isEmpty);
      expect((await sync.run()).changed, isFalse);
    });

    test('moving the event to all day makes the visit Anytime', () async {
      final v = await visit();
      await sync.run();
      final link = (await archive.calendar.linkOf(v.id!))!;
      phone.moveInPhone(link.eventId, EventTime.ofVisit(thursday, null));
      await sync.run();
      final moved = (await archive.tasks.task(v.id!))!;
      expect(moved.at, isNull);
      expect(moved.bucket, TimeBucket.none);
    });

    test('moving the visit in the app moves the event, keeping its length',
        () async {
      final v = await visit();
      await sync.run();
      final link = (await archive.calendar.linkOf(v.id!))!;
      phone.moveInPhone(
        link.eventId,
        EventTime(
          start: DateTime(2026, 10, 29, 14, 30),
          end: DateTime(2026, 10, 29, 16),
          allDay: false,
        ),
      );
      await sync.run();

      await book.moveTask(v.id!, DateTime(2026, 10, 31),
          bucket: TimeBucket.saidTime, at: const ClockTime(8, 0));
      final result = await sync.run();

      expect(result.pushed, [v.id]);
      final event = phone.events[link.eventId]!;
      expect(event.time.start, DateTime(2026, 10, 31, 8));
      expect(event.time.end, DateTime(2026, 10, 31, 9, 30));
    });

    test('deleting the event in the phone removes the visit, and Undo brings '
        'it back with a new event', () async {
      final v = await visit();
      await sync.run();
      final first = (await archive.calendar.linkOf(v.id!))!.eventId;
      await phone.delete(first);
      phone.deletes.clear();

      final result = await sync.run();

      expect([for (final r in result.removed) r.task.id], [v.id]);
      expect(result.removed.single.title, 'Priya Oakes');
      expect((await archive.tasks.task(v.id!))!.status, TaskStatus.dismissed);
      expect(await archive.calendar.linkOf(v.id!), isNull);
      expect(sync.takeRemoved().single.task.id, v.id);
      expect(sync.takeRemoved(), isEmpty);

      await book.reopenTask(v.id!);
      final back = await sync.run();

      expect(back.created, [v.id]);
      final second = (await archive.calendar.linkOf(v.id!))!.eventId;
      expect(second, isNot(first));
      expect((await archive.tasks.task(v.id!))!.status, TaskStatus.open);
    });

    test('a done visit whose event is deleted stays done', () async {
      final v = await visit();
      await sync.run();
      await book.tickTask(v.id!);
      await phone.delete((await archive.calendar.linkOf(v.id!))!.eventId);
      final result = await sync.run();
      expect(result.removed, isEmpty);
      expect((await archive.tasks.task(v.id!))!.status, TaskStatus.done);
    });

    test('an event the app did not make is never changed', () async {
      final mine = await visit();
      final theirs = phone.addForeign(
        '2',
        EventTime.ofVisit(thursday, 14 * 60 + 30),
        'Dentist',
      );
      final before = phone.events[theirs]!;

      await sync.run();
      phone.moveInPhone(
        (await archive.calendar.linkOf(mine.id!))!.eventId,
        EventTime.ofVisit(thursday, 16 * 60),
      );
      await sync.run();
      await book.dismissTask(mine.id!);
      await sync.run();

      expect(phone.events[theirs], same(before));
      expect(phone.updates, isNot(contains(theirs)));
      expect(phone.deletes, isNot(contains(theirs)));
    });
  });

  group('Undo removes the event', () {
    test('Undo on a pulled visit removes its calendar event', () async {
      final noteId = await archive.saveRecording(
        pcm: Uint8List(320),
        sentences: const [],
        words: const [],
        at: now,
      );
      final v = await visit();
      final item = PulledItem(
        id: 'task-${v.id}-1',
        kind: PulledKind.visit,
        title: 'Oakwood Aggregates',
        detail: '',
      );
      await sync.run();
      final eventId = (await archive.calendar.linkOf(v.id!))!.eventId;

      await book.undoItem(noteId, item);
      final result = await sync.run();

      expect(result.deleted, [v.id]);
      expect(phone.events.containsKey(eventId), isFalse);
      expect(phone.deletes, [eventId]);
      expect(await archive.calendar.linkOf(v.id!), isNull);
    });

    test('Dismiss removes the event too', () async {
      final v = await visit();
      await sync.run();
      final eventId = (await archive.calendar.linkOf(v.id!))!.eventId;
      await book.dismissTask(v.id!);
      await sync.run();
      expect(phone.events.containsKey(eventId), isFalse);
    });
  });

  test('watching the book syncs after a change', () async {
    sync.watch();
    await visit();
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(phone.events, hasLength(1));
  });
}
