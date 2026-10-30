import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:sqflite/sqflite.dart';

import 'app_paths.dart';
import 'calendar_store.dart';
import 'directory_store.dart';
import 'model_config.dart';
import 'note_book_schema.dart';
import 'remembered_store.dart';
import 'spoken_timeline.dart';
import 'task_store.dart';
import 'wav.dart';

class Spoken {
  const Spoken({required this.atSec, required this.text});

  final double atSec;
  final String text;

  Map<String, Object> toJson() => {'at': atSec, 'text': text};
}

enum NoteOrigin { recorded, imported }

class Note {
  const Note({
    required this.id,
    required this.title,
    required this.origin,
    required this.createdAt,
    required this.audioBytes,
    required this.audioSha256,
  });

  final String id;
  final String title;
  final NoteOrigin origin;
  final DateTime createdAt;
  final int audioBytes;
  final String audioSha256;

  double get audioSeconds => audioBytes <= wavHeaderBytes
      ? 0
      : (audioBytes - wavHeaderBytes) / 2 / ModelConfig.sampleRate;
}

class _StoredFile {
  const _StoredFile({
    required this.name,
    required this.bytes,
    required this.sha256,
  });

  final String name;
  final int bytes;
  final String sha256;
}

class WriteOnceViolation implements Exception {
  const WriteOnceViolation(this.path);

  final String path;

  @override
  String toString() => 'WriteOnceViolation: $path is already written';
}

class ImportMismatch implements Exception {
  const ImportMismatch(this.original, this.copy);

  final String original;
  final String copy;

  @override
  String toString() => 'ImportMismatch: $copy does not match $original';
}

enum ImportOutcome { nothingToImport, imported, alreadyImported }

class ImportResult {
  const ImportResult(this.outcome, [this.noteId]);

  final ImportOutcome outcome;
  final String? noteId;
}

class EntryArchive {
  EntryArchive._(this._db, this.root, this.factory);

  final Database _db;
  final Directory root;
  final DatabaseFactory factory;

  late final TaskStore tasks = TaskStore(_db);
  late final DirectoryStore directory = DirectoryStore(_db);
  late final CalendarStore calendar = CalendarStore(_db);
  late final RememberedStore remembered = RememberedStore(_db);

  static const String audioFile = 'audio.wav';
  static const String sentencesFile = 'sentences.json';
  static const String wordsFile = 'words.json';
  static const String lastEntryWav = 'last-entry.wav';
  static const String lastEntryJson = 'last-entry.json';
  static const String importedTitle = 'Imported recording';
  static const String recordedTitle = 'Recording';

  static Future<EntryArchive>? _app;

  static Future<EntryArchive> forApp() =>
      _app ??= _openForApp().catchError((Object e, StackTrace st) {
        _app = null;
        Error.throwWithStackTrace(e, st);
      });

  static Future<EntryArchive> _openForApp() async => open(
        factory: databaseFactory,
        path: await AppPaths.database(),
        root: await AppPaths.files(),
      );

