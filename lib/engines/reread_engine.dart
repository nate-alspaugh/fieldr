import '../coverage_checklist.dart';
import '../coverage_engine.dart';
import '../diag_log.dart';
import '../judge_model.dart';
import '../model_config.dart';
import '../tasks.dart';

class RunningSummary {
  const RunningSummary({required this.text, required this.upTo});

  final String text;
  final int upTo;
}

class _Vote {
  const _Vote(this.label, this.start, this.end, this.sentence, this.yes);

  final String label;
  final int start;
  final int end;
  final int sentence;
  final bool yes;

  bool overlaps(_Vote other) =>
      other.label == label && other.start < end && start < other.end;
}

class RereadEngine implements CoverageEngine {
  RereadEngine(this._judge, {this.windowTokens = ModelConfig.llmMaxTokens});

  final Judge _judge;
  final int windowTokens;

  static const double switchAt = 0.8;
  static const double measureFrom = 0.7;
  static const int keepNewestChars = 300;
  static const int refoldAboveChars = 900;
  static const int topicReplyTokens = 64;
  static const int minReplyTokens = 64;
  static const int replyMarginTokens = 16;
  static const int taskReplyTokens = 256;
  static const int confirmReplyTokens = 8;
  static const int summaryReplyTokens = 120;

  final Set<String> _open = {};
  final Map<String, _Vote> _votes = {};
  final Map<String, Reply> _confirmReplies = {};
  RunningSummary? _summary;

  int _checks = 0;

  Future<void> _counting = Future<void>.value();

  double _charsPerToken = 3.5;

  RunningSummary? get summary => _summary;

  static const String intro =
      'Below is a live speech-to-text recap of a customer visit, spoken by a '
      'field sales rep. It has no punctuation or capitals, and the last word '
      'may be cut off.';

  static const String topicRules = '''
A topic counts as covered only when words already in the recap prove it on their own. Do not guess what the speaker is about to say.

For each covered topic, copy the shortest phrase from the recap that fully proves it, word for word. Leave out the words around it that do not help prove it. The same words may prove more than one topic; then write a line for each of those topics. Write no line at all for a topic that is not covered.''';

  static const String template = '''
$intro

The recap so far:
{{recap}}

Topics to look for in the recap:
{{items}}

$topicRules

Answer only with lines like this:
topic name | exact words from the recap

If none of these topics is covered, answer NONE.''';

  static const String taskJob = '''
Look for tasks only in the newest sentences:
"""
{{newPart}}
"""

A task is something that has to be done later. Its kind is one of these:
visit: the rep goes to see a customer, for example to drop something off.
call: the rep phones someone.
message: the rep sends someone a text or an email.
order: the rep has a teammate place an order for a customer.
other: anything else the rep has to do.
check: someone other than the rep said they will do something (for example "he said he would mail the check"), so the rep checks that it happened.
Most sentences hold no task. A sentence that only tells what happened, what was talked about, or what someone asked about is not a task. A customer wanting or needing something is not a task by itself, unless a day is named or the rep says what will be done. Write a line only for something that has to be done later.

Calendar (copy days exactly as written here):
{{calendar}}

People:
{{people}}

Tasks already listed:
{{open}}

Write each new task as one line with these parts:
TASK | words: ... | kind: ... | person: ... | day: ... | time: ... | channel: ... | what: ... | why: ...
words: the shortest phrase from the newest sentences that proves the task, copied word for word.
kind: visit, call, message, order, other or check.
person: who it is with. Look for the name anywhere in the recap; "him" or "her" means the person named before. Write their P number from People, a new name, or - when no one is named. When two people have names that sound alike, pick the one whose company was named. For an order, the teammate who will place it, picked first from those who take orders.
day: one day copied from the calendar, written the way the calendar writes it. "by friday" means that friday. If no day was said, write -.
time: before lunch, afternoon, end of day, a clock time that was said as HH:MM, or -.
channel: for a call or a message, call, text or email, and a few words on why. Otherwise -.
what: what to do, in a few words, only from what was said. For an order, only the items and amounts that were said. Never add sizes, brands or prices.
why: why it matters, in a few words from what was said.
If the newest sentences say again a task already listed (the same thing to do, with the same person), write this instead:
SAME | task: T number | words: the words in the newest sentences that say it again
If the newest sentences hold no new task, write NO TASK.''';

