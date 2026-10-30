import 'package:field_note_capture/app_services.dart';
import 'package:field_note_capture/directory.dart';
import 'package:field_note_capture/note_models.dart';
import 'package:field_note_capture/note_playback.dart';
import 'package:field_note_capture/people.dart';
import 'package:field_note_capture/remember_writers.dart';
import 'package:field_note_capture/remembered.dart';
import 'package:field_note_capture/tasks.dart';
import 'package:field_note_capture/whereabouts.dart';

import 'fakes.dart';

class FakeTipWriter implements TipWriter {
  FakeTipWriter([this.tips]);

  final List<ClientTip>? tips;
  final List<TipAsk> asks = [];

  @override
  Future<List<ClientTip>?> write(TipAsk ask) async {
    asks.add(ask);
    return tips;
  }
}

AppServices servicesAt(
  Harness h,
  DateTime now, {
  TipWriter tipWriter = const NoTipWriter(),
  Whereabouts whereabouts = const NoWhereabouts(),
}) =>
    AppServices(
      book: h.book,
      readiness: h.readiness,
      speech: h.speech,
      engine: h.engine,
      playback: NotePlayback(h.audio),
      askMic: () async => h.mic,
      topicWriter: FakeTopicWriter(),
      tipWriter: tipWriter,
      whereabouts: whereabouts,
      openUri: (uri) async {
        h.opened.add(uri);
        return h.opens;
      },
      now: () => now,
    );

const List<ClientTip> designTips = [
  ClientTip(
    kind: TipKind.timing,
    title: 'Catch Ana before 11',
    detail: 'Trucks roll out after morning dispatch. Lead with the downtime '
        'numbers.',
  ),
  ClientTip(
    kind: TipKind.person,
    title: 'Ask for Karen in the shop',
    detail: 'Shop manager. She schedules tire work and signs for deliveries.',
  ),
  ClientTip(
    kind: TipKind.avoid,
    title: 'Don’t lead with price',
    detail: 'Last 2 visits stalled when pricing came up first. Save it for '
        'the end.',
  ),
];

class Seeded {
  Seeded({
    required this.riverside,
    required this.northside,
    required this.ana,
    required this.karen,
    required this.maya,
    required this.lastNote,
    required this.pastNotes,
    required this.visit,
    required this.other,
  });

  final int riverside;
  final int northside;
  final int ana;
  final int karen;
  final int maya;
  final String lastNote;
  final List<String> pastNotes;
  final PulledTask visit;
  final PulledTask other;
}

final DateTime seedToday = DateTime(2026, 10, 29);

