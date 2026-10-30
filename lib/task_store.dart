import 'package:sqflite/sqflite.dart';

import 'people.dart';
import 'task_calendar.dart';
import 'tasks.dart';

class TaskStore {
  TaskStore(this._db);

  final Database _db;

  static const String _onlyFrom =
      'SELECT task_id FROM task_sources WHERE note_id = ? '
      'EXCEPT SELECT task_id FROM task_sources WHERE note_id != ?';

  static Future<void> createTables(DatabaseExecutor db) async {
    await db.execute('CREATE TABLE people ('
        'id INTEGER PRIMARY KEY AUTOINCREMENT, '
        'name TEXT NOT NULL, '
        "company TEXT NOT NULL DEFAULT '', "
        'teammate INTEGER NOT NULL DEFAULT 0, '
        'takes_orders INTEGER NOT NULL DEFAULT 0, '
        "phone TEXT NOT NULL DEFAULT '', "
        "email TEXT NOT NULL DEFAULT '')");
    await db.execute('CREATE TABLE tasks ('
        'id INTEGER PRIMARY KEY AUTOINCREMENT, '
        'kind TEXT NOT NULL, '
        'check_on_it INTEGER NOT NULL, '
        'person TEXT, '
        'person_id INTEGER REFERENCES people (id), '
        'day TEXT NOT NULL, '
        'bucket TEXT NOT NULL, '
        'at TEXT, '
        'channel TEXT, '
        "channel_why TEXT NOT NULL DEFAULT '', "
        'what TEXT NOT NULL, '
        'why TEXT NOT NULL, '
        'check_this INTEGER NOT NULL, '
        "status TEXT NOT NULL DEFAULT 'open', "
        'done_how TEXT, '
        'created_at INTEGER NOT NULL)');
    await db.execute('CREATE TABLE task_sources ('
        'task_id INTEGER NOT NULL REFERENCES tasks (id), '
        'note_id TEXT NOT NULL REFERENCES notes (id), '
        'quote TEXT NOT NULL, '
        'said_at_ms INTEGER, '
        'PRIMARY KEY (task_id, note_id, quote))');
  }

  Future<List<Person>> people() async => [
        for (final row in await _db.query('people', orderBy: 'id'))
          Person(
            id: row['id']! as int,
            name: row['name']! as String,
            company: row['company']! as String,
            teammate: row['teammate'] == 1,
            takesOrders: row['takes_orders'] == 1,
            phone: row['phone']! as String,
            email: row['email']! as String,
          ),
      ];

  Future<int> seedPeople(List<Person> people) async {
    final have = Sqflite.firstIntValue(
            await _db.rawQuery('SELECT COUNT(*) FROM people')) ??
        0;
    if (have > 0) return 0;
    await _db.transaction((txn) async {
      for (final p in people) {
        await txn.insert('people', {
          'name': p.name,
          'company': p.company,
          'teammate': p.teammate ? 1 : 0,
          'takes_orders': p.takesOrders ? 1 : 0,
          'phone': p.phone,
          'email': p.email,
        });
      }
    });
    return people.length;
  }

