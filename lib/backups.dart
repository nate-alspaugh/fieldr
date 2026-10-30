import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'backup.dart';
import 'diag_log.dart';
import 'note_book.dart';

class SavedCopy {
  const SavedCopy({
    required this.name,
    required this.bytes,
    required this.sha256,
  });

  final String name;
  final int bytes;
  final String sha256;
}

abstract class BackupFiles {
  Future<Directory> scratch();

  Future<SavedCopy?> save(File file, String name);

  Future<File?> pick(Directory into);
}

class PlatformBackupFiles implements BackupFiles {
  const PlatformBackupFiles();

  static const MethodChannel _channel = MethodChannel('fieldr/files');

  @override
  Future<Directory> scratch() async {
    final dir = Directory('${(await getTemporaryDirectory()).path}/backup');
    await dir.create(recursive: true);
    return dir;
  }

  @override
  Future<SavedCopy?> save(File file, String name) async {
    final r = await _channel.invokeMapMethod<String, Object?>('save', {
      'path': file.path,
      'name': name,
    });
    if (r == null) return null;
    return SavedCopy(
      name: r['name'] as String? ?? name,
      bytes: (r['bytes']! as num).toInt(),
      sha256: r['sha256']! as String,
    );
  }

  @override
  Future<File?> pick(Directory into) async {
    final path = await _channel.invokeMethod<String>('pick', {
      'into': into.path,
    });
    return path == null ? null : File(path);
  }
}

sealed class BackupOutcome {
  const BackupOutcome();
}

class BackupSaved extends BackupOutcome {
  const BackupSaved(this.copy, this.summary);

  final SavedCopy copy;
  final BackupSummary summary;
}

class BackupCancelled extends BackupOutcome {
  const BackupCancelled();
}

class Backups {
  Backups(this.book, this.files);

  final NoteBook book;
  final BackupFiles files;

  Future<BackupOutcome> backUp({
    required DateTime now,
    void Function(double)? onProgress,
    void Function()? beforeSave,
  }) async {
    final scratch = await files.scratch();
    final name = BackupFormat.fileName(now);
    final out = File('${scratch.path}/$name');
    if (out.existsSync()) out.deleteSync();
    try {
      final summary = await BackupMaker.write(
        book.archive,
        out: out,
        scratch: scratch,
        at: now,
        onProgress: onProgress,
      );
      DiagLog.line(
        'FNBACKUP file made notes=${summary.notes} files=${summary.files.length} '
        'bytes=${summary.bytes} sha256=${summary.sha256}',
      );
      beforeSave?.call();
      final copy = await files.save(out, name);
      if (copy == null) return const BackupCancelled();
      if (copy.bytes != summary.bytes || copy.sha256 != summary.sha256) {
        DiagLog.line(
          'FNBACKUP saved copy mismatch bytes=${copy.bytes} sha256=${copy.sha256}',
        );
        throw const BackupBroken('the saved copy does not match the backup');
      }
      DiagLog.line('FNBACKUP saved to ${copy.name}, size and hash match');
      await book.setLastBackup(now);
      return BackupSaved(copy, summary);
    } finally {
      if (out.existsSync()) out.deleteSync();
    }
  }

  Future<RestoreReport?> restore({
    void Function(double)? onProgress,
    void Function()? afterPick,
  }) async {
    final scratch = await files.scratch();
    final picked = await files.pick(scratch);
    if (picked == null) return null;
    afterPick?.call();
    try {
      final report = await Restorer.restore(
        picked,
        book.archive,
        scratch: scratch,
        onProgress: onProgress,
      );
      DiagLog.line('FNRESTORE $report');
      book.restored();
      return report;
    } finally {
      if (picked.parent.path == scratch.path && picked.existsSync()) {
        picked.deleteSync();
      }
    }
  }
}
