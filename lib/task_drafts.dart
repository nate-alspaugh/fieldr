import 'package:flutter/foundation.dart';

import 'coverage_engine.dart';
import 'diag_log.dart';
import 'judge_model.dart';
import 'people.dart';
import 'task_calendar.dart';
import 'tasks.dart';

enum Tone {
  shorter('Shorter', 'shorter, with fewer words'),
  friendlier('Friendlier', 'warmer and friendlier'),
  formal('More formal', 'more formal and polished');

  const Tone(this.label, this.ask);

  final String label;
  final String ask;
}

@immutable
class DraftFacts {
  const DraftFacts({
    required this.task,
    required this.to,
    required this.repName,
    required this.today,
    this.notePoints = const [],
    this.saidAt,
    this.shipTo = '',
  });

  final PulledTask task;
  final Person? to;
  final String repName;
  final DateTime today;
  final List<String> notePoints;
  final DateTime? saidAt;
  final String shipTo;

  String get toName => to?.name ?? task.person ?? 'them';

  String get firstName => toName.trim().split(RegExp(r'\s+')).first;

  String get signOff => repName.trim().split(RegExp(r'\s+')).first;

  String get said => [for (final s in task.sources) s.quote].join(' … ');

  String get _who {
    final p = to;
    if (p == null) return toName;
    if (p.teammate) return '${p.name}, a teammate';
    final at = [
      if (p.role.isNotEmpty) p.role,
      if (p.company.isNotEmpty) 'at ${p.company}',
    ].join(' ');
    return at.isEmpty ? '${p.name}, a customer' : '${p.name}, $at';
  }

  String get _context => [
    'The task: ${task.what.trim()}.',
    if (task.why.trim().isNotEmpty) 'Why: ${task.why.trim()}.',
    if (said.isNotEmpty) 'What the rep said: "$said"',
    if (notePoints.isNotEmpty)
      'Notes from that conversation:\n'
          '${[for (final p in notePoints) '- $p'].join('\n')}',
    'Today is ${TaskCalendar.label(today)}.',
  ].join('\n');
}

class DraftPrompts {
  DraftPrompts._();

  static const int messageTokens = 220;
  static const int orderTokens = 240;

  static String message(DraftFacts f, Channel channel) {
    final kind = channel == Channel.email ? 'an email' : 'a text message';
    final shape = channel == Channel.email
        ? 'Answer with a first line "SUBJECT: " and a short subject, then the '
              'email body. Start the body with "Hi ${f.firstName}," and end it '
              'with "${f.signOff}" on its own line. Keep it under 90 words.'
        : 'Answer with only the text message: 1 to 3 short sentences, starting '
              '"Hi ${f.firstName}," and ending "— ${f.signOff}".';
    return '''
A field sales rep named ${f.repName} needs to send $kind to ${f._who}.
${f._context}

Write $kind in the rep's voice, in the first person, using only the facts above. Never make up prices, dates, numbers or promises.
$shape''';
  }

  static String rewrite(TaskDraft draft, Tone tone) {
    final email = draft.channel == Channel.email;
    final text = email
        ? 'SUBJECT: ${draft.subject}\n${draft.body}'
        : draft.body;
    final shape = email
        ? 'Answer with a first line "SUBJECT: " and the subject, then the body.'
        : 'Answer with only the rewritten text message.';
    return '''
Here is ${email ? 'an email' : 'a text message'} a field sales rep wrote:
"""
$text
"""

Rewrite it to be ${tone.ask}. Keep every name, date, number and fact. Do not add anything new.
$shape''';
  }

