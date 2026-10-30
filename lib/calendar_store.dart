import 'package:sqflite/sqflite.dart';

import 'visit_calendar.dart';

class CalendarStore {
  CalendarStore(this._db);

  final Database _db;

  static Future<void> createTables(DatabaseExecutor db) async {
    final have = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' "
      "AND name = 'calendar_links'",
    );
    if (have.isNotEmpty) return;
    await db.execute('CREATE TABLE calendar_links ('
        'task_id INTEGER PRIMARY KEY, '
        'event_id TEXT NOT NULL, '
        'calendar_id TEXT NOT NULL, '
        'start_ms INTEGER NOT NULL, '
        'end_ms INTEGER NOT NULL, '
        'all_day INTEGER NOT NULL, '
        'seen_at INTEGER NOT NULL)');
  }

  static const String _calendarId = 'calendar_id';
  static const String _calendarName = 'calendar_name';

  Future<ChosenCalendar?> chosen() async {
    final rows = await _db.query(
      'profile',
      where: 'key IN (?, ?)',
      whereArgs: [_calendarId, _calendarName],
    );
    final values = {
      for (final r in rows) r['key']! as String: r['value']! as String,
    };
    final id = values[_calendarId];
    if (id == null || id.isEmpty) return null;
    return ChosenCalendar(id: id, name: values[_calendarName] ?? '');
  }

  Future<void> choose(ChosenCalendar? calendar) => _db.transaction((txn) async {
        for (final (key, value) in [
          (_calendarId, calendar?.id ?? ''),
          (_calendarName, calendar?.name ?? ''),
        ]) {
          await txn.insert(
            'profile',
            {'key': key, 'value': value},
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
      });

  static CalendarLink _link(Map<String, Object?> row) => CalendarLink(
        taskId: row['task_id']! as int,
        eventId: row['event_id']! as String,
        calendarId: row['calendar_id']! as String,
        seen: EventTime.fromMs(
          row['start_ms']! as int,
          row['end_ms']! as int,
          allDay: row['all_day'] == 1,
        ),
        seenAt: DateTime.fromMillisecondsSinceEpoch(row['seen_at']! as int),
      );

  Future<List<CalendarLink>> links() async => [
        for (final row in await _db.query('calendar_links', orderBy: 'task_id'))
          _link(row),
      ];

  Future<CalendarLink?> linkOf(int taskId) async {
    final rows = await _db
        .query('calendar_links', where: 'task_id = ?', whereArgs: [taskId]);
    return rows.isEmpty ? null : _link(rows.single);
  }

  Future<void> saveLink(CalendarLink link) => _db.insert(
        'calendar_links',
        {
          'task_id': link.taskId,
          'event_id': link.eventId,
          'calendar_id': link.calendarId,
          'start_ms': link.seen.startMs,
          'end_ms': link.seen.endMs,
          'all_day': link.seen.allDay ? 1 : 0,
          'seen_at': link.seenAt.millisecondsSinceEpoch,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  Future<void> forget(int taskId) =>
      _db.delete('calendar_links', where: 'task_id = ?', whereArgs: [taskId]);
}
