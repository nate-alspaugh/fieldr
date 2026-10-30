import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:field_note_capture/entry_archive.dart';
import 'package:field_note_capture/visit_calendar.dart';

void main() {
  late Directory home;
  late EntryArchive archive;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    home = await Directory.systemTemp.createTemp('fieldr-calendar-store-');
    archive = await EntryArchive.open(
      factory: databaseFactoryFfi,
      path: '${home.path}/fieldr.db',
      root: Directory('${home.path}/files')..createSync(),
    );
  });

  tearDown(() async {
    await archive.close();
    await home.delete(recursive: true);
  });

  test('no calendar is chosen until the rep picks one, and it can be cleared',
      () async {
    expect(await archive.calendar.chosen(), isNull);

    await archive.calendar
        .choose(const ChosenCalendar(id: '7', name: 'Work'));
    final chosen = await archive.calendar.chosen();
    expect(chosen?.id, '7');
    expect(chosen?.name, 'Work');

    await archive.calendar.choose(null);
    expect(await archive.calendar.chosen(), isNull);
  });

  test('a link keeps the event id and the time it was last seen at', () async {
    final seen = EventTime.ofVisit(DateTime(2026, 10, 29), 14 * 60 + 30);
    await archive.calendar.saveLink(CalendarLink(
      taskId: 4,
      eventId: '981',
      calendarId: '7',
      seen: seen,
      seenAt: DateTime(2026, 10, 29, 9),
    ));

    final link = (await archive.calendar.linkOf(4))!;
    expect(link.eventId, '981');
    expect(link.calendarId, '7');
    expect(link.seen.sameAs(seen), isTrue);
    expect(link.seen.start, DateTime(2026, 10, 29, 14, 30));
    expect(link.seen.end, DateTime(2026, 10, 29, 15, 30));
    expect(link.seenAt, DateTime(2026, 10, 29, 9));

    await archive.calendar.forget(4);
    expect(await archive.calendar.links(), isEmpty);
  });

  test('an Anytime visit is an all-day event on its own date', () async {
    final seen = EventTime.ofVisit(DateTime(2026, 10, 30), null);
    await archive.calendar.saveLink(CalendarLink(
      taskId: 1,
      eventId: '5',
      calendarId: '7',
      seen: seen,
      seenAt: DateTime(2026, 10, 29),
    ));

    final link = (await archive.calendar.linkOf(1))!;
    expect(link.seen.allDay, isTrue);
    expect(link.seen.day, DateTime(2026, 10, 30));
    expect(link.seen.minuteOfDay, isNull);
    expect(link.seen.length, const Duration(days: 1));
  });

  test('a version 5 database gains the calendar links table', () async {
    await archive.close();
    final path = '${home.path}/v5.db';
    archive = await EntryArchive.open(
      factory: databaseFactoryFfi,
      path: path,
      root: Directory('${home.path}/files'),
    );
    await archive.database.execute('DROP TABLE calendar_links');
    await archive.database.setVersion(5);
    await archive.close();

    archive = await EntryArchive.open(
      factory: databaseFactoryFfi,
      path: path,
      root: Directory('${home.path}/files'),
    );
    expect(await archive.database.getVersion(), 6);
    expect(await archive.calendar.links(), isEmpty);
  });
}
