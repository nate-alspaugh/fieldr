import 'package:flutter_test/flutter_test.dart';

import 'package:field_note_capture/checklist_source.dart';
import 'package:field_note_capture/coverage_checklist.dart';
import 'package:field_note_capture/engines/reread_engine.dart';
import 'package:field_note_capture/judge_model.dart';
import 'package:field_note_capture/task_calendar.dart';
import 'package:field_note_capture/tasks.dart';

class FakeJudge implements Judge {
  FakeJudge(this.answer, {this.tokens});

  final String Function(String prompt) answer;
  final int Function(String prompt)? tokens;
  final List<String> asked = [];
  final List<int> caps = [];

  @override
  Future<JudgeTurn> open({required int maxOutputTokens}) async {
    caps.add(maxOutputTokens);
    return _FakeTurn(this);
  }
}

class _FakeTurn implements JudgeTurn {
  _FakeTurn(this.judge);

  final FakeJudge judge;

  @override
  Future<int> sizeInTokens(String prompt) async =>
      judge.tokens?.call(prompt) ?? prompt.length ~/ 4;

  @override
  Future<Reply> ask(String prompt) async {
    judge.asked.add(prompt);
    return Reply(
      text: judge.answer(prompt),
      millis: 1,
      firstTokenMs: 1,
      outTokens: 1,
    );
  }

  @override
  Future<void> close() async {}
}

bool isConfirm(String prompt) => prompt.contains('Which one of these topics');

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

  test('a prompt that leaves too little room shrinks the reply cap to fit',
      () async {
    final judge = FakeJudge((p) => 'NONE', tokens: (p) => 1900);
    final engine = RereadEngine(judge, windowTokens: 2048);
    await engine.begin(items);
    await engine.check(
      'word',
      items,
      tasks: TaskAsk(
        calendar: TaskCalendar(DateTime(2026, 10, 29)),
        people: const [],
        open: const [],
        newPart: 'word',
      ),
    );
    expect(judge.caps.last, 2048 - 1900);
  });

  test('past 80% of the window the older part folds into a running summary',
      () async {
    final long = List.filled(300, 'word').join(' ');
    var fullNoteTokens = 1700;
    final judge = FakeJudge(
      (p) => p.contains('Write a short summary') ? 'rick, payment plans' : 'NONE',
      tokens: (p) => p.contains('THE NEWEST PART') ? 500 : fullNoteTokens,
    );
    final engine = RereadEngine(judge, windowTokens: 2048);
    await engine.begin(items);

    await engine.check(long, items);

    expect(engine.summary!.upTo, long.length - RereadEngine.keepNewestChars);
    expect(judge.asked.last, contains('EARLIER IN THE NOTE'));
    expect(judge.asked.last, contains('rick, payment plans'));
    expect(judge.asked.last, isNot(contains(long)));

    final summaries = judge.asked.where((p) => p.contains('Write a short summary'));
    await engine.check('$long more words', items);
    expect(summaries, hasLength(1), reason: 'no refold until 900 new chars');

    fullNoteTokens = 900;
    await engine.check('$long more words again', items);
    expect(judge.asked.last, contains('$long more words again'),
        reason: 'a check that fits rereads the whole note');
  });
}
