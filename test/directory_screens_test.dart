import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:field_note_capture/directory.dart';
import 'package:field_note_capture/directory_rules.dart';
import 'package:field_note_capture/note_models.dart';
import 'package:field_note_capture/people.dart';
import 'package:field_note_capture/phone_contacts.dart';
import 'package:field_note_capture/remembered.dart';
import 'package:field_note_capture/screens/client_screen.dart';
import 'package:field_note_capture/screens/contact_screen.dart';
import 'package:field_note_capture/screens/contact_sync.dart';
import 'package:field_note_capture/screens/directory_screen.dart';
import 'package:field_note_capture/screens/settings_screen.dart';
import 'package:field_note_capture/screens/summary_screen.dart';
import 'package:field_note_capture/screens/visit_prep_screen.dart';
import 'package:field_note_capture/tasks.dart';
import 'package:field_note_capture/widgets/parts.dart';

import 'support/fakes.dart';

void main() {
  late Harness h;
  setUp(() async => h = await Harness.open());
  tearDown(() => h.close());

  Future<void> show(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(1170, 7000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(h.app(Scaffold(body: screen)));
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

  IncomingContact phone(
    String id,
    String name, {
    String company = '',
    String email = '',
    String address = '',
    String number = '',
  }) =>
      IncomingContact(
        phoneId: id,
        card: ContactCard(
          name: name,
          company: company,
          email: email,
          address: address,
          phone: number,
        ),
        addressKind: address.isEmpty ? AddressKind.other : AddressKind.work,
      );

  group('23 directory empty', () {
    testWidgets('sync and manual add, then a person from the form', (tester) async {
      await show(tester, const DirectoryScreen());
      expect(find.text('Nothing here yet'), findsOneWidget);
      expect(find.text('Bring in the people you visit'), findsOneWidget);
      expect(find.textContaining('from what’s in each contact'), findsOneWidget);
      expect(find.text('Sync contacts'), findsOneWidget);
      expect(find.text('Import a CSV file'), findsOneWidget);

      await tester.tap(find.text('Add someone manually'));
      await settle(tester);
      for (final label in ['Name', 'Company', 'Role', 'Phone', 'Email']) {
        expect(find.widgetWithText(TextField, label), findsOneWidget);
      }
      expect(find.text('Takes orders'), findsNothing);
      await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Priya Oakes');
      await tester.enterText(
          find.widgetWithText(TextField, 'Company'), 'Oakwood Aggregates');
      await tester.enterText(
          find.widgetWithText(TextField, 'Role'), 'Equipment manager');
      await tester.enterText(find.widgetWithText(TextField, 'Phone'), '555-0110');
      await tester.tap(find.text('Add to Directory'));
      await settle(tester);

      expect(find.text('Directory'), findsOneWidget);
      expect(find.text('1 business · 1 contact · 0 team'), findsOneWidget);
      expect(find.text('Oakwood Aggregates'), findsOneWidget);
      expect(find.text('Equipment manager · Oakwood'), findsOneWidget);
      expect(find.textContaining('is new in your Directory'), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await settle(tester);
      expect(await tester.runAsync(() => h.archive.directory.businesses()), isEmpty);
    });

    testWidgets('contacts denied: manual add with a place to retry the sync',
        (tester) async {
      h.contacts
        ..state = ContactsAccess.denied
        ..afterAsk = ContactsAccess.denied;
      await show(tester, const DirectoryScreen());
      await tester.tap(find.text('Sync contacts'));
      await settle(tester);
      expect(find.text('Contacts are off for fieldr'), findsOneWidget);
      expect(find.text('Try contact sync again'), findsOneWidget);
      expect(find.text('Add someone manually'), findsOneWidget);
      expect(find.text('Sync contacts'), findsNothing);

      h.contacts
        ..afterAsk = ContactsAccess.granted
        ..contacts.add(phone('p1', 'Ana Alvarez', company: 'Riverside Freight Lines'));
      await tester.tap(find.text('Try contact sync again'));
      await settle(tester);
      expect(find.text('Who do you work with?'), findsOneWidget);
      expect(h.contacts.asked, 2);
    });

    testWidgets('a teammate gets a takes-orders switch', (tester) async {
      await show(tester, const DirectoryScreen());
      await tester.tap(find.text('Add someone manually'));
      await settle(tester);
      await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Jordan Lee');
      await tester.tap(find.byType(Switch).first);
      await settle(tester);
      expect(find.text('Takes orders'), findsOneWidget);
      await tester.tap(find.byType(Switch).last);
      await tester.tap(find.text('Add to Directory'));
      await settle(tester);
      final jordan = (await tester.runAsync(() => h.archive.directory.people()))!.single;
      expect(jordan.teammate, isTrue);
      expect(jordan.takesOrders, isTrue);
      expect(find.text('TEAM'), findsOneWidget);
      expect(find.text('takes your orders'), findsOneWidget);
    });
  });

  group('24, 25, 26 sync', () {
    testWidgets('pick contacts, confirm businesses and team, then done',
        (tester) async {
      await h.book.setWorkDomain('summittire.com');
      h.contacts.contacts.addAll([
        phone('p1', 'Ana Alvarez', company: 'Riverside Freight Lines', address: '1420 River Rd'),
        phone('p2', 'Karen Liu', address: '1420 River Rd'),
        phone('p3', 'Priya Oakes', company: 'Oakwood Aggregates'),
        phone('p4', 'Maya Chen', email: 'maya@summittire.com', company: 'Summit Tire'),
        phone('p5', 'Jamie Brooks', address: '412 Elm Ct, Apt 3'),
        phone('p6', 'Mom'),
      ]);
      await show(tester, const ContactSync());
      expect(find.text('Step 1 of 3'), findsOneWidget);
      expect(find.text('Who do you work with?'), findsOneWidget);
      expect(find.text('Suggested · 5'), findsOneWidget);
      expect(find.text('All · 6'), findsOneWidget);
      expect(find.text('5 selected'), findsOneWidget);
      expect(find.text('Mom'), findsNothing);

      await tester.tap(find.text('Next'));
      await settle(tester);
      expect(find.text('Step 2 of 3'), findsOneWidget);
      expect(find.text('Who’s a business, who’s your team?'), findsOneWidget);
      expect(find.text('Same work email as you · @summittire.com'), findsOneWidget);
      expect(find.text('Ana Alvarez, Karen Liu'), findsOneWidget);
      expect(find.text('0 of 4 confirmed'), findsOneWidget);

      await tester.tap(find.text('Yes, they’re my team'));
      await settle(tester);
      expect(find.text('1 of 4 confirmed'), findsOneWidget);
      await tester.ensureVisible(find.text('Not really').last);
      await tester.tap(find.text('Not really').last);
      await settle(tester);
      expect(find.text('Kept as people only'), findsOneWidget);
      await tester.tap(find.text('Yes to all'));
      await settle(tester);
      expect(find.text('All reviewed'), findsOneWidget);
      await tester.tap(find.text('Next'));
      await settle(tester);

      expect(find.text('Step 3 of 3'), findsOneWidget);
      expect(find.text('Your directory is ready'), findsOneWidget);
      expect(find.text('Keep in sync'), findsNothing);
      expect(find.text('Add from phone contacts'), findsOneWidget);
      expect(find.text('Push to phone contacts'), findsOneWidget);
      expect(find.text('Ask about new businesses'), findsOneWidget);
      expect(find.text('Riverside Freight Lines'), findsOneWidget);
      expect(find.text('2 people'), findsOneWidget);
      expect(find.text('Your team'), findsOneWidget);

      final people = (await tester.runAsync(() => h.archive.directory.people()))!;
      expect(people, hasLength(5));
      final maya = people.firstWhere((p) => p.name == 'Maya Chen');
      expect(maya.teammate, isTrue);
      expect(maya.businessId, isNull);
      final businesses = (await tester.runAsync(() => h.archive.directory.businesses()))!;
      expect([for (final b in businesses) b.name], ['Riverside Freight Lines']);
    });
  });

  group('CSV import', () {
    testWidgets('columns matched once, then the same confirm and done steps',
        (tester) async {
      const csv = 'Full Name,Org,Mobile,Notes\n'
          'Ana Alvarez,Riverside Freight Lines,555-0100,likes mornings\n'
          'Sam Moore,Northside Paving,555-0130,\n';
      await show(
        tester,
        Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () => importCsv(context, pick: () async => csv),
              child: const Text('import'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('import'));
      await settle(tester);
      expect(find.text('Match your columns'), findsOneWidget);
      expect(find.text('Full name'), findsOneWidget);
      expect(find.text('Phone'), findsOneWidget);
      expect(find.text('Skip'), findsNWidgets(2));

      await tester.tap(find.text('Skip').first);
      await settle(tester);
      await tester.tap(find.widgetWithText(ChipPill, 'Company'));
      await settle(tester);
      expect(find.text('Skip'), findsOneWidget);
      await tester.tap(find.text('Next'));
      await settle(tester);

      expect(find.text('Step 2 of 3'), findsOneWidget);
      await tester.tap(find.text('Yes to all'));
      await settle(tester);
      await tester.tap(find.text('Next'));
      await settle(tester);
      expect(find.text('Your directory is ready'), findsOneWidget);

      final people = (await tester.runAsync(() => h.archive.directory.people()))!;
      expect([for (final p in people) p.origin], everyElement(PersonOrigin.csv));
      expect([for (final p in people) p.company],
          unorderedEquals(['Riverside Freight Lines', 'Northside Paving']));
      expect(people.every((p) => p.phoneContactId == null), isTrue);
      final saved = await tester.runAsync(
          () => h.book.csvMatch('full name|org|mobile|notes'));
      expect(saved, 'name,company,phone,skip');
    });
  });

  group('07 directory', () {
    testWidgets('pinned, team, letters, today, miles and filters', (tester) async {
      await tester.runAsync(() async {
        final d = h.archive.directory;
        final riverside = await d.saveBusiness(Business(
          name: 'Riverside Freight Lines',
          kind: 'Trucking fleet',
          address: '1420 River Rd',
          spot: const MapSpot(lat: 39.7509, lng: -104.99, source: SpotSource.lookup),
          createdAt: h.now,
        ));
        await d.saveBusiness(Business(name: 'Northside Paving', createdAt: h.now));
        final ana = await d.savePerson(Person(
          name: 'Ana Alvarez',
          role: 'Fleet manager',
          company: 'Riverside Freight Lines',
          businessId: riverside,
          phone: '555-0100',
        ));
        await d.savePerson(const Person(
          name: 'Jordan Lee',
          role: 'Order desk',
          teammate: true,
          takesOrders: true,
          phone: '555-0120',
        ));
        await h.archive.tasks.add(PulledTask(
          ref: 'T1',
          kind: TaskKind.visit,
          checkOnIt: false,
          personId: ana,
          businessId: riverside,
          day: h.now,
          bucket: TimeBucket.none,
          what: 'walk the yard',
          why: '',
          createdAt: h.now,
          sources: const [],
        ));
        h.places.gps = const MapSpot(lat: 39.74, lng: -104.99, source: SpotSource.visit);
      });
      await show(tester, const DirectoryScreen());
      expect(find.text('2 businesses · 1 contact · 1 team'), findsOneWidget);
      expect(find.text('Pinned'), findsOneWidget);
      expect(find.text('Your team'), findsOneWidget);
      expect(find.text('Order desk · takes your orders'), findsOneWidget);
      expect(find.text('TODAY'), findsOneWidget);
      expect(find.text('Trucking fleet · 1 contact · 0.8 mi'), findsOneWidget);
      expect(find.text('Fleet manager · Riverside'), findsOneWidget);
      expect(find.text('N'), findsOneWidget);
      expect(find.text('R'), findsOneWidget);

      await tester.tap(find.text('Businesses'));
      await settle(tester);
      expect(find.text('Ana Alvarez'), findsNothing);
      expect(find.text('Your team'), findsNothing);
      await tester.tap(find.text('Contacts'));
      await settle(tester);
      expect(find.text('Northside Paving'), findsNothing);
      expect(find.text('Ana Alvarez'), findsWidgets);

      await tester.tap(find.text('All'));
      await tester.enterText(find.byType(TextField), 'order');
      await settle(tester);
      expect(find.text('Jordan Lee'), findsOneWidget);
      expect(find.text('Riverside Freight Lines'), findsNothing);
    });

    testWidgets('a business with no spot opens the lookup, then a pin',
        (tester) async {
      await tester.runAsync(() => h.archive.directory.saveBusiness(Business(
            name: 'Northside Paving',
            address: '77 N Main St',
            createdAt: h.now,
          )));
      await show(tester, const DirectoryScreen());
      await tester.tap(find.bySemanticsLabel('Set where Northside Paving is'));
      await settle(tester);
      expect(find.text('Where is Northside Paving?'), findsOneWidget);
      await tester.tap(find.text('Look up this address'));
      await settle(tester);
      expect(find.textContaining('couldn’t place that address'), findsOneWidget);
      h.places.gps = const MapSpot(lat: 39.7, lng: -105, source: SpotSource.visit);
      await tester.tap(find.text('Drop a pin where I am'));
      await settle(tester);
      final b = (await tester.runAsync(() => h.archive.directory.businesses()))!.single;
      expect(b.spot!.source, SpotSource.pin);
      await tester.tap(find.bySemanticsLabel('Directions to Northside Paving'));
      await settle(tester);
      expect(h.opened.single.scheme, 'geo');
      expect(h.opened.single.path, '39.7,-105.0');
    });

    testWidgets('push shows the diff first, then pushes the ticked ones',
        (tester) async {
      await tester.runAsync(() async {
        await h.archive.directory.savePerson(const Person(name: 'Ana Alvarez', phone: '555-0100'));
        await h.archive.directory.savePerson(const Person(
          name: 'Karen Liu',
          phone: '555-0199',
          phoneContactId: 'p2',
          pushed: ContactCard(name: 'Karen Liu', phone: '555-0101'),
        ));
      });
      await show(tester, const DirectoryScreen());
      await tester.tap(find.bySemanticsLabel('Add to your Directory'));
      await settle(tester);
      await tester.tap(find.text('Push to phone contacts'));
      await settle(tester);
      expect(find.text('1 new · 1 changed since the last push'), findsOneWidget);
      expect(find.text('Phone: 555-0100'), findsOneWidget);
      expect(find.text('Phone: 555-0101 → 555-0199'), findsOneWidget);
      await tester.tap(find.byType(Checkbox).first);
      await settle(tester);
      await tester.tap(find.text('Push 1 to phone contacts'));
      await settle(tester);
      expect(h.contacts.saved.keys, ['p2']);
      expect(h.contacts.saved['p2']!.phone, '555-0199');
    });
  });

  group('12 client and 13 contact', () {
    Future<(int, int, String)> riverside(WidgetTester tester) async =>
        (await tester.runAsync(() async {
          final d = h.archive.directory;
          final biz = await d.saveBusiness(Business(
            name: 'Riverside Freight Lines',
            kind: 'Trucking fleet',
            address: '1420 River Rd',
            createdAt: h.now,
          ));
          final note = await h.recordedNote(pulled: const [sampleCompany]);
          final karen = await d.savePerson(Person(
            name: 'Karen Liu',
            role: 'Shop manager',
            company: 'Riverside Freight Lines',
            businessId: biz,
            origin: PersonOrigin.phone,
            heard: Heard(noteId: note, quote: 'ask for karen in the shop', atMs: 62000),
          ));
          await d.linkNote(note, businessId: biz);
          await d.linkNote(note, personId: karen);
          await h.archive.tasks.add(PulledTask(
            ref: 'T1',
            kind: TaskKind.visit,
            checkOnIt: false,
            businessId: biz,
            day: DateTime(2026, 11, 12),
            bucket: TimeBucket.saidTime,
            at: const ClockTime(10, 0),
            what: 'next visit',
            why: '',
            createdAt: h.now,
            sources: const [],
          ));
          await h.archive.tasks.add(PulledTask(
            ref: 'T2',
            kind: TaskKind.message,
            checkOnIt: false,
            person: 'Karen Liu',
            personId: karen,
            businessId: biz,
            channel: Channel.email,
            day: DateTime(2026, 10, 31),
            bucket: TimeBucket.none,
            what: 'q4 pricing',
            why: '',
            createdAt: h.now,
            sources: const [],
          ));
          return (biz, karen, note);
        }))!;

    testWidgets('12 shows next visit, open items, visit notes and people',
        (tester) async {
      final (biz, _, _) = await riverside(tester);
      await show(tester, ClientScreen(businessId: biz));
      expect(find.text('Riverside Freight Lines'), findsOneWidget);
      expect(find.text('Trucking fleet · 1420 River Rd'), findsOneWidget);
      for (final label in ['Prep', 'Record', 'Directions', 'Call']) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.text('Next visit · 10:00 AM'), findsOneWidget);
      expect(find.textContaining('carried over'), findsNothing);
      expect(find.text('NOV'), findsOneWidget);
      expect(find.text('12'), findsOneWidget);
      expect(find.text('Message Karen Liu'), findsOneWidget);
      expect(find.text('Email · Sat Oct 31'), findsOneWidget);
      await scrollTo(tester, find.text('Shop manager · added today'));
      expect(find.text('1 note'), findsOneWidget);
      expect(find.text('Karen Liu'), findsOneWidget);
      expect(find.text('Worth remembering'), findsNothing);
    });

    Future<void> remember(WidgetTester tester, String note, int biz, int karen) =>
        tester.runAsync(() async {
          final other = await h.archive.directory.savePerson(Person(
            name: 'Dana Pruitt',
            company: 'Cedar Ridge Rail',
          ));
          await h.archive.remembered.saveRun(
            note,
            FactRunOutcome.written,
            [
              Fact(
                noteId: note,
                personId: karen,
                text: 'Prefers a text over a call',
                quote: 'she would rather get a text',
                createdAt: h.now,
              ),
              Fact(
                noteId: note,
                businessId: biz,
                text: 'Shop is down a mechanic until December',
                quote: 'down a mechanic until december',
                createdAt: h.now,
              ),
              Fact(
                noteId: note,
                personId: other,
                text: 'Moving to the Denver yard',
                quote: 'moving to denver',
                createdAt: h.now,
              ),
            ],
            at: h.now,
          );
        });

    testWidgets('12 Prep opens Visit Prep for the next visit', (tester) async {
      final (biz, _, _) = await riverside(tester);
      await show(tester, ClientScreen(businessId: biz));
      await tester.tap(find.text('Prep'));
      await settle(tester);
      expect(find.byType(VisitPrepScreen), findsOneWidget);
    });

    testWidgets('12 worth remembering: facts about the business and its people, '
        'each opening its note', (tester) async {
      final (biz, karen, note) = await riverside(tester);
      await remember(tester, note, biz, karen);
      await show(tester, ClientScreen(businessId: biz));
      await scrollTo(tester, find.text('Worth remembering'));
      expect(find.text('From 1 note'), findsOneWidget);
      expect(find.text('Prefers a text over a call'), findsOneWidget);
      expect(find.text('Shop is down a mechanic until December'), findsOneWidget);
      expect(find.text('Moving to the Denver yard'), findsNothing);
      await tester.tap(find.text('Shop is down a mechanic until December'));
      await settle(tester);
      expect(find.byType(SummaryScreen), findsOneWidget);
      expect(tester.widget<SummaryScreen>(find.byType(SummaryScreen)).noteId, note);
    });

    testWidgets('13 worth remembering: only facts about this person',
        (tester) async {
      final (biz, karen, note) = await riverside(tester);
      await remember(tester, note, biz, karen);
      await show(tester, ContactScreen(personId: karen));
      await scrollTo(tester, find.text('Worth remembering'));
      expect(find.text('From 1 note'), findsOneWidget);
      expect(find.text('Prefers a text over a call'), findsOneWidget);
      expect(find.text('Shop is down a mechanic until December'), findsNothing);
      expect(find.text('Moving to the Denver yard'), findsNothing);
      await tester.tap(find.text('Prefers a text over a call'));
      await settle(tester);
      expect(tester.widget<SummaryScreen>(find.byType(SummaryScreen)).noteId, note);
    });

    testWidgets('13 shows where they were heard, and saves to the phone in one tap',
        (tester) async {
      final (_, karen, _) = await riverside(tester);
      await show(tester, ContactScreen(personId: karen));
      expect(find.text('KL'), findsOneWidget);
      expect(find.text('Karen Liu'), findsOneWidget);
      expect(find.text('Riverside Freight Lines'), findsOneWidget);
      expect(find.text('Added from your Riverside note · Today'), findsOneWidget);
      expect(find.text('Details found in your phone’s contacts'), findsOneWidget);
      expect(find.text('“Ask for karen in the shop.”'), findsOneWidget);
      expect(find.text('Heard at 1:02'), findsOneWidget);
      expect(find.text('+ Add phone'), findsOneWidget);
      expect(find.text('+ Add email'), findsOneWidget);
      expect(find.text('Worth remembering'), findsNothing);
      await tester.tap(find.text('Text'));
      await tester.tap(find.text('Call'));
      await settle(tester);
      expect(h.opened, isEmpty);
      await scrollTo(tester, find.text('Save to phone contacts'));
      await tester.tap(find.text('Save to phone contacts'));
      await settle(tester);
      expect(h.contacts.saved.values.single.name, 'Karen Liu');
      expect(find.text('In your phone’s contacts'), findsOneWidget);
    });
  });

  testWidgets('03 summary: someone new is asked about, then added', (tester) async {
    final noteId = (await tester.runAsync(() async {
      final id = await h.recordedNote();
      final task = PulledTask(
        ref: 'T1',
        kind: TaskKind.call,
        checkOnIt: false,
        person: 'Karen Liu',
        day: h.now,
        bucket: TimeBucket.none,
        what: 'call about tire work',
        why: '',
        createdAt: h.now,
        sources: const [TaskSource(quote: 'call karen about the tire work', saidAtMs: 3000)],
      );
      await h.archive.tasks.saveNote(id, [task]);
      await h.book.addPulled(id, [
        PulledItem(
          id: 'task-${task.id}-$id',
          kind: PulledKind.call,
          title: 'Call about tire work',
          detail: 'Karen Liu',
          quote: 'call karen about the tire work',
          atMs: 3000,
          fields: const {'who': 'Karen Liu'},
        ),
      ]);
      return id;
    }))!;
    await show(tester, SummaryScreen(noteId: noteId));
    await scrollTo(tester, find.text('Karen Liu is new'));
    await tester.tap(find.text('Add to Directory').first);
    await settle(tester);
    expect(find.widgetWithText(TextField, 'Name'), findsOneWidget);
    await tester.tap(find.text('Add to Directory').last);
    await settle(tester);
    expect(find.text('Karen Liu is new'), findsNothing);
    expect(find.text('Save to phone'), findsOneWidget);
    final karen = (await tester.runAsync(() => h.archive.directory.people()))!.single;
    expect(karen.origin, PersonOrigin.note);
    expect(karen.heard!.quote, 'call karen about the tire work');
    final task = (await tester.runAsync(
        () => h.archive.tasks.openTasks(today: h.now, now: h.now)))!.single;
    expect(task.personId, karen.id);
  });

  testWidgets('Settings: add from phone, push, and retry when contacts are off',
      (tester) async {
    h.contacts
      ..state = ContactsAccess.denied
      ..afterAsk = ContactsAccess.denied;
    await show(tester, const SettingsScreen());
    Future<void> tapRow(String text) async {
      await tester.scrollUntilVisible(find.text(text), 200,
          scrollable: find.byType(Scrollable).first);
      await tester.ensureVisible(find.text(text));
      await tester.pump();
      await tester.tap(find.text(text));
      await settle(tester);
    }

    expect(
      find.byWidgetPredicate((w) => w is SectionHeader && w.title == 'Contacts'),
      findsOneWidget,
    );
    expect(find.text('Add from phone contacts'), findsOneWidget);
    expect(find.text('Push to phone contacts'), findsOneWidget);
    expect(find.text('Retry contact access'), findsOneWidget);
    await tapRow('Retry contact access');
    expect(h.contacts.asked, 1);
    expect(find.text('Retry contact access'), findsOneWidget);

    h.contacts.afterAsk = ContactsAccess.granted;
    h.contacts.contacts.add(phone('p1', 'Ana Alvarez', company: 'Riverside Freight Lines'));
    await tapRow('Add from phone contacts');
    expect(find.text('Who do you work with?'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Close'));
    await settle(tester);
    expect(find.text('Retry contact access'), findsNothing);

    await tapRow('Push to phone contacts');
    expect(find.text('Your phone’s contacts already match the Directory'), findsOneWidget);
  });
}
