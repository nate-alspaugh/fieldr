import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:field_note_capture/people.dart';
import 'package:field_note_capture/screens/day_parts.dart';
import 'package:field_note_capture/screens/pick_day_sheet.dart';
import 'package:field_note_capture/screens/your_day_screen.dart';
import 'package:field_note_capture/tasks.dart';
import 'package:field_note_capture/widgets/parts.dart';

import 'support/fakes.dart';

void main() {
  late Harness h;

  setUp(() async {
    h = await Harness.open();
    await h.archive.directory.seedPeople(const [
      Person(
        name: 'Priya Oakes',
        company: 'Oakwood Aggregates',
        phone: '555-0110',
      ),
      Person(name: 'Maya Chen', teammate: true, phone: '555-0111'),
    ]);
  });

  tearDown(() => h.close());

  Future<void> show(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(h.app(const Scaffold(body: YourDayScreen())));
    await settle(tester);
  }

  Future<void> scrollTo(WidgetTester tester, Finder f) async {
    await tester.scrollUntilVisible(
      f,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump();
  }

  Future<PulledTask> add(
    TaskKind kind, {
    String what = 'thing',
    String? person,
    int? personId,
    DateTime? day,
    ClockTime? at,
    TaskStatus status = TaskStatus.open,
    Channel? channel,
  }) async {
    final t = PulledTask(
      ref: 'T0',
      kind: kind,
      checkOnIt: false,
      person: person,
      personId: personId,
      day: day ?? DateTime(2026, 10, 29),
      bucket: at == null ? TimeBucket.none : TimeBucket.saidTime,
      at: at,
      channel: channel,
      what: what,
      why: 'she asked',
      status: status,
      createdAt: h.now,
      sources: const [],
    );
    await h.archive.tasks.add(t);
    return t;
  }

  Future<PulledTask> fromNotes(
    List<String> notes, {
    required DateTime day,
  }) async {
    final t = PulledTask(
      ref: 'T1',
      kind: TaskKind.message,
      checkOnIt: false,
      person: 'Dana Whitfield',
      day: day,
      bucket: TimeBucket.none,
      channel: Channel.email,
      what: 'retread pricing',
      why: 'she asked for it',
      createdAt: h.now,
      sources: const [
        TaskSource(
          quote: 'email her the retread pricing by friday',
          saidAtMs: 8400,
        ),
      ],
    );
    await h.archive.tasks.saveNote(notes.first, [t]);
    t.sources[0] = TaskSource(
      noteId: notes.first,
      quote: t.sources[0].quote,
      saidAtMs: t.sources[0].saidAtMs,
    );
    for (final n in notes.skip(1)) {
      t.sources.add(
        const TaskSource(quote: 'the retread pricing', saidAtMs: 3000),
      );
      await h.archive.tasks.saveNote(n, [t]);
    }
    return t;
  }

  int ticked(WidgetTester tester) => tester
      .widgetList<CheckDot>(find.byType(CheckDot))
      .where((d) => d.state == TopicMark.covered)
      .length;

  group('05 empty day', () {
    testWidgets('week strip, + and avatar, a getting-started list that ticks', (
      tester,
    ) async {
      await h.book.setRepName('Nate');
      await show(tester);
      expect(find.text('Thursday, Oct 29'), findsOneWidget);
      expect(find.text('Nothing planned yet'), findsOneWidget);
      expect(find.bySemanticsLabel('Add to your day'), findsOneWidget);
      expect(find.bySemanticsLabel('Settings'), findsOneWidget);
      expect(find.text('N'), findsOneWidget);
      expect(find.byType(WeekStrip), findsOneWidget);
      for (final step in [
        'Add a visit or reach-out',
        'Attach talking points',
        'Speak, and watch them tick off',
      ]) {
        expect(find.text(step), findsOneWidget);
      }
      expect(ticked(tester), 0);
      await scrollTo(tester, find.text('Plan your day'));
      for (final chip in ['Add a visit', 'Call or message', 'Something else']) {
        expect(find.text(chip), findsOneWidget);
      }

      await tester.runAsync(
        () => add(TaskKind.visit, day: DateTime(2026, 10, 30)),
      );
      await tester.runAsync(() => h.book.setRepName('Nate'));
      await settle(tester);
      expect(find.text('Nothing planned yet'), findsOneWidget);
      expect(ticked(tester), 1);
    });
  });

  group('01 your day', () {
    testWidgets('Up next, Later today, Anytime, Done and Overdue', (
      tester,
    ) async {
      await tester.runAsync(() async {
        final people = await h.archive.tasks.people();
        await add(
          TaskKind.visit,
          what: 'loader return',
          person: 'Priya Oakes',
          personId: people.first.id,
          at: const ClockTime(11, 45),
        );
        await add(
          TaskKind.call,
          what: 'territory handoff',
          person: 'Maya Chen',
          at: const ClockTime(13, 0),
          channel: Channel.call,
        );
        await add(
          TaskKind.message,
          what: 'thank her for today',
          person: 'Ana Alvarez',
          channel: Channel.text,
        );
        await add(TaskKind.other, what: 'pick up tread gauge');
        await add(
          TaskKind.call,
          what: 'standup',
          status: TaskStatus.done,
          at: const ClockTime(8, 0),
          person: 'Team',
        );
        await add(
          TaskKind.call,
          what: 'old follow-up',
          person: 'Bob',
          day: DateTime(2026, 10, 27),
          channel: Channel.call,
        );
      });
      await show(tester);
      expect(find.text('UP NEXT · 11:45 AM'), findsOneWidget);
      expect(find.text('in 1 h 5 min'), findsOneWidget);
      expect(find.text('Oakwood Aggregates'), findsOneWidget);
      expect(find.text('1 of 5 done'), findsOneWidget);
      expect(find.text('1 visit · 3 reach-outs'), findsOneWidget);
      expect(find.text('Later today'), findsOneWidget);
      expect(find.text('Call Maya Chen'), findsOneWidget);
      expect(find.text('Anytime'), findsOneWidget);
      expect(find.text('Message Ana Alvarez'), findsOneWidget);
      expect(find.text('Text · thank her for today'), findsOneWidget);
      expect(find.text('YOURS'), findsWidgets);
      await scrollTo(tester, find.text('Overdue'));
      expect(find.text('Done'), findsOneWidget);
      expect(find.text('Call Bob'), findsOneWidget);
      expect(find.text('Was due Tue, Oct 27'), findsOneWidget);

      final pills = tester
          .widgetList<SmallPill>(find.byType(SmallPill))
          .toList();
      final kinds = {for (final p in pills) (p.dark, p.label)};
      expect(kinds.where((k) => k.$1 && k.$2 != 'Back to today'), isEmpty);

      await scrollTo(tester, find.bySemanticsLabel('Mark Call Maya Chen done'));
      await tester.tap(find.bySemanticsLabel('Mark Call Maya Chen done'));
      await settle(tester);
      await tester.scrollUntilVisible(
        find.text('2 of 5 done'),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('2 of 5 done'), findsOneWidget);

      await scrollTo(tester, find.text('Dismiss'));
      await tester.tap(find.text('Dismiss'));
      await settle(tester);
      expect(find.text('Overdue'), findsNothing);
      expect(find.text('Call Bob'), findsNothing);
    });

    testWidgets('an overdue item is added to a day only when the rep says so', (
      tester,
    ) async {
      final old = (await tester.runAsync(
        () => add(
          TaskKind.call,
          what: 'old',
          person: 'Bob',
          day: DateTime(2026, 10, 27),
        ),
      ))!;
      await tester.runAsync(
        () => add(
          TaskKind.call,
          what: 'early',
          person: 'Al',
          at: const ClockTime(9, 0),
        ),
      );
      await show(tester);
      expect(find.text('Today'), findsOneWidget);
      expect(find.text('Later today'), findsNothing);
      expect(find.text('Overdue'), findsOneWidget);
      await tester.tap(find.text('Add to a day'));
      await settle(tester);
      expect(find.text('Pick a day'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Friday, Oct 30').last);
      await settle(tester);
      await tester.ensureVisible(find.text('Use Fri, Oct 30'));
      await tester.tap(find.text('Use Fri, Oct 30'));
      await settle(tester);
      final moved = (await tester.runAsync(
        () => h.archive.tasks.task(old.id!),
      ))!;
      expect(moved.day, DateTime(2026, 10, 30));
      expect(moved.status, TaskStatus.open);
      expect(find.text('Overdue'), findsNothing);
    });

    testWidgets('a wrong weekday shows on today flagged "Check the day"', (
      tester,
    ) async {
      await tester.runAsync(() async {
        final t = PulledTask(
          ref: 'T1',
          kind: TaskKind.message,
          checkOnIt: false,
          person: 'Luis Ortega',
          day: DateTime(2026, 10, 29),
          bucket: TimeBucket.none,
          channel: Channel.text,
          what: 'confirm the delivery window',
          why: '',
          checkThis: true,
          createdAt: h.now,
          sources: const [],
        );
        await h.archive.tasks.add(t);
      });
      await show(tester);
      expect(find.text('Message Luis Ortega'), findsOneWidget);
      expect(find.text('Check the day'), findsOneWidget);
      await tester.tap(find.text('Message Luis Ortega'));
      await settle(tester);
      expect(find.textContaining('didn’t match the calendar'), findsOneWidget);
      await tester.tap(find.text('Move'));
      await settle(tester);
      await tester.tap(find.bySemanticsLabel('Friday, Oct 30').last);
      await settle(tester);
      await tester.ensureVisible(find.text('Use Fri, Oct 30'));
      await tester.tap(find.text('Use Fri, Oct 30'));
      await settle(tester);
      expect(find.textContaining('didn’t match the calendar'), findsNothing);
      final moved = (await tester.runAsync(
        () => h.archive.tasks.onDay(DateTime(2026, 10, 30)),
      ))!;
      expect(moved.single.checkThis, isFalse);
    });
  });

  group('item pages', () {
    testWidgets('Other opens a page with notes and Done', (tester) async {
      final other = (await tester.runAsync(
        () => add(TaskKind.other, what: 'pick up tread gauge'),
      ))!;
      await show(tester);
      await tester.tap(find.text('Pick up tread gauge'));
      await settle(tester);
      expect(find.text('NOTES'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('other-notes')),
        'at the branch yard',
      );
      await tester.tap(find.text('Done'));
      await settle(tester);
      final saved = (await tester.runAsync(
        () => h.archive.tasks.task(other.id!),
      ))!;
      expect(saved.notes, 'at the branch yard');
      expect(saved.status, TaskStatus.done);
      expect(saved.doneHow, DoneHow.tick);
      expect(find.text('Done'), findsOneWidget);
    });

    testWidgets('a message row opens the message page with its note summary', (
      tester,
    ) async {
      await tester.runAsync(() async {
        final a = await h.recordedNote(
          sentences: const ['dana asked about retread pricing'],
          pulled: const [sampleCompany],
        );
        await h.book.writeSummary(
          a,
          title: 'Riverside visit',
          bullets: const ['Dana wants retread pricing by Friday.'],
        );
        final b = await h.recordedNote(
          sentences: const ['send dana the retread pricing'],
          at: h.now.subtract(const Duration(minutes: 2)),
        );
        await fromNotes([a, b], day: DateTime(2026, 10, 29));
      });
      await show(tester);
      await tester.tap(find.text('Message Dana Whitfield'));
      await settle(tester);
      expect(find.text('Dana Whitfield'), findsOneWidget);
      expect(find.text('WHY THIS MESSAGE'), findsOneWidget);
      expect(find.text('Picked from your Riverside note'), findsOneWidget);
      expect(find.byKey(const Key('note-summary')), findsOneWidget);
      expect(find.text('Dana wants retread pricing by Friday.'), findsOneWidget);
      expect(find.textContaining('later update'), findsNothing);
    });
  });

  group('19 add to your day', () {
    testWidgets('Hold and say it fills the sheet; the rep taps Add', (
      tester,
    ) async {
      await tester.runAsync(() => h.readiness.start());
      h.engine.replyTasks = (ask) {
        expect(ask.newPart, 'call priya tomorrow at 9 about the loader return');
        expect(ask.open, isEmpty);
        return const TaskReply(
          lines: [
            TaskLine(
              checkOnIt: false,
              kind: 'call',
              person: 'P1',
              day: 'Fri Oct 30',
              time: '09:00',
              channel: 'call',
              what: 'the loader return',
              why: 'they asked',
              quote: 'call priya tomorrow at 9 about the loader return',
            ),
          ],
        );
      };
      await show(tester);
      await tester.tap(find.bySemanticsLabel('Add to your day'));
      await settle(tester);
      expect(find.text('Hold and say it'), findsOneWidget);
      expect(find.text('or pick a type'), findsOneWidget);
      await tester.tap(find.text('Hold and say it'));
      await settle(tester);
      h.speech.say('call priya tomorrow at 9 about the loader return');
      await settle(tester);
      await tester.tap(find.text('Listening'));
      await settle(tester);
      expect(find.text('Priya Oakes'), findsOneWidget);
      expect(find.text('Fri, Oct 30 · 9:00 AM'), findsOneWidget);
      expect(find.text('Reminders'), findsOneWidget);
      expect(h.engine.taskAsks, hasLength(1));
      await tester.ensureVisible(find.text('Add to tomorrow'));
      await tester.tap(find.text('Add to tomorrow'));
      await settle(tester);
      final added = (await tester.runAsync(
        () => h.archive.tasks.onDay(DateTime(2026, 10, 30)),
      ))!;
      expect(added.single.kind, TaskKind.call);
      expect(added.single.person, 'Priya Oakes');
      expect(added.single.at, const ClockTime(9, 0));
      expect(added.single.yours, isTrue);
    });

    testWidgets('pick a type by hand, any date ahead', (tester) async {
      await show(tester);
      await tester.tap(find.bySemanticsLabel('Add to your day'));
      await settle(tester);
      await tester.tap(find.text('Other'));
      await settle(tester);
      await tester.tap(find.bySemanticsLabel('What: '));
      await settle(tester);
      await tester.enterText(
        find.byType(TextField).last,
        'pick up tread gauge',
      );
      await tester.tap(find.text('Save'));
      await settle(tester);
      await tester.tap(find.bySemanticsLabel('When: Today · Anytime'));
      await settle(tester);
      for (var i = 0; i < 5; i++) {
        await tester.tap(find.bySemanticsLabel('Next month'));
        await settle(tester, rounds: 3);
      }
      await tester.tap(find.bySemanticsLabel('Monday, Mar 15').last);
      await settle(tester);
      await tester.ensureVisible(find.text('End of day · 4 PM'));
      await tester.tap(find.text('End of day · 4 PM'));
      await settle(tester);
      await tester.ensureVisible(find.text('Use Mon, Mar 15'));
      await tester.tap(find.text('Use Mon, Mar 15'));
      await settle(tester);
      await tester.ensureVisible(find.text('Add to Mar 15'));
      await tester.tap(find.text('Add to Mar 15'));
      await settle(tester);
      final added = (await tester.runAsync(
        () => h.archive.tasks.onDay(DateTime(2027, 3, 15)),
      ))!;
      expect(added.single.what, 'pick up tread gauge');
      expect(added.single.at, const ClockTime(16, 0));
      expect(added.single.bucket, TimeBucket.endOfDay);
    });
  });

  group('27 pick a day, 28 future and past days', () {
    testWidgets('pick a future day and open it', (tester) async {
      await tester.runAsync(() async {
        await add(
          TaskKind.visit,
          what: 'walk the yard',
          person: 'Priya Oakes',
          day: DateTime(2026, 11, 12),
          at: const ClockTime(10, 0),
        );
        await add(
          TaskKind.call,
          what: 'Q4 territory review',
          person: 'Raj Patel',
          day: DateTime(2026, 11, 12),
          at: const ClockTime(14, 0),
        );
      });
      await show(tester);
      await tester.tap(find.bySemanticsLabel('Pick a day, October 2026'));
      await settle(tester);
      expect(find.text('Pick a day'), findsOneWidget);
      await tester.tap(find.text('Nov'));
      await settle(tester);
      await tester.tap(find.bySemanticsLabel('Thursday, Nov 12').last);
      await settle(tester);
      expect(find.text('Thu, Nov 12'), findsOneWidget);
      expect(find.text('2 planned'), findsOneWidget);
      expect(find.text('Add to Nov 12'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(PickDaySheet),
          matching: find.byType(SmallPill),
        ),
        findsOneWidget,
      );
      await tester.ensureVisible(find.text('Open Nov 12'));
      await tester.tap(find.text('Open Nov 12'));
      await settle(tester);
      expect(find.text('Thursday, Nov 12 · in 2 weeks'), findsOneWidget);
      expect(find.text('Back to today'), findsOneWidget);
      expect(find.text('Planned'), findsOneWidget);
      expect(find.text('2 planned'), findsOneWidget);
      expect(find.text('Call Raj Patel'), findsOneWidget);
      expect(
        find.text('Add a visit, call or message to Nov 12'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('up-next')), findsNothing);
      await tester.tap(find.text('Back to today'));
      await settle(tester);
      expect(find.text('Thursday, Oct 29'), findsOneWidget);
    });

    testWidgets('a past day is greyed, with links to that day’s notes', (
      tester,
    ) async {
      await tester.runAsync(() async {
        await h.recordedNote(at: DateTime(2026, 10, 27, 15, 20));
        await add(
          TaskKind.call,
          what: 'standup',
          person: 'Team',
          day: DateTime(2026, 10, 27),
          status: TaskStatus.done,
        );
      });
      await show(tester);
      await tester.tap(find.bySemanticsLabel('Tuesday, Oct 27'));
      await settle(tester);
      expect(find.text('Tuesday, Oct 27 · 2 days ago'), findsOneWidget);
      expect(find.text('1 of 1 done'), findsOneWidget);
      expect(
        tester
            .widgetList<Opacity>(find.byType(Opacity))
            .any((o) => o.opacity == 0.55),
        isTrue,
      );
      await scrollTo(tester, find.text('Notes from this day'));
      expect(find.text('Quick note'), findsOneWidget);
      expect(find.textContaining('Add a visit, call or message'), findsNothing);
    });
  });
}
