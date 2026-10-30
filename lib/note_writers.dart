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
{{companies}}
Write the rep's notes on this visit, using only what the recap says. Answer with exactly these lines:
{{titleLine}}{{companyLine}}- one short sentence with one fact from the recap
- one short sentence with another fact
Write 2 to 4 of these lines, most important first.''';

  static const String titleLine = 'TITLE: a title of 3 to 6 words\n';

  static const int companiesShown = 8;

  static String promptFor(
    String transcript, {
    required bool withTitle,
    bool withCompany = false,
    List<Business> companies = const [],
  }) {
    final recap = transcript.length <= keepChars
        ? transcript
        : transcript.substring(transcript.length - keepChars);
    final known = withCompany && companies.isNotEmpty
        ? '\nCompanies already in the rep\'s directory:\n'
            '${[for (final (i, b) in companies.indexed) 'B${i + 1} ${b.name}'].join('\n')}\n'
        : '';
    final companyLine = !withCompany
        ? ''
        : companies.isEmpty
            ? 'COMPANY: the name of the customer company this visit was with, '
                'written as the company would write it, or none\n'
            : 'COMPANY: the customer company this visit was with: its B number '
                'alone if it is listed above; if it is not listed, only its name, '
                'written as the company would write it; or none\n';
    return template
        .replaceAll('{{recap}}', recap)
        .replaceAll('{{companies}}', known)
        .replaceAll('{{titleLine}}', withTitle ? titleLine : '')
        .replaceAll('{{companyLine}}', companyLine);
  }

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

  static ({int? pick, String? name}) company(String? said, int known) {
    final v = (said ?? '').trim();
    if (v.isEmpty || RegExp(r'^(none|n/?a|unknown|-)\.?$', caseSensitive: false).hasMatch(v)) {
      return (pick: null, name: null);
    }
    final ref = RegExp(r'\bB(\d+)\b', caseSensitive: false).firstMatch(v);
    if (ref != null) {
      final i = int.parse(ref.group(1)!) - 1;
      return i >= 0 && i < known ? (pick: i, name: null) : (pick: null, name: null);
    }
    return (pick: null, name: v);
  }

  @override
  Future<void> write(NoteBook book, String noteId, {String? title}) async {
    final transcript = (await book.detail(noteId))?.transcript.trim() ?? '';
    if (transcript.isEmpty) {
      await book.writeSummary(noteId, title: title);
      return;
    }
    final withCompany = title == null;
    final directory = book.archive.directory;
    final companies = withCompany
        ? shortlist(
            await directory.businesses(),
            transcript,
            await directory.visitCounts(),
          )
        : const <Business>[];
    final turn = await _judge.open(maxOutputTokens: replyTokens);
    final Reply reply;
    try {
      reply = await turn.ask(promptFor(
        transcript,
        withTitle: title == null,
        withCompany: withCompany,
        companies: companies,
      ));
    } finally {
      await turn.close();
    }
    final written = parse(reply.text);
    DiagLog.line(
      'FNWRITE note=$noteId ${reply.millis}ms '
      'title="${title ?? written.title ?? ''}" bullets=${written.bullets.length} '
      'company="${written.company ?? ''}" known=${companies.length} '
      'raw="${Quotes.clip(reply.text)}"',
    );
    await book.writeSummary(
      noteId,
      title: title ?? written.title,
      bullets: written.bullets.isEmpty ? null : written.bullets,
    );
    if (withCompany) {
      final said = company(written.company, companies.length);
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
  }

  static ({String? title, String? company, List<String> bullets}) parse(
    String raw,
  ) {
    String? title;
    String? company;
    final bullets = <String>[];
    for (final line in raw.split('\n')) {
      final t = line.trim();
      final at = t.toUpperCase().indexOf('TITLE:');
      if (at >= 0) {
        final value = _clean(t.substring(at + 6));
        if (value.isNotEmpty) title ??= value;
        continue;
      }
      final firm = t.toUpperCase().indexOf('COMPANY:');
      if (firm >= 0) {
        final value = _clean(t.substring(firm + 8));
        if (value.isNotEmpty) company ??= value;
        continue;
      }
      final bullet = RegExp(r'^(?:[-*•]|\d+[.)])\s*(.+)$').firstMatch(t);
      if (bullet != null) {
        final value = _clean(bullet.group(1)!);
        if (value.isNotEmpty) bullets.add(value);
      }
    }
    return (title: title, company: company, bullets: bullets.take(4).toList());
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