  static const String combined = '''
$intro

The recap so far:
{{recap}}

You have two jobs: topics, then tasks.

JOB 1: TOPICS
Topics to look for in the recap:
{{items}}

$topicRules

Topic lines look like this:
topic name | exact words from the recap

JOB 2: TASKS
$taskJob

Answer with the topic lines first, then the task lines. Write nothing for a job that has nothing. If both have nothing, answer NONE.''';

  static const String tasksOnly = '''
$intro

The recap so far:
{{recap}}

$taskJob

Answer only with task lines. If there is no new task, answer NONE.''';

  static const String confirmHead = '''
A field sales rep said these exact words during a customer visit:
"{{quote}}"

They come from this sentence, which only shows what they refer to:
"{{sentence}}"

{{items}}

''';

  static const String confirmTemplate =
      '${confirmHead}Which one of these topics do these words prove on their own? Answer with only the topic name. If they prove none of them, answer NONE.';

  static const String alsoTemplate =
      '${confirmHead}Do these words prove the topic "{{topic}}" on their own? Answer YES or NO.';

  static const String summaryTemplate = '''
Below is the start of a speech-to-text recap of a customer visit, spoken by a field sales rep.
{{before}}
"""
{{older}}
"""

Write a short summary of it in under 80 words. Keep every name, company, product, amount, day and time, every promise, and everything the rep has to do. Write only the summary.''';

  @override
  String get name => 'reread';

  @override
  Future<void> begin(List<ChecklistItem> items) async {
    _checks = 0;
    _open.clear();
    _votes.clear();
    _confirmReplies.clear();
    _summary = null;
  }

  List<ChecklistItem> _asking(List<ChecklistItem> items) => [
        for (final item in items)
          if (item.status != Coverage.covered || _open.contains(item.label))
            item,
      ];

  String _recap(String transcript, RunningSummary? s) {
    if (s == null || s.upTo >= transcript.length) {
      return '"""\n$transcript\n"""';
    }
    return 'EARLIER IN THE NOTE (a short summary, not the exact words):\n'
        '${s.text}\n\n'
        'THE NEWEST PART, WORD FOR WORD:\n'
        '"""\n${transcript.substring(s.upTo).trim()}\n"""';
  }

  String promptFor(
    String transcript,
    List<ChecklistItem> asking, [
    TaskAsk? tasks,
    RunningSummary? summary,
  ]) {
    final base = tasks == null
        ? template
        : asking.isEmpty
            ? tasksOnly
            : combined;
    var prompt = base
        .replaceAll('{{recap}}', _recap(transcript, summary))
        .replaceAll('{{items}}', Quotes.itemsBlockFor(asking));
    if (tasks != null) {
      prompt = prompt
          .replaceAll('{{newPart}}', tasks.newPart)
          .replaceAll('{{calendar}}', tasks.calendar.block)
          .replaceAll('{{people}}', tasks.peopleBlock)
          .replaceAll('{{open}}', tasks.openBlock);
    }
    return prompt;
  }

