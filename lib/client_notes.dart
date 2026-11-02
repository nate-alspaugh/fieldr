import 'clients.dart';
import 'note_book.dart';
import 'note_models.dart';

class ClientNotes {
  ClientNotes._(this._byBusiness, this._byPerson);

  final Map<int, List<NoteSummary>> _byBusiness;
  final Map<int, List<NoteSummary>> _byPerson;

  List<NoteSummary> ofBusiness(int? id) =>
      id == null ? const [] : _byBusiness[id] ?? const [];

  List<NoteSummary> ofPerson(int? id) =>
      id == null ? const [] : _byPerson[id] ?? const [];

  Set<int> get businessesWithNotes => _byBusiness.keys.toSet();

  NoteSummary? lastBefore(int businessId, DateTime before) => ofBusiness(
        businessId,
      ).where((n) => n.createdAt.isBefore(before)).firstOrNull;

  static Future<ClientNotes> load(NoteBook book, ClientIndex clients) async {
    final db = book.archive.database;
    final notes = {for (final n in await book.summaries()) n.id: n};
    final business = <int, Set<String>>{};
    final person = <int, Set<String>>{};
    void add(int? personId, int? businessId, String noteId) {
      if (!notes.containsKey(noteId)) return;
      if (personId != null) {
        person.putIfAbsent(personId, () => {}).add(noteId);
        final b = clients.businessOfPerson(clients.person(personId));
        if (b?.id != null) business.putIfAbsent(b!.id!, () => {}).add(noteId);
      }
      if (businessId != null) {
        business.putIfAbsent(businessId, () => {}).add(noteId);
      }
    }

    for (final row in await db.query('note_links')) {
      add(row['person_id'] as int?, row['business_id'] as int?,
          row['note_id']! as String);
    }
    for (final row in await db.rawQuery(
        "SELECT person_id, business_id, done_note FROM tasks "
        "WHERE kind = 'visit' AND done_note IS NOT NULL")) {
      add(row['person_id'] as int?, row['business_id'] as int?,
          row['done_note']! as String);
    }
    for (final row in await db.rawQuery(
        'SELECT s.note_id, t.person_id, t.business_id FROM task_sources s '
        'JOIN tasks t ON t.id = s.task_id')) {
      add(row['person_id'] as int?, row['business_id'] as int?,
          row['note_id']! as String);
    }
    for (final row in await db.query('facts',
        columns: ['note_id', 'person_id', 'business_id'])) {
      add(row['person_id'] as int?, row['business_id'] as int?,
          row['note_id']! as String);
    }
    for (final row in await db.query('pulled_items',
        columns: ['note_id', 'title'],
        where: "kind = 'company' AND undone_at IS NULL")) {
      add(null, clients.named(row['title']! as String)?.id,
          row['note_id']! as String);
    }
    List<NoteSummary> newestFirst(Set<String> ids) =>
        [for (final id in ids) notes[id]!]
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return ClientNotes._(
      {for (final e in business.entries) e.key: newestFirst(e.value)},
      {for (final e in person.entries) e.key: newestFirst(e.value)},
    );
  }
}