  static Future<EntryArchive> open({
    required DatabaseFactory factory,
    required String path,
    required Directory root,
  }) async {
    final db = await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 7,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: (db, version) => _converge(db),
        onUpgrade: (db, from, to) => _converge(db),
      ),
    );
    return EntryArchive._(db, root, factory);
  }

  static Future<void> _converge(Database db) async {
    final have = {
      for (final row in await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table'",
      ))
        row['name']! as String,
    };
    final batch = db.batch();
    if (!have.contains('notes')) _notesAndFiles(batch);
    if (!have.contains('profile')) NoteBookSchema.create(batch);
    await batch.commit(noResult: true);
    await DirectoryStore.createTables(db);
    if (!have.contains('tasks')) await TaskStore.createTables(db);
    await TaskStore.addColumns(db);
    await DirectoryStore.addColumns(db);
    await CalendarStore.createTables(db);
    await RememberedStore.createTables(db);
  }

  static void _notesAndFiles(Batch batch) {
    batch
      ..execute('CREATE TABLE notes ('
          'id TEXT PRIMARY KEY, '
          'title TEXT NOT NULL, '
          'origin TEXT NOT NULL, '
          'created_at INTEGER NOT NULL)')
      ..execute('CREATE TABLE note_files ('
          'note_id TEXT NOT NULL REFERENCES notes (id), '
          'name TEXT NOT NULL, '
          'bytes INTEGER NOT NULL, '
          'sha256 TEXT NOT NULL, '
          'PRIMARY KEY (note_id, name))')
      ..execute('CREATE TABLE imports ('
          'source TEXT PRIMARY KEY, '
          'note_id TEXT NOT NULL REFERENCES notes (id), '
          'imported_at INTEGER NOT NULL)');
  }

  Database get database => _db;

  Future<void> close() => _db.close();

  File fileOf(String noteId, String name) =>
      File('${root.path}/notes/$noteId/$name');

  Future<String> saveRecording({
    required Uint8List pcm,
    required List<Spoken> sentences,
    required List<SpokenWord> words,
    DateTime? at,
  }) async {
    final createdAt = at ?? DateTime.now();
    final noteId = 'rec-${createdAt.toUtc().microsecondsSinceEpoch}';
    final files = [
      await _writeOnce(
        noteId,
        audioFile,
        wavFromPcm16(pcm, sampleRate: ModelConfig.sampleRate),
      ),
      await _writeOnce(noteId, sentencesFile, _json(sentences)),
      await _writeOnce(noteId, wordsFile, _json(words)),
    ];
    await _db.transaction((txn) async {
      await txn.insert(
        'notes',
        _noteRow(noteId, recordedTitle, NoteOrigin.recorded, createdAt),
      );
      for (final file in files) {
        await txn.insert('note_files', _fileRow(noteId, file));
      }
    });
    return noteId;
  }

  Future<String> saveFollowUp({
    required String noteId,
    required Uint8List pcm,
    required List<Spoken> sentences,
    required List<SpokenWord> words,
  }) async {
    final taken = await _db.query(
      'note_files',
      columns: ['name'],
      where: 'note_id = ? AND name LIKE ?',
      whereArgs: [noteId, 'followup-%.wav'],
    );
    var n = taken.length + 1;
    while (fileOf(noteId, 'followup-$n.wav').existsSync()) {
      n++;
    }
    final audio = 'followup-$n.wav';
    final files = [
      await _writeOnce(
        noteId,
        audio,
        wavFromPcm16(pcm, sampleRate: ModelConfig.sampleRate),
      ),
      await _writeOnce(noteId, 'followup-$n-sentences.json', _json(sentences)),
      await _writeOnce(noteId, 'followup-$n-words.json', _json(words)),
    ];
    await _db.transaction((txn) async {
      for (final file in files) {
        await txn.insert('note_files', _fileRow(noteId, file));
      }
    });
    return audio;
  }

  Future<List<Spoken>> sentencesOf(String noteId, {String? file}) async {
    final source = fileOf(noteId, file ?? sentencesFile);
    if (!source.existsSync()) return const [];
    final raw = jsonDecode(await source.readAsString()) as List;
    return [
      for (final row in raw.cast<Map<String, dynamic>>())
        Spoken(
          atSec: (row['at'] as num).toDouble(),
          text: row['text'] as String,
        ),
    ];
  }

  Future<List<SpokenWord>> wordsOf(String noteId, {String? file}) async {
    final source = fileOf(noteId, file ?? wordsFile);
    if (!source.existsSync()) return const [];
    final raw = jsonDecode(await source.readAsString()) as List;
    return [
      for (final row in raw.cast<Map<String, dynamic>>())
        SpokenWord(
          text: row['text'] as String,
          startMs: row['startMs'] as int,
          lastTokenMs: row['lastTokenMs'] as int,
        ),
    ];
  }

  Future<List<Note>> notes() async {
    final rows = await _db.rawQuery(
      'SELECT n.id, n.title, n.origin, n.created_at, f.bytes, f.sha256 '
      'FROM notes n JOIN note_files f ON f.note_id = n.id AND f.name = ? '
      'ORDER BY n.created_at DESC',
      [audioFile],
    );
    return [
      for (final row in rows)
        Note(
          id: row['id']! as String,
          title: row['title']! as String,
          origin: NoteOrigin.values.byName(row['origin']! as String),
          createdAt:
              DateTime.fromMillisecondsSinceEpoch(row['created_at']! as int),
          audioBytes: row['bytes']! as int,
          audioSha256: row['sha256']! as String,
        ),
    ];
  }

  Future<Uint8List> audioPcm(Note note) async {
    final bytes = await fileOf(note.id, audioFile).readAsBytes();
    if (bytes.length <= wavHeaderBytes) return Uint8List(0);
    return Uint8List.sublistView(bytes, wavHeaderBytes);
  }

  Future<ImportResult> importLastEntry() async {
    final wav = File('${root.path}/$lastEntryWav');
    if (!wav.existsSync() || wav.lengthSync() <= wavHeaderBytes) {
      return const ImportResult(ImportOutcome.nothingToImport);
    }
    final hash = (await _describe(audioFile, wav)).sha256;
    final source = '$lastEntryWav sha256=$hash';
    final done = await _db.query(
      'imports',
      columns: ['note_id'],
      where: 'source = ?',
      whereArgs: [source],
    );
    if (done.isNotEmpty) {
      return ImportResult(
        ImportOutcome.alreadyImported,
        done.single['note_id']! as String,
      );
    }

    final noteId = 'import-${hash.substring(0, 16)}';
    final json = File('${root.path}/$lastEntryJson');
    final copies = [
      await _copyVerified(noteId, audioFile, wav),
      if (json.existsSync()) await _copyVerified(noteId, sentencesFile, json),
    ];
    await _db.transaction((txn) async {
      await txn.insert(
        'notes',
        _noteRow(
          noteId,
          importedTitle,
          NoteOrigin.imported,
          wav.lastModifiedSync(),
        ),
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
      for (final copy in copies) {
        await txn.insert(
          'note_files',
          _fileRow(noteId, copy),
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
      await txn.insert('imports', {
        'source': source,
        'note_id': noteId,
        'imported_at': DateTime.now().millisecondsSinceEpoch,
      });
    });
    return ImportResult(ImportOutcome.imported, noteId);
  }

  Future<_StoredFile> _copyVerified(
    String noteId,
    String name,
    File original,
  ) async {
    final copy = fileOf(noteId, name);
    if (!copy.existsSync()) {
      await _writeOnce(noteId, name, await original.readAsBytes());
    }
    final want = await _describe(name, original);
    final got = await _describe(name, copy);
    if (got.bytes != want.bytes || got.sha256 != want.sha256) {
      throw ImportMismatch(original.path, copy.path);
    }
    return got;
  }

  Future<_StoredFile> _writeOnce(
    String noteId,
    String name,
    List<int> bytes,
  ) async {
    final target = fileOf(noteId, name);
    if (target.existsSync()) throw WriteOnceViolation(target.path);
    target.parent.createSync(recursive: true);
    final part = File('${target.path}.part');
    await part.writeAsBytes(bytes, flush: true);
    if (target.existsSync()) throw WriteOnceViolation(target.path);
    await part.rename(target.path);
    return _StoredFile(
      name: name,
      bytes: bytes.length,
      sha256: sha256.convert(bytes).toString(),
    );
  }

  static Future<_StoredFile> _describe(String name, File file) async =>
      _StoredFile(
        name: name,
        bytes: await file.length(),
        sha256: (await sha256.bind(file.openRead()).first).toString(),
      );

  static List<int> _json(List<Object> values) =>
      utf8.encode(jsonEncode(values));

  static Map<String, Object> _noteRow(
    String id,
    String title,
    NoteOrigin origin,
    DateTime createdAt,
  ) =>
      {
        'id': id,
        'title': title,
        'origin': origin.name,
        'created_at': createdAt.millisecondsSinceEpoch,
      };

  static Map<String, Object> _fileRow(String noteId, _StoredFile file) => {
        'note_id': noteId,
        'name': file.name,
        'bytes': file.bytes,
        'sha256': file.sha256,
      };
}
