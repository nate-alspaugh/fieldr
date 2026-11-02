import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:field_note_capture/directory.dart';
import 'package:field_note_capture/directory_book.dart';
import 'package:field_note_capture/directory_rules.dart';
import 'package:field_note_capture/judge_model.dart';
import 'package:field_note_capture/note_models.dart';
import 'package:field_note_capture/note_writers.dart';
import 'package:field_note_capture/people.dart';
import 'package:field_note_capture/phone_contacts.dart';
import 'package:field_note_capture/recording_session.dart';
import 'package:field_note_capture/tasks.dart';

import 'support/fakes.dart';

class _Turn implements JudgeTurn {
  _Turn(this.judge);

  final _Judge judge;

  @override
  Future<int> sizeInTokens(String prompt) async => prompt.length ~/ 4;

  @override
  Future<Reply> ask(String prompt, {void Function(String)? onPiece}) async {
    judge.prompts.add(prompt);
    final asksCompany = prompt.contains('Which customer company');
    return Reply(
      text: asksCompany ? judge.company : judge.answer,
      millis: 5,
      firstTokenMs: 1,
      outTokens: 20,
    );
  }

  @override
  Future<void> close() async {}
}

class _Judge implements Judge {
  _Judge(this.answer, {this.company = 'COMPANY: NONE\nSAID: NONE'});

  final String answer;
  final String company;
  final List<String> prompts = [];

  @override
  Future<JudgeTurn> open({required int maxOutputTokens}) async => _Turn(this);
}

Future<void> waitFor(bool Function() done) async {
  for (var i = 0; i < 100 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 30));
  }
  expect(done(), isTrue);
}

