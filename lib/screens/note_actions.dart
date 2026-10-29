import 'package:flutter/material.dart';

import '../app_services.dart';
import '../design_tokens.dart';
import '../note_models.dart';
import '../widgets/parts.dart';

enum _NoteAction { rename, delete }

Future<void> showNoteMenu(
  BuildContext context,
  NoteDetail detail, {
  bool popOnDelete = true,
}) =>
    noteMenu(
      context,
      noteId: detail.note.id,
      title: detail.title,
      taskCount: detail.taskCount,
      popOnDelete: popOnDelete,
    );

Future<void> noteMenu(
  BuildContext context, {
  required String noteId,
  required String title,
  required int taskCount,
  bool popOnDelete = false,
}) async {
  final action = await showSheet<_NoteAction>(
    context,
    (c) {
      final t = Tokens.of(c);
      Widget row(IconData icon, String label, _NoteAction value, {Color? color}) =>
          Tap(
            onTap: () => Navigator.of(c).pop(value),
            label: label,
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: t.s16),
              child: Row(
                children: [
                  Icon(icon, color: color ?? t.ink),
                  SizedBox(width: t.s16),
                  Text(label, style: t.rowTitle.copyWith(color: color)),
                ],
              ),
            ),
          );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: t.sectionTitle),
          SizedBox(height: t.s8),
          row(Icons.edit_outlined, 'Rename', _NoteAction.rename),
          row(Icons.delete_outline, 'Delete', _NoteAction.delete, color: t.live),
        ],
      );
    },
  );
  if (action == null || !context.mounted) return;
  switch (action) {
    case _NoteAction.rename:
      await renameNote(context, noteId: noteId, title: title);
    case _NoteAction.delete:
      final deleted = await deleteNote(
        context,
        noteId: noteId,
        taskCount: taskCount,
      );
      if (deleted && popOnDelete && context.mounted) {
        Navigator.of(context).pop();
      }
  }
}

Future<void> renameNote(
  BuildContext context, {
  required String noteId,
  required String title,
}) async {
  final book = Services.of(context).book;
  final text = await askText(
    context,
    title: 'Rename note',
    initial: title,
  );
  if (text == null || text.trim().isEmpty) return;
  await book.rename(noteId, text);
}

enum _DeleteChoice { cancel, keepTasks, withTasks }

Future<bool> deleteNote(
  BuildContext context, {
  required String noteId,
  required int taskCount,
}) async {
  final book = Services.of(context).book;
  final choice = await showDialog<_DeleteChoice>(
    context: context,
    builder: (c) {
      final t = Tokens.of(c);
      return AlertDialog(
        title: const Text('Delete this note?'),
        content: Text(
          taskCount == 0
              ? 'It will be removed from Entries.'
              : 'It has $taskCount ${taskCount == 1 ? 'task' : 'tasks'}. '
                  'Delete ${taskCount == 1 ? 'it' : 'them'} too, or keep '
                  '${taskCount == 1 ? 'it' : 'them'}?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(c).pop(_DeleteChoice.cancel),
            child: const Text('Cancel'),
          ),
          if (taskCount > 0)
            TextButton(
              key: const Key('delete-keep-tasks'),
              onPressed: () => Navigator.of(c).pop(_DeleteChoice.keepTasks),
              child: const Text('Keep tasks'),
            ),
          TextButton(
            key: const Key('delete-with-tasks'),
            style: TextButton.styleFrom(foregroundColor: t.live),
            onPressed: () => Navigator.of(c).pop(_DeleteChoice.withTasks),
            child: Text(taskCount > 0 ? 'Delete tasks too' : 'Delete'),
          ),
        ],
      );
    },
  );
  if (choice == null || choice == _DeleteChoice.cancel) return false;
  await book.deleteNote(noteId, withTasks: choice == _DeleteChoice.withTasks);
  return true;
}
