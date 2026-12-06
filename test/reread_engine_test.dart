import 'package:flutter_test/flutter_test.dart';

import 'package:field_note_capture/checklist_source.dart';
import 'package:field_note_capture/coverage_checklist.dart';
import 'package:field_note_capture/engines/reread_engine.dart';
import 'package:field_note_capture/judge_model.dart';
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

bool isConfirm(String prompt) =>
    prompt.contains('Answer ONLY YES or NO.');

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

  test('a quote the confirm rejects does not prove the asked topic', () async {
    final judge = FakeJudge((p) => isConfirm(p)
        ? 'NO'
        : 'Next visit | met with rick over at springsteen trucking');
    final engine = RereadEngine(judge);
    await engine.begin(items);

    final result = await engine.check(before, items);

    expect(result.hits, isEmpty);
    expect(judge.asked.where(isConfirm), hasLength(1));
    expect(judge.asked.last, contains('TOPIC: Next visit'));
    expect(judge.asked.last, isNot(contains('TOPIC: Contact')));
  });

  test('the same refused topic, quote and sentence is not asked twice',
      () async {
    final judge = FakeJudge((p) => isConfirm(p)
        ? 'NO'
        : 'Next visit | met with rick over at springsteen trucking');
    final engine = RereadEngine(judge);
    await engine.begin(items);
    await engine.check(before, items, sentenceEnds: [before.length]);
    await engine.check('$before something', items,
        sentenceEnds: [before.length, '$before something'.length]);
    expect(judge.asked.where(isConfirm), hasLength(1));
  });

  test('confirm receives the full sentence context around the quote', () async {
    const first = 'met with rick over at springsteen trucking';
    const second = 'he said they are running forty trucks out of the yard';
    const full = '$first $second';
    final custom = [
      ChecklistItem(
        label: 'Fleet size',
        criteria: 'How many trucks, trailers or machines they run.',
      ),
    ];
    final judge = FakeJudge((p) => isConfirm(p)
        ? 'YES'
        : 'Fleet size | running 40 trucks');
    final engine = RereadEngine(judge);
    await engine.begin(custom);

    final result = await engine.check(
      full,
      custom,
      sentenceEnds: [first.length, full.length],
    );

    expect(result.hits.single.quote, 'running forty trucks');
    final confirmPrompt = judge.asked.where(isConfirm).single;
    expect(confirmPrompt, contains('"$second"'));
    expect(confirmPrompt, isNot(contains(first)));
  });

  test('two topics covered in the same sentence can both be confirmed',
      () async {
    for (final item in items) {
      item.clear();
    }
    const sentence = 'met with rick to work through our payment plans';
    final judge = FakeJudge((p) => isConfirm(p)
        ? 'YES'
        : 'Contact | met with rick\nFinancing | work through our payment plans');
    final engine = RereadEngine(judge);
    await engine.begin(items);

    final result = await engine.check(
      sentence,
      items,
      sentenceEnds: [sentence.length],
    );

    expect(result.hits.map((h) => h.label), ['Contact', 'Financing']);
    expect(judge.asked.where(isConfirm), hasLength(2));
  });

  test('a later sentence proves a topic even if an earlier sentence was refused',
      () async {
    for (final item in items) {
      item.clear();
    }
    const first = 'before and i forget i have to file my mileage report';
    const later = 'met with rick over at springsteen trucking';
    var quote = first;
    final judge = FakeJudge((p) => isConfirm(p)
        ? (p.contains('"$later"') ? 'YES' : 'NO')
        : 'Contact | $quote');
    final engine = RereadEngine(judge);
    await engine.begin(items);

    expect(
      (await engine.check(first, items, sentenceEnds: [first.length])).hits,
      isEmpty,
    );
    quote = later;
    final result = await engine.check(
      '$first $later',
      items,
      sentenceEnds: [first.length, '$first $later'.length],
    );

    expect(result.hits.single.quote, later);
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
      expect(judge.asked.single, isNot(contains('Look for tasks')));
      expect(judge.caps.first, RereadEngine.topicReplyTokens);

      judge.asked.clear();
      judge.caps.clear();
      await engine.check(before, items, tasks: ask('and we have'));
      expect(judge.asked, hasLength(2));
      expect(judge.asked[0], contains('Topics to look for'));
      expect(judge.asked[0], isNot(contains('Look for tasks')));
      expect(judge.asked[1], contains('Look for tasks'));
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
      expect(judge.asked.single, contains('Look for tasks'));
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
  });

  test('a check hands back its hits before the prompt is tokenized', () async {
    final judge = FakeJudge((p) => isConfirm(p) ? 'YES' : 'NONE');
    final engine = RereadEngine(judge);
    await engine.begin(items);

    await engine.check(before, items);
    expect(judge.calls, ['open', 'ask', 'close']);

    await engine.end();
    expect(judge.calls, ['open', 'ask', 'close', 'open', 'tokenize', 'close']);
  });

  test('the next check opens its session only after the last count closed',
      () async {
    final judge = FakeJudge((_) => 'NONE');
    final engine = RereadEngine(judge);
    await engine.begin(items);

    await engine.check(before, items);
    await engine.check('$before something', items);
    await engine.end();

    expect(judge.calls, [
      'open', 'ask', 'close', 'open', 'tokenize', 'close',
      'open', 'ask', 'close', 'open', 'tokenize', 'close',
    ]);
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

    await engine.end();
    judge.tokens = (p) => p.length ~/ 10;
    await engine.check('$long more words again', items);
    await engine.end();
    await engine.check('$long more words again and again', items);
    expect(judge.asked.last, contains('$long more words again and again'),
        reason: 'a check that fits by the measured size rereads the whole note');
  });
}
