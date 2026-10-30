import 'dart:io';

import 'package:field_note_capture/app_paths.dart';
import 'package:field_note_capture/app_services.dart';
import 'package:field_note_capture/backup.dart';
import 'package:field_note_capture/backup_tar.dart';
import 'package:field_note_capture/backups.dart';
import 'package:field_note_capture/cloud_backup.dart';
import 'package:field_note_capture/diag_log.dart';
import 'package:field_note_capture/engine_choice.dart';
import 'package:field_note_capture/entry_archive.dart';
import 'package:field_note_capture/judge_gate.dart';
import 'package:field_note_capture/judge_model.dart';
import 'package:field_note_capture/main.dart';
import 'package:field_note_capture/model_readiness.dart';
import 'package:field_note_capture/note_book.dart';
import 'package:field_note_capture/note_playback.dart';
import 'package:field_note_capture/note_writers.dart';
import 'package:field_note_capture/sherpa_transcriber.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

const String _backupName = String.fromEnvironment('FN_RESTORE_FILE');
const String _clips = String.fromEnvironment('FN_IMPORT_CLIPS');
const String _preseed = String.fromEnvironment('FN_PRESEED');
const bool _backup = bool.fromEnvironment('FN_BACKUP');
const bool _systemPicker = bool.fromEnvironment('FN_SYSTEM_PICKER');

Future<void> _importClips(EntryArchive archive, String names) async {
  final root = await AppPaths.files();
  final last = File('${root.path}/${EntryArchive.lastEntryWav}');
  for (final name in names.split(',')) {
    final clip = File('${root.path}/clips/$name');
    expect(clip.existsSync(), isTrue, reason: 'copy $name to ${clip.path}');
    if (last.existsSync()) last.deleteSync();
    await clip.copy(last.path);
    final result = await archive.importLastEntry();
    DiagLog.line('FNIMPORT $name ${result.outcome.name} note=${result.noteId}');
  }
}

class _PickTheCopy implements BackupFiles {
  _PickTheCopy(this.backup);

  final File backup;
  final BackupFiles platform = const PlatformBackupFiles();

  @override
  Future<Directory> scratch() => platform.scratch();

  @override
  Future<SavedCopy?> save(File file, String name) async {
    final folder = Directory('${(await AppPaths.files()).path}/Files');
    await folder.create(recursive: true);
    final copy = await file.copy('${folder.path}/$name');
    DiagLog.line('FNSAVED ${copy.path}');
    return SavedCopy(
      name: name,
      bytes: await copy.length(),
      sha256: await sha256OfFile(copy),
    );
  }

  @override
  Future<File?> pick(Directory into) async =>
      backup.copy('${into.path}/picked-$_backupName');
}

Future<void> _waitFor(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(minutes: 3),
}) async {
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 250));
    if (finder.evaluate().isNotEmpty) return;
  }
  throw TestFailure('Timed out waiting for $finder');
}

