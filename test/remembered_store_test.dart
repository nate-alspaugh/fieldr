import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:field_note_capture/directory.dart';
import 'package:field_note_capture/entry_archive.dart';
import 'package:field_note_capture/note_book.dart';
import 'package:field_note_capture/people.dart';
import 'package:field_note_capture/remembered.dart';
import 'package:field_note_capture/tasks.dart';

void main() {
  late Directory home;
  late EntryArchive archive;
  late NoteBook book;
  final thursday = DateTime(2026, 10, 29, 9);

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    home = await Directory.systemTemp.createTemp('fieldr-remembered-test-');
    archive = await EntryArchive.open(
      factory: databaseFactoryFfi,
      path: '${home.path}/fieldr.db',
      root: Directory('${home.path}/files')..createSync(recursive: true),
    );
    book = NoteBook(archive);
  });

  tearDown(() async {
    await archive.close();
    await home.delete(recursive: true);
  });

  Future<String> note(int n, {String transcript = 'karen prefers a text'}) async {
    final id = await archive.saveRecording(
      pcm: Uint8List(320),
      sentences: const [],
      words: const [],
      at: thursday.add(Duration(minutes: n)),
    );
    await book.saveRecorded(
      noteId: id,
      list: null,
      durationMs: 1000,
      transcript: transcript,
      topics: const [],
      pulled: const [],
    );
    return id;
  }

  Future<({int karen, int riverside})> people() async {
    final riverside = await archive.directory.saveBusiness(Business(
      name: 'Riverside Freight Lines',
      createdAt: thursday,
    ));
    final karen = await archive.directory.savePerson(Person(
      name: 'Karen Liu',
      company: 'Riverside Freight Lines',
      businessId: riverside,
    ));
    return (karen: karen, riverside: riverside);
  }

  test('each fact keeps the note it came from and who it is about', () async {
    final ids = await people();
    final noteId = await note(1);
    await book.writeSummary(noteId);
    await archive.remembered.saveRun(
      noteId,
      FactRunOutcome.written,
      [
        Fact(
          noteId: noteId,
          personId: ids.karen,
          text: 'Prefers a text over a call',
          quote: 'karen prefers a text',
          atMs: 1200,
          createdAt: thursday,
        ),
        Fact(
          noteId: noteId,
          businessId: ids.riverside,
          text: 'Shop is down a mechanic',
          quote: 'down a mechanic',
          createdAt: thursday,
        ),
      ],
      at: thursday,
    );

    final karen = await archive.remembered.about(personId: ids.karen);
    expect(karen.single.text, 'Prefers a text over a call');
    expect(karen.single.noteId, noteId);
    expect(karen.single.quote, 'karen prefers a text');
    expect(karen.single.atMs, 1200);
    final both = await archive.remembered
        .aboutAny(people: [ids.karen], businesses: [ids.riverside]);
    expect(both.map((f) => f.text).toSet(),
        {'Prefers a text over a call', 'Shop is down a mechanic'});
    expect(await archive.remembered.ranOn(noteId), isTrue);
  });

  test('a fact about nobody cannot be kept', () async {
    final noteId = await note(1);
    expect(
      () => archive.database.insert('facts', {
        'note_id': noteId,
        'text': 'x',
        'quote': 'x',
        'created_at': 0,
      }),
      throwsA(isA<DatabaseException>()),
    );
  });

  test('a note waits for its facts until its summary is written and a run is saved',
      () async {
    final first = await note(1);
    final second = await note(2);
    final empty = await note(3, transcript: '  ');
    expect(await archive.remembered.notesWaiting(), isEmpty);

    await book.writeSummary(first);
    await book.writeSummary(second);
    await book.writeSummary(empty);
    expect(await archive.remembered.notesWaiting(), [first, second]);

    await archive.remembered
        .saveRun(first, FactRunOutcome.nothingNew, const [], at: thursday);
    expect(await archive.remembered.notesWaiting(), [second]);
  });

  test('running a note again replaces its facts instead of adding twice',
      () async {
    final ids = await people();
    final noteId = await note(1);
    Fact fact(String text) => Fact(
          noteId: noteId,
          personId: ids.karen,
          text: text,
          quote: 'karen prefers a text',
          createdAt: thursday,
        );
    await archive.remembered.saveRun(
        noteId, FactRunOutcome.written, [fact('one')], at: thursday);
    await archive.remembered.saveRun(
        noteId, FactRunOutcome.written, [fact('two')], at: thursday);
    expect([for (final f in await archive.remembered.fromNote(noteId)) f.text],
        ['two']);
  });

  test('facts from a deleted note stop showing', () async {
    final ids = await people();
    final noteId = await note(1);
    await archive.remembered.saveRun(
      noteId,
      FactRunOutcome.written,
      [
        Fact(
          noteId: noteId,
          personId: ids.karen,
          text: 'Prefers a text over a call',
          quote: 'karen prefers a text',
          createdAt: thursday,
        ),
      ],
      at: thursday,
    );
    await book.deleteNote(noteId, withTasks: false);
    expect(await archive.remembered.about(personId: ids.karen), isEmpty);
  });

  test('tips are kept per client with the notes they were written from',
      () async {
    final ids = await people();
    expect(await archive.remembered.tipsFor(ids.riverside), isNull);
    final tips = TipsFor(
      notesKey: TipsFor.keyOf(['b', 'a']),
      tips: const [
        ClientTip(
          kind: TipKind.timing,
          title: 'Catch Ana before 11',
          detail: 'Trucks roll out after dispatch.',
        ),
      ],
    );
    await archive.remembered.saveTips(ids.riverside, tips, at: thursday);
    final kept = (await archive.remembered.tipsFor(ids.riverside))!;
    expect(kept.notesKey, 'a,b');
    expect(kept.tips, tips.tips);
  });

  test('brief times default to 7:30 AM and 5:30 PM and can be changed',
      () async {
    expect(await archive.remembered.briefTimes(), const BriefTimes());
    const changed =
        BriefTimes(morning: ClockTime(6, 45), endOfDay: ClockTime(18, 0), on: false);
    await archive.remembered.setBriefTimes(changed);
    expect(await archive.remembered.briefTimes(), changed);
  });

  test('a brief is marked seen once per day and kind', () async {
    final day = DateTime(2026, 10, 29);
    expect(await archive.remembered.briefSeen(BriefKind.morning, day), isFalse);
    await archive.remembered.markBriefSeen(BriefKind.morning, day, thursday);
    await archive.remembered.markBriefSeen(BriefKind.morning, day, thursday);
    expect(await archive.remembered.briefSeen(BriefKind.morning, day), isTrue);
    expect(
        await archive.remembered.briefSeen(BriefKind.endOfDay, day), isFalse);
    expect(
        await archive.remembered
            .briefSeen(BriefKind.morning, DateTime(2026, 10, 30)),
        isFalse);
  });

  test('the start place is unset until the rep gives one', () async {
    expect(await archive.remembered.startPlace(), isNull);
    await archive.remembered
        .setStartPlace(const StartPlace(lat: 41.5, lng: -90.6, label: 'Home'));
    final place = (await archive.remembered.startPlace())!;
    expect(place.lat, 41.5);
    expect(place.lng, -90.6);
    expect(place.label, 'Home');
  });
}
