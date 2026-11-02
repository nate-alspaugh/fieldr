import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:field_note_capture/directory.dart';
import 'package:field_note_capture/entry_archive.dart';
import 'package:field_note_capture/note_book.dart';
import 'package:field_note_capture/note_models.dart';
import 'package:field_note_capture/people.dart';
import 'package:field_note_capture/remembered.dart';
import 'package:field_note_capture/tasks.dart';

void main() {
  late Directory home;
  late EntryArchive archive;
  late NoteBook book;
  final thursday = DateTime(2026, 10, 29, 9);

  setUpAll(sqfliteFfiInit);

  Future<EntryArchive> openArchive() => EntryArchive.open(
        factory: databaseFactoryFfi,
        path: '${home.path}/fieldr.db',
        root: Directory('${home.path}/files')..createSync(recursive: true),
      );

  setUp(() async {
    home = await Directory.systemTemp.createTemp('fieldr-directory-test-');
    archive = await openArchive();
    book = NoteBook(archive);
  });

  tearDown(() async {
    await archive.close();
    await home.delete(recursive: true);
  });

  Future<String> note(int n, {required NoteKind kind}) async {
    final id = await archive.saveRecording(
      pcm: Uint8List(320),
      sentences: const [],
      words: const [],
      at: thursday.add(Duration(minutes: n)),
    );
    await book.saveRecorded(
      noteId: id,
      list: null,
      durationMs: 1000,
      transcript: 'met with ana',
      topics: const [],
      pulled: [
        if (kind == NoteKind.visit)
          PulledItem(
            id: 'company-$id',
            kind: PulledKind.company,
            title: 'Riverside Freight Lines',
            detail: '',
          ),
      ],
    );
    return id;
  }

  Business riverside() => Business(
        name: 'Riverside Freight Lines',
        kind: 'Trucking fleet',
        address: '1420 River Rd',
        emailDomain: 'RiversideFreight.com',
        origin: BusinessOrigin.contacts,
        createdAt: thursday,
      );

  test('a person keeps every directory field, phone link and pushed copy',
      () async {
    final biz = await archive.directory.saveBusiness(riverside());
    const card = ContactCard(
      name: 'Karen Liu',
      company: 'Riverside Freight Lines',
      role: 'Shop manager',
      phone: '555-0101',
    );
    final id = await archive.directory.savePerson(Person(
      name: 'Karen Liu',
      company: 'Riverside Freight Lines',
      role: 'Shop manager',
      phone: '555-0101',
      address: '1420 River Rd',
      businessId: biz,
      phoneContactId: 'phone-17',
      pushed: card,
      origin: PersonOrigin.note,
      heard: const Heard(
        noteId: 'rec-1',
        quote: 'ask for karen in the shop',
        atMs: 62000,
      ),
    ));

    final back = (await archive.directory.person(id))!;
    expect(back.role, 'Shop manager');
    expect(back.address, '1420 River Rd');
    expect(back.businessId, biz);
    expect(back.phoneContactId, 'phone-17');
    expect(back.pushed, card);
    expect(back.origin, PersonOrigin.note);
    expect(back.heard!.quote, 'ask for karen in the shop');
    expect(back.heard!.atMs, 62000);
    expect((await archive.directory.peopleAt(biz)).single.id, id);
  });

  test('takes orders only sticks to a teammate', () async {
    final id = await archive.directory.savePerson(
      const Person(name: 'Ana Alvarez', takesOrders: true),
    );
    expect((await archive.directory.person(id))!.takesOrders, isFalse);
    final mate = await archive.directory.savePerson(
      const Person(name: 'Jordan Lee', teammate: true, takesOrders: true),
    );
    expect((await archive.directory.person(mate))!.takesOrders, isTrue);
  });

  test('the push diff names the fields changed since the last push', () {
    const pushed = ContactCard(name: 'Karen Liu', phone: '555-0101');
    const person = Person(
      name: 'Karen Liu',
      phone: '555-0101',
      email: 'karen@riverside.com',
      phoneContactId: 'phone-17',
      pushed: pushed,
    );
    expect(person.card.differencesFrom(pushed), ['email']);
    expect(
      const Person(name: ' Karen Liu ', phone: '555-0101').card,
      pushed,
    );
  });

  test('a business keeps its map position and where it came from', () async {
    final id = await archive.directory.saveBusiness(riverside().copyWith(
      spot: () => const MapSpot(lat: 39.74, lng: -104.99, source: SpotSource.lookup),
    ));
    var back = (await archive.directory.business(id))!;
    expect(back.emailDomain, 'riversidefreight.com');
    expect(back.spot!.source, SpotSource.lookup);
    expect(back.spot!.lat, 39.74);

    await archive.directory.setSpot(
      id,
      const MapSpot(lat: 39.75, lng: -105.0, source: SpotSource.pin),
    );
    back = (await archive.directory.business(id))!;
    expect(back.spot!.source, SpotSource.pin);
    expect(back.spot!.lng, -105.0);
  });

  test('straight-line miles between two positions', () {
    const denver = MapSpot(lat: 39.7392, lng: -104.9903, source: SpotSource.pin);
    const boulder = MapSpot(lat: 40.0150, lng: -105.2705, source: SpotSource.pin);
    expect(denver.milesTo(boulder), closeTo(24.3, 0.5));
    expect(MapSpot.miles(0.84), '0.8 mi');
    expect(MapSpot.miles(24.3), '24 mi');
  });

  test('visits count per business and person; quick and deleted notes do not',
      () async {
    final biz = await archive.directory.saveBusiness(riverside());
    final ana = await archive.directory.savePerson(
      Person(name: 'Ana Alvarez', businessId: biz),
    );
    final loner = await archive.directory.savePerson(
      const Person(name: 'Jamie Brooks'),
    );
    final v1 = await note(1, kind: NoteKind.visit);
    final v2 = await note(2, kind: NoteKind.visit);
    final v3 = await note(3, kind: NoteKind.visit);
    final quick = await note(4, kind: NoteKind.quick);
    await archive.directory.linkNote(v1, businessId: biz);
    await archive.directory.linkNote(v1, personId: ana);
    await archive.directory.linkNote(v1, personId: ana);
    await archive.directory.linkNote(v2, personId: ana);
    await archive.directory.linkNote(v3, personId: loner);
    await archive.directory.linkNote(quick, businessId: biz);

    var counts = await archive.directory.visitCounts();
    expect(counts.ofBusiness(biz), 2);
    expect(counts.ofPerson(ana), 2);
    expect(counts.ofPerson(loner), 1);
    expect(await archive.directory.notesOf(businessId: biz), [quick, v1]);

    await book.deleteNote(v2, withTasks: false);
    counts = await archive.directory.visitCounts();
    expect(counts.ofBusiness(biz), 1);
    expect(counts.ofPerson(ana), 1);
    expect(await archive.directory.notesOf(personId: ana), [v1]);
  });

  test('a task links to its business; removing the business unlinks it',
      () async {
    final biz = await archive.directory.saveBusiness(riverside());
    final ana = await archive.directory.savePerson(
      Person(name: 'Ana Alvarez', businessId: biz),
    );
    final task = PulledTask(
      ref: 'T1',
      kind: TaskKind.visit,
      checkOnIt: false,
      person: 'Ana Alvarez',
      personId: ana,
      businessId: biz,
      day: DateTime(2026, 10, 30),
      bucket: TimeBucket.none,
      what: 'walk the yard',
      why: '',
      createdAt: thursday,
      sources: const [],
    );
    final taskId = await archive.tasks.add(task);
    final v = await note(1, kind: NoteKind.visit);
    await archive.directory.linkNote(v, businessId: biz);
    expect((await archive.tasks.task(taskId))!.businessId, biz);

    await archive.directory.removeBusiness(biz);
    expect(await archive.directory.business(biz), isNull);
    expect((await archive.tasks.task(taskId))!.businessId, isNull);
    expect((await archive.directory.person(ana))!.businessId, isNull);
    expect(await archive.directory.notesOf(businessId: biz), isEmpty);
  });

  test('removing a business also drops its facts and tips', () async {
    final biz = await archive.directory.saveBusiness(riverside());
    final ana = await archive.directory.savePerson(
      Person(name: 'Ana Alvarez', businessId: biz),
    );
    final v = await note(1, kind: NoteKind.visit);
    await archive.remembered.saveRun(
      v,
      FactRunOutcome.written,
      [
        Fact(
          noteId: v,
          businessId: biz,
          text: 'Gate code changes monthly',
          quote: 'the gate code changes every month',
          createdAt: thursday,
        ),
        Fact(
          noteId: v,
          personId: ana,
          text: 'Prefers texts',
          quote: 'just text me',
          createdAt: thursday,
        ),
      ],
      at: thursday,
    );
    await archive.remembered.saveTips(
      biz,
      const TipsFor(
        notesKey: '',
        tips: [ClientTip(kind: TipKind.timing, title: 'Go early', detail: 'Before 9')],
      ),
      at: thursday,
    );

    await archive.directory.removeBusiness(biz);

    expect(await archive.directory.business(biz), isNull);
    expect(await archive.remembered.about(businessId: biz), isEmpty);
    expect(await archive.remembered.tipsFor(biz), isNull);
    expect(
      (await archive.remembered.about(personId: ana)).single.text,
      'Prefers texts',
    );
  });

  test('a version 4 database gains the directory and keeps its people',
      () async {
    await archive.close();
    final path = '${home.path}/old.db';
    final old = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 4,
        onCreate: (db, _) async {
          await db.execute('CREATE TABLE people ('
              'id INTEGER PRIMARY KEY AUTOINCREMENT, '
              'name TEXT NOT NULL, '
              "company TEXT NOT NULL DEFAULT '', "
              'teammate INTEGER NOT NULL DEFAULT 0, '
              'takes_orders INTEGER NOT NULL DEFAULT 0, '
              "phone TEXT NOT NULL DEFAULT '', "
              "email TEXT NOT NULL DEFAULT '')");
          await db.insert('people', {'name': 'Steve Moran', 'teammate': 1});
        },
      ),
    );
    await old.close();

    archive = await EntryArchive.open(
      factory: databaseFactoryFfi,
      path: path,
      root: Directory('${home.path}/files'),
    );
    final steve = (await archive.directory.people()).single;
    expect(steve.name, 'Steve Moran');
    expect(steve.teammate, isTrue);
    expect(steve.origin, PersonOrigin.manual);
    expect(steve.phoneContactId, isNull);
    expect(await archive.directory.businesses(), isEmpty);
  });
}
