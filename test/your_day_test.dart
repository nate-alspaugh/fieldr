import 'package:flutter_test/flutter_test.dart';

import 'package:field_note_capture/dev_auto_notes.dart';
import 'package:field_note_capture/note_models.dart';
import 'package:field_note_capture/people.dart';
import 'package:field_note_capture/task_calendar.dart';
import 'package:field_note_capture/tasks.dart';
import 'package:field_note_capture/your_day.dart';

import 'support/fakes.dart';

void main() {
  final now = DateTime(2026, 10, 29, 10, 40);
  final today = DateTime(2026, 10, 29);
  final calendar = TaskCalendar(now);

  PulledTask fromAi({
    required String kind,
    String day = '',
    String time = '',
    String person = '',
    String what = 'something',
  }) {
    final ask = TaskAsk(
      calendar: calendar,
      people: const [],
      open: const [],
      newPart: 'x',
    );
    return TaskDesk.resolve(
      line: TaskLine(
        checkOnIt: false,
        kind: kind,
        person: person,
        day: day,
        time: time,
        channel: '',
        what: what,
        why: '',
        quote: 'x',
      ),
      ask: ask,
      ref: 'T1',
      quote: 'x',
      saidAtMs: null,
      now: now,
    );
  }

  PulledTask task(
    TaskKind kind, {
    DateTime? day,
    ClockTime? at,
    TaskStatus status = TaskStatus.open,
    String what = 'thing',
    String? person,
    bool yours = false,
  }) => PulledTask(
    ref: 'T1',
    id: what.hashCode,
    kind: kind,
    checkOnIt: false,
    person: person,
    day: day ?? today,
    bucket: at == null ? TimeBucket.none : TimeBucket.saidTime,
    at: at,
    what: what,
    why: '',
    status: status,
    createdAt: now,
    sources: yours ? const [] : const [TaskSource(noteId: 'n1', quote: 'q')],
  );

  group('day rules', () {
    test('"by Friday" goes on Friday itself, Anytime', () {
      final t = fromAi(kind: 'message', day: 'Fri Oct 30');
      expect(t.day, DateTime(2026, 10, 30));
      expect(t.at, isNull);
      expect(DayPlan.place(t, now), 'Fri Oct 30 · Anytime');
    });

    test('before lunch is 10 AM, afternoon 2 PM, end of day 4 PM', () {
      expect(
        fromAi(kind: 'visit', day: 'Tue Nov 3', time: 'before lunch').at,
        const ClockTime(10, 0),
      );
      expect(
        fromAi(kind: 'message', day: 'Fri Oct 30', time: 'afternoon').at,
        const ClockTime(14, 0),
      );
      final eod = fromAi(kind: 'other', time: 'end of day');
      expect(eod.at, const ClockTime(16, 0));
      expect(DayPlan.place(eod, now), 'Today · 4:00 PM');
    });

    test('a time only if one was said, else Anytime', () {
      expect(
        fromAi(kind: 'call', day: 'Fri Oct 30', time: '15:00').at,
        const ClockTime(15, 0),
      );
      expect(fromAi(kind: 'call', day: 'Fri Oct 30').at, isNull);
    });

    test('no day means today under Anytime', () {
      final t = fromAi(kind: 'call');
      expect(t.day, today);
      expect(t.checkThis, isFalse);
      final plan = DayPlan.of(day: today, now: now, tasks: [t]);
      expect(plan.anytime, [t]);
    });

    test('a wrong weekday from the AI is caught and flagged on today', () {
      final t = fromAi(kind: 'message', day: 'Thu Oct 30');
      expect(t.checkThis, isTrue);
      expect(t.day, today);
      expect(DayPlan.place(t, now), 'Today · Anytime · check the day');
    });

    test(
      'the dev wrong-weekday knob shifts the weekday and the check catches it',
      () {
        const said = TaskLine(
          checkOnIt: false,
          kind: 'message',
          person: '',
          day: 'Fri Oct 30',
          time: '',
          channel: '',
          what: 'pricing',
          why: '',
          quote: 'x',
        );
        final wrong = DevAutoNotes.withWrongWeekday(said);
        expect(wrong.day, 'Sat Oct 30');
        expect(calendar.pick(wrong.day).mismatch, isTrue);
        expect(
          DevAutoNotes.withWrongWeekday(
            const TaskLine(
              checkOnIt: false,
              kind: 'call',
              person: '',
              day: '',
              time: '',
              channel: '',
              what: 'x',
              why: '',
              quote: 'x',
            ),
          ).day,
          '',
        );
      },
    );
  });

  group('sections', () {
    test('Up next is the next visit only, never a call', () {
      final call = task(
        TaskKind.call,
        at: const ClockTime(11, 0),
        what: 'call',
      );
      final early = task(
        TaskKind.visit,
        at: const ClockTime(9, 0),
        what: 'early',
      );
      final next = task(
        TaskKind.visit,
        at: const ClockTime(11, 45),
        what: 'next',
      );
      final later = task(
        TaskKind.visit,
        at: const ClockTime(14, 30),
        what: 'later',
      );
      final plan = DayPlan.of(
        day: today,
        now: now,
        tasks: [later, call, next, early],
      );
      expect(plan.upNext, next);
      expect(plan.timed, [early, call, later]);
    });

    test(
      'with no timed visit ahead, an Anytime visit is up next; none on other days',
      () {
        final anytime = task(TaskKind.visit, what: 'anytime');
        expect(
          DayPlan.of(day: today, now: now, tasks: [anytime]).upNext,
          anytime,
        );
        final tomorrow = task(
          TaskKind.visit,
          day: DateTime(2026, 10, 30),
          what: 'tmrw',
        );
        final plan = DayPlan.of(
          day: DateTime(2026, 10, 30),
          now: now,
          tasks: [tomorrow],
        );
        expect(plan.upNext, isNull);
        expect(plan.when, DayWhen.ahead);
        expect(plan.anytime, [tomorrow]);
      },
    );

    test('Later, Anytime and Done split by time and status', () {
      final timed = task(TaskKind.call, at: const ClockTime(13, 0), what: 'a');
      final loose = task(TaskKind.message, what: 'b');
      final done = task(
        TaskKind.call,
        at: const ClockTime(8, 0),
        status: TaskStatus.done,
        what: 'c',
      );
      final gone = task(TaskKind.call, status: TaskStatus.dismissed, what: 'd');
      final plan = DayPlan.of(
        day: today,
        now: now,
        tasks: [timed, loose, done, gone],
      );
      expect(plan.timed, [timed]);
      expect(plan.anytime, [loose]);
      expect(plan.done, [done]);
      expect(plan.total, 3);
      expect(plan.counts, '3 reach-outs');
    });

    test(
      'Overdue shows on today only, and only open tasks from before today',
      () {
        final old = task(
          TaskKind.call,
          day: DateTime(2026, 10, 27),
          what: 'old',
        );
        final oldDone = task(
          TaskKind.call,
          day: DateTime(2026, 10, 27),
          status: TaskStatus.done,
          what: 'old done',
        );
        final onToday = DayPlan.of(
          day: today,
          now: now,
          tasks: const [],
          overdue: [old, oldDone],
        );
        expect(onToday.overdue, [old]);
        expect(onToday.isEmpty, isFalse);
        final onFuture = DayPlan.of(
          day: DateTime(2026, 11, 2),
          now: now,
          tasks: const [],
          overdue: [old],
        );
        expect(onFuture.overdue, isEmpty);
        expect(
          DayPlan.of(day: DateTime(2026, 10, 27), now: now, tasks: [old]).when,
          DayWhen.past,
        );
      },
    );

    test('counts read visits, reach-outs and orders', () {
      final plan = DayPlan.of(
        day: today,
        now: now,
        tasks: [
          task(TaskKind.visit, what: 'v1'),
          task(TaskKind.visit, at: const ClockTime(15, 0), what: 'v2'),
          task(TaskKind.call, what: 'c'),
          task(TaskKind.message, what: 'm'),
          task(TaskKind.order, what: 'o'),
          task(TaskKind.other, what: 'x'),
        ],
      );
      expect(plan.counts, '2 visits · 2 reach-outs · 1 order');
      expect(plan.total, 6);
    });
  });

  group('row text', () {
    test('titles and subtitles follow the design', () {
      final call = task(
        TaskKind.call,
        person: 'Maya Chen',
        what: 'territory handoff',
      );
      expect(TaskText.title(call), 'Call Maya Chen');
      expect(TaskText.subtitle(call), 'Call · territory handoff');
      final visit = task(
        TaskKind.visit,
        person: 'Dana Whitfield',
        what: 'walk the yard',
      );
      expect(
        TaskText.title(visit, company: 'Granite Haulers'),
        'Granite Haulers',
      );
      final order = task(
        TaskKind.order,
        person: 'Steve Moran',
        what: 'drive tires',
      );
      expect(TaskText.title(order), 'Order drive tires');
      expect(TaskText.subtitle(order), 'Draft to Steve Moran');
      final mine = task(
        TaskKind.other,
        what: 'pick up tread gauge',
        yours: true,
      );
      expect(TaskText.title(mine), 'Pick up tread gauge');
      expect(TaskText.subtitle(mine), 'Added by you');
      expect(TaskText.action(mine), isNull);
      expect(
        {
          for (final k in TaskKind.values)
            if (k != TaskKind.other) TaskText.action(task(k)),
        },
        {'Prep', 'Call', 'Draft'},
      );
    });

    test('day words', () {
      expect(fromToday(DateTime(2026, 11, 12), now), 'in 2 weeks');
      expect(fromToday(DateTime(2026, 10, 30), now), 'tomorrow');
      expect(fromToday(DateTime(2026, 10, 26), now), '3 days ago');
      expect(addLabel(DateTime(2026, 10, 30), now), 'tomorrow');
      expect(addLabel(DateTime(2026, 11, 2), now), 'Monday');
      expect(addLabel(DateTime(2026, 11, 12), now), 'Nov 12');
      expect(longDay(today), 'Thursday, Oct 29');
    });
  });

  group('store', () {
    late Harness h;

    setUp(() async => h = await Harness.open());
    tearDown(() => h.close());

    test('a task said in two notes lists both notes', () async {
      final first = await h.recordedNote();
      final second = await h.recordedNote(
        at: now.subtract(const Duration(minutes: 30)),
      );
      final t = PulledTask(
        ref: 'T1',
        kind: TaskKind.message,
        checkOnIt: false,
        person: 'Dana Whitfield',
        day: DateTime(2026, 10, 30),
        bucket: TimeBucket.none,
        what: 'retread pricing',
        why: '',
        createdAt: now,
        sources: const [TaskSource(quote: 'email her the pricing by friday')],
      );
      await h.archive.tasks.saveNote(first, [t]);
      t.sources.add(const TaskSource(quote: 'pricing by friday'));
      await h.archive.tasks.saveNote(second, [t]);
      final kept = (await h.archive.tasks.onDay(DateTime(2026, 10, 30))).single;
      expect({for (final s in kept.sources) s.noteId}, {first, second});
    });

    test('marks, overdue, dismiss and move', () async {
      final old = task(TaskKind.call, day: DateTime(2026, 10, 27), what: 'old')
        ..id = null;
      final done = task(
        TaskKind.call,
        day: DateTime(2026, 10, 30),
        status: TaskStatus.done,
        what: 'done',
      )..id = null;
      await h.book.addTask(old);
      await h.book.addTask(done);
      final marks = await h.archive.tasks.marks(
        DateTime(2026, 10, 26),
        DateTime(2026, 11, 1),
      );
      expect(marks[DateTime(2026, 10, 27)]!.open, 1);
      expect(marks[DateTime(2026, 10, 30)]!.done, 1);
      expect((await h.archive.tasks.overdue(today)).single.what, 'old');
      await h.book.moveTask(
        old.id!,
        DateTime(2026, 11, 2),
        bucket: TimeBucket.afternoon,
        at: const ClockTime(14, 0),
      );
      expect(await h.archive.tasks.overdue(today), isEmpty);
      final moved = (await h.archive.tasks.onDay(DateTime(2026, 11, 2))).single;
      expect(moved.what, 'old');
      expect(moved.at, const ClockTime(14, 0));
      await h.book.dismissTask(old.id!);
      expect(await h.archive.tasks.onDay(DateTime(2026, 11, 2)), isEmpty);
    });

    test(
      'getting started ticks as the rep does each thing, and stays ticked',
      () async {
        expect(await h.book.startSteps(), isEmpty);
        final visit = task(TaskKind.visit, what: 'v', yours: true)..id = null;
        await h.book.addTask(visit);
        expect(await h.book.startSteps(), {StartStep.added});
        final list = (await h.book.lists()).single;
        await h.book.addTask(
          PulledTask(
            ref: 'T0',
            kind: TaskKind.call,
            checkOnIt: false,
            day: today,
            bucket: TimeBucket.none,
            what: 'c',
            why: '',
            listId: list.id,
            createdAt: now,
            sources: const [],
          ),
        );
        expect(await h.book.startSteps(), {StartStep.added, StartStep.points});
        await h.recordedNote(
          topics: const [
            TopicResult(
              topicId: null,
              name: 'Contact',
              covered: true,
              quote: 'met with rick',
              atMs: 0,
            ),
          ],
        );
        expect(await h.book.startSteps(), StartStep.values.toSet());
        await h.book.dismissTask(visit.id!);
        expect(await h.book.startSteps(), StartStep.values.toSet());
      },
    );
  });

  test(
    'people: the shortlist keeps a directory person for Hold and say it',
    () {
      final people = NameShortlist.build(
        directory: const [
          Person(id: 1, name: 'Priya Oakes', company: 'Oakwood'),
        ],
        transcript: 'call priya tomorrow at 9',
        pickedEarlier: const [],
        recent: const [],
      );
      expect([for (final p in people) p.name], contains('Priya Oakes'));
    },
  );
}
