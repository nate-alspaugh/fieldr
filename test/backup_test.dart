import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:field_note_capture/backup.dart';
import 'package:field_note_capture/backup_tar.dart';
import 'package:field_note_capture/backups.dart';
import 'package:field_note_capture/directory.dart';
import 'package:field_note_capture/entry_archive.dart';
import 'package:field_note_capture/live_tasks.dart';
import 'package:field_note_capture/note_models.dart';
import 'package:field_note_capture/people.dart';
import 'package:field_note_capture/remembered.dart';
import 'package:field_note_capture/tasks.dart';
import 'package:field_note_capture/visit_calendar.dart';

import 'support/fakes.dart';

Future<Map<String, String>> hashesUnder(Directory root) async {
  final notes = Directory('${root.path}/notes');
  if (!notes.existsSync()) return {};
  return {
    for (final f in notes.listSync(recursive: true).whereType<File>())
      f.path.substring(root.path.length + 1): await sha256OfFile(f),
  };
}

Future<Map<String, int>> rowCounts(EntryArchive archive) async => {
      for (final table in [
        'notes',
        'note_files',
        'note_meta',
        'note_topics',
        'pulled_items',
        'transcript_edits',
        'undo_log',
        'lists',
        'topics',
        'profile',
        'people',
        'tasks',
        'task_sources',
        'businesses',
        'note_links',
        'facts',
        'fact_runs',
        'client_tips',
      ])
        table: (await archive.database.rawQuery('SELECT COUNT(*) c FROM $table'))
            .single['c']! as int,
    };

PulledTask pricing(DateTime at) => PulledTask(
      ref: 'T1',
      kind: TaskKind.message,
      checkOnIt: false,
      person: 'Dana Whitfield',
      day: DateTime(2026, 10, 30),
      bucket: TimeBucket.none,
      channel: Channel.email,
      what: 'send the retread pricing',
      why: 'she asked for it',
      createdAt: at,
      sources: const [TaskSource(quote: 'email her the retread pricing', saidAtMs: 8400)],
    );

