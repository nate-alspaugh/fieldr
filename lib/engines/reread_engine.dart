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

class RereadEngine implements CoverageEngine {
  RereadEngine(this._judge, {this.windowTokens = ModelConfig.llmMaxTokens});

  final Judge _judge;
  final int windowTokens;

  static const double switchAt = 0.8;
  static const double measureFrom = 0.7;
  static const int keepNewestChars = 300;
  static const int refoldAboveChars = 900;
  static const int topicReplyTokens = 64;
  static const int maxTopicReplyTokens = 384;
  static const int minReplyTokens = 64;
  static const int replyMarginTokens = 16;
  static const int taskReplyTokens = 256;
  static const int summaryReplyTokens = 120;

  static const Set<String> _trivialSingleWords = {
    'a', 'an', 'the', 'and', 'or', 'but', 'if', 'in', 'on', 'at', 'to', 'for',
    'of', 'with', 'by', 'from', 'up', 'about', 'into', 'over', 'is', 'am',
    'are', 'was', 'were', 'be', 'been', 'have', 'has', 'had', 'do', 'does',
    'did', 'i', 'me', 'my', 'we', 'our', 'you', 'your', 'he', 'him', 'his',
    'she', 'her', 'it', 'its', 'they', 'them', 'their', 'this', 'that', 'so',
    'just', 'some', 'then', 'there', 'here', 'out', 'not', 'no', 'yes',
    'uh', 'um', 'er', 'ah', 'hmm', 'mm', 'okay', 'ok', 'yeah', 'yep', 'well',
    'like',
  };

  final Set<String> _open = {};
  RunningSummary? _summary;

  int _checks = 0;

  double _charsPerToken = 3.5;

  RunningSummary? get summary => _summary;

  static const String intro =
      'Below is a live speech-to-text recap of a customer visit, spoken by a '
      'field sales rep. It has no punctuation or capitals.';

