import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:field_note_capture/entry_archive.dart';
import 'package:field_note_capture/note_book.dart';
import 'package:field_note_capture/note_models.dart';
import 'package:field_note_capture/task_store.dart';
import 'package:field_note_capture/tasks.dart';
import 'package:field_note_capture/spoken_timeline.dart';

import 'support/fakes.dart';

void main() {
  late Harness h;

  setUp(() async => h = await Harness.open());
  tearDown(() => h.close());

  test('first start seeds one default list from the built-in topics', () async {
    final lists = await h.book.lists();
    expect(lists, hasLength(1));
    expect(lists.single.isDefault, isTrue);
    expect([for (final t in lists.single.topics) t.name],
        ['Contact', 'Financing', 'Next visit']);
    await h.book.ensureSeeded();
    expect(await h.book.lists(), hasLength(1));
  });

  test('only one list is the default; New Note starts on it', () async {
    final second = h.book.newList().copyWith(name: 'First visit', isDefault: true);
    await h.book.saveList(second);
    final lists = await h.book.lists();
    expect(lists.where((l) => l.isDefault).single.name, 'First visit');
    expect((await h.book.defaultList())!.name, 'First visit');
  });

  test('deleting the default list hands the default to another list', () async {
    final first = (await h.book.lists()).single;
    await h.book.saveList(h.book.newList().copyWith(name: 'Team calls'));
    await h.book.deleteList(first.id);
    final lists = await h.book.lists();
    expect(lists.single.name, 'Team calls');
    expect(lists.single.isDefault, isTrue);
  });

  test('a topic keeps its own person or client scope', () async {
    final list = (await h.book.lists()).single;
    final scoped = list.topics.first.copyWith(
      scope: const TopicScope(ScopeKind.person, 'Ana Alvarez'),
    );
    await h.book.saveList(list.copyWith(topics: [scoped, ...list.topics.skip(1)]));
    final again = (await h.book.lists()).single.topics.first;
    expect(again.scope, const TopicScope(ScopeKind.person, 'Ana Alvarez'));
    expect(again.scope!.label, 'Only with Ana Alvarez');
  });

  test('a saved note reads back with topics, items and tasks-only count',
      () async {
    final list = (await h.book.lists()).single;
    final id = await h.recordedNote(
      list: list,
      topics: const [
        TopicResult(topicId: 't1', name: 'Contact', covered: true, quote: 'met with rick', atMs: 0),
        TopicResult(topicId: 't2', name: 'Financing', covered: false),
      ],
      pulled: const [sampleCompany, sampleKaren, sampleMessage, sampleVisit],
    );
    final d = (await h.book.detail(id))!;
    expect(d.kind, NoteKind.visit);
    expect(d.taskCount, 2);
    expect(d.coveredCount, 1);
    expect(d.missed.single.name, 'Financing');
    expect(d.flagged.single.title, 'Karen Liu');
    expect(d.summaryState, SummaryState.writing);
    expect(d.titlePending, isTrue);
    final summaries = await h.book.summaries();
    expect(summaries.single.taskCount, 2);
    expect(summaries.single.covered, 1);
    expect(summaries.single.total, 2);
  });

  test('undo hides the item and writes the private undo log', () async {
    final id = await h.recordedNote(pulled: const [sampleMessage]);
    await h.book.undoItem(id, sampleMessage);
    final d = (await h.book.detail(id))!;
    expect(d.livePulled, isEmpty);
    final log = await h.book.undoLog();
    expect(log.single['item_title'], 'Send Karen Q4 pricing');
    expect(log.single['quote'], 'send the q4 pricing by friday');
    expect(log.single['prompt_version'], NoteBook.promptVersion);
    await h.book.restoreItem(sampleMessage);
    expect((await h.book.detail(id))!.livePulled, hasLength(1));
  });

  test('delete hides the note, keeps its audio file, and can take its tasks',
      () async {
    final keep = await h.recordedNote(pulled: const [sampleMessage]);
    await h.book.deleteNote(keep, withTasks: false);
    expect(await h.book.summaries(), isEmpty);
    expect(h.archive.fileOf(keep, EntryArchive.audioFile).existsSync(), isTrue);
    expect((await h.book.detail(keep))!.livePulled, hasLength(1));

    final drop = await h.recordedNote(
      pulled: const [sampleVisit],
      at: DateTime(2026, 10, 28),
    );
    await h.book.deleteNote(drop, withTasks: true);
    expect((await h.book.detail(drop))!.livePulled, isEmpty);
    expect(h.archive.fileOf(drop, EntryArchive.audioFile).existsSync(), isTrue);
  });

  test('rename and edited bullets win over the AI text', () async {
    final id = await h.recordedNote();
    await h.book.writeSummary(id, title: 'Riverside visit', bullets: ['a', 'b']);
    var d = (await h.book.detail(id))!;
    expect(d.title, 'Riverside visit');
    expect(d.bullets, ['a', 'b']);
    await h.book.rename(id, 'Riverside follow-up');
    await h.book.editBullets(id, ['a fixed', '  ', 'c']);
    d = (await h.book.detail(id))!;
    expect(d.title, 'Riverside follow-up');
    expect(d.bullets, ['a fixed', 'c']);
    expect(d.aiBullets, ['a', 'b']);
  });

  test('no writer leaves the summary empty, not stuck writing', () async {
    final id = await h.recordedNote();
    await h.book.writeSummary(id);
    final d = (await h.book.detail(id))!;
    expect(d.summaryState, SummaryState.none);
    expect(d.title, 'Quick note');
  });

  test('a rep override flips a topic and can be cleared', () async {
    final id = await h.recordedNote(topics: const [
      TopicResult(topicId: 't1', name: 'Contact', covered: true, quote: 'met with rick'),
    ]);
    await h.book.setTopicCovered(id, 0, false);
    expect((await h.book.detail(id))!.topics.single.isCovered, isFalse);
    await h.book.setTopicCovered(id, 0, null);
    expect((await h.book.detail(id))!.topics.single.isCovered, isTrue);
  });

  test('transcript lines carry start times and edits', () async {
    final id = await h.recordedNote(sentences: const [
      'met with karen lou',
      'she wants pricing by friday',
    ]);
    var lines = await h.book.lines(id);
    expect([for (final l in lines) l.startMs], [0, 1600]);
    await h.book.editLine(id, 0, 'met with Karen Liu');
    lines = await h.book.lines(id);
    expect(lines.first.text, 'met with Karen Liu');
    expect(lines.first.heard, 'met with karen lou');
    expect(lines.first.edited, isTrue);
    expect((await h.book.detail(id))!.transcript,
        'met with Karen Liu she wants pricing by friday');
  });

  test('line starts fall back to the previous end when words run out', () {
    final starts = NoteBook.lineStarts(
      const [Spoken(atSec: 1, text: 'a b'), Spoken(atSec: 2, text: 'c')],
      const [SpokenWord(text: 'a', startMs: 100, lastTokenMs: 100)],
    );
    expect(starts, [100, 1000]);
  });

  test('search covers what was said; filters split visits and quick notes',
      () async {
    await h.recordedNote(
      sentences: const ['talked retreads with the shop'],
      pulled: const [sampleCompany],
    );
    await h.recordedNote(
      sentences: const ['remember the tread gauge'],
      at: DateTime(2026, 10, 27),
    );
    expect((await h.book.summaries(query: 'tread gauge')), hasLength(1));
    expect((await h.book.summaries(filter: EntryFilter.visits)), hasLength(1));
    expect((await h.book.summaries(filter: EntryFilter.quick)), hasLength(1));
    expect((await h.book.summaries(filter: EntryFilter.openItems)), isEmpty);
  });

  test('a step 1 database upgrades in place and keeps its notes', () async {
    final home = await Directory.systemTemp.createTemp('fieldr-v1-');
    final path = '${home.path}/fieldr.db';
    final v1 = await databaseFactoryFfiNoIsolate.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) async {
          await db.execute('CREATE TABLE notes (id TEXT PRIMARY KEY, title TEXT NOT NULL, origin TEXT NOT NULL, created_at INTEGER NOT NULL)');
          await db.execute('CREATE TABLE note_files (note_id TEXT NOT NULL REFERENCES notes (id), name TEXT NOT NULL, bytes INTEGER NOT NULL, sha256 TEXT NOT NULL, PRIMARY KEY (note_id, name))');
          await db.execute('CREATE TABLE imports (source TEXT PRIMARY KEY, note_id TEXT NOT NULL REFERENCES notes (id), imported_at INTEGER NOT NULL)');
          await db.insert('notes', {'id': 'import-abc', 'title': 'Imported recording', 'origin': 'imported', 'created_at': 1});
          await db.insert('note_files', {'note_id': 'import-abc', 'name': 'audio.wav', 'bytes': 44 + 32000, 'sha256': 'x'});
        },
      ),
    );
    await v1.close();
    final archive = await EntryArchive.open(
      factory: databaseFactoryFfiNoIsolate,
      path: path,
      root: home,
    );
    final book = NoteBook(archive);
    await book.ensureSeeded();
    final notes = await book.summaries();
    expect(notes.single.title, 'Imported recording');
    expect(notes.single.kind, NoteKind.quick);
    expect(await archive.database.getVersion(), 6);
    expect(await archive.tasks.openTasks(today: DateTime(2026, 10, 29), now: DateTime(2026, 10, 29)), isEmpty);
    await archive.close();
    await home.delete(recursive: true);
  });

  test('a step 2 database at version 2 gains the note book tables', () async {
    final home = await Directory.systemTemp.createTemp('fieldr-v2-');
    final path = '${home.path}/fieldr.db';
    final v2 = await databaseFactoryFfiNoIsolate.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 2,
        onCreate: (db, _) async {
          await db.execute('CREATE TABLE notes (id TEXT PRIMARY KEY, title TEXT NOT NULL, origin TEXT NOT NULL, created_at INTEGER NOT NULL)');
          await db.execute('CREATE TABLE note_files (note_id TEXT NOT NULL REFERENCES notes (id), name TEXT NOT NULL, bytes INTEGER NOT NULL, sha256 TEXT NOT NULL, PRIMARY KEY (note_id, name))');
          await db.execute('CREATE TABLE imports (source TEXT PRIMARY KEY, note_id TEXT NOT NULL REFERENCES notes (id), imported_at INTEGER NOT NULL)');
          await db.execute("CREATE TABLE people (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, company TEXT NOT NULL DEFAULT '', teammate INTEGER NOT NULL DEFAULT 0, takes_orders INTEGER NOT NULL DEFAULT 0, phone TEXT NOT NULL DEFAULT '', email TEXT NOT NULL DEFAULT '')");
          await TaskStore.createTables(db);
          await db.insert('notes', {'id': 'import-abc', 'title': 'Imported recording', 'origin': 'imported', 'created_at': 1});
          await db.insert('note_files', {'note_id': 'import-abc', 'name': 'audio.wav', 'bytes': 44 + 32000, 'sha256': 'x'});
          await db.insert('people', {'name': 'Karen Liu'});
        },
      ),
    );
    await v2.close();
    final archive = await EntryArchive.open(
      factory: databaseFactoryFfiNoIsolate,
      path: path,
      root: home,
    );
    final book = NoteBook(archive);
    await book.ensureSeeded();
    expect((await book.summaries()).single.title, 'Imported recording');
    expect([for (final p in await archive.tasks.people()) p.name], ['Karen Liu']);
    expect(await book.lists(), isNotEmpty);
    expect(await archive.database.getVersion(), 6);
    await archive.close();
    await home.delete(recursive: true);
  });
  test('a version 3 database keeps its tasks and gains notes, list and done note', () async {
    final home = await Directory.systemTemp.createTemp('fieldr-v3-');
    final path = '${home.path}/fieldr.db';
    final v3 = await databaseFactoryFfiNoIsolate.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 3,
        onCreate: (db, _) async {
          await db.execute('CREATE TABLE notes (id TEXT PRIMARY KEY, title TEXT NOT NULL, origin TEXT NOT NULL, created_at INTEGER NOT NULL)');
          await db.execute('CREATE TABLE note_files (note_id TEXT NOT NULL REFERENCES notes (id), name TEXT NOT NULL, bytes INTEGER NOT NULL, sha256 TEXT NOT NULL, PRIMARY KEY (note_id, name))');
          await db.execute('CREATE TABLE imports (source TEXT PRIMARY KEY, note_id TEXT NOT NULL REFERENCES notes (id), imported_at INTEGER NOT NULL)');
          await db.execute('CREATE TABLE people (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, company TEXT NOT NULL DEFAULT \'\', teammate INTEGER NOT NULL DEFAULT 0, takes_orders INTEGER NOT NULL DEFAULT 0, phone TEXT NOT NULL DEFAULT \'\', email TEXT NOT NULL DEFAULT \'\')');
          await db.execute('CREATE TABLE tasks (id INTEGER PRIMARY KEY AUTOINCREMENT, kind TEXT NOT NULL, check_on_it INTEGER NOT NULL, person TEXT, person_id INTEGER REFERENCES people (id), day TEXT NOT NULL, bucket TEXT NOT NULL, at TEXT, channel TEXT, channel_why TEXT NOT NULL DEFAULT \'\', what TEXT NOT NULL, why TEXT NOT NULL, check_this INTEGER NOT NULL, status TEXT NOT NULL DEFAULT \'open\', done_how TEXT, created_at INTEGER NOT NULL)');
          await db.execute('CREATE TABLE task_sources (task_id INTEGER NOT NULL REFERENCES tasks (id), note_id TEXT NOT NULL REFERENCES notes (id), quote TEXT NOT NULL, said_at_ms INTEGER, PRIMARY KEY (task_id, note_id, quote))');
          await db.insert('notes', {'id': 'rec-1', 'title': 'Recording', 'origin': 'recorded', 'created_at': 1});
          await db.insert('tasks', {'kind': 'message', 'check_on_it': 0, 'person': 'Dana Whitfield', 'day': '2026-10-30', 'bucket': 'none', 'channel': 'email', 'what': 'retread pricing', 'why': 'she asked', 'check_this': 0, 'created_at': 1});
          await db.insert('task_sources', {'task_id': 1, 'note_id': 'rec-1', 'quote': 'email her the retread pricing by friday'});
        },
      ),
    );
    await v3.close();
    final archive = await EntryArchive.open(
      factory: databaseFactoryFfiNoIsolate,
      path: path,
      root: home,
    );
    expect(await archive.database.getVersion(), 6);
    final kept = (await archive.tasks.onDay(DateTime(2026, 10, 30))).single;
    expect(kept.what, 'retread pricing');
    expect(kept.notes, '');
    expect(kept.listId, isNull);
    expect(kept.sources.single.noteId, 'rec-1');
    await archive.tasks.setNotes(kept.id!, 'bring the binder');
    await archive.tasks.markDone(kept.id!, DoneHow.visitRecorded, noteId: 'rec-1');
    final after = (await archive.tasks.task(kept.id!))!;
    expect(after.notes, 'bring the binder');
    expect(after.doneHow, DoneHow.visitRecorded);
    expect(after.doneNote, 'rec-1');
    await archive.close();
    await home.delete(recursive: true);
  });
}
