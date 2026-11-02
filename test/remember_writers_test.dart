import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:field_note_capture/client_notes.dart';
import 'package:field_note_capture/clients.dart';
import 'package:field_note_capture/directory.dart';
import 'package:field_note_capture/entry_archive.dart';
import 'package:field_note_capture/note_book.dart';
import 'package:field_note_capture/note_models.dart';
import 'package:field_note_capture/people.dart';
import 'package:field_note_capture/remember_writers.dart';
import 'package:field_note_capture/remembered.dart';
import 'package:field_note_capture/tasks.dart';

class ScriptedFacts implements FactWriter {
  ScriptedFacts(this.replies);

  final List<String?> replies;
  final List<String> prompts = [];

  @override
  Future<String?> ask(String prompt) async {
    prompts.add(prompt);
    return replies.isEmpty ? 'NONE' : replies.removeAt(0);
  }
}

void main() {
  late Directory home;
  late EntryArchive archive;
  late NoteBook book;
  late int karen;
  late int riverside;
  final thursday = DateTime(2026, 10, 29, 9);

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    home = await Directory.systemTemp.createTemp('fieldr-facts-test-');
    archive = await EntryArchive.open(
      factory: databaseFactoryFfi,
      path: '${home.path}/fieldr.db',
      root: Directory('${home.path}/files')..createSync(recursive: true),
    );
    book = NoteBook(archive);
    riverside = await archive.directory.saveBusiness(Business(
      name: 'Riverside Freight Lines',
      createdAt: thursday,
    ));
    karen = await archive.directory.savePerson(Person(
      name: 'Karen Liu',
      role: 'Shop manager',
      company: 'Riverside Freight Lines',
      businessId: riverside,
    ));
  });

  tearDown(() async {
    await archive.close();
    await home.delete(recursive: true);
  });

  Future<String> note(
    int n, {
    String transcript =
        'met karen at riverside she schedules all the tire work and '
        'karen prefers a text over a call',
    List<PulledItem>? pulled,
  }) async {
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
      pulled: pulled ??
          [
            PulledItem(
                id: 'c-$n',
                kind: PulledKind.company,
                title: 'Riverside Freight Lines',
                detail: ''),
            PulledItem(
                id: 'p-$n', kind: PulledKind.contact, title: 'Karen', detail: ''),
          ],
    );
    await book.writeSummary(id);
    return id;
  }

  test('each kept fact links to its note, its words and who it is about', () async {
    final noteId = await note(1);
    final writer = ScriptedFacts([
      'FACT: S1 | prefers a text over a call | words: karen prefers a text over a call\n'
          'FACT: S2 | schedules tire work | words: she schedules all the tire work\n'
          'FACT: S1 | has a boat | words: she loves her boat',
    ]);
    final keeper = FactKeeper(book: book, writer: writer, now: () => thursday);
    await keeper.wake();

    expect(writer.prompts.single, contains('S1 Karen Liu, Shop manager, at Riverside Freight Lines'));
    expect(writer.prompts.single, contains('S2 Riverside Freight Lines (the company)'));
    final aboutKaren = await archive.remembered.about(personId: karen);
    expect(aboutKaren.single.text, 'Prefers a text over a call');
    expect(aboutKaren.single.noteId, noteId);
    expect(aboutKaren.single.quote, 'karen prefers a text over a call');
    final aboutRiverside = await archive.remembered.about(businessId: riverside);
    expect(aboutRiverside.single.text, 'Schedules tire work');
    expect(aboutRiverside.single.noteId, noteId);
    expect(await archive.remembered.notesWaiting(), isEmpty);
    keeper.dispose();
  });

  test('fact lines parse with words first, the old order, or no words', () {
    final lines = FactLines.parse(
      'FACT | words: she schedules all the tire work | who: S1 | fact: schedules the tire work\n'
      'FACT: S2 | down a mechanic | words: the shop is down a mechanic\n'
      'FACT: S1 | wants to walk the yard with her\n'
      'nothing here\n'
      'FACT | who: S3 | words: x\n',
    );
    expect([for (final l in lines) (l.ref, l.text, l.quote)], [
      ('S1', 'schedules the tire work', 'she schedules all the tire work'),
      ('S2', 'down a mechanic', 'the shop is down a mechanic'),
      ('S1', 'wants to walk the yard with her', 'wants to walk the yard with her'),
    ]);
  });

  test('the prompt asks for the words first, like a task line', () {
    expect(FactAsk.template,
        contains('FACT | words: the exact words from the recap that say it | who: S1 | fact:'));
  });

  test('a fact whose words were never said is dropped', () async {
    await note(1);
    final keeper = FactKeeper(
      book: book,
      writer: ScriptedFacts(['FACT: S1 | has a boat | words: she loves her boat']),
      now: () => thursday,
    );
    await keeper.wake();
    expect(await archive.remembered.about(personId: karen), isEmpty);
    keeper.dispose();
  });

  test('the job sees facts from other notes so it learns across notes', () async {
    final first = await note(1);
    final writer = ScriptedFacts([
      'FACT: S1 | prefers a text over a call | words: karen prefers a text over a call',
      'NONE',
    ]);
    final keeper = FactKeeper(book: book, writer: writer, now: () => thursday);
    await keeper.wake();
    final second = await note(2,
        transcript: 'karen said the shop is down a mechanic until december');
    await keeper.wake();

    expect(writer.prompts, hasLength(2));
    expect(writer.prompts.first, contains('Already worth remembering:\nnone'));
    expect(writer.prompts.last, contains('S1: Prefers a text over a call'));
    final facts = await archive.remembered.about(personId: karen);
    expect([for (final f in facts) f.noteId], [first]);
    expect(await archive.remembered.ranOn(second), isTrue);
    keeper.dispose();
  });

  test('a note with no links offers the AI the people whose names sound '
      'alike, and the AI picks', () async {
    final noteId = await note(1,
        transcript: 'stopped by and talked with caren about the tire work',
        pulled: const []);
    final writer = ScriptedFacts(
        ['FACT: S1 | schedules the tire work | words: about the tire work']);
    final keeper = FactKeeper(book: book, writer: writer, now: () => thursday);
    await keeper.wake();
    expect(writer.prompts.single, contains('S1 Karen Liu'));
    expect((await archive.remembered.about(personId: karen)).single.noteId,
        noteId);
    keeper.dispose();
  });

  test('a note about nobody known is marked done without asking the AI', () async {
    final noteId = await note(1,
        transcript: 'filed my mileage report', pulled: const []);
    final writer = ScriptedFacts([]);
    final keeper = FactKeeper(book: book, writer: writer, now: () => thursday);
    await keeper.wake();
    expect(writer.prompts, isEmpty);
    expect(await archive.remembered.ranOn(noteId), isTrue);
    keeper.dispose();
  });

  test('with the AI not ready the note keeps waiting', () async {
    final noteId = await note(1);
    final keeper =
        FactKeeper(book: book, writer: ScriptedFacts([null]), now: () => thursday);
    await keeper.wake();
    expect(await archive.remembered.notesWaiting(), [noteId]);
    keeper.dispose();
  });

  test('nothing runs while a recording holds the job; release runs it', () async {
    final writer = ScriptedFacts([
      'FACT: S1 | prefers a text over a call | words: karen prefers a text over a call',
    ]);
    final keeper = FactKeeper(book: book, writer: writer, now: () => thursday);
    keeper.hold();
    final noteId = await note(1);
    await keeper.wake();
    expect(writer.prompts, isEmpty);
    expect(await archive.remembered.notesWaiting(), [noteId]);
    keeper.release();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    while (keeper.busy) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(writer.prompts, hasLength(1));
    expect(await archive.remembered.notesWaiting(), isEmpty);
    keeper.dispose();
  });

  test('a note still writing its summary waits for it', () async {
    final id = await archive.saveRecording(
      pcm: Uint8List(320),
      sentences: const [],
      words: const [],
      at: thursday,
    );
    await book.saveRecorded(
      noteId: id,
      list: null,
      durationMs: 1000,
      transcript: 'karen prefers a text',
      topics: const [],
      pulled: const [],
    );
    expect(await archive.remembered.notesWaiting(), isEmpty);
  });

  test('a note that made a task for someone counts as their client\'s note',
      () async {
    final noteId = await note(1, transcript: 'call karen', pulled: const []);
    await archive.tasks.saveNote(noteId, [
      PulledTask(
        ref: 'T1',
        kind: TaskKind.call,
        checkOnIt: false,
        person: 'Karen Liu',
        personId: karen,
        day: thursday,
        bucket: TimeBucket.none,
        what: 'tire schedule',
        why: '',
        createdAt: thursday,
        sources: const [TaskSource(quote: 'call karen')],
      ),
    ]);
    final clients = ClientIndex(
      people: await archive.directory.people(),
      businesses: await archive.directory.businesses(),
    );
    final notes = await ClientNotes.load(book, clients);
    expect([for (final n in notes.ofBusiness(riverside)) n.id], [noteId]);
    expect([for (final n in notes.ofPerson(karen)) n.id], [noteId]);
  });

  test('tips parse into a kind, a short title and one sentence', () {
    final tips = TipAsk.parse(
      'TIP: TIMING | Catch Ana before 11 | Trucks roll out after morning dispatch\n'
      'TIP: avoid | "Don’t lead with price" | Last 2 visits stalled on pricing.\n'
      'nonsense line\n'
      'TIP: PERSON | Ask for Karen | She schedules tire work.\n'
      'TIP: IDEA | Fourth | dropped.',
    );
    expect(tips, const [
      ClientTip(
          kind: TipKind.timing,
          title: 'Catch Ana before 11',
          detail: 'Trucks roll out after morning dispatch.'),
      ClientTip(
          kind: TipKind.avoid,
          title: 'Don’t lead with price',
          detail: 'Last 2 visits stalled on pricing.'),
      ClientTip(
          kind: TipKind.person,
          title: 'Ask for Karen',
          detail: 'She schedules tire work.'),
    ]);
  });

  test('a tip with no why, or several on one line, still reads', () {
    expect(
      TipAsk.parse('TIP: TIMING | Come back Tuesday before lunch for yard walk. '
          'TIP: PERSON | Talk to Dana about the trailer fleet.'),
      const [
        ClientTip(
            kind: TipKind.timing,
            title: 'Come back Tuesday before lunch for yard walk',
            detail: ''),
        ClientTip(
            kind: TipKind.person,
            title: 'Talk to Dana about the trailer fleet',
            detail: ''),
      ],
    );
  });

  test('the tips prompt lists notes newest first with their day', () {
    final prompt = TipAsk(
      client: 'Riverside Freight Lines',
      notes: [
        TipNote(at: DateTime(2026, 10, 8), lines: const ['Down to 4 spare drive tires.']),
      ],
      facts: const ['Karen Liu: prefers a text'],
    ).prompt;
    expect(prompt, contains('visits to Riverside Freight Lines'));
    expect(prompt, contains('Oct 8: Down to 4 spare drive tires.'));
    expect(prompt, contains('Karen Liu: prefers a text'));
  });
}