  static String order(DraftFacts f, Channel channel, OrderForm known) {
    final days = TaskCalendar(f.saidAt ?? f.today, length: 60);
    final greeting =
        'Hi ${f.firstName}, can you put in an order'
        '${f.shipTo.isEmpty ? '' : ' for ${f.shipTo}'}?';
    return '''
A field sales rep named ${f.repName} needs a teammate, ${f._who}, to place an order.
${f._context}
The rep said this on ${TaskCalendar.label(days.today)}.

First fill in the order using only the rep's own words. Answer these three lines, and write - for anything the rep did not say:
ITEM: what to order | WORDS: the rep's exact words
QTY: how many | WORDS: the rep's exact words
NEEDED BY: the date as "Mon Nov 3" | WORDS: the rep's exact words
Then write a line "MESSAGE:" and ${channel == Channel.email ? 'a short email' : 'a short text'} to ${f.firstName}. Start with "$greeting", list only the filled-in lines as "• ...", and end with "Thanks! — ${f.signOff}".''';
  }
}

@immutable
class OrderReply {
  const OrderReply({required this.form, required this.body});

  final OrderForm form;
  final String body;
}

class DraftReplies {
  DraftReplies._();

  static final RegExp _subject = RegExp(
    r'^\s*\**\s*subject\s*:\**\s*(.*)$',
    caseSensitive: false,
  );

  static final RegExp _special = RegExp(r'<\|?[a-z_]+\|?>');

  static String _tidy(String s) => s
      .replaceAll(_special, '')
      .replaceAll('\r', '')
      .replaceAll(RegExp(r'^\s*"""'), '')
      .replaceAll(RegExp(r'"""\s*$'), '')
      .trim();

  static TaskDraft message(String raw, Channel channel) {
    final text = _tidy(raw);
    if (channel != Channel.email) {
      return TaskDraft(channel: channel, body: _unquote(text));
    }
    final lines = text.split('\n');
    final at = lines.indexWhere((l) => _subject.hasMatch(l));
    if (at < 0) return TaskDraft(channel: channel, body: text);
    final subject = _unquote(_subject.firstMatch(lines[at])!.group(1)!);
    final body = lines.sublist(at + 1).join('\n').trim();
    return TaskDraft(channel: channel, subject: subject, body: body);
  }

  static String _unquote(String s) {
    var v = s.trim();
    if (v.length > 1 && v.startsWith('"') && v.endsWith('"')) {
      v = v.substring(1, v.length - 1).trim();
    }
    return v.replaceAll('**', '');
  }

  static final RegExp _orderLine = RegExp(
    r'^\s*[-*•]?\s*(ITEM|QTY|QUANTITY|NEEDED BY)\s*:(.*)$',
    caseSensitive: false,
  );

  static final RegExp _message = RegExp(
    r'^\s*\**\s*message\s*:\**\s*(.*)$',
    caseSensitive: false,
  );

  static OrderReply order(
    String raw, {
    required String source,
    required DateTime saidOn,
    required OrderForm known,
  }) {
    final text = _tidy(raw);
    final lines = text.split('\n');
    final at = lines.indexWhere((l) => _message.hasMatch(l));
    final head = at < 0 ? lines : lines.sublist(0, at);
    final body = at < 0
        ? ''
        : [
            _message.firstMatch(lines[at])!.group(1)!,
            ...lines.sublist(at + 1),
          ].join('\n').trim();
    var form = known;
    final days = TaskCalendar(saidOn, length: 60);
    for (final line in head) {
      final m = _orderLine.firstMatch(line);
      if (m == null) continue;
      final said = _said(m.group(2)!, source);
      if (said == null) continue;
      switch (m.group(1)!.toUpperCase()) {
        case 'ITEM':
          if (form.item.isEmpty) form = form.copyWith(item: said);
        case 'QTY' || 'QUANTITY':
          if (form.qty.isEmpty) form = form.copyWith(qty: said);
        case 'NEEDED BY':
          final day = days.pick(said).date;
          if (form.neededBy == null && day != null) {
            form = form.copyWith(neededBy: () => day);
          }
      }
    }
    return OrderReply(form: form, body: _unquote(body));
  }

