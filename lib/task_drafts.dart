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

  String get toName => to?.name ?? task.person ?? '';

  String get firstName => toName.trim().split(RegExp(r'\s+')).first;

  String get hi => firstName.isEmpty ? 'Hi,' : 'Hi $firstName,';

  String get signOff => repName.trim().split(RegExp(r'\s+')).first;

  String get _rep => repName.trim().isEmpty
      ? 'A field sales rep'
      : 'A field sales rep named ${repName.trim()}';

  String get said => [for (final s in task.sources) s.quote].join(' … ');

  String get _who {
    final p = to;
    if (p == null) return toName.isEmpty ? 'a customer' : toName;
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
  static const int orderTokens = 120;

  static String message(DraftFacts f, Channel channel) {
    final kind = channel == Channel.email ? 'an email' : 'a text message';
    final end = f.signOff.isEmpty
        ? ''
        : channel == Channel.email
        ? ' and end it with "${f.signOff}" on its own line'
        : ' and end with "— ${f.signOff}"';
    final shape = channel == Channel.email
        ? 'Answer with a first line "SUBJECT: " and a short subject, then the '
              'email body. Start the body with "${f.hi}"$end. Keep it under 90 words.'
        : 'Answer with only the text message: 1 to 3 short sentences, starting '
              '"${f.hi}"$end.';
    return '''
${f._rep} needs to send $kind to ${f._who}.
${f._context}

Write the $kind the rep sends to do this task, in the rep's voice, in the first person. Do the task in the message itself; do not say you will do it later. Use only the facts above. Never make up prices, dates, numbers or promises.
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

  static String order(DraftFacts f) {
    final days = TaskCalendar(f.saidAt ?? f.today, length: 60);
    return '''
${f._rep} needs a teammate to place an order.
${f._context}
The rep said this on ${TaskCalendar.label(days.today)}.

Fill in the order using only the rep's own words. Answer exactly these four lines, and write - for anything the rep did not say:
ITEM: what to order | WORDS: the rep's exact words
QTY: how many | WORDS: the rep's exact words
SHIP TO: the customer or place it goes to | WORDS: the rep's exact words
NEEDED BY: the day | WORDS: the rep's exact words''';
  }
}

class OrderDrafts {
  OrderDrafts._();

  static String body(
    OrderForm form, {
    required String to,
    required String from,
  }) {
    final first = to.trim().split(RegExp(r'\s+')).first;
    final what = [
      if (form.item.isNotEmpty) form.item,
      if (form.qty.isNotEmpty &&
          !form.item.toLowerCase().contains(form.qty.toLowerCase()))
        form.item.isEmpty ? 'Qty ${form.qty}' : 'qty ${form.qty}',
    ].join(', ');
    final lines = [
      if (what.isNotEmpty) '• ${what[0].toUpperCase()}${what.substring(1)}',
      if (form.shipTo.isNotEmpty) '• Ship to ${form.shipTo}',
      if (form.neededBy != null)
        '• Needed by ${form.text(OrderField.neededBy)}',
    ];
    final sign = from.trim().split(RegExp(r'\s+')).first;
    return [
      '${first.isEmpty ? 'Hi' : 'Hi $first'}, can you put in an order'
          '${form.shipTo.isEmpty ? '' : ' for ${form.shipTo}'}?',
      if (lines.isNotEmpty) lines.join('\n'),
      sign.isEmpty ? 'Thanks!' : 'Thanks! — $sign',
    ].join('\n\n');
  }

  static String subject(OrderForm form) {
    final what = form.shipTo.isNotEmpty ? form.shipTo : form.item;
    return what.isEmpty ? 'Order' : 'Order for $what';
  }
}

@immutable
class OrderReply {
  const OrderReply({required this.form});

  final OrderForm form;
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
    r'^\s*[-*•]?\s*(ITEM|QTY|QUANTITY|SHIP TO|NEEDED BY)\s*:(.*)$',
    caseSensitive: false,
  );

  static OrderReply order(
    String raw, {
    required String source,
    required DateTime saidOn,
    required OrderForm known,
    List<String> notPlaces = const [],
  }) {
    final names = {
      for (final n in notPlaces)
        for (final w in n.split(RegExp(r'\s+')))
          if (w.isNotEmpty) NameShortlist.soundKey(w),
    };
    bool aName(String text) => text
        .split(RegExp(r'\s+'))
        .any((w) => names.contains(NameShortlist.soundKey(w)));
    var form = known;
    final days = TaskCalendar(saidOn, length: 60);
    for (final line in _tidy(raw).split('\n')) {
      final m = _orderLine.firstMatch(line);
      if (m == null) continue;
      final said = _said(m.group(2)!, source);
      if (said == null) continue;
      switch (m.group(1)!.toUpperCase()) {
        case 'ITEM':
          if (form.item.isEmpty) form = form.copyWith(item: said.value);
        case 'QTY' || 'QUANTITY':
          if (form.qty.isEmpty) form = form.copyWith(qty: said.value);
        case 'SHIP TO':
          if (form.shipTo.isEmpty && !aName(said.value)) {
            form = form.copyWith(shipTo: said.value);
          }
        case 'NEEDED BY':
          final day = days.pick(said.words).date ?? days.pick(said.value).date;
          if (form.neededBy == null && day != null) {
            form = form.copyWith(neededBy: () => day);
          }
      }
    }
    return OrderReply(form: form);
  }

  static ({String value, String words})? _said(String field, String source) {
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
    final exact = Quotes.verbatimFrom(words, source);
    if (exact == null) return null;
    return (value: value, words: exact);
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

  Future<void> edit(TaskDraft next) => replace(next.copyWith(edited: true));

  Future<void> replace(TaskDraft next) async {
    _runs++;
    _tone = null;
    _draft = next;
    _state = DraftState.ready;
    _changed();
    await save(next);
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}