  @override
  Future<CheckResult> check(
    String transcript,
    List<ChecklistItem> items, {
    TaskAsk? tasks,
    List<int> sentenceEnds = const [],
  }) async {
    final asking = _asking(items);
    if (asking.isEmpty && tasks == null) return CheckResult.nothing;
    await _counting;
    final sw = Stopwatch()..start();
    final maxOut = tasks == null ? topicReplyTokens : taskReplyTokens;
    var prompt = promptFor(transcript, asking, tasks);
    var size = await _size(prompt, maxOut);
    var summarizedMs = 0;
    var usedSummary = false;
    if (size.tokens + maxOut > switchAt * windowTokens) {
      final from = _summary?.upTo ?? 0;
      if (transcript.length - from > refoldAboveChars ||
          (_summary == null && transcript.length > keepNewestChars)) {
        final summarizing = Stopwatch()..start();
        await _summarize(transcript, size.tokens);
        summarizedMs = summarizing.elapsedMilliseconds;
      }
      usedSummary = _summary != null;
      if (usedSummary) {
        prompt = promptFor(transcript, asking, tasks, _summary);
        size = await _size(prompt, maxOut);
      }
    }
    final sized = size.tokens;
    final room = windowTokens - replyMarginTokens - sized;
    final replyCap = maxOut <= room
        ? maxOut
        : room < minReplyTokens
            ? minReplyTokens
            : room;
    final turn = await _judge.open(maxOutputTokens: replyCap);
    final setupMs = sw.elapsedMilliseconds;
    final Reply reply;
    try {
      reply = await turn.ask(prompt);
    } finally {
      await turn.close();
    }
    final n = ++_checks;

    final topicRows = <String>[];
    final taskRows = <String>[];
    for (final row in reply.text.split('\n')) {
      (TaskLines.isTaskLine(row) ? taskRows : topicRows).add(row);
    }
    final claimed = Quotes.parseLines(
        topicRows.join('\n'), [for (final i in asking) i.label]);
    final hits = <TopicHit>[];
    final rejected = <String>[];
    final refused = <String>[];
    var confirmMs = 0;
    for (final hit in claimed) {
      final exact = Quotes.verbatimFrom(hit.quote, transcript);
      if (exact == null) {
        rejected.add('${hit.label}<-"${Quotes.clip(hit.quote)}"');
        continue;
      }
      final item = asking.firstWhere((i) => i.label == hit.label);
      if (item.evidence != exact) {
        final confirming = Stopwatch()..start();
        final ok =
            await _confirms(item, exact, transcript, sentenceEnds, items);
        confirmMs += confirming.elapsedMilliseconds;
        if (!ok) {
          refused.add('${hit.label}<-"${Quotes.clip(exact)}"');
          continue;
        }
      }
      hits.add(TopicHit(label: hit.label, quote: exact));
    }
    _open
      ..removeWhere((label) => asking.any((i) => i.label == label))
      ..addAll([
        for (final hit in hits)
          if (Quotes.reachesEnd(hit.quote, transcript)) hit.label,
      ]);

    final taskReply =
        tasks == null ? TaskReply.none : _taskReply(taskRows, tasks.newPart);
    sw.stop();
    final head = 'FNCHECK engine=$name n=$n '
        'total=${sw.elapsedMilliseconds}ms setup=${setupMs}ms '
        'ttft=${reply.firstTokenMs}ms outTok=${reply.outTokens} '
        'promptChars=${prompt.length} promptTokSized=$sized ';
    final tail = 'window=$windowTokens '
        'tasks=${tasks == null ? 'no' : 'yes'} '
        'confirmMs=$confirmMs '
        '${summarizedMs > 0 ? 'summarizedMs=$summarizedMs ' : ''}'
        '${usedSummary ? 'summaryUpTo=${_summary!.upTo} ' : ''}'
        '${sized + maxOut > switchAt * windowTokens ? 'overBudget ' : ''}'
        '${replyCap < maxOut ? 'replyCap=$replyCap ' : ''}'
        'asked=${[for (final i in asking) i.label]} '
        'hits=${[for (final h in hits) h.label]} open=${_open.toList()} '
        '${rejected.isEmpty ? '' : 'rejected=$rejected '}'
        '${refused.isEmpty ? '' : 'refused=$refused '}'
        'taskLines=${taskReply.lines.length} same=${taskReply.same.length} '
        '${taskReply.rejected.isEmpty ? '' : 'taskRejected=${taskReply.rejected} '}'
        'raw="${Quotes.clip(reply.text)}"';
    if (size.measured) {
      DiagLog.line('${head}promptTok=$sized measuredBeforeAsk $tail');
    } else {
      _counting = Future(() => _count(n, prompt, head, tail));
    }
    return CheckResult(
      hits: hits,
      millis: sw.elapsedMilliseconds,
      tasks: taskReply,
    );
  }