void main() {
  late Harness phone;
  late Harness other;

  setUp(() async {
    phone = await Harness.open();
    other = await Harness.open();
  });

  tearDown(() async {
    await phone.close();
    await other.close();
  });

  Future<List<String>> fill(Harness h) async {
    final first = await h.recordedNote(
      seed: 7,
      at: DateTime(2026, 10, 28, 9),
      sentences: const ['met with rick over at springsteen trucking'],
      pulled: const [sampleKaren],
    );
    await h.archive.saveFollowUp(
      noteId: first,
      pcm: Uint8List.fromList(List.generate(6400, (i) => i % 199)),
      sentences: const [Spoken(atSec: 1, text: 'one more thing')],
      words: const [],
    );
    await h.archive.tasks.saveNote(first, [pricing(DateTime(2026, 10, 28, 9))]);
    await h.book.rename(first, 'Springsteen visit');
    await h.book.editLine(first, 0, 'met with Rick at Springsteen Trucking');
    final second = await h.recordedNote(
      seed: 11,
      at: DateTime(2026, 10, 29, 8),
      sentences: const ['quick note about tread gauges'],
    );
    await h.book.saveList(TalkingPointList(
      id: 'list-first-visit',
      name: 'First visit',
      isDefault: false,
      topics: [h.book.newTopic(name: 'Decision maker', meaning: 'Who signs')],
    ));
    await h.book.setRepName('Nate');
    return [first, second];
  }

  Future<File> backUp(Harness h) async {
    final out = await h.files.scratch();
    final summary = await BackupMaker.write(
      h.archive,
      out: File('${out.path}/backup.tar'),
      scratch: out,
      at: h.now,
    );
    return summary.file;
  }

  Future<RestoreReport> restoreInto(Harness h, File backup) async =>
      Restorer.restore(backup, h.archive, scratch: await h.files.scratch());

  test('the backup file holds the database and every note file, byte for byte',
      () async {
    final ids = await fill(phone);
    final want = await hashesUnder(phone.archive.root);
    expect(want.keys, contains('notes/${ids.first}/followup-1.wav'));

    final file = await backUp(phone);
    final got = <String, String>{};
    List<int>? manifest;
    await TarReader.read(file, (entry, body) async {
      final bytes = [await for (final c in body) ...c];
      if (entry.path == BackupFormat.manifest) {
        manifest = bytes;
      } else {
        got[entry.path] = await sha256OfFile(
          await File('${phone.home.path}/entry').writeAsBytes(bytes),
        );
      }
    });

    expect(got.remove(BackupFormat.database), isNotNull);
    expect(got, want);
    final json = jsonDecode(utf8.decode(manifest!)) as Map<String, dynamic>;
    expect(json['notes'], 2);
    expect((json['files'] as List).length, want.length + 1);
  });

  test('a restore on a second install adds every note with matching hashes',
      () async {
    final ids = await fill(phone);
    final backup = await backUp(phone);
    final before = await hashesUnder(other.archive.root);

    final report = await restoreInto(other, backup);

    expect(report.added, 2);
    expect(report.alreadyHere, 0);
    expect(report.filesChecked, (await hashesUnder(phone.archive.root)).length);
    final restored = await hashesUnder(other.archive.root);
    expect(restored, {...before, ...await hashesUnder(phone.archive.root)});
    final detail = await other.book.detail(ids.first);
    expect(detail!.title, 'Springsteen visit');
    expect(
      (await other.book.lines(ids.first)).first.text,
      'met with Rick at Springsteen Trucking',
    );
    final tasks = await other.archive.tasks.openTasks(
      today: DateTime(2026, 10, 30),
      now: other.now,
    );
    expect(tasks.single.what, 'send the retread pricing');
    expect(tasks.single.sources.single.noteId, ids.first);
    expect(
      (await other.book.lists()).map((l) => l.name),
      ['Fleet visits', 'First visit'],
    );
    expect(await other.book.repName(), 'Nate');
  });

  test('restoring twice adds nothing and changes nothing', () async {
    await fill(phone);
    final backup = await backUp(phone);
    await restoreInto(other, backup);
    final files = await hashesUnder(other.archive.root);
    final rows = await rowCounts(other.archive);

    final again = await restoreInto(other, backup);

    expect(again.added, 0);
    expect(again.alreadyHere, 2);
    expect(again.filesChecked, 0);
    expect(await hashesUnder(other.archive.root), files);
    expect(await rowCounts(other.archive), rows);
  });

  test('restoring onto the phone it came from skips every note', () async {
    await fill(phone);
    final backup = await backUp(phone);
    final files = await hashesUnder(phone.archive.root);
    final rows = await rowCounts(phone.archive);

    final report = await restoreInto(phone, backup);

    expect(report.added, 0);
    expect(report.alreadyHere, 2);
    expect(await hashesUnder(phone.archive.root), files);
    expect(await rowCounts(phone.archive), rows);
  });

  test('a note with the same id but other audio is kept beside, never replaced',
      () async {
    final ids = await fill(phone);
    final mine = await other.recordedNote(
      seed: 3,
      at: DateTime(2026, 10, 28, 9),
      sentences: const ['a different visit'],
    );
    expect(mine, ids.first);
    await other.book.setRepName('Sam');
    final mineBefore = await hashesUnder(other.archive.root);

    final report = await restoreInto(other, await backUp(phone));

    expect(report.added, 2);
    expect(report.keptBoth, 1);
    final after = await hashesUnder(other.archive.root);
    for (final e in mineBefore.entries) {
      expect(after[e.key], e.value, reason: '${e.key} must stay as it was');
    }
    final copy = '${ids.first}-restored-1';
    expect(
      after['notes/$copy/audio.wav'],
      (await hashesUnder(phone.archive.root))['notes/${ids.first}/audio.wav'],
    );
    expect((await other.book.detail(mine))!.transcript, 'a different visit');
    expect((await other.book.detail(copy))!.title, 'Springsteen visit');
    expect(await other.book.repName(), 'Sam');
  });

  test('a fresh install gets back the Directory, links, facts and tips, '
      'but not the old phone\'s contact or calendar links', () async {
    final note = await phone.recordedNote(
      seed: 5,
      at: DateTime(2026, 10, 27, 14),
      sentences: const ['rick says the night shift runs the yard'],
    );
    final store = phone.archive.directory;
    await store.removeBusiness(await store.saveBusiness(
      Business(name: 'Closed Account', createdAt: phone.now),
    ));
    final shop = await store.saveBusiness(
      Business(name: 'Springsteen Trucking', createdAt: phone.now),
    );
    final rick = await store.savePerson(Person(
      name: 'Rick Alvarez',
      company: 'Springsteen Trucking',
      businessId: shop,
      phoneContactId: '57',
      pushed: const ContactCard(name: 'Rick Alvarez'),
    ));
    await store.savePerson(const Person(name: 'Lena Ortiz', phoneContactId: '58'));
    await phone.book.noteCompany(note, businessId: shop);
    await phone.archive.tasks.saveNote(note, [pricing(phone.now)]);
    final task = pricing(phone.now)
      ..personId = rick
      ..businessId = shop;
    await phone.archive.tasks.saveNote(note, [task]);
    await phone.book.addPulled(note, [LiveTasks.itemOf(task, noteId: note)]);
    await phone.archive.remembered.saveRun(
      note,
      FactRunOutcome.written,
      [
        Fact(
          noteId: note,
          personId: rick,
          text: 'Runs the night shift',
          quote: 'the night shift runs the yard',
          createdAt: phone.now,
        ),
      ],
      at: phone.now,
    );
    await phone.archive.remembered.saveTips(
      shop,
      TipsFor(
        notesKey: TipsFor.keyOf([note]),
        tips: const [
          ClientTip(kind: TipKind.timing, title: 'Go early', detail: 'Before 9'),
        ],
      ),
      at: phone.now,
    );
    await phone.archive.calendar.choose(
      const ChosenCalendar(id: '3', name: 'Work'),
    );
    final backup = await backUp(phone);

    final report = await restoreInto(other, backup);

    expect(report.added, 1);
    final directory = other.archive.directory;
    final business = (await directory.businesses()).single;
    expect(business.name, 'Springsteen Trucking');
    final people = {for (final p in await directory.people()) p.name: p};
    expect(people.keys, unorderedEquals(['Rick Alvarez', 'Lena Ortiz']));
    expect(people['Rick Alvarez']!.businessId, business.id);
    for (final p in people.values) {
      expect(p.phoneContactId, isNull, reason: p.name);
      expect(p.pushed, isNull, reason: p.name);
    }
    final restored = (await other.archive.tasks.openTasks(
      today: DateTime(2026, 10, 30),
      now: other.now,
    ))
        .single;
    expect(restored.personId, people['Rick Alvarez']!.id);
    expect(restored.businessId, business.id);
    expect(await directory.notesOf(businessId: business.id), [note]);
    final remembered = other.archive.remembered;
    expect(
      (await remembered.about(personId: people['Rick Alvarez']!.id))
          .single
          .text,
      'Runs the night shift',
    );
    expect(await remembered.ranOn(note), isTrue);
    expect((await remembered.tipsFor(business.id!))!.tips.single.title,
        'Go early');
    final pulled = (await other.book.detail(note))!.pulled;
    expect(
      LiveTasks.taskIdOf(pulled.singleWhere((p) => p.kind == PulledKind.message)),
      restored.id,
    );
    expect(
      pulled.singleWhere((p) => p.kind == PulledKind.company).fields['business_id'],
      '${business.id}',
    );
    expect(await other.archive.calendar.chosen(), isNull);

    final rows = await rowCounts(other.archive);
    await restoreInto(other, backup);
    expect(await rowCounts(other.archive), rows);
  });

  test('a restore that fails part way adds nothing and copies no recording, '
      'so a retry restores cleanly', () async {
    final ids = await fill(phone);
    final backup = await backUp(phone);
    await other.archive.database.execute(
      'CREATE TRIGGER full_disk BEFORE INSERT ON tasks '
      "BEGIN SELECT RAISE(ABORT, 'disk full'); END",
    );
    final rows = await rowCounts(other.archive);

    await expectLater(restoreInto(other, backup), throwsA(anything));

    expect(await rowCounts(other.archive), rows);
    expect(await hashesUnder(other.archive.root), isEmpty);

    await other.archive.database.execute('DROP TRIGGER full_disk');
    final report = await restoreInto(other, backup);

    expect(report.added, 2);
    expect(report.keptBoth, 0);
    expect(
      await hashesUnder(other.archive.root),
      await hashesUnder(phone.archive.root),
    );
    expect((await other.book.detail(ids.first))!.title, 'Springsteen visit');
  });

  test('a copy that fails part way keeps the recordings already copied, '
      'and Retry adds only what is missing', () async {
    final ids = await fill(phone);
    final backup = await backUp(phone);
    final root = other.archive.root.path;
    final blocker = File('$root/notes/${ids.last}')..createSync(recursive: true);
    final rows = await rowCounts(other.archive);

    await expectLater(
      restoreInto(other, backup),
      throwsA(isA<FileSystemException>()),
    );

    expect(await rowCounts(other.archive), rows);
    final source = await hashesUnder(phone.archive.root);
    final first = {
      for (final e in source.entries)
        if (e.key.startsWith('notes/${ids.first}/')) e.key: e.value,
    };
    expect(first, isNotEmpty);
    expect(
      (await hashesUnder(other.archive.root))..remove('notes/${ids.last}'),
      first,
    );

    blocker.deleteSync();
    final copied = [
      for (final path in first.keys)
        File('$root/$path')..setLastModifiedSync(DateTime(2020)),
    ];
    final cut = File('$root/notes/${ids.last}/audio.wav.part')
      ..createSync(recursive: true)
      ..writeAsBytesSync([1, 2, 3]);

    final retry = await restoreInto(other, backup);

    expect(retry.added, 2);
    expect(retry.keptBoth, 0);
    for (final f in copied) {
      expect(f.lastModifiedSync(), DateTime(2020), reason: f.path);
    }
    expect(cut.readAsBytesSync(), [1, 2, 3]);
    expect(
      (await hashesUnder(other.archive.root))
        ..remove('notes/${ids.last}/audio.wav.part'),
      source,
    );
    expect((await other.book.detail(ids.first))!.title, 'Springsteen visit');
  });

  test('Retry adopts a half-restored folder holding a file with no row',
      () async {
    final ids = await fill(phone);
    final orphan = 'notes/${ids.first}/followup-2.wav';
    final source = File('${phone.archive.root.path}/$orphan')
      ..writeAsBytesSync(List.generate(6400, (i) => i % 89));
    final backup = await backUp(phone);
    final kept = File('${other.archive.root.path}/$orphan')
      ..createSync(recursive: true)
      ..writeAsBytesSync(source.readAsBytesSync())
      ..setLastModifiedSync(DateTime(2020));

    final report = await restoreInto(other, backup);

    expect(report.added, 2);
    expect(report.keptBoth, 0);
    expect(kept.lastModifiedSync(), DateTime(2020));
    expect(
      await hashesUnder(other.archive.root),
      await hashesUnder(phone.archive.root),
    );
  });

  test('a leftover folder that is not this note is left alone', () async {
    final ids = await fill(phone);
    final stray = File('${other.archive.root.path}/notes/${ids.first}/audio.wav')
      ..createSync(recursive: true)
      ..writeAsBytesSync([9, 9, 9]);

    final report = await restoreInto(other, await backUp(phone));

    expect(report.added, 2);
    expect(report.keptBoth, 1);
    expect(stray.readAsBytesSync(), [9, 9, 9]);
    expect(
      (await other.book.detail('${ids.first}-restored-1'))!.title,
      'Springsteen visit',
    );
  });

  test('two different people with one name stay two people', () async {
    final store = phone.archive.directory;
    await store.savePerson(const Person(name: 'Mike Johnson', phone: '555-0101'));
    await store.savePerson(const Person(name: 'Mike Johnson', phone: '555-0202'));
    await store.saveBusiness(Business(name: 'Acme Inc', createdAt: phone.now));
    await store.saveBusiness(
      Business(name: 'ACME', address: '9 Dock Rd', createdAt: phone.now),
    );
    final backup = await backUp(phone);

    await restoreInto(other, backup);

    final directory = other.archive.directory;
    expect(
      [
        for (final p in await directory.people())
          if (p.name == 'Mike Johnson') p.phone,
      ],
      unorderedEquals(['555-0101', '555-0202']),
    );
    expect(
      (await directory.businesses()).map((b) => b.name),
      unorderedEquals(['Acme Inc', 'ACME']),
    );
    final rows = await rowCounts(other.archive);
    await restoreInto(other, backup);
    expect(await rowCounts(other.archive), rows);
  });

  test('one changed byte stops the restore before anything is added', () async {
    final ids = await fill(phone);
    final backup = await backUp(phone);
    final bytes = await backup.readAsBytes();
    final name = utf8.encode('notes/${ids.first}/audio.wav');
    var at = -1;
    for (var i = 0; i + name.length < bytes.length; i += TarWriter.block) {
      if (_startsWith(bytes, i, name)) at = i;
    }
    expect(at, isNonNegative);
    bytes[at + TarWriter.block + 2000] ^= 0x01;
    await backup.writeAsBytes(bytes, flush: true);
    final rows = await rowCounts(other.archive);

    await expectLater(
      restoreInto(other, backup),
      throwsA(isA<BackupBroken>().having(
        (e) => e.reason,
        'reason',
        contains('audio.wav does not match'),
      )),
    );
    expect(await hashesUnder(other.archive.root), isEmpty);
    expect(await rowCounts(other.archive), rows);
  });

  test('a cut-short file is refused', () async {
    await fill(phone);
    final backup = await backUp(phone);
    final bytes = await backup.readAsBytes();
    await backup.writeAsBytes(bytes.sublist(0, bytes.length ~/ 2), flush: true);

    await expectLater(restoreInto(other, backup), throwsA(isA<BackupBroken>()));
    expect(await hashesUnder(other.archive.root), isEmpty);
  });

  test('a file that is not a fieldr backup is refused', () async {
    final junk = File('${other.home.path}/junk.tar')
      ..writeAsBytesSync(List.filled(4096, 7));
    await expectLater(restoreInto(other, junk), throwsA(isA<BackupBroken>()));
  });

  test('Back up saves the copy, checks its hash and records the time',
      () async {
    await fill(phone);
    final outcome = await Backups(phone.book, phone.files).backUp(now: phone.now);

    expect(outcome, isA<BackupSaved>());
    final saved = (outcome as BackupSaved).copy;
    expect(saved.sha256, outcome.summary.sha256);
    expect(await phone.book.lastBackup(), phone.now);
    expect(phone.files.saved.single.lengthSync(), saved.bytes);
    expect((await phone.files.scratch()).listSync(), isEmpty);
  });

  test('a saved copy that does not match is reported, not recorded', () async {
    await fill(phone);
    phone.files.damageSavedCopy = true;

    await expectLater(
      Backups(phone.book, phone.files).backUp(now: phone.now),
      throwsA(isA<BackupBroken>()),
    );
    expect(await phone.book.lastBackup(), isNull);
  });
}

bool _startsWith(List<int> bytes, int at, List<int> prefix) {
  for (var i = 0; i < prefix.length; i++) {
    if (bytes[at + i] != prefix[i]) return false;
  }
  return true;
}
