import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import 'directory_store.dart';
import 'people.dart';
import 'task_calendar.dart';
import 'tasks.dart';

class DayMark {
  const DayMark({required this.open, required this.done});

  final int open;
  final int done;
}

class TaskStore {
  TaskStore(this._db);

  final Database _db;

  static const String _onlyFrom =
      'SELECT task_id FROM task_sources WHERE note_id = ? '
      'EXCEPT SELECT task_id FROM task_sources WHERE note_id != ?';

  static Future<void> createTables(DatabaseExecutor db) async {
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
        'done_note TEXT, '
        "notes TEXT NOT NULL DEFAULT '', "
        'list_id TEXT, '
        'created_at INTEGER NOT NULL)');
    await db.execute('CREATE TABLE task_sources ('
        'task_id INTEGER NOT NULL REFERENCES tasks (id), '
        'note_id TEXT NOT NULL REFERENCES notes (id), '
        'quote TEXT NOT NULL, '
        'said_at_ms INTEGER, '
        'PRIMARY KEY (task_id, note_id, quote))');
  }

  static const Map<String, String> _addedColumns = {
    'done_note': 'done_note TEXT',
    'notes': "notes TEXT NOT NULL DEFAULT ''",
    'list_id': 'list_id TEXT',
    'draft': 'draft TEXT',
    'order_form': 'order_form TEXT',
    'handed_off_at': 'handed_off_at INTEGER',
  };

  static Future<void> addColumns(DatabaseExecutor db) async {
    final have = {
      for (final row in await db.rawQuery('PRAGMA table_info(tasks)'))
        row['name']! as String,
    };
    for (final entry in _addedColumns.entries) {
      if (have.contains(entry.key)) continue;
      await db.execute('ALTER TABLE tasks ADD COLUMN ${entry.value}');
    }
  }

  Future<List<Person>> people() => DirectoryStore(_db).people();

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
    return [
      for (final (i, row) in rows.reversed.indexed)
        await _task(row, ref: 'T${i + 1}'),
    ];
  }

  Future<PulledTask> _task(Map<String, Object?> row, {String? ref}) async {
    final id = row['id']! as int;
    final sources = await _db.query('task_sources',
        where: 'task_id = ?', whereArgs: [id], orderBy: 'said_at_ms');
    final doneHow = row['done_how'] as String?;
    final draft = row['draft'] as String?;
    final order = row['order_form'] as String?;
    final handedOffAt = row['handed_off_at'] as int?;
    return PulledTask(
      ref: ref ?? 'T$id',
      id: id,
      kind: TaskKind.values.byName(row['kind']! as String),
      checkOnIt: row['check_on_it'] == 1,
      person: row['person'] as String?,
      personId: row['person_id'] as int?,
      businessId: row['business_id'] as int?,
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
      doneHow: doneHow == null ? null : DoneHow.values.byName(doneHow),
      doneNote: row['done_note'] as String?,
      notes: row['notes']! as String,
      listId: row['list_id'] as String?,
      draft: draft == null
          ? null
          : TaskDraft.fromJson(jsonDecode(draft) as Map<String, dynamic>),
      order: order == null
          ? null
          : OrderForm.fromJson(jsonDecode(order) as Map<String, dynamic>),
      handedOffAt: handedOffAt == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(handedOffAt),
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
    );
  }

  Future<List<PulledTask>> _tasks(String where, List<Object?> args) async => [
        for (final row in await _db.query('tasks',
            where: where, whereArgs: args, orderBy: 'created_at, id'))
          await _task(row),
      ];

  Future<PulledTask?> task(int id) async =>
      (await _tasks('id = ?', [id])).firstOrNull;

  Future<List<PulledTask>> onDay(DateTime day) =>
      _tasks("status != 'dismissed' AND day = ?", [TaskCalendar.iso(day)]);

  Future<List<PulledTask>> forClient({
    int? businessId,
    List<int> people = const [],
  }) {
    final where = [
      if (businessId != null) 'business_id = ?',
      if (people.isNotEmpty)
        'person_id IN (${List.filled(people.length, '?').join(', ')})',
    ];
    if (where.isEmpty) return Future.value(const []);
    return _tasks("status != 'dismissed' AND (${where.join(' OR ')})",
        [?businessId, ...people]);
  }

  Future<List<PulledTask>> openVisitsFrom(DateTime day) => _tasks(
      "status = 'open' AND kind = ? AND day >= ?",
      [TaskKind.visit.name, TaskCalendar.iso(day)]);

  Future<List<PulledTask>> overdue(DateTime today) =>
      _tasks("status = 'open' AND day < ?", [TaskCalendar.iso(today)]);

  Future<Map<DateTime, DayMark>> marks(DateTime from, DateTime to) async => {
        for (final row in await _db.rawQuery(
            "SELECT day, SUM(status = 'open') AS open, "
            "SUM(status = 'done') AS done FROM tasks "
            "WHERE status != 'dismissed' AND day >= ? AND day <= ? "
            'GROUP BY day',
            [TaskCalendar.iso(from), TaskCalendar.iso(to)]))
          TaskCalendar.parseIso(row['day']! as String): DayMark(
            open: row['open']! as int,
            done: row['done']! as int,
          ),
      };

  Future<int> add(PulledTask task) async =>
      task.id = await _db.insert('tasks', _row(task));

  static Map<String, Object?> _row(PulledTask task) => {
        'kind': task.kind.name,
        'check_on_it': task.checkOnIt ? 1 : 0,
        'person': task.person,
        'person_id': task.personId,
        'business_id': task.businessId,
        'day': TaskCalendar.iso(task.day),
        'bucket': task.bucket.name,
        'at': task.at?.toString(),
        'channel': task.channel?.name,
        'channel_why': task.channelWhy,
        'what': task.what,
        'why': task.why,
        'check_this': task.checkThis ? 1 : 0,
        'status': task.status.name,
        'notes': task.notes,
        'list_id': task.listId,
        'draft': task.draft == null ? null : jsonEncode(task.draft!.toJson()),
        'order_form':
            task.order == null ? null : jsonEncode(task.order!.toJson()),
        'handed_off_at': task.handedOffAt?.millisecondsSinceEpoch,
        'created_at': task.createdAt.millisecondsSinceEpoch,
      };

  Future<void> markDone(int taskId, DoneHow how, {String? noteId}) =>
      _db.update(
        'tasks',
        {
          'status': TaskStatus.done.name,
          'done_how': how.name,
          'done_note': noteId,
          'handed_off_at': null,
        },
        where: "id = ? AND status != 'dismissed'",
        whereArgs: [taskId],
      );

  Future<void> reopen(int taskId) => _db.update(
        'tasks',
        {'status': TaskStatus.open.name, 'done_how': null, 'done_note': null},
        where: 'id = ?',
        whereArgs: [taskId],
      );

  Future<void> moveTo(
    int taskId,
    DateTime day, {
    required TimeBucket bucket,
    required ClockTime? at,
  }) =>
      _db.update(
        'tasks',
        {
          'day': TaskCalendar.iso(day),
          'bucket': bucket.name,
          'at': at?.toString(),
          'check_this': 0,
        },
        where: 'id = ?',
        whereArgs: [taskId],
      );

  Future<void> setNotes(int taskId, String notes) => _db.update(
        'tasks',
        {'notes': notes},
        where: 'id = ?',
        whereArgs: [taskId],
      );

  Future<void> saveDraft(int taskId, TaskDraft? draft) => _db.update(
        'tasks',
        {'draft': draft == null ? null : jsonEncode(draft.toJson())},
        where: 'id = ?',
        whereArgs: [taskId],
      );

  Future<void> saveOrder(int taskId, OrderForm order) => _db.update(
        'tasks',
        {'order_form': jsonEncode(order.toJson())},
        where: 'id = ?',
        whereArgs: [taskId],
      );

  Future<void> setHandedOff(int taskId, DateTime? at) => _db.update(
        'tasks',
        {'handed_off_at': at?.millisecondsSinceEpoch},
        where: 'id = ?',
        whereArgs: [taskId],
      );

  Future<void> switchToMessage(int taskId, Channel channel) => _db.update(
        'tasks',
        {
          'kind': TaskKind.message.name,
          'channel': channel.name,
          'channel_why': '',
          'draft': null,
          'handed_off_at': null,
        },
        where: 'id = ?',
        whereArgs: [taskId],
      );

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
      final id = task.id ??= await txn.insert('tasks', _row(task));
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