  Future<({int tokens, bool measured})> _size(String prompt, int maxOut) async {
    final guess = (prompt.length / _charsPerToken).ceil();
    if (guess + maxOut < measureFrom * windowTokens) {
      return (tokens: guess, measured: false);
    }
    return (tokens: await _measure(prompt), measured: true);
  }

  Future<int> _measure(String prompt) async {
    final turn = await _judge.open(maxOutputTokens: 1);
    try {
      final tokens = await turn.sizeInTokens(prompt);
      if (tokens > 0) _charsPerToken = prompt.length / tokens;
      return tokens;
    } finally {
      await turn.close();
    }
  }

  Future<void> _count(int n, String prompt, String head, String tail) async {
    try {
      final tokenizing = Stopwatch()..start();
      final tokens = await _measure(prompt);
      DiagLog.line('${head}promptTok=$tokens '
          'tokenizeMs=${tokenizing.elapsedMilliseconds} '
          '${tokens == (prompt.length / 2).ceil() ? 'promptTokLooksEstimated ' : ''}'
          '$tail');
    } catch (e) {
      DiagLog.line('FNCHECK n=$n count failed: $e');
    }
  }

  TaskReply _taskReply(List<String> rows, String newPart) {
    final parsed = TaskLines.parse(rows.join('\n'));
    final lines = <TaskLine>[];
    final same = <SameLine>[];
    final rejected = [for (final b in parsed.bad) 'unreadable "${Quotes.clip(b)}"'];
    for (final line in parsed.lines) {
      final exact = Quotes.verbatimFrom(line.quote, newPart);
      if (exact == null) {
        rejected.add('not in newest sentences "${Quotes.clip(line.quote)}"');
        continue;
      }
      lines.add(TaskLine(
        checkOnIt: line.checkOnIt,
        kind: line.kind,
        person: line.person,
        day: line.day,
        time: line.time,
        channel: line.channel,
        what: line.what,
        why: line.why,
        quote: exact,
      ));
    }
    for (final s in parsed.same) {
      final exact = Quotes.verbatimFrom(s.quote, newPart);
      if (exact == null) {
        rejected.add('${s.ref} not in newest sentences "${Quotes.clip(s.quote)}"');
        continue;
      }
      same.add(SameLine(ref: s.ref, quote: exact));
    }
    return TaskReply(lines: lines, same: same, rejected: rejected);
  }

  static String sentenceAround(
    String transcript,
    int at,
    int end,
    List<int> sentenceEnds,
  ) {
    final from = sentenceEnds.lastWhere((e) => e <= at, orElse: () => 0);
    final to = sentenceEnds.firstWhere((e) => e >= end,
        orElse: () => transcript.length);
    return transcript
        .substring(from, to < transcript.length ? to : transcript.length)
        .trim();
  }

  Future<bool> _confirms(
    ChecklistItem item,
    String quote,
    String transcript,
    List<int> sentenceEnds,
    List<ChecklistItem> topics,
  ) async {
    final at = transcript.indexOf(quote);
    final end = at + quote.length;
    final sentence = sentenceEnds.where((e) => e < end).length;
    final ended = sentence < sentenceEnds.length;
    final said = sentenceAround(transcript, at, end, sentenceEnds);
    final vote = _votes['${item.label}|$quote|$ended'] ??=
        _Vote(item.label, at, end, sentence,
            await _asks(item, quote, said, ended, topics));
    if (!ended) {
      return vote.yes &&
          !_votes.values.any((other) =>
              other.label == vote.label &&
              other.sentence == sentence &&
              !other.yes);
    }
    var balance = 0;
    for (final other in _votes.values) {
      if (other.overlaps(vote)) balance += other.yes ? 1 : -1;
    }
    return vote.yes && balance >= 0;
  }

