import 'package:flutter/foundation.dart';

import 'clients.dart';
import 'coverage_engine.dart';
import 'diag_log.dart';
import 'judge_model.dart';
import 'note_book.dart';
import 'note_models.dart';
import 'people.dart';
import 'remembered.dart';

@immutable
class FactSubject {
  const FactSubject({
    required this.ref,
    required this.label,
    this.personId,
    this.businessId,
  });

  final String ref;
  final String label;
  final int? personId;
  final int? businessId;

  bool owns(Fact f) =>
      (personId != null && f.personId == personId) ||
      (businessId != null && f.businessId == businessId);
}

@immutable
class FactAsk {
  const FactAsk({
    required this.transcript,
    required this.subjects,
    required this.known,
  });

  final String transcript;
  final List<FactSubject> subjects;
  final List<Fact> known;

  static const int keepChars = 5000;
  static const int keepKnown = 12;

  static const String template = '''
Below is a speech-to-text recap of a customer visit, spoken by a field sales rep. It has no punctuation or capitals.
"""
{{recap}}
"""

People and companies this recap may be about:
{{subjects}}

Already worth remembering:
{{known}}

List new facts worth remembering for the next visit: how someone likes to work, what they decide or schedule, their situation or plans. Use only someone the recap is really about, and skip a fact that fits no one listed. Leave out tasks to do, and anything already listed. Answer with one line per fact, in this form:
FACT | words: the exact words from the recap that say it | who: S1 | fact: the fact in under 10 words
Write at most 4 lines. If there is nothing new, write NONE.''';

  String get prompt {
    final recap = transcript.length <= keepChars
        ? transcript
        : transcript.substring(transcript.length - keepChars);
    final known = [
      for (final f in this.known.take(keepKnown))
        for (final s in subjects)
          if (s.owns(f)) '${s.ref}: ${f.text}',
    ];
    return template
        .replaceAll('{{recap}}', recap)
        .replaceAll(
          '{{subjects}}',
          [for (final s in subjects) '${s.ref} ${s.label}'].join('\n'),
        )
        .replaceAll(
          '{{known}}',
          known.isEmpty ? 'none' : known.toSet().join('\n'),
        );
  }
}

@immutable
class FactLine {
  const FactLine({required this.ref, required this.text, required this.quote});

  final String ref;
  final String text;
  final String quote;
}

class FactLines {
  FactLines._();

  static final RegExp _head = RegExp(r'FACT(?=\s*[|:])');
  static final RegExp _ref = RegExp(r'\bS(\d+)\b');
  static final RegExp _labelled = RegExp(
    r'^\s*(words|who|fact)\s*:(.*)$',
    caseSensitive: false,
    dotAll: true,
  );

  static List<FactLine> parse(String raw) {
    final out = <FactLine>[];
    for (final row in raw.split('\n')) {
      final starts = [for (final m in _head.allMatches(row)) m.start];
      for (final (i, start) in starts.indexed) {
        final chunk = row
            .substring(
              start + 4,
              i + 1 < starts.length ? starts[i + 1] : row.length,
            )
            .replaceFirst(RegExp(r'^\s*:'), '');
        final line = _one(chunk);
        if (line != null) out.add(line);
      }
    }
    return out;
  }

  static FactLine? _one(String chunk) {
    final fields = <String, String>{};
    final loose = <String>[];
    for (final part in chunk.split('|')) {
      final m = _labelled.firstMatch(part);
      if (m != null) {
        fields.putIfAbsent(
          m.group(1)!.toLowerCase(),
          () => _clean(m.group(2)!),
        );
      } else if (part.trim().isNotEmpty) {
        loose.add(part);
      }
    }
    final ref = _ref.firstMatch(fields['who'] ?? loose.join(' '));
    if (ref == null) return null;
    final text =
        fields['fact'] ??
        [
          for (final l in loose)
            if (_ref.firstMatch(l)?.group(0) != l.trim()) _clean(l),
        ].where((l) => l.isNotEmpty).firstOrNull;
    if (text == null || text.isEmpty) return null;
    return FactLine(
      ref: 'S${ref.group(1)}',
      text: text,
      quote: fields['words'] ?? text,
    );
  }

  static String _clean(String s) {
    var v = s.trim();
    while (v.isNotEmpty && '"\'`*“”'.contains(v[0])) {
      v = v.substring(1).trim();
    }
    while (v.isNotEmpty && '"\'`*“”.'.contains(v[v.length - 1])) {
      v = v.substring(0, v.length - 1).trim();
    }
    return v;
  }

  static List<Fact> keep(
    List<FactLine> lines,
    FactAsk ask, {
    required String noteId,
    required DateTime at,
  }) {
    final out = <Fact>[];
    final said = <String>{};
    for (final line in lines) {
      final subject = ask.subjects.where((s) => s.ref == line.ref).firstOrNull;
      if (subject == null || line.text.isEmpty) continue;
      final quote = Quotes.verbatimFrom(line.quote, ask.transcript);
      if (quote == null) continue;
      if (!said.add('${line.ref}|${line.text.toLowerCase()}')) continue;
      out.add(
        Fact(
          noteId: noteId,
          personId: subject.personId,
          businessId: subject.personId == null ? subject.businessId : null,
          text: line.text[0].toUpperCase() + line.text.substring(1),
          quote: quote,
          createdAt: at,
        ),
      );
    }
    return out;
  }
}

