import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:field_note_capture/app_services.dart';
import 'package:field_note_capture/brief_desk.dart';
import 'package:field_note_capture/directory.dart';
import 'package:field_note_capture/remembered.dart';
import 'package:field_note_capture/screens/brief_host.dart';
import 'package:field_note_capture/screens/brief_screens.dart';
import 'package:field_note_capture/screens/recording_screen.dart';
import 'package:field_note_capture/screens/settings_screen.dart';
import 'package:field_note_capture/screens/summary_screen.dart';
import 'package:field_note_capture/screens/call_task_page.dart';
import 'package:field_note_capture/screens/visit_prep_screen.dart';
import 'package:field_note_capture/screens/your_day_screen.dart';
import 'package:field_note_capture/tasks.dart';

import 'support/fake_calendar.dart';
import 'support/fakes.dart';
import 'support/step9_seed.dart';

void main() {
  late Harness h;
  final morning = DateTime(2026, 10, 29, 10, 12);
  final evening = DateTime(2026, 10, 29, 17, 42);

  setUp(() async => h = await Harness.open());
  tearDown(() => h.close());

  Future<void> show(WidgetTester tester, Widget screen, AppServices services) async {
    tester.view.physicalSize = const Size(1082, 2402);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(h.app(screen, services: services));
    await settle(tester);
  }

  Future<void> scrollTo(WidgetTester tester, Finder f) async {
    await tester.scrollUntilVisible(f, 200,
        scrollable: find.byType(Scrollable).first);
    await tester.pump();
  }

  group('08 Visit Prep', () {
    testWidgets('last time, tips and worth remembering, with no "…" button',
        (tester) async {
      final s = (await tester.runAsync(() => seedRiverside(h)))!;
      await show(tester, VisitPrepScreen(taskId: s.visit.id!),
          servicesAt(h, morning));

      expect(find.text('Visit prep'), findsOneWidget);
      expect(find.byIcon(Icons.more_horiz), findsNothing);
      expect(find.text('in 18 min'), findsOneWidget);
      expect(find.text('Riverside Freight Lines'), findsOneWidget);
      expect(find.text('Trucking fleet · 1420 River Rd · Client since 2022'),
          findsOneWidget);
      expect(find.text('21 days', findRichText: true), findsOneWidget);
      expect(find.text('6 visits', findRichText: true), findsOneWidget);
      expect(find.text('2 open', findRichText: true), findsOneWidget);
      expect(find.text('Oct 8 · with Ana Alvarez'), findsOneWidget);
      expect(find.text('Down to 4 spare drive tires. Asked for 8 more.'),
          findsOneWidget);
      await scrollTo(tester, find.text('Bring the Q4 fleet pricing'));
      expect(find.text('From your Oct 8 visit · due today'), findsOneWidget);
      expect(find.text('Email · done Oct 9'), findsOneWidget);
      await scrollTo(tester, find.text('From your 6 visit notes'));
      expect(find.text('Tips for this client'), findsOneWidget);
      await scrollTo(tester, find.text('Catch Ana before 11'));
      await scrollTo(tester, find.text('Schedules tire work and signs for deliveries'));
      expect(find.text('Riverside retread visit · Oct 8'), findsWidgets);
      await scrollTo(tester, find.text('Karen Liu'));
      expect(find.text('Shop manager'), findsOneWidget);
      await scrollTo(tester, find.text('Retread program'));
      expect(find.text('Start visit notes'), findsOneWidget);
    });

    testWidgets('each worth-remembering fact opens the note it came from',
        (tester) async {
      final s = (await tester.runAsync(() => seedRiverside(h)))!;
      await show(tester, VisitPrepScreen(taskId: s.visit.id!),
          servicesAt(h, morning));
      final fact = find.text('Budget meeting on Nov 3');
      await scrollTo(tester, fact);
      await tester.tap(fact);
      await settle(tester);
      final summary =
          tester.widget<SummaryScreen>(find.byType(SummaryScreen));
      expect(summary.noteId, s.lastNote);
    });

    testWidgets('"Bring the Q4 fleet pricing" shows as an Other task',
        (tester) async {
      final s = (await tester.runAsync(() => seedRiverside(h)))!;
      expect(s.other.kind, TaskKind.other);
      await show(tester, VisitPrepScreen(taskId: s.visit.id!),
          servicesAt(h, morning));
      final row = find.ancestor(
        of: find.text('Bring the Q4 fleet pricing'),
        matching: find.byKey(ValueKey('prep-task-${s.other.id}')),
      );
      await scrollTo(tester, row);
      expect(
          find.descendant(
              of: row, matching: find.byIcon(Icons.description_outlined)),
          findsOneWidget);
    });

    testWidgets('tips are written from the client\'s notes when none are kept',
        (tester) async {
      final s = (await tester.runAsync(() => seedRiverside(h, cacheTips: false)))!;
      final writer = FakeTipWriter(designTips);
      await show(tester, VisitPrepScreen(taskId: s.visit.id!),
          servicesAt(h, morning, tipWriter: writer));
      expect(writer.asks.single.client, 'Riverside Freight Lines');
      expect(writer.asks.single.notes, hasLength(6));
      expect(writer.asks.single.facts,
          contains('Karen Liu: Schedules tire work and signs for deliveries'));
      await scrollTo(tester, find.text('Don’t lead with price'));
      final kept =
          await tester.runAsync(() => h.archive.remembered.tipsFor(s.riverside));
      expect(kept!.tips, designTips);
    });

    testWidgets('with the AI not ready, no tips section shows', (tester) async {
      final s = (await tester.runAsync(() => seedRiverside(h, cacheTips: false)))!;
      await show(tester, VisitPrepScreen(taskId: s.visit.id!),
          servicesAt(h, morning));
      expect(find.text('Tips for this client'), findsNothing);
    });

    testWidgets('"Start visit notes" locks the note to this client',
        (tester) async {
      final s = (await tester.runAsync(() => seedRiverside(h)))!;
      await show(tester, VisitPrepScreen(taskId: s.visit.id!),
          servicesAt(h, morning));
      await tester.tap(find.text('Start visit notes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      final rec = tester.widget<RecordingScreen>(find.byType(RecordingScreen));
      expect(rec.lockedClient, 'Riverside Freight Lines');
      expect(rec.completesTask, s.visit.id);
      expect(rec.list?.isDefault, isTrue);
    });

    testWidgets('Directions opens the phone\'s maps app for this client',
        (tester) async {
      final s = (await tester.runAsync(() => seedRiverside(h)))!;
      final where = FakeWhereabouts(null);
      await show(tester, VisitPrepScreen(taskId: s.visit.id!),
          servicesAt(h, morning, whereabouts: where));
      await tester.tap(find.bySemanticsLabel('Directions'));
      await settle(tester);
      expect(where.opened.single.name, 'Riverside Freight Lines');
      expect(where.opened.single.address, '1420 River Rd');
      expect(where.opened.single.spot, isNotNull);
    });

    testWidgets('a visit row on Your Day opens Visit Prep, not a placeholder',
        (tester) async {
      final s = (await tester.runAsync(() => seedRiverside(h)))!;
      await show(tester, const Scaffold(body: YourDayScreen()),
          servicesAt(h, morning));
      await tester.tap(find.text('Prep for visit'));
      await settle(tester);
      expect(find.byType(VisitPrepScreen), findsOneWidget);
      expect(
          tester.widget<VisitPrepScreen>(find.byType(VisitPrepScreen)).taskId,
          s.visit.id);
      expect(find.textContaining('later update'), findsNothing);
    });
  });

  group('call reminders', () {
    testWidgets('a call shows reminders from other notes', (tester) async {
      final s = (await tester.runAsync(() => seedRiverside(h)))!;
      final call = PulledTask(
        ref: 'T0',
        kind: TaskKind.call,
        checkOnIt: false,
        person: 'Karen Liu',
        personId: s.karen,
        day: seedToday,
        bucket: TimeBucket.none,
        what: 'tire schedule',
        why: '',
        createdAt: morning,
        sources: const [],
      );
      await tester.runAsync(() => h.archive.tasks.add(call));
      await show(tester, CallTaskPage(taskId: call.id!), servicesAt(h, morning));
      await scrollTo(tester, find.text('Cover on this call'));
      expect(find.text('Schedules tire work and signs for deliveries'),
          findsOneWidget);
      expect(find.text('From your Oct 8 note'), findsWidgets);
    });
  });

  group('21 Morning Brief', () {
    testWidgets('counts, first stop with leave-by, don\'t forget, yesterday; '
        'no "home by"', (tester) async {
      final s = (await tester.runAsync(() => seedRiverside(h)))!;
      await tester.runAsync(() => seedDay(h, s));
      final at = DateTime(2026, 10, 29, 7, 30);
      await show(tester, MorningBriefScreen(at: at), servicesAt(h, at));
      expect(find.text('Thursday, Oct 29 · 7:30 AM'), findsOneWidget);
      expect(find.text('Good morning.'), findsOneWidget);
      expect(
          find.text('A full one, but very doable. Three visits, four people '
              'to reach, one order and one other thing.'),
          findsOneWidget);
      expect(find.textContaining('home by'), findsNothing);
      expect(find.text('Reach-outs'), findsOneWidget);
      expect(find.text('Riverside Freight Lines'), findsOneWidget);
      expect(find.textContaining('Leave by'), findsOneWidget);
      expect(find.textContaining('prep is ready'), findsOneWidget);
      await scrollTo(tester, find.text('Northside Paving is overdue for a visit'));
      expect(find.text('Confirm 8 drive tires shipped'), findsOneWidget);
      expect(find.text('42 days since you were there · 2:30 PM today'),
          findsOneWidget);
      await scrollTo(tester, find.byKey(const Key('yesterday')));
      expect(
          find.text('Yesterday you covered 92% of your talking points. '
              'Keep it rolling.'),
          findsOneWidget);
    });

    testWidgets('the first stop opens Visit Prep', (tester) async {
      final s = (await tester.runAsync(() => seedRiverside(h)))!;
      final at = DateTime(2026, 10, 29, 7, 30);
      await show(tester, MorningBriefScreen(at: at), servicesAt(h, at));
      await tester.tap(find.text('Riverside Freight Lines'));
      await settle(tester);
      expect(
          tester.widget<VisitPrepScreen>(find.byType(VisitPrepScreen)).taskId,
          s.visit.id);
    });
  });

  group('22 End of Day', () {
    testWidgets('done of planned, wins, still open shows under Overdue',
        (tester) async {
      final s = (await tester.runAsync(() => seedRiverside(h)))!;
      await tester.runAsync(() async {
        await seedDay(h, s);
        await h.archive.tasks.markDone(s.visit.id!, DoneHow.visitRecorded,
            noteId: s.lastNote);
        for (final t in await h.archive.tasks.onDay(seedToday)) {
          if (t.kind == TaskKind.call && t.person == 'Maya Chen') {
            await h.archive.tasks.markDone(t.id!, DoneHow.called);
          }
        }
      });
      await show(tester, EndOfDayScreen(at: evening), servicesAt(h, evening));
      expect(find.text('Thursday, Oct 29 · 5:42 PM'), findsOneWidget);
      expect(find.text('That’s a wrap for today.'), findsOneWidget);
      expect(find.text('2 of 9 done'), findsOneWidget);
      expect(find.text('Straight from your visit note'), findsOneWidget);
      expect(find.text('Called'), findsOneWidget);
      await scrollTo(tester, find.text('Message Karen Liu'));
      expect(find.text('Still open · shows under Overdue'), findsWidgets);
      expect(find.textContaining('moves to tomorrow'), findsNothing);
    });

    testWidgets('"See tomorrow" shows tomorrow on Your Day', (tester) async {
      final services = servicesAt(h, evening);
      await show(
        tester,
        Builder(
          builder: (context) => Scaffold(
            body: Column(children: [
              const Expanded(child: YourDayScreen()),
              TextButton(
                onPressed: () => openBrief(
                    context, BriefOpen(BriefKind.endOfDay, seedToday)),
                child: const Text('open brief'),
              ),
            ]),
          ),
        ),
        services,
      );
      await tester.tap(find.text('open brief'));
      await settle(tester);
      await tester.tap(find.text('See tomorrow'));
      await settle(tester);
      expect(find.textContaining('Friday, Oct 30'), findsOneWidget);
      expect(
          await tester.runAsync(() =>
              h.archive.remembered.briefSeen(BriefKind.endOfDay, seedToday)),
          isTrue);
    });
  });

  group('first open', () {
    testWidgets('after 5 PM the first open shows End of Day, once',
        (tester) async {
      final services = servicesAt(h, evening);
      await show(tester, const BriefHost(child: Scaffold(body: Text('home'))),
          services);
      expect(find.byType(EndOfDayScreen), findsOneWidget);
      await tester.tap(find.text('Done for today'));
      await settle(tester);
      expect(find.text('home'), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await settle(tester);
      expect(find.byType(EndOfDayScreen), findsNothing);
    });

    testWidgets('a brief never opens over a recording', (tester) async {
      final services = servicesAt(h, morning)..recording.value = true;
      await show(tester, const BriefHost(child: Scaffold(body: Text('home'))),
          services);
      expect(find.byType(MorningBriefScreen), findsNothing);
      services.recording.value = false;
      await settle(tester);
      expect(find.byType(MorningBriefScreen), findsOneWidget);
    });

    testWidgets('a tapped notification opens its brief', (tester) async {
      final services = servicesAt(h, DateTime(2026, 10, 29, 14));
      await show(tester, const BriefHost(child: Scaffold(body: Text('home'))),
          services);
      expect(find.text('home'), findsOneWidget);
      services.briefs.opened.value = BriefOpen(BriefKind.morning, seedToday);
      await settle(tester);
      expect(find.byType(MorningBriefScreen), findsOneWidget);
    });

    testWidgets('briefs turned off never open', (tester) async {
      await tester.runAsync(() =>
          h.archive.remembered.setBriefTimes(const BriefTimes(on: false)));
      await show(tester, const BriefHost(child: Scaffold(body: Text('home'))),
          servicesAt(h, evening));
      expect(find.byType(EndOfDayScreen), findsNothing);
    });
  });

  group('Settings: brief times', () {
    testWidgets('the avatar on Your Day opens Settings with a Briefs section',
        (tester) async {
      await show(tester, const Scaffold(body: YourDayScreen()),
          servicesAt(h, DateTime(2026, 10, 29, 14)));
      await tester.tap(find.bySemanticsLabel('Settings'));
      await settle(tester);
      expect(find.byType(SettingsScreen), findsOneWidget);
      await tester.scrollUntilVisible(find.text('End of day'), 200,
          scrollable: find.byType(Scrollable).last);
      expect(find.text('Briefs'), findsOneWidget);
      expect(find.text('7:30 AM'), findsOneWidget);
      expect(find.text('5:30 PM'), findsOneWidget);
    });

    testWidgets('turning briefs off is kept and greys the times', (tester) async {
      await show(tester, const Scaffold(body: SingleChildScrollView(child: BriefTimesSection())),
          servicesAt(h, DateTime(2026, 10, 29, 14)));
      await tester.tap(find.byKey(const Key('briefs-on')));
      await settle(tester);
      final kept =
          await tester.runAsync(() => h.archive.remembered.briefTimes());
      expect(kept!.on, isFalse);
    });

    testWidgets('a picked time is saved and the notifications are rescheduled',
        (tester) async {
      final notices = RecordingNotices();
      final at = DateTime(2026, 10, 29, 14);
      final services = AppServicesWith.briefs(
          servicesAt(h, at), BriefDesk(book: h.book, notices: notices, now: () => at));
      await show(tester, const Scaffold(body: SingleChildScrollView(child: BriefTimesSection())),
          services);
      await tester.tap(find.byKey(const Key('brief-time-endOfDay')));
      await settle(tester);
      await tester.tap(find.text('OK'));
      await settle(tester);
      final kept =
          await tester.runAsync(() => h.archive.remembered.briefTimes());
      expect(kept!.endOfDay, const ClockTime(17, 30));
      expect(notices.last.first.at, DateTime(2026, 10, 29, 17, 30));
    });
  });

  group('scheduled notifications', () {
    test('with no start place, the brief opened now leaves from where the '
        'phone is; a scheduled one does not guess', () async {
      final s = await seedRiverside(h);
      final at = DateTime(2026, 10, 29, 7, 30);
      final desk = BriefDesk(
        book: h.book,
        whereabouts: FakeWhereabouts(const MapSpot(
            lat: 41.44, lng: -90.50, source: SpotSource.visit)),
        now: () => at,
      );
      expect((await desk.morning(at)).firstStop!.leaveBy, isNull);
      final live = (await desk.morning(at, live: true)).firstStop!;
      expect(live.task.id, s.visit.id);
      expect(live.leaveBy, isNotNull);
    });

    test('the next week of briefs is handed to the phone with fresh text',
        () async {
      final notices = RecordingNotices();
      final s = await seedRiverside(h);
      await seedDay(h, s);
      final desk = BriefDesk(
        book: h.book,
        notices: notices,
        now: () => DateTime(2026, 10, 29, 6),
      );
      await desk.reschedule();
      expect(notices.last, hasLength(14));
      final first = notices.last.first;
      expect(first.at, DateTime(2026, 10, 29, 7, 30));
      expect(first.open.payload, 'brief:morning:2026-10-29');
      expect(first.body, contains('First stop Riverside Freight Lines at 10:30 AM'));
      final eod = notices.last[1];
      expect(eod.at, DateTime(2026, 10, 29, 17, 30));
      expect(eod.body, contains('0 of 9 done'));
      expect(notices.last[3].body,
          'See what got done today and what’s still open.');
    });
  });
}

class RecordingNotices implements BriefNotices {
  List<ScheduledBrief> last = const [];

  @override
  Future<void> start(void Function(BriefOpen open) onOpen) async {}

  @override
  Future<void> replace(List<ScheduledBrief> briefs) async => last = briefs;
}

extension AppServicesWith on AppServices {
  static AppServices briefs(AppServices s, BriefDesk briefs) => AppServices(
        book: s.book,
        readiness: s.readiness,
        speech: s.speech,
        engine: s.engine,
        playback: s.playback,
        askMic: s.askMic,
        topicWriter: s.topicWriter,
        briefs: briefs,
        now: s.now,
      );
}