Future<void> _hold(WidgetTester tester, String shot) async {
  DiagLog.line('FNSHOT $shot');
  debugPrint('FNSHOT $shot');
  for (var i = 0; i < 24; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
}

Future<(NoteBook, AppServices)> _open(File backup) async {
  final archive = await EntryArchive.forApp();
  final book = NoteBook(archive);
  await book.ensureSeeded();
  if (!await book.setupDone()) {
    await book.setRepName('Sam');
    await book.markSetupDone();
  }
  final model = JudgeModel();
  final judge = JudgeGate(model);
  return (
    book,
    AppServices(
      book: book,
      readiness: ModelReadiness(
        prepareSpeech: (_) async {},
        prepareModel: (_) async {},
      ),
      speech: SherpaTranscriber(),
      engine: buildEngine(judge),
      playback: NotePlayback(JustAudioOut()),
      askMic: () async => MicAccess.granted,
      topicWriter: GemmaTopicWriter(model, judge),
      files: _systemPicker ? const PlatformBackupFiles() : _PickTheCopy(backup),
      cloud: const PhoneCloudBackup(),
    ),
  );
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'imports copies of saved clips, then backs every note up to one file',
    skip: _clips.isEmpty && !_backup,
    timeout: const Timeout(Duration(minutes: 20)),
    (tester) async {
      await DiagLog.init();
      final root = await AppPaths.files();
      final archive = await EntryArchive.forApp();
      if (_clips.isNotEmpty) await _importClips(archive, _clips);
      final (book, services) = await _open(File('${root.path}/unused.tar'));
      for (final note in await archive.notes()) {
        DiagLog.line('FNNOTE ${note.id} audio sha256=${note.audioSha256} '
            'bytes=${note.audioBytes}');
      }

      await tester.pumpWidget(FieldrApp(services: services));
      await _waitFor(tester, find.text('Entries'));
      await tester.tap(find.text('Entries'));
      await _waitFor(tester, find.text('Talking point lists'));
      await _hold(tester, 'entries-top');
      final card = find.byKey(const Key('entries-backup-card'));
      await tester.dragUntilVisible(
        card,
        find.byType(Scrollable).first,
        const Offset(0, -300),
      );
      await _hold(tester, 'entries-card-before');
      await tester.tap(card);
      await _waitFor(
        tester,
        find.textContaining('Every file checked.'),
        timeout: const Duration(minutes: 10),
      );
      await _hold(tester, 'entries-card-after');
      expect(await book.lastBackup(), isNotNull);

      await tester.tap(find.text('Today'));
      await _waitFor(tester, find.bySemanticsLabel('Settings'));
      await tester.tap(find.bySemanticsLabel('Settings'));
      await _waitFor(tester, find.text('Restore from a backup'));
      await _hold(tester, 'settings-after-backup');
    },
  );

  testWidgets(
    'restores a backup made on another install and every hash matches',
    skip: _backupName.isEmpty && !(_systemPicker && !_backup),
    timeout: const Timeout(Duration(minutes: 20)),
    (tester) async {
      await DiagLog.init();
      final backup = File('${(await AppPaths.files()).path}/$_backupName');
      if (!_systemPicker) {
        expect(backup.existsSync(), isTrue,
            reason: 'put a copy of the backup at ${backup.path}');
      }

      final archive = await EntryArchive.forApp();
      if (_preseed.isNotEmpty) await _importClips(archive, _preseed);
      final (book, services) = await _open(backup);
      final before = {for (final n in await archive.notes()) n.id};
      await tester.pumpWidget(FieldrApp(services: services));
      await _waitFor(tester, find.text('Today'));
      await tester.tap(find.text('Today'));
      await _waitFor(tester, find.bySemanticsLabel('Settings'));
      await tester.tap(find.bySemanticsLabel('Settings'));
      await _waitFor(tester, find.text('Restore from a backup'));
      await _hold(tester, 'settings');

      await tester.tap(find.byKey(const Key('cloud-switch')));
      await _waitFor(tester, find.byKey(const Key('cloud-warning')));
      await _hold(tester, 'cloud-warning');
      await tester.tap(find.text('Keep it off'));
      await tester.pump(const Duration(seconds: 1));
      expect(await CloudBackup.isAllowed(), isFalse);

      await tester.tap(find.text('Restore from a backup'));
      await _waitFor(tester, find.text('Choose backup file'));
      await _hold(tester, 'restore-ask');
      await tester.tap(find.text('Choose backup file'));
      await _waitFor(
        tester,
        find.byKey(const Key('restore-result')),
        timeout: const Duration(minutes: 10),
      );
      await _hold(tester, 'restore-result');

      if (_systemPicker) {
        expect(find.text('No new notes in this backup'), findsOneWidget);
        expect(find.textContaining('already here, skipped'), findsOneWidget);
        DiagLog.line('FNVERIFY system picker restore skipped every note');
        return;
      }
      final manifest = <String, String>{};
      await TarReader.read(backup, (entry, body) async {
        if (entry.path == BackupFormat.manifest) return;
        final hash = HashingSink();
        await for (final c in body) {
          hash.add(c);
        }
        manifest[entry.path] = hash.close();
      });
      var checked = 0;
      for (final note in await archive.notes()) {
        if (before.contains(note.id)) continue;
        final rows = await archive.database.query(
          'note_files',
          where: 'note_id = ?',
          whereArgs: [note.id],
        );
        for (final row in rows) {
          final file = archive.fileOf(note.id, row['name']! as String);
          final sha = await sha256OfFile(file);
          final from = manifest.entries
              .where((e) =>
                  e.key.endsWith('/${row['name']}') && e.value == sha)
              .map((e) => e.key)
              .firstOrNull;
          expect(from, isNotNull, reason: '${file.path} must match the backup');
          expect(sha, row['sha256']);
          DiagLog.line('FNVERIFY ${note.id}/${row['name']} sha256=$sha from=$from');
          checked++;
        }
      }
      DiagLog.line('FNVERIFY checked=$checked');
      expect(checked, greaterThan(0));

      await tester.tap(find.text('Done'));
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.bySemanticsLabel('Back'));
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('Entries'));
      await _waitFor(tester, find.text('Talking point lists'));
      await tester.dragUntilVisible(
        find.byKey(const Key('entries-backup-card')),
        find.byType(Scrollable).first,
        const Offset(0, -300),
      );
      await _hold(tester, 'entries-card');
    },
  );
}
