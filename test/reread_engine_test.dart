import 'package:flutter_test/flutter_test.dart';

import 'package:field_note_capture/checklist_source.dart';
import 'package:field_note_capture/coverage_checklist.dart';
import 'package:field_note_capture/engines/reread_engine.dart';
import 'package:field_note_capture/judge_model.dart';
import 'package:field_note_capture/live_tasks.dart';
import 'package:field_note_capture/people.dart';
import 'package:field_note_capture/task_calendar.dart';
import 'package:field_note_capture/tasks.dart';

class FakeJudge implements Judge {
  FakeJudge(this.answer, {this.tokens});

  final String Function(String prompt) answer;
  int Function(String prompt)? tokens;
  final List<String> asked = [];
  final List<int> caps = [];
  final List<String> calls = [];

  @override
  Future<JudgeTurn> open({required int maxOutputTokens}) async {
    calls.add('open');
    caps.add(maxOutputTokens);
    return _FakeTurn(this);
  }
}

class _FakeTurn implements JudgeTurn {
  _FakeTurn(this.judge);

  final FakeJudge judge;

  @override
  Future<int> sizeInTokens(String prompt) async {
    judge.calls.add('tokenize');
    return judge.tokens?.call(prompt) ?? prompt.length ~/ 4;
  }

  @override
  Future<Reply> ask(
    String prompt, {
    void Function(String piece)? onPiece,
  }) async {
    judge.calls.add('ask');
    judge.asked.add(prompt);
    return Reply(
      text: judge.answer(prompt),
      millis: 1,
      firstTokenMs: 1,
      outTokens: 1,
    );
  }

  @override
  Future<void> close() async => judge.calls.add('close');
}

