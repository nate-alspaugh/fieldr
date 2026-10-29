import 'coverage_engine.dart';
import 'diag_log.dart';
import 'judge_model.dart';
import 'note_book.dart';
import 'note_models.dart';

abstract class NoteWriter {
  Future<void> write(NoteBook book, String noteId);
}

class NoNoteWriter implements NoteWriter {
  const NoNoteWriter();

  @override
  Future<void> write(NoteBook book, String noteId) =>
      book.writeSummary(noteId);
}

class TopicDraft {
  const TopicDraft({required this.name, required this.meaning});

  final String name;
  final String meaning;
}

abstract class TopicWriter {
  Future<TopicDraft> draft(String sentence);
}

class GemmaTopicWriter implements TopicWriter {
  GemmaTopicWriter(this._model);

  final JudgeModel _model;

  static const String template = '''
A field sales rep said one sentence about something they want to remember to cover on customer visits:
"""
{{sentence}}
"""

Turn it into a talking point. Answer with exactly two lines:
NAME: a short name of 2 to 4 words
MEANING: one sentence saying what counts as covering it''';

  @override
  Future<TopicDraft> draft(String sentence) async {
    final fallback = TopicDraft(name: _shortName(sentence), meaning: sentence);
    if (!_model.isReady || sentence.trim().isEmpty) return fallback;
    final session = await _model.openSession(maxOutputTokens: 64);
    try {
      final reply = await JudgeModel.ask(
        session,
        template.replaceAll('{{sentence}}', sentence.trim()),
      );
      DiagLog.line('FNTOPICVOICE ${reply.millis}ms '
          'raw="${Quotes.clip(reply.text)}"');
      return parse(reply.text) ?? fallback;
    } finally {
      await session.close();
    }
  }

  static TopicDraft? parse(String raw) {
    String? field(String key) {
      for (final line in raw.split('\n')) {
        final at = line.toUpperCase().indexOf('$key:');
        if (at >= 0) {
          final value = line.substring(at + key.length + 1).trim();
          if (value.isNotEmpty) return value;
        }
      }
      return null;
    }

    final name = field('NAME');
    final meaning = field('MEANING');
    if (name == null || meaning == null) return null;
    return TopicDraft(name: name, meaning: meaning);
  }

  static String _shortName(String sentence) {
    final words = sentence.trim().split(RegExp(r'\s+'));
    final head = words.take(4).join(' ');
    if (head.isEmpty) return 'New topic';
    return head[0].toUpperCase() + head.substring(1);
  }
}

typedef PulledReader = List<PulledItem> Function(CheckResult result);

List<PulledItem> noPulledItems(CheckResult result) => const [];