  Future<List<PulledTask>> openTasks({
    required DateTime today,
    required DateTime now,
    String? exceptNote,
    int limit = 16,
  }) async {
    final startOfToday = DateTime(today.year, today.month, today.day);
    final rows = await _db.query(
      'tasks',
      where: "status = 'open' AND (day = ? OR created_at >= ?)"
          '${exceptNote == null ? '' : ' AND id NOT IN ($_onlyFrom)'}',
      whereArgs: [
        TaskCalendar.iso(today),
        startOfToday.millisecondsSinceEpoch,
        if (exceptNote != null) ...[exceptNote, exceptNote],
      ],
      orderBy: 'created_at DESC, id DESC',
      limit: limit,
    );
    final out = <PulledTask>[];
    for (final (i, row) in rows.reversed.indexed) {
      final id = row['id']! as int;
      final sources = await _db.query('task_sources',
          where: 'task_id = ?', whereArgs: [id], orderBy: 'said_at_ms');
      out.add(PulledTask(
        ref: 'T${i + 1}',
        id: id,
        kind: TaskKind.values.byName(row['kind']! as String),
        checkOnIt: row['check_on_it'] == 1,
        person: row['person'] as String?,
        personId: row['person_id'] as int?,
        day: TaskCalendar.parseIso(row['day']! as String),
        bucket: TimeBucket.values.byName(row['bucket']! as String),
        at: row['at'] == null ? null : ClockTime.parse(row['at']! as String),
        channel: row['channel'] == null
            ? null
            : Channel.values.byName(row['channel']! as String),
        channelWhy: row['channel_why']! as String,
        what: row['what']! as String,
        why: row['why']! as String,
        checkThis: row['check_this'] == 1,
        status: TaskStatus.values.byName(row['status']! as String),
        createdAt:
            DateTime.fromMillisecondsSinceEpoch(row['created_at']! as int),
        sources: [
          for (final s in sources)
            TaskSource(
              noteId: s['note_id']! as String,
              quote: s['quote']! as String,
              saidAtMs: s['said_at_ms'] as int?,
            ),
        ],
      ));
    }
    return out;
  }

  Future<List<String>> recentPeople({int limit = 5}) async => [
        for (final row in await _db.rawQuery(
            'SELECT person FROM tasks WHERE person IS NOT NULL '
            'GROUP BY person ORDER BY MAX(created_at) DESC LIMIT ?',
            [limit]))
          row['person']! as String,
      ];

  Future<void> saveNote(String noteId, List<PulledTask> pulled) async {
    await _db.transaction((txn) async {
      final kept = {for (final task in pulled) task.id};
      final stale = [
        for (final row in await txn.rawQuery(_onlyFrom, [noteId, noteId]))
          if (!kept.contains(row['task_id'])) row['task_id']! as int,
      ];
      await txn.delete('task_sources',
          where: 'note_id = ?', whereArgs: [noteId]);
      for (final id in stale) {
        await txn.delete('tasks', where: 'id = ?', whereArgs: [id]);
      }
      await _insert(txn, noteId, pulled);
    });
  }

  Future<void> appendToNote(String noteId, List<PulledTask> pulled) =>
      _db.transaction((txn) => _insert(txn, noteId, pulled));

  static Future<void> _insert(
    Transaction txn,
    String noteId,
    List<PulledTask> pulled,
  ) async {
    for (final task in pulled) {
      final id = task.id ??= await txn.insert('tasks', {
        'kind': task.kind.name,
        'check_on_it': task.checkOnIt ? 1 : 0,
        'person': task.person,
        'person_id': task.personId,
        'day': TaskCalendar.iso(task.day),
        'bucket': task.bucket.name,
        'at': task.at?.toString(),
        'channel': task.channel?.name,
        'channel_why': task.channelWhy,
        'what': task.what,
        'why': task.why,
        'check_this': task.checkThis ? 1 : 0,
        'status': task.status.name,
        'created_at': task.createdAt.millisecondsSinceEpoch,
      });
      for (final source in task.sources) {
        if (source.noteId != null) continue;
        await txn.insert(
          'task_sources',
          {
            'task_id': id,
            'note_id': noteId,
            'quote': source.quote,
            'said_at_ms': source.saidAtMs,
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
    }
  }

  static Future<void> setStatus(
    DatabaseExecutor db,
    int taskId,
    TaskStatus status,
  ) =>
      db.update('tasks', {'status': status.name},
          where: 'id = ?', whereArgs: [taskId]);

  static Future<void> dismissFromNote(DatabaseExecutor db, String noteId) =>
      db.rawUpdate(
          "UPDATE tasks SET status = 'dismissed' WHERE status = 'open' AND id IN "
          '(SELECT task_id FROM task_sources WHERE note_id = ?)',
          [noteId]);

  Future<List<String>> sourceNotes(int taskId) async => [
        for (final row in await _db.query('task_sources',
            columns: ['note_id'],
            distinct: true,
            where: 'task_id = ?',
            whereArgs: [taskId]))
          row['note_id']! as String,
      ];
}
