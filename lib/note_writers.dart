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
Which customer company does the recap name? Only pick a B number if it is the EXACT same business; a generic word like "trucking", "tire", or "logistics" alone is NOT the same business. Answer with exactly two lines:
COMPANY: {{companyAsk}}
SAID: the exact words from the recap that name that company, or NONE''';

  static const String polishTemplate = '''
Below is a raw speech-to-text transcript of a field sales visit, one line per spoken segment.
Fix obvious speech-to-text mishearings (especially company names, people's names, and industry words like trucking, tires, retreads, pricing, quotes) and add natural capitalization and punctuation.
Do NOT summarize, invent facts, or merge lines. Keep the exact same line numbers.
{{names}}
Lines:
{{lines}}

Answer ONLY with the cleaned lines in this exact shape:
L1: cleaned line 1
L2: cleaned line 2''';

  static const int companyTokens = 40;

  static const int companiesShown = 8;

  static const Set<String> _genericCompanyWords = {
    'trucking', 'trucks', 'truck', 'logistics', 'transport', 'transportation',
    'freight', 'fleet', 'tire', 'tires', 'equipment', 'heavy', 'hvac',
    'heating', 'cooling', 'service', 'services', 'supply', 'supplies',
    'company', 'co', 'corp', 'corporation', 'inc', 'llc', 'ltd', 'group',
    'enterprises', 'industries', 'solutions', 'systems', 'auto', 'automotive',
    'motors', 'parts', 'shop', 'yard', 'construction', 'paving', 'contracting',
  };

  static bool hasDistinctiveCompanyWord(String name) =>
      _distinctiveWords(name).isNotEmpty;

  static List<String> _distinctiveWords(String text) => [
        for (final w in text.toLowerCase().split(RegExp('[^a-z0-9]+')))
          if (w.length >= 3 && !_genericCompanyWords.contains(w)) w,
      ];

  static bool companyMatchesSaid(String companyName, String said) {
    final cWords = _distinctiveWords(companyName);
    final sWords = _distinctiveWords(said);
    if (cWords.isEmpty || sWords.isEmpty) return false;
    for (final c in cWords) {
      final cKey = NameShortlist.soundKey(c);
      for (final s in sWords) {
        if (c == s) return true;
        if (cKey.isNotEmpty && cKey == NameShortlist.soundKey(s)) return true;
        if (c.length >= 4 && s.length >= 4 && (c.contains(s) || s.contains(c))) {
          return true;
        }
      }
    }
    return false;
  }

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
    final eligible = [
      for (final b in all)
        if (hasDistinctiveCompanyWord(b.name)) b,
    ];
    if (eligible.length <= companiesShown) return eligible;
    final heard = {
      for (final w in transcript.toLowerCase().split(RegExp('[^a-z]+')))
        if (w.length >= 3) NameShortlist.soundKey(w),
    };
    bool soundsHeard(Business b) => b.name
        .toLowerCase()
        .split(RegExp('[^a-z]+'))
        .where((w) => w.length >= 3 && !_genericCompanyWords.contains(w))
        .any((w) => heard.contains(NameShortlist.soundKey(w)));
    final byVisits = [...eligible]
      ..sort((a, b) => counts.ofBusiness(b.id!).compareTo(counts.ofBusiness(a.id!)));
    return {...eligible.where(soundsHeard), ...byVisits}.take(companiesShown).toList();
  }

  static String polishPromptFor(
    List<TranscriptLine> lines, {
    List<String> knownNames = const [],
  }) {
    final names = knownNames.isEmpty
        ? ''
        : '\nKnown names in the directory (use only if the speaker actually said them): '
            '${knownNames.join(', ')}\n';
    final body = [
      for (var i = 0; i < lines.length; i++) 'L${i + 1}: ${lines[i].text}',
    ].join('\n');
    return polishTemplate
        .replaceAll('{{names}}', names)
        .replaceAll('{{lines}}', body);
  }

  static Map<int, String> parsePolished(
    String raw,
    List<TranscriptLine> originals,
  ) {
    final out = <int, String>{};
    for (final row in raw.split('\n')) {
      final m = RegExp(r'^\s*L(\d+)\s*[:\-]\s*(.+)$', caseSensitive: false)
          .firstMatch(row);
      if (m == null) continue;
      final idx = int.parse(m.group(1)!) - 1;
      if (idx < 0 || idx >= originals.length) continue;
      final cleaned = _clean(m.group(2)!);
      if (cleaned.isEmpty) continue;
      final orig = originals[idx].text.trim();
      if (orig.isNotEmpty) {
        final ratio = cleaned.length / orig.length;
        if (ratio < 0.5 || ratio > 1.8) continue;
      }
      if (cleaned != orig) {
        out[originals[idx].index] = cleaned;
      }
    }
    return out;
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
    final rawLines = await book.lines(noteId);
    if (rawLines.isNotEmpty) {
      await _polishTranscript(book, noteId, rawLines);
    }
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

  Future<void> _polishTranscript(
    NoteBook book,
    String noteId,
    List<TranscriptLine> rawLines,
  ) async {
    try {
      final directory = book.archive.directory;
      final businesses = await directory.businesses();
      final knownNames = [
        for (final b in businesses)
          if (hasDistinctiveCompanyWord(b.name)) b.name,
      ].take(12).toList();
      final prompt = polishPromptFor(rawLines, knownNames: knownNames);
      final totalChars = rawLines.fold<int>(0, (s, l) => s + l.text.length);
      final maxOut = ((totalChars / 3).ceil() + 64).clamp(96, 512);
      final turn = await _judge.open(maxOutputTokens: maxOut);
      final Reply reply;
      try {
        reply = await turn.ask(prompt);
      } finally {
        await turn.close();
      }
      final updates = parsePolished(reply.text, rawLines);
      if (updates.isNotEmpty) {
        await book.polishLines(noteId, updates);
      }
      DiagLog.line(
        'FNPOLISH note=$noteId ${reply.millis}ms '
        'lines=${rawLines.length} updated=${updates.length} '
        'raw="${Quotes.clip(reply.text)}"',
      );
    } catch (e) {
      DiagLog.line('FNPOLISH failed note=$noteId: $e');
    }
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
    final saidText = _fieldFrom(reply.text, 'SAID');
    int? verifiedPick = said.pick;
    String? verifiedName = said.name;
    if (verifiedPick != null &&
        saidText.isNotEmpty &&
        !companyMatchesSaid(companies[verifiedPick].name, saidText)) {
      final better = [
        for (var i = 0; i < companies.length; i++)
          if (companyMatchesSaid(companies[i].name, saidText)) i,
      ];
      final saidHasCompanyWord = saidText
          .toLowerCase()
          .split(RegExp('[^a-z0-9]+'))
          .any(_genericCompanyWords.contains);
      if (better.length == 1) {
        verifiedPick = better.single;
      } else if (saidHasCompanyWord) {
        verifiedPick = null;
        if (hasDistinctiveCompanyWord(saidText)) {
          verifiedName = saidText;
        }
      }
    }
    DiagLog.line(
      'FNCOMPANY note=$noteId ${reply.millis}ms known=${companies.length} '
      'pick=${verifiedPick == null ? '-' : companies[verifiedPick].name} '
      'new="${verifiedName ?? ''}" raw="${Quotes.clip(reply.text)}"',
    );
    if (verifiedPick != null) {
      await book.noteCompany(noteId, businessId: companies[verifiedPick].id);
    } else if (verifiedName != null && hasDistinctiveCompanyWord(verifiedName)) {
      final known = (await directory.businesses())
          .where((b) => BusinessSpotter.companyKey(b.name) ==
              BusinessSpotter.companyKey(verifiedName!))
          .firstOrNull;
      await book.noteCompany(noteId, businessId: known?.id, newName: verifiedName);
    }
  }

  static String _fieldFrom(String raw, String key) {
    for (final line in raw.split('\n')) {
      final at = line.toUpperCase().indexOf('$key:');
      if (at >= 0) return _clean(line.substring(at + key.length + 1));
    }
    return '';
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
