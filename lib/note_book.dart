import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

import 'checklist_source.dart';
import 'coverage_checklist.dart';
import 'directory.dart';
import 'entry_archive.dart';
import 'live_tasks.dart';
import 'note_models.dart';
import 'profile.dart';
import 'remembered.dart';
import 'spoken_timeline.dart';
import 'task_store.dart';
import 'tasks.dart';
import 'your_day.dart';

enum EntryFilter { all, visits, quick, openItems }

enum DownloadChoice { now, later }

class NoteBook extends ChangeNotifier {
  NoteBook(this.archive);

  final EntryArchive archive;

  static const String promptVersion = 'reread-v1';

  Database get _db => archive.database;

  int _ids = 0;

  String _newId(String prefix) =>
      '$prefix-${DateTime.now().toUtc().microsecondsSinceEpoch}-${_ids++}';

  Future<String?> _profile(String key) async {
    final rows = await _db.query('profile', where: 'key = ?', whereArgs: [key]);
    return rows.isEmpty ? null : rows.single['value']! as String;
  }

  Future<void> _setProfile(String key, String value) async {
    await _db.insert(
      'profile',
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    notifyListeners();
  }

  Future<String?> repName() => _profile('name');

  Future<void> setRepName(String name) => _setProfile('name', name.trim());

  Future<String> workDomain() async => await _profile('work_domain') ?? '';

  Future<void> setWorkDomain(String domain) => _setProfile(
      'work_domain', domain.trim().toLowerCase().replaceFirst('@', ''));

  Future<Profile> profile() async {
    final v = {
      for (final r in await _db.query('profile'))
        r['key']! as String: r['value']! as String,
    };
    return Profile(
      name: v['name'] ?? '',
      signOff: v['sign_off'] ?? '',
      workDomain: v['work_domain'] ?? '',
      startLabel: v['start_label'] ?? '',
      hasStartSpot: double.tryParse(v['start_lat'] ?? '') != null,
      hours: WorkHours(
        start: ClockTime.parse(v['work_start'] ?? '') ?? WorkHours.defaultStart,
        end: ClockTime.parse(v['work_end'] ?? '') ?? WorkHours.defaultEnd,
      ),
    );
  }

  Future<void> saveProfile(Profile profile) async {
    await _db.transaction((txn) async {
      for (final (key, value) in [
        ('name', profile.name.trim()),
        ('sign_off', profile.signOff.trim()),
        ('work_domain', Profile.cleanDomain(profile.workDomain)),
        ('work_start', profile.hours.start.toString()),
        ('work_end', profile.hours.end.toString()),
      ]) {
        await txn.insert(
          'profile',
          {'key': key, 'value': value},
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });
    notifyListeners();
  }

  Future<void> setStart(String label, {StartPlace? spot}) async {
    if (spot != null) {
      await archive.remembered.setStartPlace(
        StartPlace(lat: spot.lat, lng: spot.lng, label: label.trim()),
      );
    } else {
      await _db.transaction((txn) async {
        await txn.delete(
          'profile',
          where: 'key IN (?, ?)',
          whereArgs: ['start_lat', 'start_lng'],
        );
        await txn.insert(
          'profile',
          {'key': 'start_label', 'value': label.trim()},
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      });
    }
    notifyListeners();
  }
  Future<String?> csvMatch(String signature) => _profile('csv:$signature');

  Future<void> setCsvMatch(String signature, String match) =>
      _setProfile('csv:$signature', match);

  Future<bool> askAboutNewBusinesses() async =>
      await _profile('ask_new_businesses') != 'no';

  Future<void> setAskAboutNewBusinesses(bool ask) =>
      _setProfile('ask_new_businesses', ask ? 'yes' : 'no');

  void changed() => notifyListeners();

  Future<bool> setupDone() async => await _profile('setup_done') == 'yes';

  Future<void> markSetupDone() => _setProfile('setup_done', 'yes');

  Future<DownloadChoice?> downloadChoice() async {
    final v = await _profile('download');
    return v == null ? null : DownloadChoice.values.byName(v);
  }

  Future<void> setDownloadChoice(DownloadChoice choice) =>
      _setProfile('download', choice.name);

  Future<DateTime?> lastBackup() async {
    final v = int.tryParse(await _profile('last_backup_at') ?? '');
    return v == null ? null : DateTime.fromMillisecondsSinceEpoch(v);
  }

  Future<void> setLastBackup(DateTime at) =>
      _setProfile('last_backup_at', '${at.millisecondsSinceEpoch}');

  Future<int> storedBytes() async =>
      Sqflite.firstIntValue(
        await _db.rawQuery('SELECT COALESCE(SUM(bytes), 0) FROM note_files'),
      ) ??
      0;

  void restored() => notifyListeners();

  Future<void> ensureSeeded({CoverageChecklist? legacy}) async {
    final count = Sqflite.firstIntValue(
          await _db.rawQuery('SELECT COUNT(*) FROM lists'),
        ) ??
        0;
    if (count > 0) return;
    final seed = legacy ?? (await const BuiltInChecklistSource().load()).first;
    final topics = [
      for (final item in seed.items)
        if (!item.isBlank)
          Topic(
            id: _newId('topic'),
            name: item.label,
            meaning: item.criteria,
            examples: item.examples,
          ),
    ];
    await saveList(
      TalkingPointList(
        id: _newId('list'),
        name: 'Fleet visits',
        isDefault: true,
        topics: topics,
      ),
    );
  }

  Future<List<TalkingPointList>> lists() async {
    final listRows = await _db.query('lists', orderBy: 'position, created_at');
    final topicRows = await _db.query('topics', orderBy: 'position');
    return [
      for (final row in listRows)
        TalkingPointList(
          id: row['id']! as String,
          name: row['name']! as String,
          isDefault: row['is_default'] == 1,
          topics: [
            for (final t in topicRows)
              if (t['list_id'] == row['id']) _topicFrom(t),
          ],
        ),
    ];
  }

  Future<TalkingPointList?> defaultList() async {
    final all = await lists();
    return all.where((l) => l.isDefault).firstOrNull ?? all.firstOrNull;
  }

  TalkingPointList newList() => TalkingPointList(
        id: _newId('list'),
        name: '',
        isDefault: false,
        topics: const [],
      );

  Topic newTopic({required String name, required String meaning}) =>
      Topic(id: _newId('topic'), name: name, meaning: meaning);

  Future<void> saveList(TalkingPointList list) async {
    await _db.transaction((txn) async {
      final existing = await txn.query(
        'lists',
        columns: ['position', 'created_at'],
        where: 'id = ?',
        whereArgs: [list.id],
      );
      final position = existing.isNotEmpty
          ? existing.single['position']! as int
          : (Sqflite.firstIntValue(
                await txn.rawQuery('SELECT COUNT(*) FROM lists'),
              ) ??
              0);
      if (list.isDefault) {
        await txn.update('lists', {'is_default': 0});
      }
      await txn.insert(
        'lists',
        {
          'id': list.id,
          'name': list.name.trim(),
          'is_default': list.isDefault ? 1 : 0,
          'position': position,
          'created_at': existing.isNotEmpty
              ? existing.single['created_at']! as int
              : DateTime.now().millisecondsSinceEpoch,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await txn.delete('topics', where: 'list_id = ?', whereArgs: [list.id]);
      for (final (i, topic) in list.topics.indexed) {
        await txn.insert('topics', {
          'id': topic.id,
          'list_id': list.id,
          'position': i,
          'name': topic.name.trim(),
          'meaning': topic.meaning.trim(),
          'examples': topic.examples,
          'scope_kind': topic.scope?.kind.name,
          'scope_name': topic.scope?.name,
        });
      }
    });
    notifyListeners();
  }

  Future<void> deleteList(String id) async {
    await _db.transaction((txn) async {
      await txn.delete('topics', where: 'list_id = ?', whereArgs: [id]);
      await txn.delete('lists', where: 'id = ?', whereArgs: [id]);
      final anyDefault = Sqflite.firstIntValue(
            await txn.rawQuery('SELECT COUNT(*) FROM lists WHERE is_default = 1'),
          ) ??
          0;
      if (anyDefault == 0) {
        await txn.rawUpdate(
          'UPDATE lists SET is_default = 1 WHERE id = '
          '(SELECT id FROM lists ORDER BY position LIMIT 1)',
        );
      }
    });
    notifyListeners();
  }

  Topic _topicFrom(Map<String, Object?> row) {
    final kind = row['scope_kind'] as String?;
    final name = row['scope_name'] as String?;
    return Topic(
      id: row['id']! as String,
      name: row['name']! as String,
      meaning: row['meaning']! as String,
      examples: row['examples']! as String,
      scope: kind == null || name == null
          ? null
          : TopicScope(ScopeKind.values.byName(kind), name),
    );
  }

  Future<void> saveRecorded({
    required String noteId,
    required TalkingPointList? list,
    required int durationMs,
    required String transcript,
    required List<TopicResult> topics,
    required List<PulledItem> pulled,
  }) async {
    final kind = pulled.any((p) => p.kind == PulledKind.company && !p.undone)
        ? NoteKind.visit
        : NoteKind.quick;
    await _db.transaction((txn) async {
      await txn.insert('note_meta', {
        'note_id': noteId,
        'list_id': list?.id,
        'list_name': list?.name,
        'kind': kind.name,
        'duration_ms': durationMs,
        'transcript': transcript,
        'summary_state': SummaryState.writing.name,
      });
      for (final (i, topic) in topics.indexed) {
        await txn.insert('note_topics', {
          'note_id': noteId,
          'position': i,
          'topic_id': topic.topicId,
          'name': topic.name,
          'covered': topic.covered ? 1 : 0,
          'quote': topic.quote,
          'at_ms': topic.atMs,
        });
      }
      for (final (i, item) in pulled.indexed) {
        await txn.insert('pulled_items', _itemRow(noteId, i, item));
      }
    });
    notifyListeners();
  }

  Map<String, Object?> _itemRow(String noteId, int position, PulledItem item) =>
      {
        'id': item.id,
        'note_id': noteId,
        'position': position,
        'kind': item.kind.name,
        'title': item.title,
        'detail': item.detail,
        'quote': item.quote,
        'at_ms': item.atMs,
        'check_this': item.checkThis ? 1 : 0,
        'choices': jsonEncode(item.choices),
        'fields': jsonEncode(item.fields),
        'undone_at': item.undone ? DateTime.now().millisecondsSinceEpoch : null,
      };

  Future<void> writeSummary(
    String noteId, {
    String? title,
    List<String>? bullets,
  }) async {
    await _db.update(
      'note_meta',
      {
        'ai_title': ?title,
        if (bullets != null) 'ai_bullets': jsonEncode(bullets),
        'summary_state': bullets == null && title == null
            ? SummaryState.none.name
            : SummaryState.written.name,
      },
      where: 'note_id = ?',
      whereArgs: [noteId],
    );
    notifyListeners();
  }

  Future<void> rename(String noteId, String title) async {
    await _db.update(
      'note_meta',
      {'rep_title': title.trim()},
      where: 'note_id = ?',
      whereArgs: [noteId],
    );
    notifyListeners();
  }

  Future<void> editBullets(String noteId, List<String> bullets) async {
    await _db.update(
      'note_meta',
      {
        'rep_bullets': jsonEncode([
          for (final b in bullets)
            if (b.trim().isNotEmpty) b.trim(),
        ]),
      },
      where: 'note_id = ?',
      whereArgs: [noteId],
    );
    notifyListeners();
  }

  Future<void> setTopicCovered(String noteId, int position, bool? covered) async {
    await _db.update(
      'note_topics',
      {'rep_covered': covered == null ? null : (covered ? 1 : 0)},
      where: 'note_id = ? AND position = ?',
      whereArgs: [noteId, position],
    );
    notifyListeners();
  }

  Future<void> updateTopicHit(
    String noteId,
    int position, {
    required bool covered,
    String? quote,
    int? atMs,
  }) async {
    await _db.update(
      'note_topics',
      {'covered': covered ? 1 : 0, 'quote': quote, 'at_ms': atMs},
      where: 'note_id = ? AND position = ?',
      whereArgs: [noteId, position],
    );
    notifyListeners();
  }

  Future<void> addPulled(String noteId, List<PulledItem> items) async {
    if (items.isEmpty) return;
    await _db.transaction((txn) async {
      final start = Sqflite.firstIntValue(
            await txn.rawQuery(
              'SELECT COUNT(*) FROM pulled_items WHERE note_id = ?',
              [noteId],
            ),
          ) ??
          0;
      for (final (i, item) in items.indexed) {
        await txn.insert('pulled_items', _itemRow(noteId, start + i, item));
      }
    });
    notifyListeners();
  }

  Future<void> updateItem(PulledItem item) async {
    await _db.update(
      'pulled_items',
      {
        'title': item.title,
        'detail': item.detail,
        'quote': item.quote,
        'check_this': item.checkThis ? 1 : 0,
        'choices': jsonEncode(item.choices),
        'fields': jsonEncode(item.fields),
      },
      where: 'id = ?',
      whereArgs: [item.id],
    );
    notifyListeners();
  }

  static String companyItemId(int businessId, String noteId) =>
      'company-$businessId-$noteId';

  Future<void> noteCompany(
    String noteId, {
    int? businessId,
    String? newName,
  }) async {
    final directory = archive.directory;
    final madeHere = businessId != null &&
        (await directory.business(businessId))?.originNote == noteId;
    final added = businessId == null || madeHere;
    final id = businessId ??
        await directory.saveBusiness(Business(
          name: newName!.trim(),
          origin: BusinessOrigin.note,
          originNote: noteId,
          createdAt: DateTime.now(),
        ));
    final business = (await directory.business(id))!;
    await directory.linkNote(noteId, businessId: id);
    await _ensureMeta(_db, noteId);
    await _db.update('note_meta', {'kind': NoteKind.visit.name},
        where: 'note_id = ?', whereArgs: [noteId]);
    await addPulled(noteId, [
      PulledItem(
        id: companyItemId(id, noteId),
        kind: PulledKind.company,
        title: business.name,
        detail: added ? 'New in your Directory' : 'In your Directory',
        fields: {'business_id': '$id', if (added) 'added': 'yes'},
      ),
    ]);
  }

  Future<void> _undoCompany(PulledItem item, String noteId) async {
    final id = int.tryParse(item.fields['business_id'] ?? '');
    if (id == null) return;
    final business = await archive.directory.business(id);
    if (item.fields['added'] == 'yes' && business?.originNote == noteId) {
      await archive.directory.removeBusiness(id);
    } else {
      await _db.delete('note_links',
          where: 'note_id = ? AND business_id = ?', whereArgs: [noteId, id]);
    }
  }

  Future<void> undoItem(String noteId, PulledItem item) async {
    if (item.kind == PulledKind.company) await _undoCompany(item, noteId);
    final now = DateTime.now().millisecondsSinceEpoch;
    await _db.transaction((txn) async {
      await txn.update(
        'pulled_items',
        {'undone_at': now},
        where: 'id = ?',
        whereArgs: [item.id],
      );
      await txn.insert('undo_log', {
        'note_id': noteId,
        'item_kind': item.kind.name,
        'item_title': item.title,
        'quote': item.quote,
        'at_ms': item.atMs,
        'undone_at': now,
        'prompt_version': promptVersion,
      });
      final taskId = LiveTasks.taskIdOf(item);
      if (taskId != null) {
        await TaskStore.setStatus(txn, taskId, TaskStatus.dismissed);
      }
    });
    notifyListeners();
  }

  Future<void> restoreItem(PulledItem item) async {
    final noteId = (await _db.query('pulled_items',
            columns: ['note_id'], where: 'id = ?', whereArgs: [item.id]))
        .firstOrNull?['note_id'] as String?;
    final businessId = int.tryParse(item.fields['business_id'] ?? '');
    if (noteId != null && businessId != null) {
      final directory = archive.directory;
      var id = businessId;
      if (await directory.business(id) == null) {
        id = await directory.saveBusiness(Business(
          name: item.title,
          origin: BusinessOrigin.note,
          originNote: noteId,
          createdAt: DateTime.now(),
        ));
        await _db.update(
          'pulled_items',
          {'fields': jsonEncode({...item.fields, 'business_id': '$id'})},
          where: 'id = ?',
          whereArgs: [item.id],
        );
      }
      await directory.linkNote(noteId, businessId: id);
    }
    await _db.transaction((txn) async {
      await txn.update(
        'pulled_items',
        {'undone_at': null},
        where: 'id = ?',
        whereArgs: [item.id],
      );
      final taskId = LiveTasks.taskIdOf(item);
      if (taskId != null) {
        await TaskStore.setStatus(txn, taskId, TaskStatus.open);
      }
    });
    notifyListeners();
  }

  TaskStore get tasks => archive.tasks;

  Future<void> addTask(PulledTask task) async {
    await tasks.add(task);
    notifyListeners();
  }

  Future<void> tickTask(int taskId) async {
    await tasks.markDone(taskId, DoneHow.tick);
    notifyListeners();
  }

  Future<void> completeVisit(int taskId, String noteId) async {
    await tasks.markDone(taskId, DoneHow.visitRecorded, noteId: noteId);
    notifyListeners();
  }

  Future<void> reopenTask(int taskId) async {
    await tasks.reopen(taskId);
    notifyListeners();
  }

  Future<void> dismissTask(int taskId) async {
    await TaskStore.setStatus(_db, taskId, TaskStatus.dismissed);
    notifyListeners();
  }

  Future<void> moveTask(
    int taskId,
    DateTime day, {
    required TimeBucket bucket,
    required ClockTime? at,
  }) async {
    await tasks.moveTo(taskId, day, bucket: bucket, at: at);
    notifyListeners();
  }

  Future<void> setTaskNotes(int taskId, String notes) async {
    await tasks.setNotes(taskId, notes);
    notifyListeners();
  }

  Future<void> saveDraft(int taskId, TaskDraft? draft) async {
    await tasks.saveDraft(taskId, draft);
    notifyListeners();
  }

  Future<void> saveOrder(int taskId, OrderForm order) async {
    await tasks.saveOrder(taskId, order);
    notifyListeners();
  }

  Future<void> handedOff(int taskId, DateTime at) async {
    await tasks.setHandedOff(taskId, at);
    notifyListeners();
  }

  Future<void> notSentYet(int taskId) async {
    await tasks.setHandedOff(taskId, null);
    notifyListeners();
  }

  Future<void> finishTask(int taskId, DoneHow how) async {
    await tasks.markDone(taskId, how);
    notifyListeners();
  }

  Future<void> messageInstead(int taskId, Channel channel) async {
    await tasks.switchToMessage(taskId, channel);
    notifyListeners();
  }

  Future<Set<StartStep>> startSteps() async {
    final latched = {
      for (final name in (await _profile('started') ?? '').split(','))
        if (name.isNotEmpty) StartStep.values.byName(name),
    };
    Future<bool> any(String sql) async =>
        (await _db.rawQuery('$sql LIMIT 1')).isNotEmpty;
    final now = {
      ...latched,
      if (await any("SELECT 1 FROM tasks WHERE kind IN ('visit', 'call', 'message')"))
        StartStep.added,
      if (await any('SELECT 1 FROM tasks WHERE list_id IS NOT NULL'))
        StartStep.points,
      if (await any('SELECT 1 FROM note_topics WHERE covered = 1'))
        StartStep.spoken,
    };
    if (now.length > latched.length) {
      await _setProfile('started', [for (final s in now) s.name].join(','));
    }
    return now;
  }

  Future<List<Map<String, Object?>>> undoLog() =>
      _db.query('undo_log', orderBy: 'id');

  Future<void> deleteNote(String noteId, {required bool withTasks}) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await _db.transaction((txn) async {
      await _ensureMeta(txn, noteId);
      await txn.update(
        'note_meta',
        {'deleted_at': now},
        where: 'note_id = ?',
        whereArgs: [noteId],
      );
      if (withTasks) {
        final kinds = [
          for (final k in PulledKind.values)
            if (k.isTask) k.name,
        ];
        await txn.update(
          'pulled_items',
          {'undone_at': now},
          where: 'note_id = ? AND undone_at IS NULL AND kind IN '
              '(${List.filled(kinds.length, '?').join(', ')})',
          whereArgs: [noteId, ...kinds],
        );
        await TaskStore.dismissFromNote(txn, noteId);
      }
    });
    notifyListeners();
  }

  Future<void> _ensureMeta(DatabaseExecutor db, String noteId) async {
    final have = await db.query(
      'note_meta',
      columns: ['note_id'],
      where: 'note_id = ?',
      whereArgs: [noteId],
    );
    if (have.isNotEmpty) return;
    final words = await archive.sentencesOf(noteId);
    final notes = await archive.notes();
    final note = notes.where((n) => n.id == noteId).firstOrNull;
    await db.insert('note_meta', {
      'note_id': noteId,
      'kind': NoteKind.quick.name,
      'duration_ms': ((note?.audioSeconds ?? 0) * 1000).round(),
      'transcript': [for (final s in words) s.text].join(' '),
      'summary_state': SummaryState.none.name,
    });
  }

  Future<List<NoteSummary>> summaries({
    String query = '',
    EntryFilter filter = EntryFilter.all,
  }) async {
    final notes = await archive.notes();
    final metaRows = await _db.query('note_meta');
    final meta = {for (final r in metaRows) r['note_id']! as String: r};
    final topicRows = await _db.query('note_topics');
    final itemRows = await _db.query(
      'pulled_items',
      where: 'undone_at IS NULL',
    );
    final q = query.trim().toLowerCase();
    final out = <NoteSummary>[];
    for (final note in notes) {
      final m = meta[note.id];
      if (m?['deleted_at'] != null) continue;
      final topics = [
        for (final t in topicRows)
          if (t['note_id'] == note.id) t,
      ];
      final covered = topics.where((t) {
        final rep = t['rep_covered'] as int?;
        return (rep ?? t['covered']! as int) == 1;
      }).length;
      final tasks = itemRows.where((i) {
        if (i['note_id'] != note.id) return false;
        return PulledKind.values.byName(i['kind']! as String).isTask;
      }).length;
      final kind = m == null
          ? NoteKind.quick
          : NoteKind.values.byName(m['kind']! as String);
      final title = (m?['rep_title'] as String?) ??
          (m?['ai_title'] as String?) ??
          (m == null
              ? note.title
              : (m['list_name'] == null
                  ? 'Quick note'
                  : '${m['list_name']} note'));
      final summary = NoteSummary(
        id: note.id,
        title: title,
        createdAt: note.createdAt,
        durationMs: (m?['duration_ms'] as int?) ??
            (note.audioSeconds * 1000).round(),
        kind: kind,
        listName: m?['list_name'] as String?,
        covered: covered,
        total: topics.length,
        taskCount: tasks,
      );
      final keep = switch (filter) {
        EntryFilter.all => true,
        EntryFilter.visits => kind == NoteKind.visit,
        EntryFilter.quick => kind == NoteKind.quick,
        EntryFilter.openItems => tasks > 0,
      };
      if (!keep) continue;
      if (q.isNotEmpty) {
        final haystack = [
          title,
          m?['transcript'] as String? ?? '',
          m?['list_name'] as String? ?? '',
        ].join(' ').toLowerCase();
        if (!haystack.contains(q)) continue;
      }
      out.add(summary);
    }
    return out;
  }

  Future<NoteDetail?> detail(String noteId) async {
    final notes = await archive.notes();
    final note = notes.where((n) => n.id == noteId).firstOrNull;
    if (note == null) return null;
    final metaRows = await _db.query(
      'note_meta',
      where: 'note_id = ?',
      whereArgs: [noteId],
    );
    final m = metaRows.firstOrNull;
    final topicRows = await _db.query(
      'note_topics',
      where: 'note_id = ?',
      whereArgs: [noteId],
      orderBy: 'position',
    );
    final itemRows = await _db.query(
      'pulled_items',
      where: 'note_id = ?',
      whereArgs: [noteId],
      orderBy: 'position',
    );
    final transcript = m?['transcript'] as String? ??
        [for (final s in await archive.sentencesOf(noteId)) s.text].join(' ');
    return NoteDetail(
      note: note,
      kind: m == null
          ? NoteKind.quick
          : NoteKind.values.byName(m['kind']! as String),
      durationMs:
          (m?['duration_ms'] as int?) ?? (note.audioSeconds * 1000).round(),
      listId: m?['list_id'] as String?,
      listName: m?['list_name'] as String?,
      aiTitle: m == null ? note.title : m['ai_title'] as String?,
      repTitle: m?['rep_title'] as String?,
      aiBullets: _strings(m?['ai_bullets']),
      repBullets: m?['rep_bullets'] == null ? null : _strings(m!['rep_bullets']),
      summaryState: m == null
          ? SummaryState.none
          : SummaryState.values.byName(m['summary_state']! as String),
      topics: [
        for (final t in topicRows)
          TopicResult(
            topicId: t['topic_id'] as String?,
            name: t['name']! as String,
            covered: t['covered'] == 1,
            quote: t['quote'] as String?,
            atMs: t['at_ms'] as int?,
            repCovered: t['rep_covered'] == null ? null : t['rep_covered'] == 1,
          ),
      ],
      pulled: [for (final r in itemRows) _itemFrom(r)],
      transcript: transcript,
    );
  }

  static List<String> _strings(Object? raw) => raw == null
      ? const []
      : [for (final s in jsonDecode(raw as String) as List) s as String];

  PulledItem _itemFrom(Map<String, Object?> r) => PulledItem(
        id: r['id']! as String,
        kind: PulledKind.values.byName(r['kind']! as String),
        title: r['title']! as String,
        detail: r['detail']! as String,
        quote: r['quote'] as String?,
        atMs: r['at_ms'] as int?,
        checkThis: r['check_this'] == 1,
        choices: _strings(r['choices']),
        fields: {
          for (final e
              in (jsonDecode(r['fields']! as String) as Map).entries)
            e.key as String: e.value as String,
        },
        undone: r['undone_at'] != null,
      );

  Future<List<TranscriptLine>> lines(String noteId) async {
    final edits = {
      for (final r in await _db.query(
        'transcript_edits',
        where: 'note_id = ?',
        whereArgs: [noteId],
      ))
        r['line']! as int: r['text']! as String,
    };
    final out = <TranscriptLine>[];
    final sources = [
      (EntryArchive.audioFile, null, null),
      for (final f in await _followUps(noteId))
        (f, f.replaceFirst('.wav', '-sentences.json'),
            f.replaceFirst('.wav', '-words.json')),
    ];
    for (final (audio, sentencesFile, wordsFile) in sources) {
      final sentences =
          await archive.sentencesOf(noteId, file: sentencesFile);
      final words = await archive.wordsOf(noteId, file: wordsFile);
      for (final (i, start) in lineStarts(sentences, words).indexed) {
        final index = out.length;
        out.add(TranscriptLine(
          index: index,
          startMs: start,
          heard: sentences[i].text,
          text: edits[index] ?? sentences[i].text,
          source: audio,
        ));
      }
    }
    return out;
  }

  Future<List<String>> _followUps(String noteId) async {
    final rows = await _db.query(
      'note_files',
      columns: ['name'],
      where: 'note_id = ? AND name LIKE ?',
      whereArgs: [noteId, 'followup-%.wav'],
      orderBy: 'name',
    );
    return [for (final r in rows) r['name']! as String];
  }

  @visibleForTesting
  static List<int> lineStarts(List<Spoken> sentences, List<SpokenWord> words) {
    final starts = <int>[];
    var cursor = 0;
    var previousEnd = 0;
    for (final sentence in sentences) {
      final endMs = (sentence.atSec * 1000).round();
      final count = sentence.text.trim().isEmpty
          ? 0
          : sentence.text.trim().split(RegExp(r'\s+')).length;
      final fromWords =
          cursor < words.length ? words[cursor].startMs : null;
      final start = fromWords == null || fromWords > endMs
          ? previousEnd
          : fromWords;
      starts.add(start);
      cursor += count;
      previousEnd = endMs;
    }
    return starts;
  }

  Future<void> polishLines(String noteId, Map<int, String> updates) async {
    if (updates.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    await _db.transaction((txn) async {
      for (final entry in updates.entries) {
        final cleaned = entry.value.trim();
        if (cleaned.isEmpty) continue;
        await txn.insert(
          'transcript_edits',
          {
            'note_id': noteId,
            'line': entry.key,
            'text': cleaned,
            'edited_at': now,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });
    final all = await lines(noteId);
    await _db.update(
      'note_meta',
      {'transcript': [for (final l in all) l.text].join(' ')},
      where: 'note_id = ?',
      whereArgs: [noteId],
    );
    notifyListeners();
  }

  Future<void> editLine(String noteId, int line, String text) async {
    await _db.insert(
      'transcript_edits',
      {
        'note_id': noteId,
        'line': line,
        'text': text.trim(),
        'edited_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    final all = await lines(noteId);
    await _db.update(
      'note_meta',
      {'transcript': [for (final l in all) l.text].join(' ')},
      where: 'note_id = ?',
      whereArgs: [noteId],
    );
    notifyListeners();
  }

  Future<void> appendTranscript(String noteId, String more) async {
    final rows = await _db.query(
      'note_meta',
      columns: ['transcript'],
      where: 'note_id = ?',
      whereArgs: [noteId],
    );
    if (rows.isEmpty) return;
    final now = rows.single['transcript']! as String;
    await _db.update(
      'note_meta',
      {'transcript': now.isEmpty ? more : '$now $more'},
      where: 'note_id = ?',
      whereArgs: [noteId],
    );
    notifyListeners();
  }
}
