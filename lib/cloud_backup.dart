import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'app_paths.dart';
import 'diag_log.dart';
import 'entry_archive.dart';

abstract class CloudSwitch {
  bool get offered;

  Future<bool> isOn();

  Future<void> turn(bool on);
}

class PhoneCloudBackup implements CloudSwitch {
  const PhoneCloudBackup();

  @override
  bool get offered => Platform.isAndroid || Platform.isIOS;

  @override
  Future<bool> isOn() => CloudBackup.isAllowed();

  @override
  Future<void> turn(bool on) => CloudBackup.setAllowed(on);
}

class CloudBackup {
  CloudBackup._();

  static const MethodChannel _channel = MethodChannel('fieldr/cloud_backup');
  static const String _allowedMarker = 'cloud-backup-allowed';

  static Future<File> _marker() async {
    final support = await getApplicationSupportDirectory();
    return File('${support.path}/$_allowedMarker');
  }

  static Future<bool> isAllowed() async => (await _marker()).exists();

  static Future<void> setAllowed(bool allowed) async {
    final marker = await _marker();
    if (allowed) {
      await marker.create(recursive: true);
    } else if (await marker.exists()) {
      await marker.delete();
    }
    await apply();
  }

  static Future<void> apply() async {
    final allowed = await isAllowed();
    if (Platform.isIOS) {
      final files = await AppPaths.files();
      final notes = Directory('${files.path}/notes');
      await notes.create(recursive: true);
      final db = await AppPaths.database();
      await _channel.invokeMethod<void>('setExcluded', {
        'excluded': !allowed,
        'paths': [
          notes.path,
          ?DiagLog.path,
          '${files.path}/${EntryArchive.lastEntryWav}',
          '${files.path}/${EntryArchive.lastEntryJson}',
          db,
          '$db-journal',
          '$db-wal',
          '$db-shm',
        ],
      });
      final models = Directory(
        '${(await getApplicationSupportDirectory()).path}/models',
      );
      await models.create(recursive: true);
      final documents = await getApplicationDocumentsDirectory();
      await _channel.invokeMethod<void>('setExcluded', {
        'excluded': true,
        'paths': [models.path, documents.path],
      });
    }
    DiagLog.line('FNBACKUP cloud backup ${allowed ? 'on' : 'off'}');
  }
}