Future<Seeded> seedRiverside(Harness h, {bool cacheTips = true}) async {
  final dir = h.archive.directory;
  final riverside = await dir.saveBusiness(Business(
    name: 'Riverside Freight Lines',
    kind: 'Trucking fleet',
    address: '1420 River Rd',
    spot: const MapSpot(lat: 41.5236, lng: -90.5776, source: SpotSource.lookup),
    origin: BusinessOrigin.contacts,
    createdAt: DateTime(2022, 3, 1),
  ));
  final northside = await dir.saveBusiness(Business(
    name: 'Northside Paving',
    kind: 'Paving contractor',
    spot: const MapSpot(lat: 41.6100, lng: -90.6200, source: SpotSource.lookup),
    createdAt: DateTime(2023, 5, 1),
  ));
  final ana = await dir.savePerson(Person(
    name: 'Ana Alvarez',
    role: 'Decision maker',
    company: 'Riverside Freight Lines',
    businessId: riverside,
  ));
  final karen = await dir.savePerson(Person(
    name: 'Karen Liu',
    role: 'Shop manager',
    company: 'Riverside Freight Lines',
    businessId: riverside,
    phone: '555-0142',
  ));
  final maya = await dir.savePerson(const Person(
    name: 'Maya Chen',
    role: 'Territory manager',
    teammate: true,
    phone: '555-0111',
  ));

  final list = (await h.book.defaultList())!;
  await h.book.saveList(TalkingPointList(
    id: list.id,
    name: list.name,
    isDefault: true,
    topics: const [
      Topic(id: 'tp-downtime', name: 'Roadside downtime', meaning: 'downtime'),
      Topic(id: 'tp-drive', name: 'Drive tire order', meaning: 'drive tires'),
      Topic(id: 'tp-q4', name: 'Q4 fleet pricing', meaning: 'pricing'),
      Topic(id: 'tp-retread', name: 'Retread program', meaning: 'retreads'),
    ],
  ));

  PulledItem company(String id) => PulledItem(
        id: 'co-$id',
        kind: PulledKind.company,
        title: 'Riverside Freight Lines',
        detail: '',
      );
  final past = <String>[];
  for (final (i, at) in [
    DateTime(2026, 6, 3, 9),
    DateTime(2026, 7, 1, 9),
    DateTime(2026, 7, 29, 10),
    DateTime(2026, 8, 26, 10),
    DateTime(2026, 9, 17, 10),
  ].indexed) {
    final id = await h.recordedNote(
      at: at,
      sentences: ['stopped by riverside for the monthly check in $i'],
      pulled: [company('old$i')],
    );
    await h.book.writeSummary(id,
        title: 'Riverside check-in', bullets: ['Monthly check-in.']);
    past.add(id);
  }
  final lastNote = await h.recordedNote(
    at: DateTime(2026, 10, 8, 10, 30),
    sentences: const [
      'met with ana at riverside she is interested in the retread program',
      'she is worried about blowouts on long hauls',
      'they are down to four spare drive tires and asked for eight more',
      'ask for karen in the shop she schedules all the tire work',
      'ana wants q4 fleet pricing before their budget meeting on november third',
    ],
    pulled: [
      company('last'),
      const PulledItem(
          id: 'ct-ana', kind: PulledKind.contact, title: 'Ana', detail: ''),
    ],
  );
  await h.book.writeSummary(lastNote,
      title: 'Riverside retread visit',
      bullets: const [
        'Interested in the retread program, but worried about blowouts on '
            'long hauls.',
        'Down to 4 spare drive tires. Asked for 8 more.',
        'Wants Q4 fleet pricing before their budget meeting on Nov 3.',
      ]);
  past.add(lastNote);

  await h.archive.remembered.saveRun(
    lastNote,
    FactRunOutcome.written,
    [
      Fact(
        noteId: lastNote,
        personId: karen,
        text: 'Schedules tire work and signs for deliveries',
        quote: 'she schedules all the tire work',
        createdAt: DateTime(2026, 10, 8, 10, 40),
      ),
      Fact(
        noteId: lastNote,
        businessId: riverside,
        text: 'Budget meeting on Nov 3',
        quote: 'their budget meeting on november third',
        createdAt: DateTime(2026, 10, 8, 10, 40),
      ),
    ],
    at: DateTime(2026, 10, 8, 10, 40),
  );

  Future<PulledTask> add(PulledTask t, {String? note}) async {
    if (note == null) {
      await h.archive.tasks.add(t);
    } else {
      await h.archive.tasks.appendToNote(note, [t]);
    }
    return t;
  }

  final visit = await add(PulledTask(
    ref: 'T0',
    kind: TaskKind.visit,
    checkOnIt: false,
    person: 'Ana Alvarez',
    personId: ana,
    businessId: riverside,
    day: seedToday,
    bucket: TimeBucket.saidTime,
    at: const ClockTime(10, 30),
    what: 'retread follow-up',
    why: '',
    createdAt: DateTime(2026, 10, 8, 11),
    sources: const [],
  ));
  await add(
    PulledTask(
      ref: 'T0',
      kind: TaskKind.order,
      checkOnIt: false,
      person: 'Jordan',
      businessId: riverside,
      day: DateTime(2026, 10, 30),
      bucket: TimeBucket.none,
      what: '8 drive tires',
      why: 'down to 4 spares',
      createdAt: DateTime(2026, 10, 8, 10, 31),
      sources: const [TaskSource(quote: 'asked for eight more')],
    ),
    note: lastNote,
  );
  final other = await add(
    PulledTask(
      ref: 'T0',
      kind: TaskKind.other,
      checkOnIt: false,
      businessId: riverside,
      day: seedToday,
      bucket: TimeBucket.none,
      what: 'bring the Q4 fleet pricing',
      why: 'budget meeting on Nov 3',
      createdAt: DateTime(2026, 10, 8, 10, 32),
      sources: const [TaskSource(quote: 'ana wants q4 fleet pricing')],
    ),
    note: lastNote,
  );
  await add(PulledTask(
    ref: 'T0',
    kind: TaskKind.message,
    checkOnIt: false,
    person: 'Karen Liu',
    personId: karen,
    businessId: riverside,
    day: DateTime(2026, 10, 9),
    bucket: TimeBucket.none,
    channel: Channel.email,
    what: 'send retread warranty sheet',
    why: '',
    status: TaskStatus.done,
    doneHow: DoneHow.sent,
    createdAt: DateTime(2026, 10, 8, 10, 33),
    sources: const [],
  ));
  await h.archive.tasks.markDone(
    (await h.archive.tasks.forClient(businessId: riverside))
        .firstWhere((t) => t.kind == TaskKind.message)
        .id!,
    DoneHow.sent,
  );
  if (cacheTips) {
    await h.archive.remembered.saveTips(
      riverside,
      TipsFor(notesKey: TipsFor.keyOf(past), tips: designTips),
      at: DateTime(2026, 10, 28),
    );
  }
  return Seeded(
    riverside: riverside,
    northside: northside,
    ana: ana,
    karen: karen,
    maya: maya,
    lastNote: lastNote,
    pastNotes: past,
    visit: visit,
    other: other,
  );
}