  static const String topicRules = '''
A topic counts as covered only when words already in the recap genuinely prove it. Mentioning a related word in passing is not enough, and do not guess what the speaker is about to say.

For each covered topic, copy the shortest phrase from the recap that fully proves it, word for word. Leave out unrelated words around it. Never use the same words for two topics. Write no line at all for a topic that is not covered.''';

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
Look for FUTURE tasks only in the newest sentences:
"""
{{newPart}}
"""

FIRST decide if the newest sentences contain a FUTURE action that still needs to happen later.
Most sentences hold NO task. Past-tense recap of what ALREADY happened on this visit ("met with", "talked to", "brought up", "chatted", "visited", "they are struggling", "they liked that") is NEVER a task. A customer wanting or needing something is not a task unless a day is named or the rep says what will be done.
If there is NO future action in the newest sentences, answer ONLY:
NO TASK

Only if there IS a clear future action, classify its kind:
visit: a FUTURE visit the rep still needs to make later (NOT the visit that just happened).
call: the rep still needs to phone someone.
message: the rep still needs to send someone a text or email.
order: the rep needs a teammate to place an order for a customer.
other: another concrete future action the rep has to do.
check: someone other than the rep promised to do something later (for example "he said he would mail the check"), so the rep checks that it happened.

Calendar (copy days exactly as written here):
{{calendar}}

People:
{{people}}

Tasks already listed:
{{open}}

Write each new future task as one line with these parts:
TASK | words: ... | kind: ... | person: ... | day: ... | time: ... | channel: ... | what: ... | why: ...
words: the shortest phrase from the newest sentences that proves the task, copied word for word.
kind: visit, call, message, order, other or check.
person: who it is with. Look for the name anywhere in the recap; "him", "her", "them" or "they" means the contact person named earlier. Write their P number from People, a new name, or - when no one is named. When two people have names that sound alike, pick the one whose company was named. For an order, the teammate who will place it, picked first from those who take orders.
day: one day copied from the calendar, written the way the calendar writes it. "by friday" means that friday. If no day was said, write -.
time: a spoken clock time in 24-hour HH:MM (for example "three pm" -> 15:00, "nine am" -> 09:00), or before lunch, afternoon, end of day, or -.
channel: for a call or a message, call, text or email, and a few words on why. Otherwise -.
what: a specific, concrete action in a few words using the visit context (for example "Follow up on 16-tire order", NOT generic "meeting with them"). For an order, only the items and amounts that were said. Never add sizes, brands or prices.
why: why it matters, in a few words from what was said.
If the newest sentences say again a task already listed (the same thing to do, with the same person), write this instead:
SAME | task: T number | words: the words in the newest sentences that say it again''';

  static const String tasksOnly = '''
$intro

The recap so far:
{{recap}}

$taskJob

If there is no future task, answer ONLY: NO TASK''';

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
    _summary = null;
  }

  static int topicReplyTokensFor(int itemCount) =>
      (itemCount * 28).clamp(topicReplyTokens, maxTopicReplyTokens);

  static bool isUsableQuote(String quote) {
    final words = quote
        .trim()
        .split(RegExp(r'\s+'))
        .map((w) => w.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), ''))
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.isEmpty) return false;
    if (words.length == 1) {
      return !_trivialSingleWords.contains(words.single);
    }
    return words.any((w) => !_trivialSingleWords.contains(w));
  }

  static List<TopicHit> dropCollidingQuotes(List<TopicHit> hits) {
    final flat = [for (final h in hits) Quotes.flatten(h.quote)];
    final shared = <int>{};
    for (var i = 0; i < hits.length; i++) {
      for (var j = i + 1; j < hits.length; j++) {
        if (hits[i].label == hits[j].label) continue;
        final a = flat[i];
        final b = flat[j];
        if (a.isEmpty || b.isEmpty) continue;
        if (a.contains(b) || b.contains(a)) {
          final shorter = a.length < b.length ? a.length : b.length;
          final longer = a.length > b.length ? a.length : b.length;
          if (shorter / longer >= 0.85) {
            shared.add(i);
            shared.add(j);
          }
        }
      }
    }
    return [
      for (var i = 0; i < hits.length; i++)
        if (!shared.contains(i)) hits[i],
    ];
  }

  List<ChecklistItem> _asking(List<ChecklistItem> items) => [
        for (final item in items)
          if (!item.isBlank &&
              (item.status != Coverage.covered || _open.contains(item.label)))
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
    if (tasks != null) {
      return tasksOnly
          .replaceAll('{{recap}}', _recap(transcript, summary))
          .replaceAll('{{newPart}}', tasks.newPart)
          .replaceAll('{{calendar}}', tasks.calendar.block)
          .replaceAll('{{people}}', tasks.peopleBlock)
          .replaceAll('{{open}}', tasks.openBlock);
    }
    return template
        .replaceAll('{{recap}}', _recap(transcript, summary))
        .replaceAll('{{items}}', Quotes.itemsBlockFor(asking));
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
    final sw = Stopwatch()..start();

    final hits = <TopicHit>[];
    if (asking.isNotEmpty) {
      hits.addAll(await _checkTopics(transcript, asking));
    }

    final taskReply = tasks == null
        ? TaskReply.none
        : await _checkTasks(transcript, tasks);

    sw.stop();
    return CheckResult(
      hits: hits,
      millis: sw.elapsedMilliseconds,
      tasks: taskReply,
    );
  }

  Future<List<TopicHit>> _checkTopics(
    String transcript,
    List<ChecklistItem> asking,
  ) async {
    final sw = Stopwatch()..start();
    final maxOut = topicReplyTokensFor(asking.length);
    final prepared = await _preparePrompt(
      transcript: transcript,
      maxOut: maxOut,
      build: (s) => promptFor(transcript, asking, null, s),
    );
    final turn = await _judge.open(maxOutputTokens: prepared.replyCap);
    final setupMs = sw.elapsedMilliseconds;
    final Reply reply;
    try {
      reply = await turn.ask(prepared.prompt);
    } finally {
      await turn.close();
    }
    final n = ++_checks;

    final claimed =
        Quotes.parseLines(reply.text, [for (final i in asking) i.label]);
    final candidates = <TopicHit>[];
    final rejected = <String>[];
    for (final hit in claimed) {
      final exact = Quotes.verbatimFrom(hit.quote, transcript);
      if (exact == null || !isUsableQuote(exact)) {
        rejected.add('${hit.label}<-"${Quotes.clip(hit.quote)}"');
        continue;
      }
      candidates.add(TopicHit(label: hit.label, quote: exact));
    }
    final hits = dropCollidingQuotes(candidates);
    for (final hit in candidates) {
      if (!hits.contains(hit)) {
        rejected.add('${hit.label}<-shared"${Quotes.clip(hit.quote)}"');
      }
    }
    _open
      ..removeWhere((label) => asking.any((i) => i.label == label))
      ..addAll([
        for (final hit in hits)
          if (Quotes.reachesEnd(hit.quote, transcript)) hit.label,
      ]);

    sw.stop();
    DiagLog.line('FNCHECK engine=$name job=topics n=$n '
        'total=${sw.elapsedMilliseconds}ms setup=${setupMs}ms '
        'ttft=${reply.firstTokenMs}ms outTok=${reply.outTokens} '
        'promptChars=${prepared.prompt.length} promptTok=${prepared.sized}'
        '${prepared.measured ? ' measuredBeforeAsk' : ''} '
        'window=$windowTokens '
        '${prepared.summarizedMs > 0 ? 'summarizedMs=${prepared.summarizedMs} ' : ''}'
        '${prepared.usedSummary ? 'summaryUpTo=${_summary!.upTo} ' : ''}'
        '${prepared.sized + maxOut > switchAt * windowTokens ? 'overBudget ' : ''}'
        '${prepared.replyCap < maxOut ? 'replyCap=${prepared.replyCap} ' : ''}'
        'asked=${[for (final i in asking) i.label]} '
        'hits=${[for (final h in hits) h.label]} open=${_open.toList()} '
        '${rejected.isEmpty ? '' : 'rejected=$rejected '}'
        'raw="${Quotes.clip(reply.text)}"');
    return hits;
  }

  Future<TaskReply> _checkTasks(String transcript, TaskAsk tasks) async {
    final sw = Stopwatch()..start();
    const maxOut = taskReplyTokens;
    final prepared = await _preparePrompt(
      transcript: transcript,
      maxOut: maxOut,
      build: (s) => promptFor(transcript, const [], tasks, s),
    );
    final turn = await _judge.open(maxOutputTokens: prepared.replyCap);
    final setupMs = sw.elapsedMilliseconds;
    final Reply reply;
    try {
      reply = await turn.ask(prepared.prompt);
    } finally {
      await turn.close();
    }
    final n = ++_checks;
    final taskRows = [
      for (final row in reply.text.split('\n'))
        if (TaskLines.isTaskLine(row)) row,
    ];
    final taskReply = _taskReply(taskRows, tasks.newPart, transcript);
    sw.stop();
    DiagLog.line('FNCHECK engine=$name job=tasks n=$n '
        'total=${sw.elapsedMilliseconds}ms setup=${setupMs}ms '
        'ttft=${reply.firstTokenMs}ms outTok=${reply.outTokens} '
        'promptChars=${prepared.prompt.length} promptTok=${prepared.sized}'
        '${prepared.measured ? ' measuredBeforeAsk' : ''} '
        'window=$windowTokens '
        '${prepared.summarizedMs > 0 ? 'summarizedMs=${prepared.summarizedMs} ' : ''}'
        '${prepared.usedSummary ? 'summaryUpTo=${_summary!.upTo} ' : ''}'
        '${prepared.sized + maxOut > switchAt * windowTokens ? 'overBudget ' : ''}'
        '${prepared.replyCap < maxOut ? 'replyCap=${prepared.replyCap} ' : ''}'
        'taskLines=${taskReply.lines.length} same=${taskReply.same.length} '
        '${taskReply.rejected.isEmpty ? '' : 'taskRejected=${taskReply.rejected} '}'
        'raw="${Quotes.clip(reply.text)}"');
    return taskReply;
  }

  Future<_PreparedPrompt> _preparePrompt({
    required String transcript,
    required int maxOut,
    required String Function(RunningSummary? summary) build,
  }) async {
    var prompt = build(null);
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
        prompt = build(_summary);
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
    return _PreparedPrompt(
      prompt: prompt,
      sized: sized,
      measured: size.measured,
      replyCap: replyCap,
      summarizedMs: summarizedMs,
      usedSummary: usedSummary,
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

  String? _quoteInNewest(String quote, String newPart, String transcript) {
    final direct = Quotes.verbatimFrom(quote, newPart);
    if (direct != null) return direct;
    final full = Quotes.verbatimFrom(quote, transcript);
    if (full == null) return null;
    final newTrim = newPart.trim();
    if (newTrim.isEmpty) return null;
    final newStart = transcript.lastIndexOf(newTrim);
    final quoteAt = transcript.lastIndexOf(full);
    if (newStart >= 0 && quoteAt >= 0 && quoteAt + full.length > newStart) {
      return full;
    }
    return null;
  }

  TaskReply _taskReply(
    List<String> rows,
    String newPart,
    String transcript,
  ) {
    final parsed = TaskLines.parse(rows.join('\n'));
    final lines = <TaskLine>[];
    final same = <SameLine>[];
    final rejected = [
      for (final b in parsed.bad) 'unreadable "${Quotes.clip(b)}"',
    ];
    for (final line in parsed.lines) {
      final exact = _quoteInNewest(line.quote, newPart, transcript);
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
      final exact = _quoteInNewest(s.quote, newPart, transcript);
      if (exact == null) {
        rejected.add('${s.ref} not in newest sentences "${Quotes.clip(s.quote)}"');
        continue;
      }
      same.add(SameLine(ref: s.ref, quote: exact));
    }
    return TaskReply(lines: lines, same: same, rejected: rejected);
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
  Future<void> end() async {}
}

class _PreparedPrompt {
  const _PreparedPrompt({
    required this.prompt,
    required this.sized,
    required this.measured,
    required this.replyCap,
    required this.summarizedMs,
    required this.usedSummary,
  });

  final String prompt;
  final int sized;
  final bool measured;
  final int replyCap;
  final int summarizedMs;
  final bool usedSummary;
}