  Future<bool> _asks(
    ChecklistItem item,
    String quote,
    String said,
    bool ended,
    List<ChecklistItem> topics,
  ) async {
    final key = '$said|$quote|$ended';
    final earlier = _confirmReplies[key];
    final reply = earlier ??
        (_confirmReplies[key] =
            await _confirmReply(confirmPrompt(said, quote, topics)));
    final picked = Quotes.parseLines(reply.text, [for (final t in topics) t.label]);
    final first = picked.isEmpty ? null : picked.first.label;
    final also = first == null || first == item.label
        ? null
        : await _alsoProves(item, said, quote, topics);
    final yes = first == item.label || (also?.yes ?? false);
    DiagLog.line('FNCONFIRM ${item.label} ${yes ? 'yes' : 'no'} '
        'picked=${first ?? 'none'} '
        '${earlier == null ? reply.millis : 0}ms quote="$quote" '
        'said="${Quotes.clip(said)}" '
        'raw="${Quotes.clip(reply.text)}"${earlier == null ? '' : ' sameAsk'}'
        '${also == null ? '' : ' also=${also.yes ? 'yes' : 'no'} alsoMs=${also.reply.millis} alsoRaw="${Quotes.clip(also.reply.text)}"'}');
    return yes;
  }

  static String confirmPrompt(
    String said,
    String quote,
    List<ChecklistItem> topics, [
    String? topic,
  ]) =>
      (topic == null ? confirmTemplate : alsoTemplate)
          .replaceAll('{{sentence}}', said)
          .replaceAll('{{quote}}', quote)
          .replaceAll('{{items}}', Quotes.itemsBlockFor(topics))
          .replaceAll('{{topic}}', topic ?? '');

  Future<({bool yes, Reply reply})> _alsoProves(
    ChecklistItem item,
    String said,
    String quote,
    List<ChecklistItem> topics,
  ) async {
    final reply =
        await _confirmReply(confirmPrompt(said, quote, topics, item.label));
    return (yes: reply.text.trim().toUpperCase().startsWith('YES'), reply: reply);
  }

  Future<Reply> _confirmReply(String prompt) async {
    final turn = await _judge.open(maxOutputTokens: confirmReplyTokens);
    try {
      return await turn.ask(prompt);
    } finally {
      await turn.close();
    }
  }

  Future<void> _summarize(String transcript, int sized) async {
    final from = _summary?.upTo ?? 0;
    var cut = transcript.length - keepNewestChars;
    while (cut > from && cut < transcript.length && transcript[cut] != ' ') {
      cut++;
    }
    if (cut <= from) {
      DiagLog.line('FNSUMMARY skipped: nothing older to fold in '
          'promptTokSized=$sized upTo=$from');
      return;
    }
    final before = _summary == null
        ? ''
        : 'Summary of what came before it:\n${_summary!.text}\n\nWhat came next:';
    final prompt = summaryTemplate
        .replaceAll('{{before}}', before)
        .replaceAll('{{older}}', transcript.substring(from, cut).trim());
    final turn = await _judge.open(maxOutputTokens: summaryReplyTokens);
    final Reply reply;
    try {
      reply = await turn.ask(prompt);
    } finally {
      await turn.close();
    }
    _summary = RunningSummary(text: reply.text.trim(), upTo: cut);
    DiagLog.line('FNSUMMARY folded chars=$from..$cut of ${transcript.length} '
        'promptTokSized=$sized ${reply.millis}ms '
        'summary="${Quotes.clip(reply.text)}"');
  }

  @override
  Future<void> end() => _counting;
}
