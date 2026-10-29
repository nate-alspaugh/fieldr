import 'coverage_checklist.dart';
import 'coverage_engine.dart';
import 'diag_log.dart';
import 'note_book.dart';
import 'note_models.dart';

class LineEditOutcome {
  const LineEditOutcome({
    required this.rechecked,
    required this.topicsChanged,
    required this.itemsChanged,
  });

  final bool rechecked;
  final int topicsChanged;
  final int itemsChanged;
}

class TranscriptEditor {
  TranscriptEditor({
    required this.book,
    required this.engine,
    required this.engineReady,
  });

  final NoteBook book;
  final CoverageEngine engine;
  final bool Function() engineReady;

  static bool _inLine(String? quote, String line) =>
      quote != null && Quotes.verbatimFrom(quote, line) != null;

  Future<LineEditOutcome> edit(
    String noteId,
    TranscriptLine line,
    String text,
  ) async {
    final before = await book.detail(noteId);
    await book.editLine(noteId, line.index, text);
    final after = await book.detail(noteId);
    if (before == null || after == null) {
      return const LineEditOutcome(
        rechecked: false,
        topicsChanged: 0,
        itemsChanged: 0,
      );
    }
    final old = line.text;
    final topics = [
      for (final (i, t) in before.topics.indexed)
        if (_inLine(t.quote, old)) (i, t),
    ];
    var topicsChanged = 0;
    final rechecked = topics.isNotEmpty && engineReady();
    if (rechecked) {
      final lists = await book.lists();
      final list = lists.where((l) => l.id == after.listId).firstOrNull;
      final items = [
        for (final (_, t) in topics)
          ChecklistItem(
            label: t.name,
            criteria: list?.topics
                    .where((x) => x.id == t.topicId)
                    .firstOrNull
                    ?.meaning ??
                t.name,
          ),
      ];
      await engine.begin(items);
      final result = await engine.check(after.transcript, items);
      await engine.end();
      for (final (position, t) in topics) {
        final hit = result.hits.where((h) => h.label == t.name).firstOrNull;
        if (hit?.quote == t.quote) continue;
        await book.updateTopicHit(
          noteId,
          position,
          covered: hit != null,
          quote: hit?.quote,
          atMs: hit == null ? null : t.atMs,
        );
        topicsChanged++;
      }
    }
    var itemsChanged = 0;
    for (final item in before.livePulled) {
      if (!_inLine(item.quote, old) || _inLine(item.quote, text)) continue;
      await book.updateItem(item.copyWith(quote: text.trim()));
      itemsChanged++;
    }
    DiagLog.line('FNEDIT note=$noteId line=${line.index} '
        'rechecked=$rechecked topics=$topicsChanged items=$itemsChanged');
    return LineEditOutcome(
      rechecked: rechecked,
      topicsChanged: topicsChanged,
      itemsChanged: itemsChanged,
    );
  }
}
