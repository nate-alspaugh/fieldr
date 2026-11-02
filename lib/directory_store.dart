import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import 'directory.dart';
import 'directory_rules.dart';
import 'people.dart';
import 'tasks.dart';

class DirectoryStore {
  DirectoryStore(this._db);

  final Database _db;

  static Future<void> createTables(DatabaseExecutor db) async {
    final have = {
      for (final row in await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table'",
      ))
        row['name']! as String,
    };
    if (!have.contains('people')) {
      await db.execute('CREATE TABLE people ('
          'id INTEGER PRIMARY KEY AUTOINCREMENT, '
          'name TEXT NOT NULL, '
          "company TEXT NOT NULL DEFAULT '', "
          'teammate INTEGER NOT NULL DEFAULT 0, '
          'takes_orders INTEGER NOT NULL DEFAULT 0, '
          "phone TEXT NOT NULL DEFAULT '', "
          "email TEXT NOT NULL DEFAULT '')");
    }
    if (!have.contains('businesses')) {
      await db.execute('CREATE TABLE businesses ('
          'id INTEGER PRIMARY KEY AUTOINCREMENT, '
          'name TEXT NOT NULL, '
          "kind TEXT NOT NULL DEFAULT '', "
          "address TEXT NOT NULL DEFAULT '', "
          "email_domain TEXT NOT NULL DEFAULT '', "
          'lat REAL, '
          'lng REAL, '
          'spot_source TEXT, '
          'origin TEXT NOT NULL, '
          'origin_note TEXT, '
          'created_at INTEGER NOT NULL)');
    }
    if (!have.contains('note_links')) {
      await db.execute('CREATE TABLE note_links ('
          'note_id TEXT NOT NULL REFERENCES notes (id), '
          'person_id INTEGER REFERENCES people (id), '
          'business_id INTEGER REFERENCES businesses (id), '
          'CHECK ((person_id IS NULL) != (business_id IS NULL)))');
      await db.execute('CREATE UNIQUE INDEX note_links_once ON note_links '
          '(note_id, IFNULL(person_id, 0), IFNULL(business_id, 0))');
    }
  }

  static const Map<String, String> _addedPeopleColumns = {
    'role': "role TEXT NOT NULL DEFAULT ''",
    'address': "address TEXT NOT NULL DEFAULT ''",
    'business_id': 'business_id INTEGER REFERENCES businesses (id)',
    'phone_contact_id': 'phone_contact_id TEXT',
    'pushed': 'pushed TEXT',
    'origin': "origin TEXT NOT NULL DEFAULT 'manual'",
    'heard_note': 'heard_note TEXT',
    'heard_quote': 'heard_quote TEXT',
    'heard_at_ms': 'heard_at_ms INTEGER',
  };

  static Future<void> addColumns(DatabaseExecutor db) async {
    Future<Set<String>> columns(String table) async => {
          for (final row in await db.rawQuery('PRAGMA table_info($table)'))
            row['name']! as String,
        };
    final people = await columns('people');
    for (final entry in _addedPeopleColumns.entries) {
      if (people.contains(entry.key)) continue;
      await db.execute('ALTER TABLE people ADD COLUMN ${entry.value}');
    }
    if (!(await columns('tasks')).contains('business_id')) {
      await db.execute('ALTER TABLE tasks ADD COLUMN '
          'business_id INTEGER REFERENCES businesses (id)');
    }
  }

  static Person _person(Map<String, Object?> row) {
    final pushed = row['pushed'] as String?;
    final heardNote = row['heard_note'] as String?;
    return Person(
      id: row['id']! as int,
      name: row['name']! as String,
      company: row['company']! as String,
      role: row['role']! as String,
      teammate: row['teammate'] == 1,
      takesOrders: row['takes_orders'] == 1,
      phone: row['phone']! as String,
      email: row['email']! as String,
      address: row['address']! as String,
      businessId: row['business_id'] as int?,
      phoneContactId: row['phone_contact_id'] as String?,
      pushed: pushed == null
          ? null
          : ContactCard.fromJson(jsonDecode(pushed) as Map<String, dynamic>),
      origin: PersonOrigin.values.byName(row['origin']! as String),
      heard: heardNote == null
          ? null
          : Heard(
              noteId: heardNote,
              quote: row['heard_quote']! as String,
              atMs: row['heard_at_ms'] as int?,
            ),
    );
  }

  static Map<String, Object?> _personRow(Person p) => {
        'name': p.name.trim(),
        'company': p.company.trim(),
        'role': p.role.trim(),
        'teammate': p.teammate ? 1 : 0,
        'takes_orders': p.teammate && p.takesOrders ? 1 : 0,
        'phone': p.phone.trim(),
        'email': p.email.trim(),
        'address': p.address.trim(),
        'business_id': p.businessId,
        'phone_contact_id': p.phoneContactId,
        'pushed': p.pushed == null ? null : jsonEncode(p.pushed!.toJson()),
        'origin': p.origin.name,
        'heard_note': p.heard?.noteId,
        'heard_quote': p.heard?.quote,
        'heard_at_ms': p.heard?.atMs,
      };

  static Business _business(Map<String, Object?> row) {
    final source = row['spot_source'] as String?;
    return Business(
      id: row['id']! as int,
      name: row['name']! as String,
      kind: row['kind']! as String,
      address: row['address']! as String,
      emailDomain: row['email_domain']! as String,
      spot: source == null
          ? null
          : MapSpot(
              lat: row['lat']! as double,
              lng: row['lng']! as double,
              source: SpotSource.values.byName(source),
            ),
      origin: BusinessOrigin.values.byName(row['origin']! as String),
      originNote: row['origin_note'] as String?,
      createdAt:
          DateTime.fromMillisecondsSinceEpoch(row['created_at']! as int),
    );
  }

  static Map<String, Object?> _businessRow(Business b) => {
        'name': b.name.trim(),
        'kind': b.kind.trim(),
        'address': b.address.trim(),
        'email_domain': b.emailDomain.trim().toLowerCase(),
        'lat': b.spot?.lat,
        'lng': b.spot?.lng,
        'spot_source': b.spot?.source.name,
        'origin': b.origin.name,
        'origin_note': b.originNote,
        'created_at': b.createdAt.millisecondsSinceEpoch,
      };

  Future<List<Person>> people() async => [
        for (final row in await _db.query('people', orderBy: 'id'))
          _person(row),
      ];

  Future<Person?> person(int id) async {
    final rows = await _db.query('people', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : _person(rows.single);
  }

  Future<List<Person>> peopleAt(int businessId) async => [
        for (final row in await _db.query('people',
            where: 'business_id = ?', whereArgs: [businessId], orderBy: 'name'))
          _person(row),
      ];

  Future<int> savePerson(Person p) async {
    if (p.id == null) return _db.insert('people', _personRow(p));
    await _db.update('people', _personRow(p),
        where: 'id = ?', whereArgs: [p.id]);
    return p.id!;
  }

  Future<int> seedPeople(List<Person> people) async {
    final have = Sqflite.firstIntValue(
            await _db.rawQuery('SELECT COUNT(*) FROM people')) ??
        0;
    if (have > 0) return 0;
    await _db.transaction((txn) async {
      for (final p in people) {
        await txn.insert('people', _personRow(p));
      }
    });
    return people.length;
  }

  Future<void> markPushed(int personId, String phoneContactId, ContactCard card) =>
      _db.update(
        'people',
        {'phone_contact_id': phoneContactId, 'pushed': jsonEncode(card.toJson())},
        where: 'id = ?',
        whereArgs: [personId],
      );

  Future<List<Business>> businesses() async => [
        for (final row in await _db.query('businesses', orderBy: 'name, id'))
          _business(row),
      ];

  Future<Business?> business(int id) async {
    final rows =
        await _db.query('businesses', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : _business(rows.single);
  }

  Future<int> saveBusiness(Business b) async {
    if (b.id == null) return _db.insert('businesses', _businessRow(b));
    await _db.update('businesses', _businessRow(b),
        where: 'id = ?', whereArgs: [b.id]);
    return b.id!;
  }

  Future<void> setSpot(int businessId, MapSpot spot) => _db.update(
        'businesses',
        {'lat': spot.lat, 'lng': spot.lng, 'spot_source': spot.source.name},
        where: 'id = ?',
        whereArgs: [businessId],
      );

  Future<void> removeBusiness(int businessId) => _db.transaction((txn) async {
        await txn.update('people', {'business_id': null},
            where: 'business_id = ?', whereArgs: [businessId]);
        await txn.update('tasks', {'business_id': null},
            where: 'business_id = ?', whereArgs: [businessId]);
        await txn.delete('note_links',
            where: 'business_id = ?', whereArgs: [businessId]);
        await txn.delete('facts',
            where: 'business_id = ?', whereArgs: [businessId]);
        await txn.delete('client_tips',
            where: 'business_id = ?', whereArgs: [businessId]);
        await txn.delete('businesses',
            where: 'id = ?', whereArgs: [businessId]);
      });

  Future<Person> adopt(Person p, {Heard? heard}) async {
    final key = BusinessSpotter.companyKey(p.company);
    var at = key.isEmpty
        ? null
        : (await businesses())
            .where((b) => BusinessSpotter.companyKey(b.name) == key)
            .firstOrNull;
    if (at == null && key.isNotEmpty) {
      at = await business(await saveBusiness(Business(
        name: p.company.trim(),
        address: p.address,
        emailDomain: BusinessSpotter.workDomainOf(p.email),
        origin: BusinessOrigin.note,
        originNote: heard?.noteId,
        createdAt: DateTime.now(),
      )));
    }
    final adopted = Person(
      name: p.name,
      company: at?.name ?? p.company,
      role: p.role,
      phone: p.phone,
      email: p.email,
      address: p.address,
      businessId: at?.id,
      phoneContactId: p.phoneContactId,
      pushed: p.pushed,
      origin: PersonOrigin.phone,
      heard: heard,
    );
    return (await person(await savePerson(adopted)))!;
  }

  Future<void> linkTasks(String noteId, List<PulledTask> tasks) async {
    for (final t in tasks) {
      if (t.personId != null) await linkNote(noteId, personId: t.personId);
      if (t.businessId != null) await linkNote(noteId, businessId: t.businessId);
    }
  }

  Future<void> linkNote(String noteId, {int? personId, int? businessId}) =>
      _db.insert(
        'note_links',
        {'note_id': noteId, 'person_id': personId, 'business_id': businessId},
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );

  Future<List<String>> notesOf({int? personId, int? businessId}) async => [
        for (final row in await _db.rawQuery(
            'SELECT l.note_id FROM note_links l '
            'JOIN notes n ON n.id = l.note_id '
            'LEFT JOIN note_meta m ON m.note_id = l.note_id '
            'WHERE m.deleted_at IS NULL AND '
            '${personId != null ? 'l.person_id = ?' : 'l.business_id = ?'} '
            'ORDER BY n.created_at DESC',
            [personId ?? businessId]))
          row['note_id']! as String,
      ];

  Future<Business?> businessOfNote(String noteId) async {
    final rows = await _db.rawQuery(
        'SELECT b.* FROM note_links l JOIN businesses b ON b.id = l.business_id '
        'WHERE l.note_id = ? ORDER BY b.id LIMIT 1',
        [noteId]);
    return rows.isEmpty ? null : _business(rows.single);
  }

  static const String _visitNotes = "SELECT note_id FROM note_meta "
      "WHERE kind = 'visit' AND deleted_at IS NULL";

  Future<VisitCounts> visitCounts() async {
    final people = await _db.rawQuery(
        'SELECT person_id AS id, COUNT(DISTINCT note_id) AS n FROM note_links '
        'WHERE person_id IS NOT NULL AND note_id IN ($_visitNotes) '
        'GROUP BY person_id');
    final businesses = await _db.rawQuery(
        'SELECT b AS id, COUNT(DISTINCT note_id) AS n FROM ('
        'SELECT note_id, business_id AS b FROM note_links '
        'WHERE business_id IS NOT NULL '
        'UNION SELECT l.note_id, p.business_id FROM note_links l '
        'JOIN people p ON p.id = l.person_id WHERE p.business_id IS NOT NULL'
        ') WHERE note_id IN ($_visitNotes) GROUP BY b');
    Map<int, int> counts(List<Map<String, Object?>> rows) =>
        {for (final r in rows) r['id']! as int: r['n']! as int};
    return VisitCounts(people: counts(people), businesses: counts(businesses));
  }
}