  static String? _said(String field, String source) {
    final parts = field.split('|');
    final value = parts.first.trim();
    if (value.isEmpty || value == '-' || value.toLowerCase() == 'none') {
      return null;
    }
    final words = parts
        .skip(1)
        .map(
          (p) => p.replaceFirst(
            RegExp(r'^\s*words\s*:', caseSensitive: false),
            '',
          ),
        )
        .join(' ')
        .replaceAll('"', '')
        .trim();
    if (words.isEmpty || words == '-') return null;
    if (Quotes.verbatimFrom(words, source) == null) return null;
    return value;
  }
}

abstract class DraftWriter {
  bool get ready;

  Future<String> write(
    String prompt, {
    required int maxTokens,
    required void Function(String soFar) onText,
  });
}

class NoDraftWriter implements DraftWriter {
  const NoDraftWriter();

  @override
  bool get ready => false;

  @override
  Future<String> write(
    String prompt, {
    required int maxTokens,
    required void Function(String soFar) onText,
  }) async => '';
}

class GemmaDraftWriter implements DraftWriter {
  GemmaDraftWriter(this._model, this._judge);

  final JudgeModel _model;
  final Judge _judge;

  @override
  bool get ready => _model.isReady;

  @override
  Future<String> write(
    String prompt, {
    required int maxTokens,
    required void Function(String soFar) onText,
  }) async {
    final turn = await _judge.open(maxOutputTokens: maxTokens);
    final buffer = StringBuffer();
    try {
      final reply = await turn.ask(
        prompt,
        onPiece: (piece) {
          buffer.write(piece);
          onText(buffer.toString());
        },
      );
      DiagLog.line(
        'FNDRAFT ${reply.millis}ms first=${reply.firstTokenMs}ms '
        'pieces=${reply.outTokens} raw="${Quotes.clip(reply.text)}"',
      );
      return reply.text;
    } finally {
      await turn.close();
    }
  }
}

enum DraftState { writing, ready, unavailable, failed }

class DraftSession extends ChangeNotifier {
  DraftSession({required this.writer, required this.save, TaskDraft? kept})
    : _draft = kept,
      _state = kept == null ? DraftState.unavailable : DraftState.ready;

  final DraftWriter writer;
  final Future<void> Function(TaskDraft draft) save;

  TaskDraft? _draft;
  DraftState _state;
  Tone? _tone;
  bool _closed = false;
  int _runs = 0;
  Duration? lastWrite;

  TaskDraft? get draft => _draft;
  DraftState get state => _state;
  Tone? get tone => _tone;
  bool get writing => _state == DraftState.writing;

  void _changed() {
    if (!_closed) notifyListeners();
  }

  Future<String?> write({
    required String prompt,
    required int maxTokens,
    required TaskDraft Function(String raw) parse,
    Tone? tone,
  }) async {
    if (!writer.ready) {
      _state = _draft == null ? DraftState.unavailable : DraftState.ready;
      _changed();
      return null;
    }
    final run = ++_runs;
    final before = _draft;
    _tone = tone;
    _state = DraftState.writing;
    _changed();
    final sw = Stopwatch()..start();
    try {
      final raw = await writer.write(
        prompt,
        maxTokens: maxTokens,
        onText: (soFar) {
          if (run != _runs) return;
          _draft = parse(soFar);
          _changed();
        },
      );
      lastWrite = sw.elapsed;
      final done = parse(raw);
      if (run != _runs) return raw;
      _tone = null;
      if (done.body.trim().isEmpty) {
        _draft = before;
        _state = before == null ? DraftState.failed : DraftState.ready;
        _changed();
        return raw;
      }
      _draft = done;
      _state = DraftState.ready;
      _changed();
      await save(done);
      return raw;
    } catch (e) {
      DiagLog.line('FNDRAFT failed: $e');
      if (run != _runs) return null;
      _tone = null;
      _draft = before;
      _state = before == null ? DraftState.failed : DraftState.ready;
      _changed();
      return null;
    }
  }

  Future<void> edit(TaskDraft next) async {
    _runs++;
    _tone = null;
    _draft = next.copyWith(edited: true);
    _state = DraftState.ready;
    _changed();
    await save(_draft!);
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}