void main() {
  late Harness h;
  setUp(() async => h = await Harness.open());
  tearDown(() => h.close());

  IncomingContact phone(String id, String name, {String company = '', String email = '', String address = ''}) =>
      IncomingContact(
        phoneId: id,
        card: ContactCard(name: name, company: company, email: email, address: address),
        addressKind: address.isEmpty ? AddressKind.other : AddressKind.work,
      );

  test('bringing in phone contacts makes businesses, teammates and phone links',
      () async {
    await h.book.setWorkDomain('@SummitTire.com');
    h.contacts.contacts.addAll([
      phone('p1', 'Ana Alvarez', company: 'Riverside Freight Lines', address: '1420 River Rd'),
      phone('p2', 'Karen Liu', address: '1420 River Rd'),
      phone('p3', 'Maya Chen', email: 'maya@summittire.com'),
    ]);
    h.places.addresses['1420 River Rd'] =
        const MapSpot(lat: 39.75, lng: -104.99, source: SpotSource.lookup);

    final picked = await h.directory.newFromPhone();
    final spotted = await h.directory.spot(picked);
    expect(spotted.team.single.card.name, 'Maya Chen');
    final done = await h.directory.bringIn(SyncChoices(
      picked: picked,
      team: spotted.team,
      businesses: spotted.businesses,
      origin: PersonOrigin.phone,
    ));
    expect(done.businesses, 1);
    expect(done.contacts, 2);
    expect(done.teammates, 1);
    expect(done.grouped, [('Riverside Freight Lines', 2), ('Your team', 1)]);

    final view = await h.directory.view();
    final riverside = view.businesses.single;
    expect([for (final p in view.peopleAt(riverside.id!)) p.name],
        unorderedEquals(['Ana Alvarez', 'Karen Liu']));
    expect(view.team.single.name, 'Maya Chen');
    final karen = view.people.firstWhere((p) => p.name == 'Karen Liu');
    expect(karen.phoneContactId, 'p2');
    expect(karen.pushed!.company, isEmpty);
    expect(karen.company, 'Riverside Freight Lines');
    final plan = await h.directory.pushPlan();
    expect([for (final c in plan) c.person.name], ['Karen Liu']);
    expect(plan.single.fields, ['company']);
    await waitFor(() => h.places.looked.isNotEmpty);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect((await h.archive.directory.business(riverside.id!))!.spot!.source,
        SpotSource.lookup);
    expect(await h.directory.newFromPhone(), isEmpty);
  });

  test('the form adds a new company as a business, with Undo', () async {
    final saved = await h.directory.savePerson(const Person(
      name: 'Priya Oakes',
      company: 'Oakwood Aggregates',
      role: 'Equipment manager',
      phone: '555-0110',
    ));
    expect(saved.newBusiness!.name, 'Oakwood Aggregates');
    final again = await h.directory.savePerson(const Person(
      name: 'Sam Moore',
      company: 'oakwood aggregates',
    ));
    expect(again.newBusiness, isNull);
    final sam = (await h.archive.directory.person(again.id))!;
    expect(sam.businessId, saved.newBusiness!.id);
    expect(sam.company, 'Oakwood Aggregates');

    await h.directory.removeBusiness(saved.newBusiness!.id!);
    expect(await h.archive.directory.businesses(), isEmpty);
    expect((await h.archive.directory.person(saved.id))!.businessId, isNull);
  });

  test('a hand-marked teammate sets the work domain when none is known',
      () async {
    await h.directory.savePerson(const Person(
      name: 'Jordan Lee',
      teammate: true,
      takesOrders: true,
      email: 'jordan@summittire.com',
      company: 'Summit Tire',
    ));
    expect(await h.book.workDomain(), 'summittire.com');
    expect(await h.archive.directory.businesses(), isEmpty);
  });

  test('push sends new and changed contacts and records what was pushed',
      () async {
    final ana = await h.directory.savePerson(
      const Person(name: 'Ana Alvarez', phone: '555-0100'),
    );
    var plan = await h.directory.pushPlan();
    expect(plan.single.isNew, isTrue);
    expect(await h.directory.push(plan), 1);
    expect(h.contacts.saved['phone-1']!.phone, '555-0100');
    expect(await h.directory.pushPlan(), isEmpty);

    final person = (await h.archive.directory.person(ana.id))!;
    await h.directory.savePerson(person.copyWith(email: 'ana@riverside.com'));
    plan = await h.directory.pushPlan();
    expect(plan.single.fields, ['email']);
    await h.directory.push(plan);
    expect(h.contacts.saved['phone-1']!.email, 'ana@riverside.com');
    expect(h.contacts.saved, hasLength(1));
  });

  test('denied contacts: saving to the phone asks again and stops if refused',
      () async {
    h.contacts
      ..state = ContactsAccess.denied
      ..afterAsk = ContactsAccess.denied;
    final id = await h.directory.savePerson(const Person(name: 'Ana Alvarez'));
    final ok = await h.directory
        .saveToPhone((await h.archive.directory.person(id.id))!);
    expect(ok, isFalse);
    expect(h.contacts.asked, 1);
    expect(h.contacts.saved, isEmpty);
  });

  test('with no address lookup, a pin where the rep stands still places it',
      () async {
    final id = await h.archive.directory.saveBusiness(Business(
      name: 'Northside Paving',
      address: '77 N Main St',
      createdAt: h.now,
    ));
    final b = (await h.archive.directory.business(id))!;
    expect(await h.directory.lookUp(b), isNull);
    h.places.gps = const MapSpot(lat: 39.7, lng: -105, source: SpotSource.visit);
    expect((await h.directory.pinHere(b))!.source, SpotSource.pin);
    expect((await h.archive.directory.business(id))!.spot!.source, SpotSource.pin);
    final view = await h.directory.view();
    expect(view.milesTo(view.businesses.single), '0.0 mi');
  });

  test("today's visit and visit notes pin a business", () async {
    final biz = await h.archive.directory.saveBusiness(Business(
      name: 'Riverside Freight Lines',
      createdAt: h.now,
    ));
    final other = await h.archive.directory.saveBusiness(Business(
      name: 'Oakwood Aggregates',
      createdAt: h.now,
    ));
    await h.archive.tasks.add(PulledTask(
      ref: 'T1',
      kind: TaskKind.visit,
      checkOnIt: false,
      businessId: biz,
      day: h.now,
      bucket: TimeBucket.none,
      what: 'walk the yard',
      why: '',
      createdAt: h.now,
      sources: const [],
    ));
    final note = await h.recordedNote(pulled: const [
      PulledItem(id: 'c1', kind: PulledKind.company, title: 'Oakwood', detail: ''),
    ]);
    await h.archive.directory.linkNote(note, businessId: other);
    final pins = (await h.directory.view()).pins;
    expect([for (final p in pins) p.label],
        ['Riverside Freight Lines', 'Oakwood Aggregates']);
  });

  group('someone new from a note', () {
    TaskReply callKaren(TaskAsk ask) {
      final i = ask.people.indexWhere((p) => p.name == 'Karen Liu');
      return TaskReply(lines: [
        TaskLine(
          checkOnIt: false,
          kind: 'call',
          person: i < 0 ? 'Karen Liu' : 'P${i + 1}',
          day: '',
          time: '',
          channel: '',
          what: 'call karen about tire work',
          why: '',
          quote: 'call karen about the tire work',
        ),
      ]);
    }

    test('a phone contact the AI picks joins the Directory and the task',
        () async {
      final biz = await h.archive.directory.saveBusiness(Business(
        name: 'Riverside Freight Lines',
        createdAt: h.now,
      ));
      h.contacts.contacts.add(
        phone('p9', 'Karen Liu', company: 'Riverside Freight Lines'),
      );
      h.engine.replyTasks = callKaren;
      final s = RecordingSession(
        speech: h.speech,
        engine: h.engine,
        book: h.book,
        list: null,
        directory: h.directory,
      );
      await s.start();
      h.speech.say('call karen about the tire work');
      h.speech.endSentence();
      await waitFor(() => s.taskCount == 1);
      final noteId = (await s.finish())!;

      expect(h.engine.taskAsks.first.people.map((p) => p.name),
          contains('Karen Liu'));
      final karen = (await h.archive.directory.people()).single;
      expect(karen.phoneContactId, 'p9');
      expect(karen.origin, PersonOrigin.phone);
      expect(karen.businessId, biz);
      expect(karen.heard!.noteId, noteId);
      expect(karen.heard!.quote, 'call karen about the tire work');
      expect(await h.archive.directory.businesses(), hasLength(1));
      final task = (await h.archive.tasks
              .openTasks(today: h.now, now: h.now))
          .single;
      expect(task.personId, karen.id);
      expect(task.businessId, biz);
      expect(await h.archive.directory.notesOf(personId: karen.id), [noteId]);
    });

    test('no phone match leaves the name for the rep to add', () async {
      h.engine.replyTasks = callKaren;
      final s = RecordingSession(
        speech: h.speech,
        engine: h.engine,
        book: h.book,
        list: null,
        directory: h.directory,
      );
      await s.start();
      h.speech.say('call karen about the tire work');
      h.speech.endSentence();
      await waitFor(() => s.taskCount == 1);
      final noteId = (await s.finish())!;
      final task = (await h.archive.tasks.openTasks(today: h.now, now: h.now))
          .single;
      expect(task.person, 'Karen Liu');
      expect(task.personId, isNull);

      final id = await h.directory.addHeard(
        Person(
          name: 'Karen Liu',
          origin: PersonOrigin.note,
          heard: Heard(noteId: noteId, quote: 'call karen about the tire work'),
        ),
        tasks: [task],
      );
      expect((await h.archive.tasks.task(task.id!))!.personId, id);
      expect(await h.archive.directory.notesOf(personId: id), [noteId]);
    });
  });

  test('a note recorded from a client page links to it and marks the spot',
      () async {
    final biz = await h.archive.directory.saveBusiness(Business(
      name: 'Riverside Freight Lines',
      createdAt: h.now,
    ));
    h.places.gps = const MapSpot(lat: 39.7, lng: -105, source: SpotSource.visit);
    final s = RecordingSession(
      speech: h.speech,
      engine: h.engine,
      book: h.book,
      list: null,
      directory: h.directory,
      lock: NoteLock(name: 'Riverside Freight Lines', businessId: biz),
    );
    await s.start();
    h.speech.say('walked the yard with ana');
    final noteId = (await s.finish())!;
    expect(await h.archive.directory.notesOf(businessId: biz), [noteId]);
    expect((await h.book.detail(noteId))!.kind, NoteKind.visit);
    await waitFor(() => true);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect((await h.archive.directory.business(biz))!.spot!.source,
        SpotSource.visit);
    expect((await h.archive.directory.visitCounts()).ofBusiness(biz), 1);
  });

  group('the company a note was with', () {
    Future<String> note() async {
      final id = await h.archive.saveRecording(
        pcm: Uint8List(3200),
        sentences: const [],
        words: const [],
      );
      await h.book.saveRecorded(
        noteId: id,
        list: null,
        durationMs: 100,
        transcript: 'met with rick over at springsteen trucking',
        topics: const [],
        pulled: const [],
      );
      return id;
    }

    test('the AI picks a known company by its number', () async {
      final biz = await h.archive.directory.saveBusiness(Business(
        name: 'Springsteen Trucking',
        createdAt: h.now,
      ));
      final judge = _Judge(
        'TITLE: Rick at Springsteen\n- Met with Rick.',
        company: 'COMPANY: B1\nSAID: springsteen trucking',
      );
      final id = await note();
      await GemmaNoteWriter(judge).write(h.book, id);
      expect(judge.prompts.first, isNot(contains('B1 Springsteen')));
      expect(judge.prompts.last, contains('B1 Springsteen Trucking'));
      expect(await h.archive.directory.notesOf(businessId: biz), [id]);
      final d = (await h.book.detail(id))!;
      expect(d.kind, NoteKind.visit);
      expect(d.livePulled.single.title, 'Springsteen Trucking');
      expect(await h.archive.directory.businesses(), hasLength(1));
    });

    test('a company not in the Directory is added as new, and Undo removes it',
        () async {
      final judge = _Judge(
        'TITLE: Rick visit\n- Met.',
        company: 'COMPANY: Vanessa Trucking\nSAID: over at springsteen trucking',
      );
      final id = await note();
      await GemmaNoteWriter(judge).write(h.book, id);
      final added = (await h.archive.directory.businesses()).single;
      expect(added.name, 'Vanessa Trucking');
      expect(added.origin, BusinessOrigin.note);
      expect(added.originNote, id);
      final item = (await h.book.detail(id))!.livePulled.single;
      expect(item.detail, 'New in your Directory');

      await h.book.undoItem(id, item);
      expect(await h.archive.directory.businesses(), isEmpty);
      await h.book.restoreItem(item);
      final back = (await h.archive.directory.businesses()).single;
      expect(back.name, 'Vanessa Trucking');
      expect(await h.archive.directory.notesOf(businessId: back.id), [id]);
    });

    test('a phone contact from a note brings its company, which the writer then picks',
        () async {
      h.contacts.contacts.add(
        phone('p9', 'Karen Holt', company: 'Delta Freight'),
      );
      h.engine.replyTasks = (ask) => TaskReply(lines: [
            TaskLine(
              checkOnIt: false,
              kind: 'call',
              person: 'P${ask.people.indexWhere((p) => p.name == 'Karen Holt') + 1}',
              day: '',
              time: '',
              channel: '',
              what: 'billing question',
              why: '',
              quote: 'call karen back about billing',
            ),
          ]);
      final s = RecordingSession(
        speech: h.speech,
        engine: h.engine,
        book: h.book,
        list: null,
        directory: h.directory,
        writer: GemmaNoteWriter(_Judge(
          'TITLE: Billing\n- Billing.',
          company: 'COMPANY: B1 Delta Freight\nSAID: karen',
        )),
      );
      await s.start();
      h.speech.say('call karen back about billing');
      h.speech.endSentence();
      await waitFor(() => s.taskCount == 1);
      final noteId = (await s.finish())!;
      await waitFor(() => true);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final delta = (await h.archive.directory.businesses()).single;
      expect(delta.name, 'Delta Freight');
      expect(delta.originNote, noteId);
      final karen = (await h.archive.directory.people()).single;
      expect(karen.businessId, delta.id);
      final item = (await h.book.detail(noteId))!
          .livePulled
          .firstWhere((p) => p.kind == PulledKind.company);
      expect(item.fields['added'], 'yes');
      await h.book.undoItem(noteId, item);
      expect(await h.archive.directory.businesses(), isEmpty);
    });

    test('none adds nothing; a locked note never asks', () async {
      final none = _Judge('TITLE: Quick note\n- Met.');
      final id = await note();
      await GemmaNoteWriter(none).write(h.book, id);
      expect(await h.archive.directory.businesses(), isEmpty);

      final unproved = _Judge(
        'TITLE: Mileage\n- Filed.',
        company: 'COMPANY: B1 Canyon Logistics\nSAID: canyon logistics',
      );
      await h.archive.directory.saveBusiness(Business(name: 'Canyon Logistics', createdAt: h.now));
      final id3 = await note();
      await GemmaNoteWriter(unproved).write(h.book, id3);
      expect(await h.archive.directory.notesOf(businessId: 1), isEmpty);

      final locked = _Judge('- Met with Rick.');
      final id2 = await note();
      await GemmaNoteWriter(locked).write(h.book, id2, title: 'Springsteen Trucking');
      expect(locked.prompts.single, isNot(contains('COMPANY:')));
      expect(locked.prompts.single, isNot(contains('Which customer company')));
    });
  });
}