Future<void> seedDay(Harness h, Seeded s) async {
  Future<void> add(PulledTask t) => h.archive.tasks.add(t);
  PulledTask task(
    TaskKind kind, {
    required String what,
    String? person,
    int? personId,
    int? businessId,
    ClockTime? at,
    Channel? channel,
    bool checkOnIt = false,
    String why = '',
  }) =>
      PulledTask(
        ref: 'T0',
        kind: kind,
        checkOnIt: checkOnIt,
        person: person,
        personId: personId,
        businessId: businessId,
        day: seedToday,
        bucket: at == null ? TimeBucket.none : TimeBucket.saidTime,
        at: at,
        channel: channel,
        what: what,
        why: why,
        createdAt: DateTime(2026, 10, 27, 9),
        sources: const [TaskSource(noteId: null, quote: 'x')],
      );
  await add(task(TaskKind.visit,
      what: 'paving check-in', businessId: s.northside, at: const ClockTime(14, 30)));
  await add(task(TaskKind.visit, what: 'Oakwood loader rental', at: const ClockTime(16, 0)));
  await add(task(TaskKind.call,
      what: 'hand off the north territory',
      person: 'Maya Chen',
      personId: s.maya,
      at: const ClockTime(13, 0)));
  await add(task(TaskKind.message,
      what: 'the Q4 pricing',
      person: 'Karen Liu',
      personId: s.karen,
      channel: Channel.email));
  await add(task(TaskKind.call, what: 'confirm the delivery window', person: 'Rick'));
  await add(task(TaskKind.message,
      what: 'loader rental paperwork', person: 'Priya', channel: Channel.text));
  await add(task(TaskKind.order,
      what: 'confirm 8 drive tires shipped',
      checkOnIt: true,
      why: 'Riverside is expecting them this week'));
  final northNote = await h.recordedNote(
    at: DateTime(2026, 9, 17, 14),
    sentences: const ['northside paving check in'],
    pulled: const [
      PulledItem(
          id: 'co-north',
          kind: PulledKind.company,
          title: 'Northside Paving',
          detail: ''),
    ],
  );
  await h.book.writeSummary(northNote, title: 'Northside check-in');
  await h.recordedNote(
    at: DateTime(2026, 10, 28, 15),
    sentences: const ['yesterday visit'],
    topics: [
      for (var i = 0; i < 12; i++)
        TopicResult(topicId: 't$i', name: 'Topic $i', covered: i < 11),
    ],
  );
  await h.archive.remembered.setStartPlace(
      const StartPlace(lat: 41.4400, lng: -90.5000, label: 'Home'));
}
