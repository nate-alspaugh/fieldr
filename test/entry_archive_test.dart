import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:field_note_capture/entry_archive.dart';
import 'package:field_note_capture/spoken_timeline.dart';
import 'package:field_note_capture/wav.dart';

Uint8List tone(int samples, int seed) => Uint8List.fromList(
      [for (var i = 0; i < samples * 2; i++) (i * seed + seed) % 251],
    );

String sha(List<int> bytes) => sha256.convert(bytes).toString();

void main() {
  late Directory home;
  late Directory files;
  late EntryArchive archive;

  Future<EntryArchive> open() => EntryArchive.open(
        factory: databaseFactoryFfi,
        path: '${home.path}/fieldr.db',
        root: files,
      );

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    home = await Directory.systemTemp.createTemp('fieldr-archive-test-');
    files = Directory('${home.path}/files')..createSync();
    archive = await open();
  });

  tearDown(() async {
    await archive.close();
    await home.delete(recursive: true);
  });

  group('recordings', () {
    test('each recording gets its own folder with audio, sentences and words',
        () async {
      final pcm = tone(16000, 3);
      final noteId = await archive.saveRecording(
        pcm: pcm,
        sentences: const [Spoken(atSec: 0.9, text: 'met with rick')],
        words: const [
          SpokenWord(text: 'met', startMs: 400, lastTokenMs: 400),
          SpokenWord(text: 'rick', startMs: 1000, lastTokenMs: 1120),
        ],
        at: DateTime(2026, 10, 29, 9),
      );

      final audio = archive.fileOf(noteId, EntryArchive.audioFile);
      expect(audio.parent.path, '${files.path}/notes/$noteId');
      expect(audio.readAsBytesSync(),
          wavFromPcm16(pcm, sampleRate: 16000));
      expect(
        jsonDecode(archive
            .fileOf(noteId, EntryArchive.sentencesFile)
            .readAsStringSync()),
        [
          {'at': 0.9, 'text': 'met with rick'},
        ],
      );
      expect(
        jsonDecode(
            archive.fileOf(noteId, EntryArchive.wordsFile).readAsStringSync()),
        [
          {'text': 'met', 'startMs': 400, 'lastTokenMs': 400},
          {'text': 'rick', 'startMs': 1000, 'lastTokenMs': 1120},
        ],
      );

      final notes = await archive.notes();
      expect(notes.single.id, noteId);
      expect(notes.single.origin, NoteOrigin.recorded);
      expect(notes.single.audioSeconds, 1.0);
      expect(notes.single.audioSha256, sha(audio.readAsBytesSync()));
    });

    test('a second recording never touches the first one', () async {
      final first = tone(800, 5);
      final second = tone(1600, 7);
      final a = await archive.saveRecording(
        pcm: first,
        sentences: const [],
        words: const [],
        at: DateTime(2026, 10, 29, 9),
      );
      final b = await archive.saveRecording(
        pcm: second,
        sentences: const [],
        words: const [],
        at: DateTime(2026, 10, 29, 10),
      );

      expect(a, isNot(b));
      expect(archive.fileOf(a, EntryArchive.audioFile).readAsBytesSync(),
          wavFromPcm16(first, sampleRate: 16000));
      expect(archive.fileOf(b, EntryArchive.audioFile).readAsBytesSync(),
          wavFromPcm16(second, sampleRate: 16000));
      expect([for (final n in await archive.notes()) n.id], [b, a]);
    });

    test('a note\'s audio is written once; a second write is refused',
        () async {
      final at = DateTime(2026, 10, 29, 9);
      final original = tone(800, 5);
      final noteId = await archive.saveRecording(
        pcm: original,
        sentences: const [],
        words: const [],
        at: at,
      );

      await expectLater(
        archive.saveRecording(
          pcm: tone(800, 9),
          sentences: const [],
          words: const [],
          at: at,
        ),
        throwsA(isA<WriteOnceViolation>()),
      );

      expect(archive.fileOf(noteId, EntryArchive.audioFile).readAsBytesSync(),
          wavFromPcm16(original, sampleRate: 16000));
      expect((await archive.notes()).length, 1);
    });

    test('a follow-up skips a name an earlier failed save left on disk',
        () async {
      final noteId = await archive.saveRecording(
        pcm: tone(800, 5),
        sentences: const [],
        words: const [],
        at: DateTime(2026, 10, 29, 9),
      );
      final leftover = archive.fileOf(noteId, 'followup-1.wav')
        ..writeAsBytesSync(wavFromPcm16(tone(400, 3), sampleRate: 16000));
      final kept = leftover.readAsBytesSync();
      final follow = tone(800, 9);

      final name = await archive.saveFollowUp(
        noteId: noteId,
        pcm: follow,
        sentences: const [],
        words: const [],
      );

      expect(name, 'followup-2.wav');
      expect(leftover.readAsBytesSync(), kept);
      expect(archive.fileOf(noteId, name).readAsBytesSync(),
          wavFromPcm16(follow, sampleRate: 16000));
    });
  });

  group('import of the old last-entry recording', () {
    late File oldWav;
    late File oldJson;
    late Uint8List oldPcm;

    setUp(() {
      oldPcm = tone(16000 * 2, 11);
      oldWav = File('${files.path}/last-entry.wav')
        ..writeAsBytesSync(wavFromPcm16(oldPcm, sampleRate: 16000));
      oldJson = File('${files.path}/last-entry.json')
        ..writeAsStringSync(jsonEncode([
          {'at': 1.5, 'text': 'next wednesday'},
        ]));
    });

    test('copies both files, checks size and hash, leaves the originals',
        () async {
      final wavBefore = oldWav.readAsBytesSync();
      final jsonBefore = oldJson.readAsBytesSync();
      final wavModified = oldWav.lastModifiedSync();

      final result = await archive.importLastEntry();

      expect(result.outcome, ImportOutcome.imported);
      final noteId = result.noteId!;
      final note = (await archive.notes()).single;
      expect(note.id, noteId);
      expect(note.title, EntryArchive.importedTitle);
      expect(note.origin, NoteOrigin.imported);
      expect(note.audioSeconds, 2.0);

      final audioCopy = archive.fileOf(noteId, EntryArchive.audioFile);
      final jsonCopy = archive.fileOf(noteId, EntryArchive.sentencesFile);
      expect(audioCopy.readAsBytesSync(), wavBefore);
      expect(jsonCopy.readAsBytesSync(), jsonBefore);
      expect(note.audioSha256, sha(wavBefore));

      expect(oldWav.readAsBytesSync(), wavBefore);
      expect(oldJson.readAsBytesSync(), jsonBefore);
      expect(oldWav.lastModifiedSync(), wavModified);
    });

    test('runs once: a restart finds it already imported', () async {
      final first = await archive.importLastEntry();
      await archive.close();
      archive = await open();

      final again = await archive.importLastEntry();

      expect(again.outcome, ImportOutcome.alreadyImported);
      expect(again.noteId, first.noteId);
      expect((await archive.notes()).length, 1);
      expect(Directory('${files.path}/notes').listSync().length, 1);
    });

    test('finishes after a crash that left the copy but no record', () async {
      final noteId = 'import-${sha(oldWav.readAsBytesSync()).substring(0, 16)}';
      final leftover = archive.fileOf(noteId, EntryArchive.audioFile);
      leftover.parent.createSync(recursive: true);
      oldWav.copySync(leftover.path);
      final leftoverModified = leftover.lastModifiedSync();

      final result = await archive.importLastEntry();

      expect(result.outcome, ImportOutcome.imported);
      expect(result.noteId, noteId);
      expect((await archive.notes()).single.id, noteId);
      expect(leftover.lastModifiedSync(), leftoverModified);
    });

    test('a different last-entry.wav later becomes its own note', () async {
      final first = await archive.importLastEntry();
      final newer = tone(16000, 13);
      oldWav
        ..deleteSync()
        ..writeAsBytesSync(wavFromPcm16(newer, sampleRate: 16000));

      final second = await archive.importLastEntry();

      expect(second.outcome, ImportOutcome.imported);
      expect(second.noteId, isNot(first.noteId));
      expect((await archive.notes()).length, 2);
      final firstCopy = archive.fileOf(first.noteId!, EntryArchive.audioFile);
      expect(firstCopy.readAsBytesSync(),
          wavFromPcm16(oldPcm, sampleRate: 16000));
    });

    test('nothing to import when there is no old recording', () async {
      oldWav.deleteSync();

      final result = await archive.importLastEntry();

      expect(result.outcome, ImportOutcome.nothingToImport);
      expect(await archive.notes(), isEmpty);
    });
  });

  test('replay reads the chosen note\'s audio, not the newest one', () async {
    final oldPcm = tone(1600, 11);
    File('${files.path}/last-entry.wav')
        .writeAsBytesSync(wavFromPcm16(oldPcm, sampleRate: 16000));
    final imported = (await archive.importLastEntry()).noteId;
    final recordedPcm = tone(800, 3);
    await archive.saveRecording(
      pcm: recordedPcm,
      sentences: const [],
      words: const [],
      at: DateTime.now().add(const Duration(days: 1)),
    );

    final notes = await archive.notes();
    expect(notes.first.origin, NoteOrigin.recorded);
    final chosen = notes.singleWhere((n) => n.id == imported);

    expect(await archive.audioPcm(chosen), oldPcm);
    expect(await archive.audioPcm(notes.first), recordedPcm);
  });
}