abstract class FactWriter {
  Future<String?> ask(String prompt);
}

class GemmaFactWriter implements FactWriter {
  GemmaFactWriter(this._model, this._judge);

  final JudgeModel _model;
  final Judge _judge;

  static const int replyTokens = 160;

  @override
  Future<String?> ask(String prompt) async {
    if (!_model.isReady) return null;
    final turn = await _judge.open(maxOutputTokens: replyTokens);
    try {
      final reply = await turn.ask(prompt);
      DiagLog.line(
        'FNFACTS ${reply.millis}ms raw="${Quotes.clip(reply.text)}"',
      );
      return reply.text;
    } finally {
      await turn.close();
    }
  }
}

class FactKeeper extends ChangeNotifier {
  FactKeeper({
    required this.book,
    required this.writer,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now {
    book.addListener(_poke);
  }

  final NoteBook book;
  final FactWriter writer;
  final DateTime Function() _now;

  int _holds = 0;
  Future<void>? _current;
  bool _again = false;
  bool _disposed = false;

  bool get busy => _current != null;

  void hold() => _holds++;

  void release() {
    if (_holds > 0) _holds--;
    _poke();
  }

  void _poke() {
    if (_holds == 0 && !_disposed) wake();
  }

  @override
  void dispose() {
    _disposed = true;
    book.removeListener(_poke);
    super.dispose();
  }

  Future<void> wake() {
    final current = _current;
    if (current != null) {
      _again = true;
      return current;
    }
    return _current = _drain().whenComplete(() => _current = null);
  }

  Future<void> _drain() async {
    try {
      do {
        _again = false;
        for (final noteId in await book.archive.remembered.notesWaiting()) {
          if (_holds > 0 || _disposed) return;
          final outcome = await run(noteId);
          if (outcome == FactRunOutcome.skipped) return;
        }
      } while (_again && _holds == 0 && !_disposed);
    } catch (e) {
      DiagLog.line('FNFACTS failed: $e');
    }
  }

  Future<FactRunOutcome> run(String noteId) async {
    final remembered = book.archive.remembered;
    final detail = await book.detail(noteId);
    final transcript = detail?.transcript.trim() ?? '';
    final subjects = await subjectsOf(noteId, detail);
    if (detail == null || transcript.isEmpty || subjects.isEmpty) {
      await remembered.saveRun(
        noteId,
        FactRunOutcome.noSubject,
        const [],
        at: _now(),
      );
      DiagLog.line('FNFACTS note=$noteId no subject');
      return FactRunOutcome.noSubject;
    }
    final known = [
      for (final f in await remembered.aboutAny(
        people: [for (final s in subjects) ?s.personId],
        businesses: [for (final s in subjects) ?s.businessId],
      ))
        if (f.noteId != noteId) f,
    ];
    final ask = FactAsk(
      transcript: transcript,
      subjects: subjects,
      known: known,
    );
    final raw = await writer.ask(ask.prompt);
    if (raw == null) return FactRunOutcome.skipped;
    final facts = FactLines.keep(
      FactLines.parse(raw),
      ask,
      noteId: noteId,
      at: _now(),
    );
    final outcome = facts.isEmpty
        ? FactRunOutcome.nothingNew
        : FactRunOutcome.written;
    await remembered.saveRun(noteId, outcome, facts, at: _now());
    DiagLog.line(
      'FNFACTS note=$noteId kept=${facts.length} '
      'subjects=${[for (final s in subjects) s.label].join('; ')}',
    );
    if (!_disposed) notifyListeners();
    return outcome;
  }

  Future<List<FactSubject>> subjectsOf(
    String noteId,
    NoteDetail? detail,
  ) async {
    final directory = book.archive.directory;
    final clients = ClientIndex(
      people: await directory.people(),
      businesses: await directory.businesses(),
    );
    final peopleIds = <int>{};
    final businessIds = <int>{};
    for (final row in await book.archive.database.rawQuery(
      'SELECT person_id, business_id FROM note_links WHERE note_id = ? '
      'UNION SELECT t.person_id, t.business_id FROM tasks t '
      'WHERE t.done_note = ? OR t.id IN '
      '(SELECT task_id FROM task_sources WHERE note_id = ?)',
      [noteId, noteId, noteId],
    )) {
      if (row['person_id'] case final int id) peopleIds.add(id);
      if (row['business_id'] case final int id) businessIds.add(id);
    }
    for (final item in detail?.pulled ?? const <PulledItem>[]) {
      if (item.undone) continue;
      if (item.kind == PulledKind.company) {
        final b = clients.named(item.title);
        if (b?.id != null) businessIds.add(b!.id!);
      }
      if (item.kind == PulledKind.contact) {
        final p = personNamed(item.title, clients.people);
        if (p?.id != null) peopleIds.add(p!.id!);
      }
    }
    final transcript = detail?.transcript ?? '';
    if (transcript.trim().isNotEmpty) {
      for (final p in NameShortlist.build(
        directory: clients.people.toList(),
        transcript: transcript,
      )) {
        if (!p.teammate && p.id != null) peopleIds.add(p.id!);
      }
    }
    for (final id in peopleIds) {
      final b = clients.businessOfPerson(clients.person(id));
      if (b?.id != null) businessIds.add(b!.id!);
    }
    final subjects = <FactSubject>[];
    for (final id in peopleIds) {
      final p = clients.person(id);
      if (p == null) continue;
      final at = clients.businessOfPerson(p)?.name ?? p.company;
      subjects.add(
        FactSubject(
          ref: 'S${subjects.length + 1}',
          label: [
            p.name,
            if (p.teammate) 'your teammate',
            if (p.role.isNotEmpty) p.role,
            if (at.isNotEmpty) 'at $at',
          ].join(', '),
          personId: id,
        ),
      );
    }
    for (final id in businessIds) {
      final b = clients.business(id);
      if (b == null) continue;
      subjects.add(
        FactSubject(
          ref: 'S${subjects.length + 1}',
          label: '${b.name} (the company)',
          businessId: id,
        ),
      );
    }
    return subjects;
  }

  static Person? personNamed(String said, Iterable<Person> people) {
    final want = said.trim().toLowerCase();
    if (want.isEmpty) return null;
    for (final p in people) {
      if (p.name.trim().toLowerCase() == want) return p;
    }
    final words = want.split(RegExp(r'\s+'));
    final named = [
      for (final p in people)
        if (words.every(p.name.toLowerCase().split(RegExp(r'\s+')).contains)) p,
    ];
    return named.length == 1 ? named.single : null;
  }
}

@immutable
class TipNote {
  const TipNote({required this.at, required this.lines});

  final DateTime at;
  final List<String> lines;
}

class TipAsk {
  const TipAsk({
    required this.client,
    required this.notes,
    required this.facts,
  });

  final String client;
  final List<TipNote> notes;
  final List<String> facts;

  static const int keepNotes = 6;

  static const String template = '''
A field sales rep keeps notes on visits to {{client}}. What the notes say, newest first:
{{notes}}

Worth remembering:
{{facts}}

Write 2 or 3 tips for the rep's next visit, using only what the notes say. Answer with one line per tip:
TIP: TIMING or PERSON or AVOID or IDEA | a tip of 3 to 6 words | one sentence saying why, from the notes''';

  String get prompt => template
      .replaceAll('{{client}}', client)
      .replaceAll(
        '{{notes}}',
        [
          for (final n in notes.take(keepNotes))
            '${_month[n.at.month - 1]} ${n.at.day}: ${n.lines.join(' ')}',
        ].join('\n'),
      )
      .replaceAll('{{facts}}', facts.isEmpty ? 'none' : facts.join('\n'));

  static const List<String> _month = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  static final RegExp _line = RegExp(
    r'^\s*:\s*([A-Za-z]+)\s*\|([^|]+)(?:\|(.+))?$',
    caseSensitive: false,
  );

  static List<ClientTip> parse(String raw) => [
    for (final row in raw.split('\n'))
      for (final chunk in row.split(RegExp(r'TIP(?=\s*:)')).skip(1))
        if (_line.firstMatch(chunk) case final m?)
          if (FactLines._clean(m.group(2)!) case final title
              when title.isNotEmpty)
            ClientTip(
              kind: TipKind.fromWord(m.group(1)!),
              title: _sentenceCase(title.replaceFirst(RegExp(r'\.$'), '')),
              detail: _sentence(FactLines._clean(m.group(3) ?? '')),
            ),
  ].take(3).toList();

  static String _sentenceCase(String s) =>
      s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

  static String _sentence(String s) => s.isEmpty || s.endsWith('.') ? s : '$s.';
}

abstract class TipWriter {
  Future<List<ClientTip>?> write(TipAsk ask);
}

class NoTipWriter implements TipWriter {
  const NoTipWriter();

  @override
  Future<List<ClientTip>?> write(TipAsk ask) async => null;
}

class GemmaTipWriter implements TipWriter {
  GemmaTipWriter(this._model, this._judge);

  final JudgeModel _model;
  final Judge _judge;

  @override
  Future<List<ClientTip>?> write(TipAsk ask) async {
    if (!_model.isReady || ask.notes.isEmpty) return null;
    final turn = await _judge.open(maxOutputTokens: 160);
    try {
      final reply = await turn.ask(ask.prompt);
      DiagLog.line('FNTIPS ${reply.millis}ms raw="${Quotes.clip(reply.text)}"');
      return TipAsk.parse(reply.text);
    } finally {
      await turn.close();
    }
  }
}
