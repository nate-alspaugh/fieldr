import 'package:flutter_test/flutter_test.dart';

import 'package:field_note_capture/checklist_source.dart';
import 'package:field_note_capture/coverage_checklist.dart';
import 'package:field_note_capture/coverage_engine.dart';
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

bool isConfirm(String prompt) => prompt.contains('Which one of these topics');

bool isAlso(String prompt) => prompt.contains('Do these words prove the topic');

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

  test('a quote that proves another topic never proves the asked topic', () async {
    final judge = FakeJudge((p) => isConfirm(p)
        ? 'Contact'
        : 'Next visit | met with rick over at springsteen trucking');
    final engine = RereadEngine(judge);
    await engine.begin(items);

    final result = await engine.check(before, items);

    expect(result.hits, isEmpty);
    expect(judge.asked.where(isConfirm), hasLength(1));
    expect(judge.asked.last, contains('TOPIC: Contact'));
  });

  test('the same refused pair is not asked twice', () async {
    final judge = FakeJudge((p) => isConfirm(p)
        ? 'Contact'
        : 'Next visit | met with rick over at springsteen trucking');
    final engine = RereadEngine(judge);
    await engine.begin(items);
    await engine.check(before, items);
    await engine.check('$before something', items);
    expect(judge.asked.where(isConfirm), hasLength(1));
  });

  test('a quote the AI confirms for the asked topic is kept', () async {
    const said = '$before something set up for next wednesday';
    final judge = FakeJudge((p) => isConfirm(p)
        ? 'Next visit'
        : 'Next visit | something set up for next wednesday');
    final engine = RereadEngine(judge);
    await engine.begin(items);

    final result = await engine.check(said, items);

    expect(result.hits.single.quote, 'something set up for next wednesday');
  });

  group('votes on one sentence', () {
    setUp(() {
      for (final item in items) {
        item.clear();
      }
    });

    test('one stray yes cannot overturn the refusals as the sentence grows (tn08)',
        () async {
      const growing = [
        'before and i forget',
        'before and i forget i have to file my',
        'before and i forget i have to file my mileage report by',
        'before and i forget i have to file my mileage report by the end of the',
        'before and i forget i have to file my mileage report by the end of the day',
      ];
      final votes = ['NONE', 'NONE', 'Next visit', 'NONE', 'Contact'];
      var said = '';
      final judge = FakeJudge((p) => isConfirm(p)
          ? (votes.length > 1 ? votes.removeAt(0) : votes.single)
          : 'Contact | $said');
      final engine = RereadEngine(judge);
      await engine.begin(items);

      for (final s in growing) {
        said = s;
        expect((await engine.check(s, items)).hits, isEmpty, reason: s);
      }
      final full = growing.last;
      expect(
          (await engine.check(full, items, sentenceEnds: [full.length])).hits,
          isEmpty,
          reason: 'the fresh confirm once the sentence ended');
      expect(
          (await engine.check(full, items, sentenceEnds: [full.length])).hits,
          isEmpty,
          reason: 'the Stop check');
      expect(judge.asked.where(isConfirm), hasLength(6));
    });

    test('a refusal holds for any other phrase of the same unfinished sentence',
        () async {
      const said =
          'before and i forget i have to file my mileage report by the end of the day';
      var quote = 'before and i forget';
      final judge = FakeJudge((p) => isConfirm(p)
          ? (quote == 'before and i forget' ? 'NONE' : 'Contact')
          : 'Contact | $quote');
      final engine = RereadEngine(judge);
      await engine.begin(items);

      expect((await engine.check('before and i forget i have', items)).hits,
          isEmpty);
      quote = 'file my mileage report by the end of the day';
      expect((await engine.check(said, items)).hits, isEmpty);
      expect(judge.asked.where(isConfirm), hasLength(2));
    });

    test('a later sentence gets its own vote and can prove that topic',
        () async {
      const first = 'before and i forget i have to file my mileage report';
      const later = 'met with rick over at springsteen trucking';
      var quote = '';
      final judge = FakeJudge((p) => isConfirm(p)
          ? (p.contains('"$later"') ? 'Contact' : 'NONE')
          : 'Contact | $quote');
      final engine = RereadEngine(judge);
      await engine.begin(items);

      quote = 'before and i forget';
      await engine.check(quote, items);
      quote = first;
      await engine.check(quote, items);
      quote = later;
      final result = await engine.check('$first $later', items,
          sentenceEnds: [first.length]);

      expect(result.hits.single.quote, later);
      expect(judge.asked.where(isConfirm), hasLength(3));
    });

    Future<List<TopicHit>> headingBack(List<String> fragments) async {
      const said = 'it was a good talk and i am heading back next wednesday';
      const proving = 'i am heading back next wednesday';
      var quote = '';
      final judge = FakeJudge((p) => isConfirm(p)
          ? (p.contains('"$proving"') ? 'Next visit' : 'NONE')
          : 'Next visit | $quote');
      final engine = RereadEngine(judge);
      await engine.begin(items);

      for (final fragment in fragments) {
        quote = fragment;
        expect((await engine.check(said, items)).hits, isEmpty,
            reason: fragment);
      }
      quote = proving;
      expect((await engine.check(said, items)).hits, isEmpty,
          reason: 'held while the sentence is still being said');
      return (await engine.check(said, items, sentenceEnds: [said.length]))
          .hits;
    }

    test('a fragment refused before the proving words are said is proved at '
        'the sentence end (clip-11s)', () async {
      expect((await headingBack(['heading back'])).single.quote,
          'i am heading back next wednesday');
    });

    test('two refused fragments do not block a proof confirmed again at the '
        'sentence end', () async {
      expect((await headingBack(['heading back', 'heading back next']))
              .single
              .quote,
          'i am heading back next wednesday');
    });
  });

  group('one phrase for two topics', () {
    const said = 'visited rudolpho over at springsteen trucking and we talked';
    const phrase = 'visited rudolpho over at springsteen trucking';

    late List<ChecklistItem> topics;

    setUp(() async {
      topics = [
        ...(await const BuiltInChecklistSource().load()).first.items,
        ChecklistItem(
          label: 'Business name',
          criteria: 'The name of the comoany being visited during a stop',
        ),
      ];
    });

    FakeJudge judgeSaying(String pick, {required bool also}) =>
        FakeJudge((p) => isConfirm(p)
            ? pick
            : isAlso(p)
                ? (also ? 'YES' : 'NO')
                : 'Contact | $phrase\nBusiness name | $phrase');

    test('the same words prove a second topic when the confirm says they '
        'prove it too', () async {
      final judge = judgeSaying('Contact', also: true);
      final engine = RereadEngine(judge);
      await engine.begin(topics);

      final result = await engine.check(said, topics);

      expect([for (final h in result.hits) h.label], ['Contact', 'Business name']);
      expect(result.hits.map((h) => h.quote).toSet(), {phrase});
      expect(judge.asked.first,
          contains('The same words may prove more than one topic'));
      expect(judge.asked.first, isNot(contains('Never use the same words')));
      expect(judge.asked.where(isConfirm), hasLength(1),
          reason: 'one pick answers for every topic that shares the words');
      expect(judge.asked.where(isAlso).single,
          contains('prove the topic "Business name" on their own'));
    });

    test('words the confirm gives to another topic, and says do not prove the '
        'asked topic, are refused (Pixel: Contact for "visited rudolpho over '
        'at")', () async {
      final judge = judgeSaying('Business name', also: false);
      final engine = RereadEngine(judge);
      await engine.begin(topics);

      final result = await engine.check(said, topics);

      expect([for (final h in result.hits) h.label], ['Business name']);
      expect(judge.asked.where(isAlso).single,
          contains('prove the topic "Contact" on their own'));
    });

    test('words that prove no topic ask no second question', () async {
      final judge = judgeSaying('NONE', also: true);
      final engine = RereadEngine(judge);
      await engine.begin(topics);

      expect((await engine.check(said, topics)).hits, isEmpty);
      expect(judge.asked.where(isAlso), isEmpty);
    });
  });

  group('the confirm reads the whole sentence', () {
    const first = 'stop by granite haulers and talked with dana';
    const second = 'bob at vanessa trucking ordered thirteen new steer tires';
    const third = 'he wants a demo next';
    const quote = 'vanessa trucking';
    const said = '$first $second $third';

    late List<ChecklistItem> topics;

    setUp(() async {
      topics = [
        ...(await const BuiltInChecklistSource().load()).first.items,
        ChecklistItem(
          label: 'Business name',
          criteria: 'The name of the comoany being visited during a stop',
        ),
      ];
    });

    FakeJudge judgeSaying(String pick) => FakeJudge((p) => isConfirm(p)
        ? pick
        : isAlso(p)
            ? 'YES'
            : 'Business name | $quote');

    test('the confirm and the second question see the sentence the words sit '
        'in, and the proof stays the exact words', () async {
      final judge = judgeSaying('Contact');
      final engine = RereadEngine(judge);
      await engine.begin(topics);

      final result = await engine.check(said, topics,
          sentenceEnds: [first.length, first.length + 1 + second.length]);

      expect(result.hits.single.label, 'Business name');
      expect(result.hits.single.quote, quote);
      for (final prompt in [
        judge.asked.where(isConfirm).single,
        judge.asked.where(isAlso).single,
      ]) {
        expect(prompt, contains('"$second"'));
        expect(prompt, contains('"$quote"'));
        expect(prompt, isNot(contains(first)));
        expect(prompt, isNot(contains(third)));
      }
    });

    test('while the sentence is still being said the confirm sees it so far',
        () async {
      final judge = judgeSaying('Business name');
      final engine = RereadEngine(judge);
      await engine.begin(topics);

      await engine.check('$first $second', topics,
          sentenceEnds: [first.length]);

      expect(judge.asked.where(isConfirm).single, contains('"$second"'));
      expect(judge.asked.where(isConfirm).single, isNot(contains(first)));
    });

    test('words the confirm finds in no topic are refused even when the '
        'sentence proves one', () async {
      final judge = judgeSaying('NONE');
      final engine = RereadEngine(judge);
      await engine.begin(topics);

      final result = await engine.check(said, topics,
          sentenceEnds: [first.length, first.length + 1 + second.length]);

      expect(result.hits, isEmpty);
      expect(judge.asked.where(isAlso), isEmpty);
    });
  });

  group('task part', () {
    final calendar = TaskCalendar(DateTime(2026, 10, 29));

    TaskAsk ask(String newPart) => TaskAsk(
          calendar: calendar,
          people: const [],
          open: const [],
          newPart: newPart,
        );

    test('rides only when asked, with a larger reply cap', () async {
      final judge = FakeJudge((p) => isConfirm(p) ? 'NONE' : 'NONE');
      final engine = RereadEngine(judge);
      await engine.begin(items);

      await engine.check(before, items);
      expect(judge.asked.last, isNot(contains('JOB 2')));
      expect(judge.caps.last, RereadEngine.topicReplyTokens);

      await engine.check(before, items, tasks: ask('and we have'));
      expect(judge.asked.last, contains('JOB 2: TASKS'));
      expect(judge.asked.last, contains('Thu Oct 29 (today)'));
      expect(judge.caps.last, RereadEngine.taskReplyTokens);
    });

    test('runs with no open topics when a sentence just ended', () async {
      for (final item in items) {
        item.status = Coverage.covered;
      }
      final judge = FakeJudge((p) => 'NO TASK');
      final engine = RereadEngine(judge);
      await engine.begin(items);

      expect((await engine.check(before, items)).millis, 0);
      await engine.check(before, items, tasks: ask('and we have'));
      expect(judge.asked.single, isNot(contains('JOB 1')));
    });

    test('a task proved only by older sentences is refused', () async {
      final judge = FakeJudge((p) => isConfirm(p)
          ? 'NONE'
          : 'TASK | words: bring up our payment plans | kind: other | '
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
    final judge = FakeJudge((p) => isConfirm(p) ? 'Next visit' : 'NONE');
    final engine = RereadEngine(judge);
    await engine.begin(items);

    await engine.check(before, items);
    expect(judge.calls, ['open', 'ask', 'close']);

    await engine.end();
    expect(judge.calls, ['open', 'ask', 'close', 'open', 'tokenize', 'close']);
  });

  test('the next check opens its session only after the last count closed',
      () async {
    final judge = FakeJudge((p) => 'NONE');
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
        RereadEngine(FakeJudge((_) => '')).promptFor('word', pending(), ask));
    final window =
        ((estimate + RereadEngine.taskReplyTokens) / 0.75).ceil();
    final measured = window - 100;
    final judge = FakeJudge((p) => 'NONE', tokens: (_) => measured);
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
