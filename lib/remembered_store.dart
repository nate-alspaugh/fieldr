import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import 'remembered.dart';
import 'task_calendar.dart';
import 'tasks.dart';

class RememberedStore {
  RememberedStore(this._db);

  final Database _db;

  static Future<void> createTables(DatabaseExecutor db) async {
    final have = {
      for (final row in await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table'",
      ))
        row['name']! as String,
    };
    if (!have.contains('facts')) {
      await db.execute('CREATE TABLE facts ('
          'id INTEGER PRIMARY KEY AUTOINCREMENT, '
          'note_id TEXT NOT NULL REFERENCES notes (id), '
          'person_id INTEGER REFERENCES people (id), '
          'business_id INTEGER REFERENCES businesses (id), '
          'text TEXT NOT NULL, '
          'quote TEXT NOT NULL, '
          'at_ms INTEGER, '
          'created_at INTEGER NOT NULL, '
          'CHECK ((person_id IS NULL) != (business_id IS NULL)))');
    }
    if (!have.contains('fact_runs')) {
      await db.execute('CREATE TABLE fact_runs ('
          'note_id TEXT PRIMARY KEY REFERENCES notes (id), '
          'outcome TEXT NOT NULL, '
          'ran_at INTEGER NOT NULL)');
    }
    if (!have.contains('client_tips')) {
      await db.execute('CREATE TABLE client_tips ('
          'business_id INTEGER PRIMARY KEY REFERENCES businesses (id), '
          'notes_key TEXT NOT NULL, '
          'tips TEXT NOT NULL, '
          'written_at INTEGER NOT NULL)');
    }
    if (!have.contains('brief_seen')) {
      await db.execute('CREATE TABLE brief_seen ('
          'kind TEXT NOT NULL, '
          'day TEXT NOT NULL, '
          'seen_at INTEGER NOT NULL, '
          'PRIMARY KEY (kind, day))');
    }
  }

  static Fact _fact(Map<String, Object?> row) => Fact(
        id: row['id']! as int,
        noteId: row['note_id']! as String,
        personId: row['person_id'] as int?,
        businessId: row['business_id'] as int?,
        text: row['text']! as String,
        quote: row['quote']! as String,
        atMs: row['at_ms'] as int?,
        createdAt:
            DateTime.fromMillisecondsSinceEpoch(row['created_at']! as int),
      );

  static const String _liveNotes = 'note_id NOT IN '
      '(SELECT note_id FROM note_meta WHERE deleted_at IS NOT NULL)';

  Future<List<Fact>> about({int? personId, int? businessId}) async {
    final rows = await _db.query(
      'facts',
      where: '${personId != null ? 'person_id' : 'business_id'} = ? '
          'AND $_liveNotes',
      whereArgs: [personId ?? businessId],
      orderBy: 'created_at DESC, id DESC',
    );
    return [for (final row in rows) _fact(row)];
  }

  Future<List<Fact>> aboutAny({
    Iterable<int> people = const [],
    Iterable<int> businesses = const [],
  }) async {
    final p = people.toList();
    final b = businesses.toList();
    if (p.isEmpty && b.isEmpty) return const [];
    final rows = await _db.query(
      'facts',
      where: '(${[
        if (p.isNotEmpty) 'person_id IN (${List.filled(p.length, '?').join(', ')})',
        if (b.isNotEmpty) 'business_id IN (${List.filled(b.length, '?').join(', ')})',
      ].join(' OR ')}) AND $_liveNotes',
      whereArgs: [...p, ...b],
      orderBy: 'created_at DESC, id DESC',
    );
    return [for (final row in rows) _fact(row)];
  }

  Future<List<Fact>> fromNote(String noteId) async => [
        for (final row in await _db.query('facts',
            where: 'note_id = ?', whereArgs: [noteId], orderBy: 'id'))
          _fact(row),
      ];

  Future<bool> ranOn(String noteId) async => (await _db.query('fact_runs',
          where: 'note_id = ?', whereArgs: [noteId]))
      .isNotEmpty;

  Future<void> saveRun(
    String noteId,
    FactRunOutcome outcome,
    List<Fact> facts, {
    required DateTime at,
  }) =>
      _db.transaction((txn) async {
        await txn.delete('facts', where: 'note_id = ?', whereArgs: [noteId]);
        for (final f in facts) {
          await txn.insert('facts', {
            'note_id': noteId,
            'person_id': f.personId,
            'business_id': f.businessId,
            'text': f.text.trim(),
            'quote': f.quote.trim(),
            'at_ms': f.atMs,
            'created_at': f.createdAt.millisecondsSinceEpoch,
          });
        }
        await txn.insert(
          'fact_runs',
          {
            'note_id': noteId,
            'outcome': outcome.name,
            'ran_at': at.millisecondsSinceEpoch,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      });

  Future<void> forget(int factId) =>
      _db.delete('facts', where: 'id = ?', whereArgs: [factId]);

  Future<List<String>> notesWaiting() async => [
        for (final row in await _db.rawQuery(
            'SELECT m.note_id FROM note_meta m '
            'JOIN notes n ON n.id = m.note_id '
            'WHERE m.deleted_at IS NULL '
            "AND m.summary_state != 'writing' "
            "AND TRIM(m.transcript) != '' "
            'AND m.note_id NOT IN (SELECT note_id FROM fact_runs) '
            'ORDER BY n.created_at'))
          row['note_id']! as String,
      ];

  Future<TipsFor?> tipsFor(int businessId) async {
    final rows = await _db.query('client_tips',
        where: 'business_id = ?', whereArgs: [businessId]);
    if (rows.isEmpty) return null;
    final row = rows.single;
    return TipsFor(
      notesKey: row['notes_key']! as String,
      tips: [
        for (final t in jsonDecode(row['tips']! as String) as List)
          ClientTip.fromJson(t as Map<String, dynamic>),
      ],
    );
  }

  Future<void> saveTips(int businessId, TipsFor tips, {required DateTime at}) =>
      _db.insert(
        'client_tips',
        {
          'business_id': businessId,
          'notes_key': tips.notesKey,
          'tips': jsonEncode([for (final t in tips.tips) t.toJson()]),
          'written_at': at.millisecondsSinceEpoch,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  static const String _morning = 'brief_morning';
  static const String _endOfDay = 'brief_end_of_day';
  static const String _on = 'briefs_on';
  static const String _startLat = 'start_lat';
  static const String _startLng = 'start_lng';
  static const String _startLabel = 'start_label';

  Future<Map<String, String>> _profile(List<String> keys) async => {
        for (final r in await _db.query('profile',
            where: 'key IN (${List.filled(keys.length, '?').join(', ')})',
            whereArgs: keys))
          r['key']! as String: r['value']! as String,
      };

  Future<void> _setProfile(Map<String, String> values) =>
      _db.transaction((txn) async {
        for (final e in values.entries) {
          await txn.insert('profile', {'key': e.key, 'value': e.value},
              conflictAlgorithm: ConflictAlgorithm.replace);
        }
      });

  Future<BriefTimes> briefTimes() async {
    final v = await _profile([_morning, _endOfDay, _on]);
    return BriefTimes(
      morning: ClockTime.parse(v[_morning] ?? '') ?? BriefTimes.defaultMorning,
      endOfDay:
          ClockTime.parse(v[_endOfDay] ?? '') ?? BriefTimes.defaultEndOfDay,
      on: v[_on] != 'no',
    );
  }

  Future<void> setBriefTimes(BriefTimes times) => _setProfile({
        _morning: times.morning.toString(),
        _endOfDay: times.endOfDay.toString(),
        _on: times.on ? 'yes' : 'no',
      });

  Future<StartPlace?> startPlace() async {
    final v = await _profile([_startLat, _startLng, _startLabel]);
    final lat = double.tryParse(v[_startLat] ?? '');
    final lng = double.tryParse(v[_startLng] ?? '');
    if (lat == null || lng == null) return null;
    return StartPlace(lat: lat, lng: lng, label: v[_startLabel] ?? '');
  }

  Future<void> setStartPlace(StartPlace place) => _setProfile({
        _startLat: '${place.lat}',
        _startLng: '${place.lng}',
        _startLabel: place.label,
      });

  Future<bool> briefSeen(BriefKind kind, DateTime day) async =>
      (await _db.query('brief_seen',
              where: 'kind = ? AND day = ?',
              whereArgs: [kind.name, TaskCalendar.iso(day)]))
          .isNotEmpty;

  Future<void> markBriefSeen(BriefKind kind, DateTime day, DateTime at) =>
      _db.insert(
        'brief_seen',
        {
          'kind': kind.name,
          'day': TaskCalendar.iso(day),
          'seen_at': at.millisecondsSinceEpoch,
        },
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
}
