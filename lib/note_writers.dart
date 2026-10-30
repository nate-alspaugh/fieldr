import 'coverage_engine.dart';
import 'diag_log.dart';
import 'judge_model.dart';
import 'note_book.dart';
import 'note_models.dart';

abstract class NoteWriter {
  Future<void> write(NoteBook book, String noteId, {String? title});
}

class NoNoteWriter implements NoteWriter {
  const NoNoteWriter();

  @override
  Future<void> write(NoteBook book, String noteId, {String? title}) =>
      book.writeSummary(noteId, title: title);
}

class GemmaNoteWriter implements NoteWriter {
  GemmaNoteWriter(this._judge);

  final Judge _judge;

  static const int replyTokens = 160;
  static const int keepChars = 5000;

  static const String template = '''
Below is a speech-to-text recap of a customer visit, spoken by a field sales rep. It has no punctuation or capitals.
"""
{{recap}}
"""

Write the rep's notes on this visit, using only what the recap says. Answer with exactly these lines:
{{titleLine}}- one short sentence with one fact from the recap
- one short sentence with another fact
Write 2 to 4 of these lines, most important first.''';

  static const String titleLine = 'TITLE: a title of 3 to 6 words\n';

  static String promptFor(String transcript, {required bool withTitle}) {
    final recap = transcript.length <= keepChars
        ? transcript
        : transcript.substring(transcript.length - keepChars);
    return template
        .replaceAll('{{recap}}', recap)
        .replaceAll('{{titleLine}}', withTitle ? titleLine : '');
  }

  @override
  Future<void> write(NoteBook book, String noteId, {String? title}) async {
    final transcript = (await book.detail(noteId))?.transcript.trim() ?? '';
    if (transcript.isEmpty) {
      await book.writeSummary(noteId, title: title);
      return;
    }
    final turn = await _judge.open(maxOutputTokens: replyTokens);
    final Reply reply;
    try {
      reply = await turn.ask(promptFor(transcript, withTitle: title == null));
    } finally {
      await turn.close();
    }
    final written = parse(reply.text);
    DiagLog.line(
      'FNWRITE note=$noteId ${reply.millis}ms '
      'title="${title ?? written.title ?? ''}" bullets=${written.bullets.length} '
      'raw="${Quotes.clip(reply.text)}"',
    );
    await book.writeSummary(
      noteId,
      title: title ?? written.title,
      bullets: written.bullets.isEmpty ? null : written.bullets,
    );
  }

  static ({String? title, List<String> bullets}) parse(String raw) {
    String? title;
    final bullets = <String>[];
    for (final line in raw.split('\n')) {
      final t = line.trim();
      final at = t.toUpperCase().indexOf('TITLE:');
      if (at >= 0) {
        final value = _clean(t.substring(at + 6));
        if (value.isNotEmpty) title ??= value;
        continue;
      }
      final bullet = RegExp(r'^(?:[-*•]|\d+[.)])\s*(.+)$').firstMatch(t);
      if (bullet != null) {
        final value = _clean(bullet.group(1)!);
        if (value.isNotEmpty) bullets.add(value);
      }
    }
    return (title: title, bullets: bullets.take(4).toList());
  }

  static String _clean(String s) {
    var v = s.replaceAll(RegExp(r'<\|?[a-z_]+\|?>'), ' ').trim();
    while (v.isNotEmpty && '"\'`*'.contains(v[0])) {
      v = v.substring(1).trim();
    }
    while (v.isNotEmpty && '"\'`*'.contains(v[v.length - 1])) {
      v = v.substring(0, v.length - 1).trim();
    }
    return v;
  }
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
  GemmaTopicWriter(this._model, this._judge);

  final JudgeModel _model;
  final Judge _judge;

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
    final turn = await _judge.open(maxOutputTokens: 64);
    try {
      final reply = await turn.ask(
        template.replaceAll('{{sentence}}', sentence.trim()),
      );
      DiagLog.line('FNTOPICVOICE ${reply.millis}ms '
          'raw="${Quotes.clip(reply.text)}"');
      return parse(reply.text) ?? fallback;
    } finally {
      await turn.close();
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
