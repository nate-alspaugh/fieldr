import '../coverage_checklist.dart';
import '../coverage_engine.dart';
import '../diag_log.dart';
import '../judge_model.dart';

class RereadEngine implements CoverageEngine {
  RereadEngine(this._model);

  final JudgeModel _model;

  final Set<String> _open = {};

  int _checks = 0;

  static const String template = '''
Below is a live speech-to-text recap of a customer visit, spoken by a field sales rep. It has no punctuation or capitals, and the last word may be cut off.

The recap so far:
"""
{{transcript}}
"""

Topics to look for in the recap:
{{items}}
{{open}}
A topic counts as covered only when words already in the recap prove it on their own. Do not guess what the speaker is about to say.

For each covered topic, copy the speaker's exact words that prove it: the whole phrase that proves it, from where it starts to where it ends, and nothing after. Never use the same words for two topics. Write no line at all for a topic that is not covered.

Answer only with lines like this:
topic name | exact words from the recap

If none of these topics is covered, answer NONE.''';

  @override
  String get name => 'reread';

  @override
  Future<void> begin(List<ChecklistItem> items) async {
    _checks = 0;
    _open.clear();
  }

  List<ChecklistItem> _asking(List<ChecklistItem> items) => [
        for (final item in items)
          if (item.status != Coverage.covered || _open.contains(item.label))
            item,
      ];

  String promptFor(String transcript, List<ChecklistItem> asking) {
    final open = [
      for (final item in asking)
        if (item.status == Coverage.covered)
          '${item.label} was found already, and its proof so far is '
              '"${item.evidence}". The recap has grown since, so that phrase '
              'may be longer now. Give the whole phrase that proves '
              '${item.label}, and stop where that proof ends.',
    ];
    return template
        .replaceAll('{{transcript}}', transcript)
        .replaceAll('{{items}}', Quotes.itemsBlockFor(asking))
        .replaceAll('{{open}}', open.isEmpty ? '' : '\n${open.join('\n')}\n');
  }

  @override
  Future<CheckResult> check(String transcript, List<ChecklistItem> items) async {
    final asking = _asking(items);
    if (asking.isEmpty) return CheckResult.nothing;
    final sw = Stopwatch()..start();
    final prompt = promptFor(transcript, asking);
    final session = await _model.openSession(maxOutputTokens: 64);
    final setupMs = sw.elapsedMilliseconds;
    final Reply reply;
    try {
      reply = await JudgeModel.ask(session, prompt);
    } finally {
      await session.close();
    }
    sw.stop();
    _checks++;
    final claimed =
        Quotes.parseLines(reply.text, [for (final i in asking) i.label]);
    final hits = <TopicHit>[];
    final rejected = <String>[];
    for (final hit in claimed) {
      final exact = Quotes.verbatimFrom(hit.quote, transcript);
      if (exact == null) {
        rejected.add('${hit.label}<-"${Quotes.clip(hit.quote)}"');
      } else {
        hits.add(TopicHit(label: hit.label, quote: exact));
      }
    }
    _open
      ..removeWhere((label) => asking.any((i) => i.label == label))
      ..addAll([
        for (final hit in hits)
          if (Quotes.reachesEnd(hit.quote, transcript)) hit.label,
      ]);
    DiagLog.line('FNCHECK engine=$name n=$_checks '
        'total=${sw.elapsedMilliseconds}ms setup=${setupMs}ms '
        'ttft=${reply.firstTokenMs}ms outTok=${reply.outTokens} '
        'promptChars=${prompt.length} '
        'asked=${[for (final i in asking) i.label]} '
        'hits=${[for (final h in hits) h.label]} open=${_open.toList()} '
        '${rejected.isEmpty ? '' : 'rejected=$rejected '}'
        'raw="${Quotes.clip(reply.text)}"');
    return CheckResult(hits: hits, millis: sw.elapsedMilliseconds);
  }

  @override
  Future<void> end() async {}
}
