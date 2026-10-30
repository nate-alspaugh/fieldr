import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:field_note_capture/backup.dart';
import 'package:field_note_capture/backup_tar.dart';
import 'package:field_note_capture/backups.dart';
import 'package:field_note_capture/entry_archive.dart';
import 'package:field_note_capture/note_models.dart';
import 'package:field_note_capture/tasks.dart';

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
