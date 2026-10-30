import 'dart:convert';
import 'dart:io';

import 'package:sqflite/sqflite.dart';

import 'backup_tar.dart';
import 'directory_rules.dart';
import 'entry_archive.dart';

class BackupBroken implements Exception {
  const BackupBroken(this.reason);

  final String reason;

  @override
  String toString() => 'BackupBroken: $reason';
}

class BackedUpFile {
  const BackedUpFile(this.path, this.bytes, this.sha256);

  final String path;
  final int bytes;
  final String sha256;

  Map<String, Object> toJson() =>
      {'path': path, 'bytes': bytes, 'sha256': sha256};
}

class BackupSummary {
  const BackupSummary({
    required this.file,
    required this.bytes,
    required this.sha256,
    required this.notes,
    required this.files,
  });

  final File file;
  final int bytes;
  final String sha256;
  final int notes;
  final List<BackedUpFile> files;
}

class RestoreReport {
  int added = 0;
  int alreadyHere = 0;
  int keptBoth = 0;
  int filesChecked = 0;
  int listsAdded = 0;
  int tasksAdded = 0;

  @override
  String toString() => 'added=$added alreadyHere=$alreadyHere '
      'keptBoth=$keptBoth filesChecked=$filesChecked '
      'listsAdded=$listsAdded tasksAdded=$tasksAdded';
}

class BackupFormat {
  BackupFormat._();

  static const String manifest = 'fieldr-backup.json';
  static const String database = 'database.sqlite';
  static const String format = 'fieldr-backup';
  static const int version = 1;

  static final RegExp _notePath = RegExp(r'^notes/([A-Za-z0-9._-]+)/([A-Za-z0-9._-]+)$');

  static (String, String)? notePath(String path) {
    final m = _notePath.firstMatch(path);
    if (m == null || m[1]!.startsWith('.') || m[2]!.startsWith('.')) {
      return null;
    }
    return (m[1]!, m[2]!);
  }

  static String fileName(DateTime at) =>
      'fieldr-backup-${at.year}-${_two(at.month)}-${_two(at.day)}-'
      '${_two(at.hour)}${_two(at.minute)}.tar';

  static String _two(int n) => n.toString().padLeft(2, '0');
}

class BackupMaker {
  BackupMaker._();

  static Future<BackupSummary> write(
    EntryArchive archive, {
    required File out,
    required Directory scratch,
    DateTime? at,
    void Function(double)? onProgress,
  }) async {
    final when = at ?? DateTime.now();
    final snapshot = File(
      '${scratch.path}/fieldr-snapshot-${when.microsecondsSinceEpoch}.sqlite',
    );
    if (snapshot.existsSync()) snapshot.deleteSync();
    await archive.database.execute(
      "VACUUM INTO '${snapshot.path.replaceAll("'", "''")}'",
    );
    final expected = {
      for (final row in await archive.database.query('note_files'))
        'notes/${row['note_id']}/${row['name']}': (
          row['bytes']! as int,
          row['sha256']! as String,
        ),
    };
    final noteCount = Sqflite.firstIntValue(
          await archive.database.rawQuery('SELECT COUNT(*) FROM notes'),
        ) ??
        0;
    final writer = TarWriter.create(out);
    final files = <BackedUpFile>[];
    try {
      final dbHash = await writer.addFile(BackupFormat.database, snapshot);
      files.add(
        BackedUpFile(BackupFormat.database, snapshot.lengthSync(), dbHash),
      );
      final noteFiles = _noteFiles(archive.root);
      final total = noteFiles.fold<int>(0, (a, f) => a + f.$2.lengthSync());
      var done = 0;
      for (final (path, file) in noteFiles) {
        final hash = await writer.addFile(path, file);
        final bytes = file.lengthSync();
        done += bytes;
        onProgress?.call(total == 0 ? 1 : done / total);
        final want = expected[path];
        if (want != null && (want.$1 != bytes || want.$2 != hash)) {
          throw BackupBroken('$path does not match its saved size and hash');
        }
        files.add(BackedUpFile(path, bytes, hash));
      }
      final have = {for (final f in files) f.path};
      final missing = expected.keys.where((p) => !have.contains(p)).toList();
      if (missing.isNotEmpty) {
        throw BackupBroken('missing on this phone: ${missing.join(', ')}');
      }
      writer.addBytes(
        BackupFormat.manifest,
        utf8.encode(jsonEncode({
          'format': BackupFormat.format,
          'version': BackupFormat.version,
          'createdAt': when.toUtc().toIso8601String(),
          'notes': noteCount,
          'files': [for (final f in files) f.toJson()],
        })),
      );
      final whole = await writer.close();
      return BackupSummary(
        file: out,
        bytes: whole.bytes,
        sha256: whole.sha256,
        notes: noteCount,
        files: files,
      );
    } catch (_) {
      await writer.close().catchError((_) => (bytes: 0, sha256: ''));
      if (out.existsSync()) out.deleteSync();
      rethrow;
    } finally {
      if (snapshot.existsSync()) snapshot.deleteSync();
    }
  }

