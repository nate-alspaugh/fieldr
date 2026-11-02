import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:field_note_capture/app_services.dart';
import 'package:field_note_capture/calendar_sync.dart';
import 'package:field_note_capture/directory.dart';
import 'package:field_note_capture/note_playback.dart';
import 'package:field_note_capture/screens/calendar_choice.dart';
import 'package:field_note_capture/screens/home_shell.dart';
import 'package:field_note_capture/screens/nearest_sheet.dart';
import 'package:field_note_capture/screens/your_day_screen.dart';
import 'package:field_note_capture/tasks.dart';
import 'package:field_note_capture/visit_calendar.dart';

import 'support/fake_calendar.dart';
import 'support/fakes.dart';

void main() {
  late Harness h;
  late FakePhoneCalendar phone;
  late FakeWhereabouts where;
  late CalendarSync sync;
  late List<Uri> opened;
  const here = MapSpot(lat: 41.0, lng: -87.0, source: SpotSource.visit);
  final oakwoodSpot =
      MapSpot(lat: 41.02, lng: -87.0, source: SpotSource.lookup);

  setUp(() async {
    h = await Harness.open();
    phone = FakePhoneCalendar();
    where = FakeWhereabouts(here);
    sync = CalendarSync(book: h.book, phone: phone, now: () => h.now);
    opened = [];
  });

  tearDown(() async {
    sync.dispose();
    await h.close();
  });

  AppServices services() => AppServices(
        book: h.book,
        readiness: h.readiness,
        speech: h.speech,
        engine: h.engine,
        playback: NotePlayback(h.audio),
        askMic: () async => h.mic,
        topicWriter: FakeTopicWriter(),
        whereabouts: where,
        calendar: sync,
        openUri: (uri) async {
          opened.add(uri);
          return true;
        },
        now: () => h.now,
      );

  Future<void> show(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(h.app(screen, services: services()));
    await settle(tester);
  }

  Future<int> business(String name, MapSpot? spot, {String address = ''}) =>
      h.archive.directory.saveBusiness(Business(
        name: name,
        spot: spot,
        address: address,
        createdAt: h.now,
      ));

  Future<PulledTask> add(
    TaskKind kind,
    String what, {
    ClockTime? at,
    int? businessId,
    String? person,
  }) async {
    final t = PulledTask(
      ref: 'T0',
      kind: kind,
      checkOnIt: false,
      person: person,
      businessId: businessId,
      day: DateTime(2026, 10, 29),
      bucket: at == null ? TimeBucket.none : TimeBucket.saidTime,
      at: at,
      what: what,
      why: '',
      createdAt: h.now,
      sources: const [],
    );
    await h.archive.tasks.add(t);
    return t;
  }

  Future<ClockTime?> timeOf(PulledTask t) async =>
      (await h.archive.tasks.task(t.id!))!.at;

  group('20 Reorder by Nearest', () {
    testWidgets(
        'visits only, nearest first from here; Use this order moves the '
        'visit times and the calendar', (tester) async {
      final oakwood = await add(TaskKind.visit, 'retread program',
          at: const ClockTime(11, 15),
          businessId: await business('Oakwood Aggregates', oakwoodSpot,
              address: '88 Oak St'));
      final riverside = await add(TaskKind.visit, 'fleet count',
          at: const ClockTime(13, 0),
          businessId: await business('Riverside Freight Lines',
              const MapSpot(lat: 41.2, lng: -87.0, source: SpotSource.lookup)));
      final northside = await add(TaskKind.visit, 'paving tires',
          at: const ClockTime(14, 30),
          businessId: await business('Northside Paving',
              const MapSpot(lat: 41.03, lng: -87.0, source: SpotSource.pin)));
      final call = await add(TaskKind.call, 'territory handoff',
          at: const ClockTime(13, 30), person: 'Maya Chen');
      await add(TaskKind.other, 'pick up tread gauge');
      await h.archive.calendar
          .choose(const ChosenCalendar(id: '2', name: 'Work'));
      await tester.runAsync(sync.run);
      expect(phone.events, hasLength(3));

      await show(tester, const Scaffold(body: YourDayScreen()));
      await tester.scrollUntilVisible(find.byKey(const Key('nearest-first')), 200,
          scrollable: find.byType(Scrollable).first);
      await tester.tap(find.byKey(const Key('nearest-first')));
      await settle(tester);

      final sheet = find.byType(NearestSheet);
      Finder inSheet(String text) =>
          find.descendant(of: sheet, matching: find.text(text));
      expect(where.asks, 1);
      expect(inSheet('Nearest first'), findsOneWidget);
      expect(inSheet('From where you are now · 10:40 AM'), findsOneWidget);
      expect(inSheet('Saves about 12 mi of driving'), findsOneWidget);
      expect(inSheet('Oakwood Aggregates'), findsOneWidget);
      expect(inSheet('Northside Paving'), findsOneWidget);
      expect(inSheet('Riverside Freight Lines'), findsOneWidget);
      expect(inSheet('Pick up tread gauge'), findsNothing);
      expect(inSheet('Call Maya Chen'), findsNothing);
      expect(inSheet('11:15 AM · fixed time'), findsOneWidget);
      List<String?> moved(PulledTask t) => tester
          .widgetList<Text>(find.descendant(
              of: find.byKey(ValueKey('moved-${t.id}')),
              matching: find.byType(Text)))
          .map((w) => w.data)
          .toList();
      expect(moved(northside), ['2:30 PM', '1:00 PM']);
      expect(moved(riverside), ['1:00 PM', '2:30 PM']);
      expect(inSheet('1.4 mi'), findsOneWidget);
      expect(inSheet('Calls, texts and emails keep their times.'),
          findsOneWidget);
      final names = tester
          .widgetList<Text>(find.descendant(of: sheet, matching: find.byType(Text)))
          .map((t) => t.data)
          .where((d) => d != null && d.contains(RegExp('Aggregates|Paving|Freight')))
          .toList();
      expect(names, [
        'Oakwood Aggregates',
        'Northside Paving',
        'Riverside Freight Lines',
      ]);

      await tester.tap(inSheet('Use this order'));
      await settle(tester);

      expect(await tester.runAsync(() => timeOf(oakwood)), const ClockTime(11, 15));
      expect(await tester.runAsync(() => timeOf(northside)), const ClockTime(13, 0));
      expect(await tester.runAsync(() => timeOf(riverside)), const ClockTime(14, 30));
      expect(await tester.runAsync(() => timeOf(call)), const ClockTime(13, 30));
      expect(find.text('Visit times moved · calendar updated'), findsOneWidget);

      await tester.runAsync(sync.run);
      final northEvent = (await tester
          .runAsync(() => h.archive.calendar.linkOf(northside.id!)))!;
      expect(phone.events[northEvent.eventId]!.time.start,
          DateTime(2026, 10, 29, 13));
      final riverEvent = (await tester
          .runAsync(() => h.archive.calendar.linkOf(riverside.id!)))!;
      expect(phone.events[riverEvent.eventId]!.time.start,
          DateTime(2026, 10, 29, 14, 30));
    });

    testWidgets('Keep my order changes nothing', (tester) async {
      final a = await add(TaskKind.visit, 'a',
          at: const ClockTime(13, 0),
          businessId: await business('Far Co',
              const MapSpot(lat: 41.3, lng: -87.0, source: SpotSource.pin)));
      await add(TaskKind.visit, 'b',
          at: const ClockTime(15, 0),
          businessId: await business('Near Co', oakwoodSpot));

      await show(tester, const Scaffold(body: YourDayScreen()));
      await tester.tap(find.byKey(const Key('nearest-first')));
      await settle(tester);
      await tester.tap(find.text('Keep my order'));
      await settle(tester);

      expect(find.byType(NearestSheet), findsNothing);
      expect(await tester.runAsync(() => timeOf(a)), const ClockTime(13, 0));
    });

    testWidgets('one visit shows no Nearest first', (tester) async {
      await add(TaskKind.visit, 'a',
          at: const ClockTime(13, 0),
          businessId: await business('Far Co', oakwoodSpot));
      await add(TaskKind.call, 'b', at: const ClockTime(15, 0), person: 'Maya');
      await show(tester, const Scaffold(body: YourDayScreen()));
      expect(find.byKey(const Key('nearest-first')), findsNothing);
    });
  });

  testWidgets('Up next shows miles and the address; Directions opens Maps',
      (tester) async {
    await add(TaskKind.visit, 'retread program',
        at: const ClockTime(11, 15),
        businessId: await business('Oakwood Aggregates', oakwoodSpot,
            address: '88 Oak St'));

    await show(tester, const Scaffold(body: YourDayScreen()));

    expect(find.text('Visit · 1.4 mi · 88 Oak St'), findsOneWidget);
    await add(TaskKind.visit, 'later',
        at: const ClockTime(15, 0),
        businessId: await business('Northside Paving', oakwoodSpot));
    await tester.runAsync(() => h.book.addTask(PulledTask(
          ref: 'T0',
          kind: TaskKind.visit,
          checkOnIt: false,
          businessId: null,
          day: DateTime(2026, 10, 29),
          bucket: TimeBucket.none,
          what: 'no address yet',
          why: '',
          createdAt: h.now,
          sources: const [],
        )));
    await settle(tester);
    expect(find.text('Visit · 1.4 mi'), findsOneWidget);
    await tester.tap(find.byKey(const Key('up-next-directions')));
    await settle(tester);

    final maps = opened.single;
    expect(maps.scheme, 'geo');
    expect(maps.path, '${oakwoodSpot.lat},${oakwoodSpot.lng}');
    expect(maps.queryParameters['q'], contains('Oakwood Aggregates'));
  });

  testWidgets('a visit deleted in the phone calendar leaves Your Day, and Undo '
      'brings it back into the calendar', (tester) async {
    final v = await add(TaskKind.visit, 'retread program',
        at: const ClockTime(14, 0),
        businessId: await business('Oakwood Aggregates', oakwoodSpot));
    await h.archive.calendar
        .choose(const ChosenCalendar(id: '2', name: 'Work'));
    await tester.runAsync(sync.run);
    final first = (await tester
        .runAsync(() => h.archive.calendar.linkOf(v.id!)))!.eventId;

    await show(tester, const HomeShell());
    expect(find.text('Oakwood Aggregates'), findsWidgets);

    await tester.runAsync(() => phone.delete(first));
    await tester.runAsync(sync.run);
    await settle(tester);

    expect(
      find.text('Oakwood Aggregates was deleted in your calendar, '
          'so it left Your Day'),
      findsOneWidget,
    );
    expect(
      (await tester.runAsync(() => h.archive.tasks.task(v.id!)))!.status,
      TaskStatus.dismissed,
    );
    await tester.tap(find.text('Undo'));
    await settle(tester);
    await tester.runAsync(sync.run);

    expect(
      (await tester.runAsync(() => h.archive.tasks.task(v.id!)))!.status,
      TaskStatus.open,
    );
    final second = (await tester
        .runAsync(() => h.archive.calendar.linkOf(v.id!)))!.eventId;
    expect(second, isNot(first));
    expect(phone.events.containsKey(second), isTrue);
  });

  group('calendar choice', () {
    testWidgets('the rep picks the calendar visits go into', (tester) async {
      await show(tester, const Scaffold(body: CalendarChoiceRow()));
      expect(find.text('Not synced'), findsOneWidget);

      await tester.tap(find.byKey(const Key('calendar-choice')));
      await settle(tester);
      expect(phone.asked, isTrue);
      expect(find.text('Personal'), findsOneWidget);
      expect(find.text('Work'), findsOneWidget);
      expect(find.text('Don’t sync visits'), findsOneWidget);

      await tester.tap(find.text('Work'));
      await settle(tester);

      expect(find.text('Work · synced'), findsOneWidget);
      final chosen = await tester.runAsync(h.archive.calendar.chosen);
      expect(chosen!.id, '2');
    });

    testWidgets('without calendar access the sheet says so', (tester) async {
      phone.granted = false;
      await show(tester, const Scaffold(body: CalendarChoiceRow()));
      await tester.tap(find.byKey(const Key('calendar-choice')));
      await settle(tester);
      expect(find.text('fieldr can’t see your calendars yet.'), findsOneWidget);
      expect(find.text('Open settings'), findsOneWidget);
    });
  });
}
