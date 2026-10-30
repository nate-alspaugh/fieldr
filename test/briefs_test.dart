import 'package:flutter_test/flutter_test.dart';

import 'package:field_note_capture/briefs.dart';
import 'package:field_note_capture/clients.dart';
import 'package:field_note_capture/directory.dart';
import 'package:field_note_capture/people.dart';
import 'package:field_note_capture/remembered.dart';
import 'package:field_note_capture/tasks.dart';

void main() {
  final morning = DateTime(2026, 10, 29, 7, 30);
  final evening = DateTime(2026, 10, 29, 17, 42);
  final today = DateTime(2026, 10, 29);
  var ids = 0;

  PulledTask task(
    TaskKind kind, {
    String what = 'something',
    String? person,
    int? personId,
    int? businessId,
    ClockTime? at,
    DateTime? day,
    TaskStatus status = TaskStatus.open,
    DoneHow? doneHow,
    bool checkOnIt = false,
    String why = '',
    Channel? channel,
    bool fromNote = true,
  }) =>
      PulledTask(
        ref: 'T${++ids}',
        id: ids,
        kind: kind,
        checkOnIt: checkOnIt,
        person: person,
        personId: personId,
        businessId: businessId,
        day: day ?? today,
        bucket: at == null ? TimeBucket.none : TimeBucket.saidTime,
        at: at,
        channel: channel,
        what: what,
        why: why,
        status: status,
        doneHow: doneHow,
        createdAt: DateTime(2026, 10, 8, 9),
        sources: [if (fromNote) const TaskSource(noteId: 'n1', quote: 'x')],
      );

  final riverside = Business(
    id: 1,
    name: 'Riverside Freight Lines',
    spot: const MapSpot(lat: 41.60, lng: -90.50, source: SpotSource.lookup),
    createdAt: today,
  );
  final northside = Business(
    id: 2,
    name: 'Northside Paving',
    spot: const MapSpot(lat: 41.70, lng: -90.60, source: SpotSource.lookup),
    createdAt: today,
  );
  final clients = ClientIndex(
    people: const [
      Person(id: 10, name: 'Ana Alvarez', businessId: 1),
      Person(id: 11, name: 'Maya Chen', teammate: true),
      Person(id: 12, name: 'Karen Liu', businessId: 1),
    ],
    businesses: [riverside, northside],
  );
  const home = StartPlace(lat: 41.55, lng: -90.45);

  group('leave by', () {
    test('drive time at a fixed average speed, plus a buffer, rounded down',
        () {
      expect(LeaveBy.averageMph, 30);
      expect(LeaveBy.bufferMinutes, 10);
      expect(LeaveBy.of(const ClockTime(10, 30), 7.5), const ClockTime(10, 5));
      expect(LeaveBy.of(const ClockTime(10, 30), 0), const ClockTime(10, 20));
      expect(LeaveBy.of(const ClockTime(9, 0), 1), const ClockTime(8, 45));
    });

    test('no leave-by before midnight', () {
      expect(LeaveBy.of(const ClockTime(0, 5), 3), isNull);
    });

    test('driving adds the straight-line legs from the start through each stop',
        () {
      final start = const MapSpot(lat: 41.55, lng: -90.45, source: SpotSource.pin);
      final miles = Driving.miles(
        start: start,
        stops: [riverside.spot, null, northside.spot],
      )!;
      expect(
        miles,
        closeTo(start.milesTo(riverside.spot!) +
            riverside.spot!.milesTo(northside.spot!), 1e-9),
      );
      expect(Driving.miles(stops: [riverside.spot]), isNull);
    });
  });

  group('morning brief', () {
    test('greets by first name and counts visits and people to reach, '
        'teammates included, with no "home by"', () {
      final brief = MorningBrief.build(
        now: morning,
        rep: 'Nate Alspaugh',
        today: [
          task(TaskKind.visit, businessId: 1, at: const ClockTime(10, 30)),
          task(TaskKind.visit, businessId: 2, at: const ClockTime(14, 30)),
          task(TaskKind.visit, what: 'Oakwood', at: const ClockTime(16, 0)),
          task(TaskKind.call, person: 'Maya Chen', personId: 11),
          task(TaskKind.message, person: 'Karen Liu', personId: 12),
          task(TaskKind.message, person: 'Ana Alvarez', personId: 10),
          task(TaskKind.call, person: 'Rick', what: 'call rick'),
          task(TaskKind.other, status: TaskStatus.done),
        ],
        overdue: const [],
        clients: clients,
      );
      expect(brief.greeting, 'Good morning, Nate.');
      expect(brief.lead,
          'A steady one. Three visits and four people to reach.');
      expect(brief.lead.toLowerCase(), isNot(contains('home by')));
      expect(brief.visits, 3);
      expect(brief.reachOuts, 4);
    });

    test('a full day says so; an empty one says what to do', () {
      final full = MorningBrief.build(
        now: morning,
        rep: '',
        today: [for (var i = 0; i < 8; i++) task(TaskKind.visit)],
        overdue: const [],
        clients: clients,
      );
      expect(full.lead, startsWith('A full one, but very doable.'));
      expect(full.greeting, 'Good morning.');
      final empty = MorningBrief.build(
        now: morning,
        rep: 'Nate',
        today: const [],
        overdue: const [],
        clients: clients,
      );
      expect(empty.lead,
          'Nothing on the plan yet. Add a visit or a reach-out to get going.');
      expect(empty.firstStop, isNull);
    });

    test('first stop is the earliest visit, with leave-by from the start place',
        () {
      final brief = MorningBrief.build(
        now: morning,
        rep: 'Nate',
        today: [
          task(TaskKind.visit, businessId: 2, at: const ClockTime(14, 30)),
          task(TaskKind.visit, businessId: 1, at: const ClockTime(10, 30)),
        ],
        overdue: const [],
        clients: clients,
        start: home,
        prepReady: {1},
      );
      final stop = brief.firstStop!;
      expect(stop.name, 'Riverside Freight Lines');
      final miles = const MapSpot(
              lat: 41.55, lng: -90.45, source: SpotSource.pin)
          .milesTo(riverside.spot!);
      expect(stop.leaveBy, LeaveBy.of(const ClockTime(10, 30), miles));
      expect(stop.line, 'Leave by ${_hm(stop.leaveBy!)} · prep is ready');
      expect(brief.miles, isNotNull);
    });

    test('no start place: no leave-by, and no driving miles from one stop', () {
      final brief = MorningBrief.build(
        now: morning,
        rep: 'Nate',
        today: [task(TaskKind.visit, businessId: 1, at: const ClockTime(10, 30))],
        overdue: const [],
        clients: clients,
      );
      expect(brief.firstStop!.leaveBy, isNull);
      expect(brief.firstStop!.line, '');
      expect(brief.miles, isNull);
    });

    test("don't forget: check-ons, clients overdue for a visit, then overdue tasks",
        () {
      final brief = MorningBrief.build(
        now: morning,
        rep: 'Nate',
        today: [
          task(TaskKind.order,
              what: 'confirm 8 drive tires shipped',
              checkOnIt: true,
              why: 'riverside is expecting them this week'),
          task(TaskKind.visit, businessId: 2, at: const ClockTime(14, 30)),
          task(TaskKind.visit, businessId: 1, at: const ClockTime(10, 30)),
        ],
        overdue: [task(TaskKind.call, day: DateTime(2026, 10, 27))],
        clients: clients,
        lastVisits: {
          1: DateTime(2026, 10, 8),
          2: DateTime(2026, 9, 17),
        },
      );
      expect([for (final l in brief.dontForget) l.title], [
        'Confirm 8 drive tires shipped',
        'Northside Paving is overdue for a visit',
        'One thing still open from earlier days',
      ]);
      expect(brief.dontForget[0].detail,
          'Riverside is expecting them this week');
      expect(brief.dontForget[1].detail,
          '42 days since you were there · 2:30 PM today');
      expect(brief.dontForget[2].detail,
          'It shows under Overdue on Your day');
    });

    test("yesterday's coverage line only when there were talking points", () {
      MorningBrief brief(Coverage c) => MorningBrief.build(
            now: morning,
            rep: 'Nate',
            today: const [],
            overdue: const [],
            clients: clients,
            yesterday: c,
          );
      expect(brief(Coverage.none).yesterdayLine, isNull);
      expect(brief(const Coverage(11, 12)).yesterdayLine,
          'Yesterday you covered 92% of your talking points. Keep it rolling.');
      expect(brief(const Coverage(1, 2)).yesterdayLine,
          'Yesterday you covered 50% of your talking points. Today’s a fresh start.');
    });

    test('the notification carries the lead and the first stop', () {
      final brief = MorningBrief.build(
        now: morning,
        rep: 'Nate',
        today: [task(TaskKind.visit, businessId: 1, at: const ClockTime(10, 30))],
        overdue: const [],
        clients: clients,
        start: home,
      );
      expect(brief.notificationTitle, 'Good morning, Nate');
      expect(brief.notificationBody,
          startsWith('A light one. One visit. First stop Riverside Freight Lines at 10:30 AM, leave by'));
    });
  });

  group('end of day', () {
    test('counts done of planned, lists wins, and keeps open items under Overdue',
        () {
      final brief = EndOfDayBrief.build(
        now: evening,
        today: [
          task(TaskKind.visit,
              businessId: 1,
              status: TaskStatus.done,
              doneHow: DoneHow.visitRecorded,
              at: const ClockTime(10, 30)),
          task(TaskKind.call,
              person: 'Maya Chen',
              personId: 11,
              status: TaskStatus.done,
              doneHow: DoneHow.called),
          task(TaskKind.message,
              person: 'Karen',
              what: 'the Q4 pricing',
              channel: Channel.email),
          task(TaskKind.other, status: TaskStatus.dismissed),
        ],
        clients: clients,
        topics: const Coverage(15, 17),
      );
      expect(brief.doneLine, '2 of 3 done');
      expect(brief.headline, 'That’s a wrap. Good work today.');
      expect(brief.topicsLine, '15 of 17 talking points covered.');
      expect([for (final w in brief.wins) w.title],
          ['Riverside Freight Lines', 'Call Maya Chen']);
      expect([for (final w in brief.wins) w.detail],
          ['Straight from your visit note', 'Called']);
      expect(brief.stillOpen.single.person, 'Karen');
      expect(EndOfDayBrief.stillOpenLine, 'Still open · shows under Overdue');
      expect(EndOfDayBrief.actionFor(brief.stillOpen.single), 'Send now');
      expect(brief.notificationBody,
          '2 of 3 done. One thing still open shows under Overdue.');
    });

    test('everything done is a nice day; nothing planned is just a wrap', () {
      expect(
        EndOfDayBrief.build(
          now: evening,
          today: [task(TaskKind.call, status: TaskStatus.done)],
          clients: clients,
        ).headline,
        'That’s a wrap. Nice work today.',
      );
      final empty =
          EndOfDayBrief.build(now: evening, today: const [], clients: clients);
      expect(empty.headline, 'That’s a wrap.');
      expect(empty.doneLine, 'Nothing was planned today');
      expect(empty.topicsLine, isNull);
    });

    test('best weekday only when today beats every earlier one this month', () {
      EndOfDayBrief brief(List<int> earlier) => EndOfDayBrief.build(
            now: evening,
            today: [
              task(TaskKind.call, status: TaskStatus.done),
              task(TaskKind.call, status: TaskStatus.done),
            ],
            clients: clients,
            earlierSameWeekdayDone: earlier,
          );
      expect(brief(const [1, 0]).bestLine, 'Your best Thursday this month.');
      expect(brief(const [2]).bestLine, isNull);
      expect(brief(const []).bestLine, isNull);
    });

    test('try tomorrow: the topic skipped at two or more places, '
        'and visits with no note', () {
      final brief = EndOfDayBrief.build(
        now: evening,
        today: [
          task(TaskKind.visit,
              businessId: 2, status: TaskStatus.done, doneHow: DoneHow.tick),
        ],
        clients: clients,
        skippedThisWeek: const [
          SkippedTopic(name: 'Drive tire order', places: ['Riverside']),
          SkippedTopic(
              name: 'Retread program', places: ['Riverside', 'Northside']),
        ],
      );
      expect([for (final l in brief.tryTomorrow) l.title],
          ['Lead with retread program', 'Record right after you leave']);
      expect(brief.tryTomorrow[0].detail,
          'You skipped it at Riverside and Northside this week.');
      expect(brief.tryTomorrow[1].detail,
          'One visit today had no note, so nothing was caught from it.');
    });

    test('a topic skipped twice at the same place is not a pattern', () {
      final brief = EndOfDayBrief.build(
        now: evening,
        today: const [],
        clients: clients,
        skippedThisWeek: const [
          SkippedTopic(
              name: 'Retread program', places: ['Riverside', 'Riverside']),
        ],
      );
      expect(brief.tryTomorrow, isEmpty);
    });
  });

  group('when briefs show', () {
    BriefKind? due(DateTime now,
            {bool morningSeen = false,
            bool eveningSeen = false,
            BriefTimes times = const BriefTimes()}) =>
        BriefGate.dueOnOpen(
          now: now,
          times: times,
          seenMorning: morningSeen,
          seenEndOfDay: eveningSeen,
        );

    test('first open in the morning, and first open after 5 PM', () {
      expect(due(DateTime(2026, 10, 29, 6, 10)), BriefKind.morning);
      expect(due(DateTime(2026, 10, 29, 11, 59)), BriefKind.morning);
      expect(due(DateTime(2026, 10, 29, 12, 0)), isNull);
      expect(due(DateTime(2026, 10, 29, 16, 59)), isNull);
      expect(due(DateTime(2026, 10, 29, 17, 0)), BriefKind.endOfDay);
      expect(due(DateTime(2026, 10, 29, 23, 30)), BriefKind.endOfDay);
      expect(due(DateTime(2026, 10, 29, 2, 0)), isNull);
    });

    test('only the first open: a seen brief does not show again that day', () {
      expect(due(DateTime(2026, 10, 29, 8), morningSeen: true), isNull);
      expect(due(DateTime(2026, 10, 29, 18), eveningSeen: true), isNull);
    });

    test('briefs turned off never show', () {
      expect(
          due(DateTime(2026, 10, 29, 8), times: const BriefTimes(on: false)),
          isNull);
      expect(
          BriefGate.upcoming(now: morning, times: const BriefTimes(on: false)),
          isEmpty);
    });

    test('the schedule is in time order even when the morning time is later',
        () {
      final at = BriefGate.upcoming(
        now: DateTime(2026, 10, 29, 9),
        times: const BriefTimes(
            morning: ClockTime(21, 40), endOfDay: ClockTime(21, 38)),
        days: 1,
      );
      expect([for (final a in at) a.kind], [BriefKind.endOfDay, BriefKind.morning]);
    });

    test('notifications go at the set times for the next week, never in the past',
        () {
      final times = const BriefTimes(
          morning: ClockTime(6, 45), endOfDay: ClockTime(18, 0));
      final at = BriefGate.upcoming(
          now: DateTime(2026, 10, 29, 9), times: times, days: 2);
      expect([for (final a in at) (a.kind, a.at)], [
        (BriefKind.endOfDay, DateTime(2026, 10, 29, 18)),
        (BriefKind.morning, DateTime(2026, 10, 30, 6, 45)),
        (BriefKind.endOfDay, DateTime(2026, 10, 30, 18)),
      ]);
    });
  });
}

String _hm(ClockTime c) {
  final h = c.hour % 12 == 0 ? 12 : c.hour % 12;
  return '$h:${c.minute.toString().padLeft(2, '0')}';
}