  static List<(String, File)> _noteFiles(Directory root) {
    final notes = Directory('${root.path}/notes');
    if (!notes.existsSync()) return const [];
    final out = <(String, File)>[];
    for (final entry in notes.listSync(recursive: true, followLinks: false)) {
      if (entry is! File) continue;
      final rel = entry.path.substring(root.path.length + 1);
      if (BackupFormat.notePath(rel) == null) continue;
      if (rel.endsWith('.part')) continue;
      out.add((rel, entry));
    }
    out.sort((a, b) => a.$1.compareTo(b.$1));
    return out;
  }
}

class _Staged {
  _Staged(this.database, this.files);

  final File database;
  final Map<String, BackedUpFile> files;
}

class Restorer {
  Restorer._();

  static Future<RestoreReport> restore(
    File backup,
    EntryArchive archive, {
    required Directory scratch,
    void Function(double)? onProgress,
  }) async {
    final staged = await _stage(
      backup,
      scratch,
      (f) => onProgress?.call(f / 2),
    );
    try {
      final source = await archive.factory.openDatabase(
        staged.database.path,
        options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
      );
      try {
        return await _merge(
          backup,
          source,
          staged,
          archive,
          (f) => onProgress?.call(0.5 + f / 2),
        );
      } finally {
        await source.close();
      }
    } finally {
      if (staged.database.existsSync()) staged.database.deleteSync();
    }
  }