void main() {
  const before =
      'met with rick over at springsteen trucking they are going through a '
      'hard quarter this year it was a good opportunity for me to bring up our '
      'payment plans and they really liked that so from there we chatted a bit '
      'more and we have';

  late List<ChecklistItem> items;

  setUp(() async {
    items = (await const BuiltInChecklistSource().load()).first.items;
    for (final item in items) {
      if (item.label != 'Next visit') {
        item.status = Coverage.covered;
        item.evidence = item.label == 'Contact'
            ? 'met with rick over at springsteen trucking'
            : 'bring up our payment plans';
      }
    }
  });

  test('valid topic hits land in a single pass with no second veto LLM call',
      () async {
    for (final item in items) {
      item.clear();
    }
    const sentence = 'met with bill over at racon trucking';
    final judge = FakeJudge(
      (_) => 'Contact | met with bill over at racon trucking',
    );
    final engine = RereadEngine(judge);
    await engine.begin(items);

    final result = await engine.check(sentence, items);

    expect(result.hits.single.label, 'Contact');
    expect(result.hits.single.quote, 'met with bill over at racon trucking');
    expect(judge.asked, hasLength(1));
  });

  test('two topics covered in the same sentence both land when quotes differ',
      () async {
    for (final item in items) {
      item.clear();
    }
    const sentence = 'met with rick to work through our payment plans';
    final judge = FakeJudge(
      (_) => 'Contact | met with rick\nFinancing | work through our payment plans',
    );
    final engine = RereadEngine(judge);
    await engine.begin(items);

    final result = await engine.check(sentence, items);

    expect(result.hits.map((h) => h.label), ['Contact', 'Financing']);
    expect(judge.asked, hasLength(1));
  });

  test('exact same phrase stolen by two topics is rejected for both', () async {
    for (final item in items) {
      item.clear();
    }
    const sentence = 'we opened up our payment plans for them';
    final judge = FakeJudge(
      (_) => 'Contact | opened up our payment plans for them\n'
          'Financing | we opened up our payment plans for them',
    );
    final engine = RereadEngine(judge);
    await engine.begin(items);

    final result = await engine.check(sentence, items);

    expect(result.hits, isEmpty);
  });

  test('trivial single filler quotes are rejected, concrete ones survive', () {
    expect(RereadEngine.isUsableQuote('um'), isFalse);
    expect(RereadEngine.isUsableQuote('some'), isFalse);
    expect(RereadEngine.isUsableQuote('the'), isFalse);
    expect(RereadEngine.isUsableQuote('wednesday'), isTrue);
    expect(RereadEngine.isUsableQuote('met with bill'), isTrue);
  });

  test('number normalization snaps ASR words cleanly in a single pass',
      () async {
    const full = 'he said they are running forty trucks out of the yard';
    final custom = [
      ChecklistItem(
        label: 'Fleet size',
        criteria: 'How many trucks, trailers or machines they run.',
      ),
    ];
    final judge = FakeJudge((_) => 'Fleet size | running 40 trucks');
    final engine = RereadEngine(judge);
    await engine.begin(custom);

    final result = await engine.check(full, custom);

    expect(result.hits.single.quote, 'running forty trucks');
    expect(judge.asked, hasLength(1));
  });

  test('reply token cap scales up for 10-15 item checklists', () async {
    final many = [
      for (var i = 1; i <= 15; i++)
        ChecklistItem(label: 'Topic $i', criteria: 'Meaning for topic $i'),
    ];
    final judge = FakeJudge((_) => 'NONE');
    final engine = RereadEngine(judge);
    await engine.begin(many);

    await engine.check(before, many);

    expect(judge.caps.first, RereadEngine.topicReplyTokensFor(15));
    expect(judge.caps.first, 384);
  });

  test('0ms task cue gate filters past-tense recaps and catches real actions',
      () {
    expect(LiveTasks.hasTaskCue('met with bill over at racon trucking'), isFalse);
    expect(LiveTasks.hasTaskCue('really in a pinch'), isFalse);
    expect(LiveTasks.hasTaskCue('and they have been struggling financially so i brought up'), isFalse);
    expect(LiveTasks.hasTaskCue('um options for them'), isFalse);
    expect(LiveTasks.hasTaskCue('they are pretty stoked about that'), isFalse);

    expect(LiveTasks.hasTaskCue('i need to send them the q4 pricing'), isTrue);
    expect(LiveTasks.hasTaskCue('call karen'), isTrue);
    expect(LiveTasks.hasTaskCue('he said he would mail the check'), isTrue);
    expect(LiveTasks.hasTaskCue('heading back next tuesday with a quote'), isTrue);
    expect(LiveTasks.hasTaskCue('karen asked if i can email her by friday'), isTrue);
  });

  group('task part', () {
    final calendar = TaskCalendar(DateTime(2026, 10, 29));

    TaskAsk ask(String newPart) => TaskAsk(
          calendar: calendar,
          people: const [],
          open: const [],
          newPart: newPart,
        );

    test('topics and tasks run as separate focused passes with their own caps',
        () async {
      final judge = FakeJudge((_) => 'NONE');
      final engine = RereadEngine(judge);
      await engine.begin(items);

      await engine.check(before, items);
      expect(judge.asked, hasLength(1));
      expect(judge.asked.single, contains('Topics to look for'));
      expect(judge.asked.single, isNot(contains('Look for FUTURE tasks')));
      expect(judge.caps.first, RereadEngine.topicReplyTokens);

      judge.asked.clear();
      judge.caps.clear();
      await engine.check(before, items, tasks: ask('and we have'));
      expect(judge.asked, hasLength(2));
      expect(judge.asked[0], contains('Topics to look for'));
      expect(judge.asked[0], isNot(contains('Look for FUTURE tasks')));
      expect(judge.asked[1], contains('Look for FUTURE tasks'));
      expect(judge.asked[1], contains('Thu Oct 29 (today)'));
      expect(judge.asked[1], isNot(contains('Topics to look for')));
      expect(judge.caps.where((c) => c != 1).toList(), [
        RereadEngine.topicReplyTokens,
        RereadEngine.taskReplyTokens,
      ]);
    });

    test('runs only the task pass when all topics are already covered',
        () async {
      for (final item in items) {
        item.status = Coverage.covered;
      }
      final judge = FakeJudge((_) => 'NO TASK');
      final engine = RereadEngine(judge);
      await engine.begin(items);

      expect((await engine.check(before, items)).millis, 0);
      await engine.check(before, items, tasks: ask('and we have'));
      expect(judge.asked.single, contains('Look for FUTURE tasks'));
      expect(judge.asked.single, isNot(contains('Topics to look for')));
    });

    test('a task proved only by older sentences is refused', () async {
      for (final item in items) {
        item.status = Coverage.covered;
      }
      final judge = FakeJudge((_) =>
          'TASK | words: bring up our payment plans | kind: other | '
          'what: payment plans\n'
          'TASK | words: we chatted a bit more | kind: visit | '
          'what: drop off the order');
      final engine = RereadEngine(judge);
      await engine.begin(items);

      final result = await engine.check(before, items,
          tasks: ask('from there we chatted a bit more and we have'));

      expect(result.tasks.lines.single.quote, 'we chatted a bit more');
      expect(result.tasks.rejected.single, contains('not in newest sentences'));
    });

    test('a task quote spanning previous + newest sentence is accepted',
        () async {
      for (final item in items) {
        item.status = Coverage.covered;
      }
      const full =
          "met with rick i'll be meeting with them again next week tuesday at three pm";
      final judge = FakeJudge((_) =>
          'TASK | words: meeting with them again next week tuesday at three pm | '
          'kind: visit | person: Rick | day: Tue Nov 3 | time: 15:00 | '
          'what: follow up on tire order | why: 16 tires');
      final engine = RereadEngine(judge);
      await engine.begin(items);

      final result = await engine.check(full, items,
          tasks: ask('tuesday at three pm'));

      expect(result.tasks.lines, hasLength(1));
      expect(result.tasks.lines.single.day, 'Tue Nov 3');
      expect(result.tasks.lines.single.time, '15:00');
      expect(result.tasks.rejected, isEmpty);
    });

    test('positional pipe task lines without repeated field labels still parse',
        () {
      const raw =
          'TASK | words: go over the lease renewal call her monday at nine in the morning | '
          'call | P2 | Mon Dec 7 | 09:00 | call | lease renewal | Calendar: Sun Dec 6';
      final parsed = TaskLines.parse(raw);

      expect(parsed.bad, isEmpty);
      expect(parsed.lines, hasLength(1));
      final line = parsed.lines.single;
      expect(line.kind, 'call');
      expect(line.person, 'P2');
      expect(line.day, 'Mon Dec 7');
      expect(line.time, '09:00');
      expect(line.channel, 'call');
      expect(line.what, 'lease renewal');
      expect(line.why, isEmpty);
    });
  });

  test('short prompts do not open a separate tokenize session', () async {
    final judge = FakeJudge((_) => 'NONE');
    final engine = RereadEngine(judge);
    await engine.begin(items);

    await engine.check(before, items);
    await engine.end();

    expect(judge.calls, ['open', 'ask', 'close']);
  });

  int estimateFor(String prompt) => (prompt.length / 3.5).ceil();

  List<ChecklistItem> pending() => [
        for (final i in items)
          if (i.status != Coverage.covered) i,
      ];

  test('near the window the reply cap fits the measured size, not the estimate',
      () async {
    for (final item in items) {
      item.status = Coverage.covered;
    }
    final ask = TaskAsk(
      calendar: TaskCalendar(DateTime(2026, 10, 29)),
      people: [
        for (var i = 0; i < 80; i++)
          Person(name: 'Person Number$i', company: 'Company Number$i'),
      ],
      open: const [],
      newPart: 'word',
    );
    final estimate = estimateFor(
        RereadEngine(FakeJudge((_) => '')).promptFor('word', const [], ask));
    final window =
        ((estimate + RereadEngine.taskReplyTokens) / 0.75).ceil();
    final measured = window - 100;
    final judge = FakeJudge((_) => 'NONE', tokens: (_) => measured);
    final engine = RereadEngine(judge, windowTokens: window);
    await engine.begin(items);

    await engine.check('word', items, tasks: ask);

    expect(measured + judge.caps.last,
        window - RereadEngine.replyMarginTokens);
    expect(judge.calls, ['open', 'tokenize', 'close', 'open', 'ask', 'close']);
  });

  test('the summary switch follows the measured size when the estimate under-counts',
      () async {
    final long = List.filled(300, 'word').join(' ');
    final estimate = estimateFor(
        RereadEngine(FakeJudge((_) => '')).promptFor(long, pending()));
    final window =
        ((estimate + RereadEngine.topicReplyTokens) / 0.75).ceil();
    final judge = FakeJudge(
      (p) => p.contains('Write a short summary') ? 'rick, payment plans' : 'NONE',
      tokens: (p) => p.length ~/ 2,
    );
    final engine = RereadEngine(judge, windowTokens: window);
    await engine.begin(items);

    await engine.check(long, items);

    expect(engine.summary, isNotNull);
    expect(judge.asked.last, contains('EARLIER IN THE NOTE'));
  });

  test('past 80% of the window the older part folds into a running summary',
      () async {
    final long = List.filled(300, 'word').join(' ');
    final judge = FakeJudge(
      (p) => p.contains('Write a short summary') ? 'rick, payment plans' : 'NONE',
    );
    final engine = RereadEngine(judge, windowTokens: 800);
    await engine.begin(items);

    await engine.check(long, items);

    expect(engine.summary!.upTo, long.length - RereadEngine.keepNewestChars);
    expect(judge.asked.last, contains('EARLIER IN THE NOTE'));
    expect(judge.asked.last, contains('rick, payment plans'));
    expect(judge.asked.last, isNot(contains(long)));

    final summaries =
        judge.asked.where((p) => p.contains('Write a short summary'));
    await engine.check('$long more words', items);
    expect(summaries, hasLength(1), reason: 'no refold until 900 new chars');
  });
}
