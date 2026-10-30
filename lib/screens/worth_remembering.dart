import 'package:flutter/material.dart';

import '../design_tokens.dart';
import '../note_models.dart';
import '../remembered.dart';
import '../widgets/parts.dart';
import '../your_day.dart';

class WorthRemembering extends StatelessWidget {
  const WorthRemembering({
    super.key,
    required this.facts,
    required this.notes,
    required this.onOpenNote,
  });

  final List<Fact> facts;
  final Map<String, NoteSummary> notes;
  final void Function(String noteId) onOpenNote;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final noteCount = {for (final f in facts) f.noteId}.length;
    return Column(
      key: const Key('worth-remembering'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: 'Worth remembering',
          trailing: 'From $noteCount note${noteCount == 1 ? '' : 's'}',
        ),
        for (final (i, f) in facts.indexed)
          Tap(
            key: ValueKey('fact-${f.id}'),
            onTap: () => onOpenNote(f.noteId),
            label: '${f.text}, from your ${_noteLabel(f)}',
            child: Container(
              padding: EdgeInsets.symmetric(vertical: t.s16),
              decoration: BoxDecoration(
                border: i == facts.length - 1
                    ? null
                    : Border(
                        bottom: BorderSide(color: t.line, width: t.hairline),
                      ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('•  ', style: t.body.copyWith(fontSize: 17)),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(f.text, style: t.body.copyWith(fontSize: 17)),
                        SizedBox(height: t.s2),
                        Text(
                          _noteLabel(f),
                          style: t.caption.copyWith(color: t.muted),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right, color: t.faint, size: 20),
                ],
              ),
            ),
          ),
      ],
    );
  }

  String _noteLabel(Fact f) {
    final note = notes[f.noteId];
    if (note == null) return '${monthDay(f.createdAt)} note';
    return '${note.title} · ${monthDay(note.createdAt)}';
  }
}