  static Future<_Staged> _stage(
    File backup,
    Directory scratch,
    void Function(double) onProgress,
  ) async {
    final database = File(
      '${scratch.path}/fieldr-restore-${DateTime.now().microsecondsSinceEpoch}.sqlite',
    );
    final seen = <String, BackedUpFile>{};
    List<int>? manifest;
    try {
      await TarReader.read(backup, (entry, body) async {
        if (seen.containsKey(entry.path) ||
            entry.path == BackupFormat.manifest && manifest != null) {
          throw BackupBroken('${entry.path} is in the file twice');
        }
        if (entry.path == BackupFormat.manifest) {
          manifest = [await for (final c in body) ...c];
          return;
        }
        if (entry.path != BackupFormat.database &&
            BackupFormat.notePath(entry.path) == null) {
          throw BackupBroken('unexpected file ${entry.path}');
        }
        final hash = HashingSink();
        final sink = entry.path == BackupFormat.database
            ? database.openWrite()
            : null;
        await for (final chunk in body) {
          hash.add(chunk);
          sink?.add(chunk);
        }
        await sink?.close();
        seen[entry.path] = BackedUpFile(entry.path, hash.bytes, hash.close());
      }, onProgress: onProgress);
    } on TarBroken catch (e) {
      throw BackupBroken(e.reason);
    }
    if (manifest == null) throw const BackupBroken('this is not a fieldr backup');
    final Map<String, dynamic> json;
    try {
      json = jsonDecode(utf8.decode(manifest!)) as Map<String, dynamic>;
    } on FormatException {
      throw const BackupBroken('the backup list is unreadable');
    }
    if (json['format'] != BackupFormat.format) {
      throw const BackupBroken('this is not a fieldr backup');
    }
    if ((json['version'] as int? ?? 0) > BackupFormat.version) {
      throw const BackupBroken('this backup is from a newer fieldr');
    }
    final listed = {
      for (final f in (json['files'] as List).cast<Map<String, dynamic>>())
        f['path'] as String: BackedUpFile(
          f['path'] as String,
          f['bytes'] as int,
          f['sha256'] as String,
        ),
    };
    for (final want in listed.values) {
      final got = seen[want.path];
      if (got == null) throw BackupBroken('${want.path} is missing');
      if (got.bytes != want.bytes || got.sha256 != want.sha256) {
        throw BackupBroken('${want.path} does not match its size and hash');
      }
    }
    final extra = seen.keys.where((p) => !listed.containsKey(p));
    if (extra.isNotEmpty) throw BackupBroken('unlisted file ${extra.first}');
    if (!listed.containsKey(BackupFormat.database)) {
      throw const BackupBroken('the backup has no database');
    }
    return _Staged(database, listed);
  }

