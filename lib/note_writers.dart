import 'coverage_engine.dart';
import 'diag_log.dart';
import 'directory.dart';
import 'directory_rules.dart';
import 'judge_model.dart';
import 'note_book.dart';
import 'note_models.dart';
import 'people.dart';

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

  static const String companyTemplate = '''
Below is a speech-to-text recap spoken by a field sales rep. It has no punctuation or capitals.
"""
{{recap}}
"""
{{companies}}
Which customer company does the recap name? Answer with exactly two lines:
COMPANY: {{companyAsk}}
SAID: the exact words from the recap that name that company, or NONE''';

  static const int companyTokens = 40;

  static const int companiesShown = 8;

  static String promptFor(String transcript, {required bool withTitle}) =>
      template
          .replaceAll('{{recap}}', _recap(transcript))
          .replaceAll('{{titleLine}}', withTitle ? titleLine : '');

  static String _recap(String transcript) => transcript.length <= keepChars
      ? transcript
      : transcript.substring(transcript.length - keepChars);

  static String companyPromptFor(String transcript, List<Business> companies) =>
      companyTemplate
          .replaceAll('{{recap}}', _recap(transcript))
          .replaceAll(
            '{{companies}}',
            companies.isEmpty
                ? ''
                : '\nCompanies already in the rep\'s directory:\n'
                    '${[for (final (i, b) in companies.indexed) 'B${i + 1} ${b.name}'].join('\n')}\n',
          )
          .replaceAll(
            '{{companyAsk}}',
            companies.isEmpty
                ? 'the company name written the way the company writes it, or NONE'
                : 'its B number if it is listed above; if it is not listed, the '
                    'company name written the way the company writes it; NONE if '
                    'the recap names no company',
          );

  static List<Business> shortlist(
    List<Business> all,
    String transcript,
    VisitCounts counts,
  ) {
    if (all.length <= companiesShown) return all;
    final heard = {
      for (final w in transcript.toLowerCase().split(RegExp('[^a-z]+')))
        if (w.length >= 3) NameShortlist.soundKey(w),
    };
    bool soundsHeard(Business b) => b.name
        .toLowerCase()
        .split(RegExp('[^a-z]+'))
        .where((w) => w.length >= 3)
        .any((w) => heard.contains(NameShortlist.soundKey(w)));
    final byVisits = [...all]
      ..sort((a, b) => counts.ofBusiness(b.id!).compareTo(counts.ofBusiness(a.id!)));
    return {...all.where(soundsHeard), ...byVisits}.take(companiesShown).toList();
  }

  static ({int? pick, String? name}) company(
    String raw,
    int known, {
    required String transcript,
  }) {
    String field(String key) {
      for (final line in raw.split('\n')) {
        final at = line.toUpperCase().indexOf('$key:');
        if (at >= 0) return _clean(line.substring(at + key.length + 1));
      }
      return '';
    }

    const nothing = (pick: null, name: null);
    bool none(String v) =>
        v.isEmpty || RegExp(r'^(none|n/?a|unknown|-)\.?$', caseSensitive: false).hasMatch(v);
    final said = field('SAID');
    final answer = field('COMPANY');
    if (none(answer) || none(said)) return nothing;
    if (Quotes.verbatimFrom(said, transcript) == null) return nothing;
    final ref = RegExp(r'\bB(\d+)\b', caseSensitive: false).firstMatch(answer);
    if (ref != null) {
      final i = int.parse(ref.group(1)!) - 1;
      return i >= 0 && i < known ? (pick: i, name: null) : nothing;
    }
    return (pick: null, name: answer);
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
    if (title == null) await _company(book, noteId, transcript);
  }

  Future<void> _company(NoteBook book, String noteId, String transcript) async {
    final directory = book.archive.directory;
    final companies = shortlist(
      await directory.businesses(),
      transcript,
      await directory.visitCounts(),
    );
    final turn = await _judge.open(maxOutputTokens: companyTokens);
    final Reply reply;
    try {
      reply = await turn.ask(companyPromptFor(transcript, companies));
    } finally {
      await turn.close();
    }
    final said = company(reply.text, companies.length, transcript: transcript);
    DiagLog.line(
      'FNCOMPANY note=$noteId ${reply.millis}ms known=${companies.length} '
      'pick=${said.pick == null ? '-' : companies[said.pick!].name} '
      'new="${said.name ?? ''}" raw="${Quotes.clip(reply.text)}"',
    );
    if (said.pick != null) {
      await book.noteCompany(noteId, businessId: companies[said.pick!].id);
    } else if (said.name != null) {
      final known = (await directory.businesses())
          .where((b) => BusinessSpotter.companyKey(b.name) ==
              BusinessSpotter.companyKey(said.name!))
          .firstOrNull;
      await book.noteCompany(noteId, businessId: known?.id, newName: said.name);
    }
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
