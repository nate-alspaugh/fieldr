import 'package:sqflite/sqflite.dart';

class NoteBookSchema {
  NoteBookSchema._();

  static void create(Batch batch) {
    batch
      ..execute('CREATE TABLE profile ('
          'key TEXT PRIMARY KEY, '
          'value TEXT NOT NULL)')
      ..execute('CREATE TABLE lists ('
          'id TEXT PRIMARY KEY, '
          'name TEXT NOT NULL, '
          'is_default INTEGER NOT NULL DEFAULT 0, '
          'position INTEGER NOT NULL, '
          'created_at INTEGER NOT NULL)')
      ..execute('CREATE TABLE topics ('
          'id TEXT PRIMARY KEY, '
          'list_id TEXT NOT NULL REFERENCES lists (id) ON DELETE CASCADE, '
          'position INTEGER NOT NULL, '
          'name TEXT NOT NULL, '
          'meaning TEXT NOT NULL, '
          'examples TEXT NOT NULL DEFAULT \'\', '
          'scope_kind TEXT, '
          'scope_name TEXT)')
      ..execute('CREATE TABLE note_meta ('
          'note_id TEXT PRIMARY KEY REFERENCES notes (id), '
          'list_id TEXT, '
          'list_name TEXT, '
          'kind TEXT NOT NULL, '
          'duration_ms INTEGER NOT NULL, '
          'transcript TEXT NOT NULL, '
          'ai_title TEXT, '
          'rep_title TEXT, '
          'ai_bullets TEXT, '
          'rep_bullets TEXT, '
          'summary_state TEXT NOT NULL, '
          'deleted_at INTEGER)')
      ..execute('CREATE TABLE note_topics ('
          'note_id TEXT NOT NULL REFERENCES notes (id), '
          'position INTEGER NOT NULL, '
          'topic_id TEXT, '
          'name TEXT NOT NULL, '
          'covered INTEGER NOT NULL, '
          'quote TEXT, '
          'at_ms INTEGER, '
          'rep_covered INTEGER, '
          'PRIMARY KEY (note_id, position))')
      ..execute('CREATE TABLE pulled_items ('
          'id TEXT PRIMARY KEY, '
          'note_id TEXT NOT NULL REFERENCES notes (id), '
          'position INTEGER NOT NULL, '
          'kind TEXT NOT NULL, '
          'title TEXT NOT NULL, '
          'detail TEXT NOT NULL, '
          'quote TEXT, '
          'at_ms INTEGER, '
          'check_this INTEGER NOT NULL DEFAULT 0, '
          'choices TEXT NOT NULL DEFAULT \'[]\', '
          'fields TEXT NOT NULL DEFAULT \'{}\', '
          'undone_at INTEGER)')
      ..execute('CREATE TABLE transcript_edits ('
          'note_id TEXT NOT NULL REFERENCES notes (id), '
          'line INTEGER NOT NULL, '
          'text TEXT NOT NULL, '
          'edited_at INTEGER NOT NULL, '
          'PRIMARY KEY (note_id, line))')
      ..execute('CREATE TABLE undo_log ('
          'id INTEGER PRIMARY KEY AUTOINCREMENT, '
          'note_id TEXT NOT NULL, '
          'item_kind TEXT NOT NULL, '
          'item_title TEXT NOT NULL, '
          'quote TEXT, '
          'at_ms INTEGER, '
          'undone_at INTEGER NOT NULL, '
          'prompt_version TEXT NOT NULL)');
  }
}