  static Future<RestoreReport> _merge(
    File backup,
    Database source,
    _Staged staged,
    EntryArchive archive,
    void Function(double) onProgress,
  ) async {
    final report = RestoreReport();
    final target = archive.database;
    final sourceTables = await _tables(source);
    final noteRows = sourceTables.contains('notes')
        ? await source.query('notes', orderBy: 'created_at')
        : const <Map<String, Object?>>[];
    final fileRows = sourceTables.contains('note_files')
        ? await source.query('note_files')
        : const <Map<String, Object?>>[];
    final haveIds = {
      for (final r in await target.query('notes', columns: ['id']))
        r['id']! as String,
    };
    final haveAudio = {
      for (final r in await target.query(
        'note_files',
        columns: ['sha256'],
        where: 'name = ?',
        whereArgs: [EntryArchive.audioFile],
      ))
        r['sha256']! as String,
    };

    final noteIds = <String, String>{};
    for (final note in noteRows) {
      final id = note['id']! as String;
      final files = fileRows.where((f) => f['note_id'] == id).toList();
      for (final f in files) {
        final path = 'notes/$id/${f['name']}';
        final listed = staged.files[path];
        if (listed == null ||
            listed.bytes != f['bytes'] ||
            listed.sha256 != f['sha256']) {
          throw BackupBroken('$path does not match the backup database');
        }
      }
      final audio = files
          .where((f) => f['name'] == EntryArchive.audioFile)
          .map((f) => f['sha256']! as String)
          .firstOrNull;
      if (audio != null ? haveAudio.contains(audio) : haveIds.contains(id)) {
        report.alreadyHere++;
        continue;
      }
      var newId = id;
      for (var k = 1;
          haveIds.contains(newId) ||
              noteIds.containsValue(newId) ||
              !await _freeOrHalfRestored(
                Directory('${archive.root.path}/notes/$newId'),
                files,
              );
          k++) {
        newId = '$id-restored-$k';
      }
      if (newId != id) report.keptBoth++;
      noteIds[id] = newId;
    }

    await target.transaction((txn) async {
      final cols = <String, Set<String>>{};
      Future<Set<String>> columns(String table) async => cols[table] ??= {
            for (final r in await txn.rawQuery('PRAGMA table_info($table)'))
              r['name']! as String,
          };
      Future<int> put(
        String table,
        Map<String, Object?> row, {
        ConflictAlgorithm? conflict,
      }) async {
        final have = await columns(table);
        return txn.insert(
          table,
          {
            for (final e in row.entries)
              if (have.contains(e.key)) e.key: e.value,
          },
          conflictAlgorithm: conflict,
        );
      }

      Future<List<Map<String, Object?>>> rows(String table) async =>
          sourceTables.contains(table) && (await columns(table)).isNotEmpty
              ? [...await source.query(table)]
              : const [];

      for (final row in await rows('profile')) {
        final key = row['key']! as String;
        if (key.startsWith('last_backup') || _otherPhoneOnly.contains(key)) {
          continue;
        }
        await put('profile', row, conflict: ConflictAlgorithm.ignore);
      }

      final topicIds = <String>{};
      final topicsByList = <String, List<String>>{};
      for (final r in await txn.query('topics', orderBy: 'position')) {
        topicIds.add(r['id']! as String);
        (topicsByList[r['list_id']! as String] ??= []).add(_topicKey(r));
      }
      final listIds = <String>{};
      final listShapes = <String>{};
      for (final r in await txn.query('lists')) {
        final id = r['id']! as String;
        listIds.add(id);
        listShapes.add(_listKey(r, topicsByList[id] ?? const []));
      }
      var hasDefault = (Sqflite.firstIntValue(await txn.rawQuery(
                'SELECT COUNT(*) FROM lists WHERE is_default = 1',
              )) ??
              0) >
          0;
      final topicRows = await rows('topics');
      for (final list in (await rows('lists'))
        ..sort((a, b) => (a['position']! as int).compareTo(b['position']! as int))) {
        final id = list['id']! as String;
        final shape = _listKey(list, [
          for (final t in topicRows.where((t) => t['list_id'] == id).toList()
            ..sort((a, b) =>
                (a['position']! as int).compareTo(b['position']! as int)))
            _topicKey(t),
        ]);
        if (listIds.contains(id) || listShapes.contains(shape)) continue;
        final isDefault = list['is_default'] == 1 && !hasDefault;
        hasDefault = hasDefault || isDefault;
        await put('lists', {
          ...list,
          'is_default': isDefault ? 1 : 0,
          'position': listIds.length,
        });
        listIds.add(id);
        report.listsAdded++;
        for (final topic in topicRows.where((t) => t['list_id'] == id)) {
          var topicId = topic['id']! as String;
          while (topicIds.contains(topicId)) {
            topicId = '$topicId-restored';
          }
          topicIds.add(topicId);
          await put('topics', {...topic, 'id': topicId});
        }
      }

      String? noteHere(Object? id) =>
          noteIds[id] ?? (haveIds.contains(id) ? id! as String : null);

      final businessIds = {
        for (final b in await txn.query('businesses'))
          BusinessSpotter.companyKey(b['name']! as String): b['id']! as int,
      };
      final businessMap = <Object?, int>{};
      for (final b in await rows('businesses')) {
        final key = BusinessSpotter.companyKey(b['name']! as String);
        businessMap[b['id']] = businessIds[key] ?? await put(
          'businesses',
          {...b, 'origin_note': noteHere(b['origin_note'])}..remove('id'),
        );
      }

      String who(Map<String, Object?> p) =>
          '${(p['name'] as String? ?? '').trim().toLowerCase()}|'
          '${(p['company'] as String? ?? '').trim().toLowerCase()}';
      final personIds = {
        for (final p in await txn.query('people')) who(p): p['id']! as int,
      };
      final personMap = <Object?, int>{};
      for (final p in await rows('people')) {
        personMap[p['id']] = personIds[who(p)] ?? await put(
          'people',
          {
            ...p,
            'business_id': businessMap[p['business_id']],
            'heard_note': noteHere(p['heard_note']),
          }
            ..remove('id')
            ..remove('phone_contact_id')
            ..remove('pushed'),
        );
      }

      final noteMeta = await rows('note_meta');
      final noteTopics = await rows('note_topics');
      final edits = await rows('transcript_edits');
      final undo = await rows('undo_log');
      final imports = await rows('imports');
      final links = await rows('note_links');
      final facts = await rows('facts');
      final factRuns = await rows('fact_runs');
      for (final note in noteRows) {
        final id = note['id']! as String;
        final newId = noteIds[id];
        if (newId == null) continue;
        Map<String, Object?> moved(Map<String, Object?> r) =>
            {...r, 'note_id': newId};
        Map<String, Object?> about(Map<String, Object?> r) => {
              ...moved(r),
              'person_id': personMap[r['person_id']],
              'business_id': businessMap[r['business_id']],
            };
        await put('notes', {...note, 'id': newId});
        for (final f in fileRows.where((f) => f['note_id'] == id)) {
          await put('note_files', moved(f));
        }
        for (final r in noteMeta.where((r) => r['note_id'] == id)) {
          await put('note_meta', moved(r));
        }
        for (final r in noteTopics.where((r) => r['note_id'] == id)) {
          await put('note_topics', moved(r));
        }
        for (final r in edits.where((r) => r['note_id'] == id)) {
          await put('transcript_edits', moved(r));
        }
        for (final r in undo.where((r) => r['note_id'] == id)) {
          await put('undo_log', moved(r)..remove('id'));
        }
        for (final r in imports.where((r) => r['note_id'] == id)) {
          await put('imports', moved(r), conflict: ConflictAlgorithm.ignore);
        }
        for (final r in links.where((r) => r['note_id'] == id)) {
          await put('note_links', about(r), conflict: ConflictAlgorithm.ignore);
        }
        for (final r in facts.where((r) => r['note_id'] == id)) {
          await put('facts', about(r)..remove('id'));
        }
        for (final r in factRuns.where((r) => r['note_id'] == id)) {
          await put('fact_runs', moved(r));
        }
        report.added++;
      }

      final sources = await rows('task_sources');
      String taskKey(Map<String, Object?> t) =>
          '${t['kind']}|${t['what']}|${t['day']}|${t['created_at']}';
      final taskIds = {
        for (final t in await txn.query('tasks')) taskKey(t): t['id']! as int,
      };
      final taskMap = <Object?, int>{};
      for (final task in await rows('tasks')) {
        final own = sources.where((s) => s['task_id'] == task['id']).toList();
        final fromAdded = own.isNotEmpty &&
            own.every((s) => noteIds.containsKey(s['note_id']));
        final handMade = own.isEmpty && !taskIds.containsKey(taskKey(task));
        if (!fromAdded && !handMade) {
          if (taskIds[taskKey(task)] case final same?) taskMap[task['id']] = same;
          continue;
        }
        final order = task['order_form'] as String?;
        final form =
            order == null ? null : jsonDecode(order) as Map<String, dynamic>;
        final newTask = await put(
          'tasks',
          {
            ...task,
            'person_id': personMap[task['person_id']],
            'business_id': businessMap[task['business_id']],
            'done_note': noteHere(task['done_note']),
            if (form != null)
              'order_form': jsonEncode(
                {...form, 'teammate_id': personMap[form['teammate_id']]},
              ),
          }..remove('id'),
        );
        taskMap[task['id']] = newTask;
        for (final s in own) {
          await put('task_sources', {
            ...s,
            'task_id': newTask,
            'note_id': noteIds[s['note_id']],
          });
        }
        report.tasksAdded++;
      }

      final itemIds = {
        for (final r in await txn.query('pulled_items', columns: ['id']))
          r['id']! as String,
      };
      for (final r in await rows('pulled_items')) {
        final newId = noteIds[r['note_id']];
        if (newId == null) continue;
        final id = r['id']! as String;
        final task = _taskItem.firstMatch(id);
        var itemId = task == null
            ? id
            : id.replaceRange(
                0,
                task.end,
                'task-${taskMap[int.parse(task[1]!)] ?? _noRowHere}-',
              );
        while (itemIds.contains(itemId)) {
          itemId = '$itemId-restored';
        }
        itemIds.add(itemId);
        final fields = jsonDecode(r['fields']! as String) as Map<String, dynamic>;
        final business = fields['business_id'] as String?;
        await put('pulled_items', {
          ...r,
          'id': itemId,
          'note_id': newId,
          if (business != null)
            'fields': jsonEncode({
              ...fields,
              'business_id':
                  '${businessMap[int.tryParse(business)] ?? _noRowHere}',
            }),
        });
      }

      for (final r in await rows('client_tips')) {
        await put(
          'client_tips',
          {...r, 'business_id': businessMap[r['business_id']]},
          conflict: ConflictAlgorithm.ignore,
        );
      }

      if (noteIds.isNotEmpty) {
        try {
          await TarReader.read(backup, (entry, body) async {
            final parts = BackupFormat.notePath(entry.path);
            final newId = parts == null ? null : noteIds[parts.$1];
            if (parts == null || newId == null) return;
            await _copyOnce(
              body,
              archive.fileOf(newId, parts.$2),
              staged.files[entry.path]!,
            );
            report.filesChecked++;
          }, onProgress: onProgress);
        } on TarBroken catch (e) {
          throw BackupBroken(e.reason);
        }
      }
    });
    return report;
  }

  static const Set<String> _otherPhoneOnly = {'calendar_id', 'calendar_name'};

  static const int _noRowHere = 0;

  static final RegExp _taskItem = RegExp(r'^task-(\d+)-');

  static Future<void> _copyOnce(
    Stream<List<int>> body,
    File target,
    BackedUpFile want,
  ) async {
    if (target.existsSync()) {
      if (await _same(target, want.bytes, want.sha256)) return;
      throw WriteOnceViolation(target.path);
    }
    target.parent.createSync(recursive: true);
    var part = File('${target.path}.part');
    for (var k = 1; part.existsSync(); k++) {
      part = File('${target.path}.$k.part');
    }
    final sink = part.openWrite();
    final hash = HashingSink();
    await for (final chunk in body) {
      hash.add(chunk);
      sink.add(chunk);
    }
    await sink.flush();
    await sink.close();
    final wrote = hash.close();
    if (hash.bytes != want.bytes || wrote != want.sha256) {
      throw BackupBroken('${want.path} changed while it was restored');
    }
    if (target.existsSync()) throw WriteOnceViolation(target.path);
    await part.rename(target.path);
    if (!await _same(target, want.bytes, want.sha256)) {
      throw BackupBroken('${want.path} does not match after it was restored');
    }
  }

  static Future<bool> _freeOrHalfRestored(
    Directory folder,
    List<Map<String, Object?>> files,
  ) async {
    if (!folder.existsSync()) return true;
    for (final entry in folder.listSync(followLinks: false)) {
      final name = entry.path.substring(folder.path.length + 1);
      if (entry is File && name.endsWith('.part')) continue;
      final want = files.where((f) => f['name'] == name).firstOrNull;
      if (entry is! File ||
          want == null ||
          !await _same(entry, want['bytes']! as int, want['sha256']! as String)) {
        return false;
      }
    }
    return true;
  }

  static Future<bool> _same(File file, int bytes, String sha256) async =>
      file.lengthSync() == bytes && await sha256OfFile(file) == sha256;

  static String _topicKey(Map<String, Object?> t) =>
      jsonEncode([t['name'], t['meaning']]);

  static String _listKey(Map<String, Object?> list, List<String> topics) =>
      jsonEncode([
        (list['name']! as String).trim().toLowerCase(),
        ...topics,
      ]);

  static Future<Set<String>> _tables(Database db) async => {
        for (final r in await db.rawQuery(
          "SELECT name FROM sqlite_master WHERE type = 'table'",
        ))
          r['name']! as String,
      };
}
