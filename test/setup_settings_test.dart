import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:field_note_capture/app_services.dart';
import 'package:field_note_capture/calendar_sync.dart';
import 'package:field_note_capture/directory.dart';
import 'package:field_note_capture/model_readiness.dart';
import 'package:field_note_capture/note_book.dart';
import 'package:field_note_capture/note_playback.dart';
import 'package:field_note_capture/phone_access.dart';
import 'package:field_note_capture/phone_contacts.dart';
import 'package:field_note_capture/profile.dart';
import 'package:field_note_capture/screens/app_root.dart';
import 'package:field_note_capture/screens/brief_host.dart';
import 'package:field_note_capture/screens/contact_sync.dart';
import 'package:field_note_capture/screens/home_shell.dart';
import 'package:field_note_capture/screens/profile_parts.dart';
import 'package:field_note_capture/screens/settings_screen.dart';
import 'package:field_note_capture/screens/setup_flow.dart';
import 'package:field_note_capture/tasks.dart';
import 'package:field_note_capture/widgets/parts.dart';
import 'package:field_note_capture/visit_calendar.dart';
import 'package:field_note_capture/whereabouts.dart';

import 'support/fake_calendar.dart';
import 'support/fakes.dart';

class _Here implements Whereabouts {
  _Here(this.spot);

  final MapSpot? spot;
  final List<bool> asks = [];

  @override
  Future<MapSpot?> here({bool ask = false}) async {
    asks.add(ask);
    return spot;
  }

}

void main() {
  late Harness h;
  late FakePhoneCalendar phone;
  late CalendarSync sync;
  late _Here where;

  setUp(() async {
    h = await Harness.open();
    phone = FakePhoneCalendar();
    sync = CalendarSync(book: h.book, phone: phone, now: () => h.now);
    where = _Here(const MapSpot(lat: 41.5, lng: -90.6, source: SpotSource.visit));
  });

  tearDown(() => h.close());

  AppServices services() => AppServices(
        book: h.book,
        readiness: h.readiness,
        speech: h.speech,
        engine: h.engine,
        playback: NotePlayback(h.audio),
        askMic: () async => h.mic,
        topicWriter: FakeTopicWriter(),
        directory: h.directory,
        files: h.files,
        cloud: h.cloud,
        access: h.access,
        whereabouts: where,
        calendar: sync,
        now: () => h.now,
      );

  Future<void> show(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(1081.5, 2401.875);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(h.app(screen, services: services()));
    await settle(tester);
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    final f = find.text(text);
    await tester.ensureVisible(f);
    await tester.pump();
    await tester.tap(f);
    await settle(tester);
  }

  Future<void> tapIn(WidgetTester tester, Finder parent, String text) async {
    final f = find.descendant(of: parent, matching: find.text(text));
    await tester.ensureVisible(f);
    await tester.pump();
    await tester.tap(f);
    await settle(tester);
  }

  Future<void> throughName(WidgetTester tester, {String name = 'Nate Alspaugh'}) async {
    await tapText(tester, 'Get started');
    await tester.enterText(find.byKey(const Key('setup-name')), name);
    await tester.pump();
    await tapText(tester, 'Continue');
  }

  group('guided setup', () {
    testWidgets('runs welcome, you, work, access, download, contacts, calendar in order',
        (tester) async {
      var done = false;
      await show(tester, SetupFlow(onDone: () => done = true));
      expect(find.text('Your day in the field, handled.'), findsOneWidget);
      expect(find.textContaining('Step'), findsNothing);

      await tapText(tester, 'Get started');
      expect(find.text('Step 1 of 6'), findsOneWidget);
      expect(find.text('What should we call you?'), findsOneWidget);
      final cont = find.ancestor(of: find.text('Continue'), matching: find.byType(AnimatedOpacity));
      expect(tester.widget<AnimatedOpacity>(cont).opacity, lessThan(1));
      await tester.enterText(find.byKey(const Key('setup-name')), 'Nate');
      await tester.pump();
      await tapText(tester, 'Continue');

      expect(find.text('Step 2 of 6'), findsOneWidget);
      expect(find.text('About your work'), findsOneWidget);
      await tapText(tester, 'Continue');

      expect(find.text('Step 3 of 6'), findsOneWidget);
      expect(find.text('Let fieldr use your phone'), findsOneWidget);
      for (final title in ['Microphone', 'Contacts', 'Calendar', 'Location', 'Notifications']) {
        expect(find.text(title), findsOneWidget);
      }
      expect(h.access.asked, isEmpty);
      await tapText(tester, 'Allow all');
      expect(h.access.asked, Access.values);
      await tapText(tester, 'Continue');

      expect(find.text('Step 4 of 6'), findsOneWidget);
      expect(find.text('Download now on Wi-Fi?'), findsOneWidget);
      await tapText(tester, 'Later');

      expect(find.text('Step 5 of 6'), findsOneWidget);
      expect(find.text('Bring in the people you visit'), findsOneWidget);
      expect(find.text('Sync contacts'), findsOneWidget);
      await tapText(tester, 'Skip for now');

      expect(find.text('Step 6 of 6'), findsOneWidget);
      expect(find.text('Which calendar gets your visits?'), findsOneWidget);
      expect(done, isFalse);
      await tapText(tester, 'Work');
      await tapText(tester, 'Finish setup');

      expect(done, isTrue);
      expect(await tester.runAsync(h.book.setupDone), isTrue);
      expect(await tester.runAsync(h.book.downloadChoice), DownloadChoice.later);
      expect(h.readiness.state, Readiness.notStarted);
      expect((await tester.runAsync(sync.chosen))!.name, 'Work');
    });

    testWidgets('Back goes to the step before', (tester) async {
      await show(tester, SetupFlow(onDone: () {}));
      await throughName(tester);
      expect(find.text('About your work'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Back'));
      await settle(tester);
      expect(find.text('What should we call you?'), findsOneWidget);
      expect(find.text('Nate Alspaugh'), findsOneWidget);
    });

    testWidgets('saves name, sign-off, work domain, start and hours', (tester) async {
      await show(tester, SetupFlow(onDone: () {}));
      await tapText(tester, 'Get started');
      await tester.enterText(find.byKey(const Key('setup-name')), 'Nate Alspaugh');
      await tester.pump();
      final signOff = tester.widget<TextField>(find.byKey(const Key('setup-signoff')));
      expect(signOff.controller!.text, 'Nate');
      await tester.enterText(find.byKey(const Key('setup-signoff')), 'N.A.');
      await tester.pump();
      await tapText(tester, 'Continue');

      await tester.enterText(find.byKey(const Key('setup-domain')), 'Nate@Acme-Tires.com');
      await tester.enterText(find.byKey(const Key('setup-start')), '12 Elm St');
      await tester.pump();
      await tapText(tester, 'Use where I am now');
      expect(where.asks, [true]);
      expect(find.text('Saved where you are now'), findsOneWidget);
      await tapText(tester, 'Continue');

      final profile = (await tester.runAsync(h.book.profile))!;
      expect(profile.name, 'Nate Alspaugh');
      expect(profile.signOff, 'N.A.');
      expect(profile.workDomain, 'acme-tires.com');
      expect(profile.startLabel, '12 Elm St');
      expect(profile.hasStartSpot, isTrue);
      expect(profile.hours, const WorkHours());
      final start = (await tester.runAsync(h.archive.remembered.startPlace))!;
      expect((start.lat, start.lng, start.label), (41.5, -90.6, '12 Elm St'));
      expect(await tester.runAsync(h.book.repName), 'Nate Alspaugh');
    });

    testWidgets('typing a start with no location keeps only the words', (tester) async {
      await show(tester, SetupFlow(onDone: () {}));
      await throughName(tester);
      await tester.enterText(find.byKey(const Key('setup-start')), 'Home');
      await tester.pump();
      await tapText(tester, 'Continue');
      final profile = (await tester.runAsync(h.book.profile))!;
      expect(profile.startLabel, 'Home');
      expect(profile.hasStartSpot, isFalse);
      expect(where.asks, isEmpty);
      expect(h.places.looked, isEmpty);
    });

    testWidgets('work hours open a start and end picker', (tester) async {
      await show(tester, SetupFlow(onDone: () {}));
      await throughName(tester);
      expect(find.text('8:00 AM – 5:00 PM'), findsOneWidget);
      await tapText(tester, '8:00 AM – 5:00 PM');
      expect(find.bySemanticsLabel('Start: 8:00 AM'), findsOneWidget);
      expect(find.bySemanticsLabel('End: 5:00 PM'), findsOneWidget);
    });

    testWidgets('work hours that end before they start cannot be saved', (tester) async {
      WorkHours? saved;
      await show(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => saved = await pickWorkHours(
                context,
                const WorkHours(start: ClockTime(9, 0), end: ClockTime(8, 0)),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tapText(tester, 'open');
      expect(find.text('Your day has to end after it starts.'), findsOneWidget);
      final save = find.ancestor(of: find.text('Save'), matching: find.byType(AnimatedOpacity));
      expect(tester.widget<AnimatedOpacity>(save).opacity, lessThan(1));
      await tester.tap(find.text('Save'), warnIfMissed: false);
      await settle(tester);
      expect(saved, isNull);
      expect(find.text('Your day has to end after it starts.'), findsOneWidget);
    });

    for (final denied in Access.values) {
      testWidgets('${denied.name} denied shows its own off state with Try again',
          (tester) async {
        h.access = FakePhoneAccess(answers: {
          for (final a in Access.values)
            a: a == denied ? AccessState.denied : AccessState.allowed,
        });
        await show(tester, SetupFlow(onDone: () {}));
        await throughName(tester);
        await tapText(tester, 'Continue');
        await tapText(tester, 'Allow all');

        final off = find.byKey(ValueKey('access-off-${denied.name}'));
        expect(off, findsOneWidget);
        for (final other in Access.values.where((a) => a != denied)) {
          expect(find.byKey(ValueKey('access-off-${other.name}')), findsNothing);
        }
        expect(find.descendant(of: off, matching: find.text('Try again')), findsOneWidget);
        expect(find.text('Continue'), findsOneWidget);

        h.access.answers[denied] = AccessState.allowed;
        await tapIn(tester, off, 'Try again');
        expect(off, findsNothing);
        expect(h.access.asked.where((a) => a == denied).length, 2);
      });
    }

    testWidgets('a blocked permission sends the rep to the phone settings', (tester) async {
      h.access = FakePhoneAccess(answers: {
        for (final a in Access.values)
          a: a == Access.microphone ? AccessState.blocked : AccessState.allowed,
      });
      await show(tester, SetupFlow(onDone: () {}));
      await throughName(tester);
      await tapText(tester, 'Continue');
      await tapText(tester, 'Allow all');
      final off = find.byKey(const ValueKey('access-off-microphone'));
      expect(find.descendant(of: off, matching: find.text('Open settings')), findsOneWidget);
      await tapIn(tester, off, 'Open settings');
      expect(h.access.openedSettings, 1);
      expect(h.access.asked.where((a) => a == Access.microphone).length, 1);
    });

    testWidgets('contacts off on the contacts step offers a retry, not Sync', (tester) async {
      h.access = FakePhoneAccess(answers: {
        for (final a in Access.values)
          a: a == Access.contacts ? AccessState.denied : AccessState.allowed,
      });
      await show(tester, SetupFlow(onDone: () {}));
      await throughName(tester);
      await tapText(tester, 'Continue');
      await tapText(tester, 'Allow all');
      await tapText(tester, 'Continue');
      await tapText(tester, 'Later');
      expect(find.text('Bring in the people you visit'), findsOneWidget);
      expect(find.text('Sync contacts'), findsNothing);
      expect(find.byKey(const ValueKey('access-off-contacts')), findsOneWidget);
      h.access.answers[Access.contacts] = AccessState.allowed;
      await tapText(tester, 'Try again');
      expect(find.text('Sync contacts'), findsOneWidget);
    });

    testWidgets('Sync contacts runs the contact sync, then goes on to the calendar',
        (tester) async {
      await show(tester, SetupFlow(onDone: () {}));
      await throughName(tester);
      await tapText(tester, 'Continue');
      await tapText(tester, 'Allow all');
      await tapText(tester, 'Continue');
      await tapText(tester, 'Later');
      await tapText(tester, 'Sync contacts');
      expect(find.byType(ContactSync), findsOneWidget);
      expect(find.text('Who do you work with?'), findsOneWidget);
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await settle(tester);
      expect(find.byType(ContactSync), findsNothing);
      expect(find.text('Which calendar gets your visits?'), findsOneWidget);
    });

    testWidgets('a typed street address gets a map position from the lookup',
        (tester) async {
      h.places.addresses['12 Elm St, Moline'] =
          const MapSpot(lat: 41.5, lng: -90.5, source: SpotSource.lookup);
      await show(tester, SetupFlow(onDone: () {}));
      await throughName(tester);
      await tester.enterText(find.byKey(const Key('setup-start')), '12 Elm St, Moline');
      await tester.pump();
      await tapText(tester, 'Continue');
      expect(h.places.looked, ['12 Elm St, Moline']);
      final start = (await tester.runAsync(h.archive.remembered.startPlace))!;
      expect((start.lat, start.lng, start.label), (41.5, -90.5, '12 Elm St, Moline'));
    });

    testWidgets('calendar off on the calendar step shows its off state', (tester) async {
      h.access = FakePhoneAccess(answers: {
        for (final a in Access.values)
          a: a == Access.calendar ? AccessState.denied : AccessState.allowed,
      });
      await show(tester, SetupFlow(onDone: () {}));
      await throughName(tester);
      await tapText(tester, 'Continue');
      await tapText(tester, 'Allow all');
      await tapText(tester, 'Continue');
      await tapText(tester, 'Download now');
      expect(h.readiness.state, Readiness.ready);
      await tapText(tester, 'Skip for now');
      expect(find.byKey(const ValueKey('access-off-calendar')), findsOneWidget);
      expect(find.text('Work'), findsNothing);
      expect(phone.asked, isFalse);
      await tapText(tester, 'Finish setup');
      expect(await tester.runAsync(sync.chosen), isNull);
    });

    testWidgets('first launch walks from splash through setup to Your Day', (tester) async {
      await show(tester, const AppRoot(minSplash: Duration(milliseconds: 10)));
      await tester.pump(const Duration(seconds: 1));
      await settle(tester);
      await throughName(tester, name: 'Nate');
      await tapText(tester, 'Continue');
      await tapText(tester, 'Allow all');
      await tapText(tester, 'Continue');
      await tapText(tester, 'Download now');
      await tapText(tester, 'Skip for now');
      await tapText(tester, 'Finish setup');
      await tester.pump(const Duration(seconds: 1));
      await settle(tester);
      expect(find.text('Good morning, Nate.'), findsOneWidget);
      expect(find.byType(BriefHost, skipOffstage: false), findsOneWidget);
      expect(find.byType(HomeShell, skipOffstage: false), findsOneWidget);
      expect(find.text('Your day', skipOffstage: false), findsOneWidget);
    });
  });

  group('Settings', () {
    Future<void> openSettings(WidgetTester tester) async {
      await show(tester, const SettingsScreen());
    }

    testWidgets('shows profile, calendar, phone access and backup sections', (tester) async {
      await tester.runAsync(() => h.book.saveProfile(const Profile(
            name: 'Nate Alspaugh',
            workDomain: 'acme.com',
            hours: WorkHours(start: ClockTime(7, 30), end: ClockTime(16, 0)),
          )));
      await tester.runAsync(() => h.book.setStart('Home'));
      h.access.states.updateAll((_, _) => AccessState.allowed);
      await openSettings(tester);
      expect(find.bySemanticsLabel('Name: Nate Alspaugh'), findsOneWidget);
      expect(find.bySemanticsLabel('Sign-off: Nate'), findsOneWidget);
      expect(find.bySemanticsLabel('Work email: @acme.com'), findsOneWidget);
      expect(find.bySemanticsLabel('Day starts from: Home'), findsOneWidget);
      expect(find.bySemanticsLabel('Work hours: 7:30 AM – 4:00 PM'), findsOneWidget);
      expect(find.text('Not synced'), findsOneWidget);
      expect(find.byKey(const ValueKey('access-off-contacts')), findsNothing);
      for (final header in [
        'Profile', 'Calendar', 'Contacts', 'Briefs', 'Phone access', 'Backup',
      ]) {
        final f = find.byWidgetPredicate(
            (w) => w is SectionHeader && w.title == header);
        await tester.scrollUntilVisible(f, 200,
            scrollable: find.byType(Scrollable).first);
        expect(f, findsOneWidget);
      }
      for (final key in [
        'settings-contacts-add', 'settings-contacts-push',
        'briefs-on', 'brief-time-morning', 'brief-time-endOfDay',
      ]) {
        await tester.scrollUntilVisible(find.byKey(Key(key)), -200,
            scrollable: find.byType(Scrollable).first);
        expect(find.byKey(Key(key)), findsOneWidget);
      }
      expect(find.text('7:30 AM'), findsOneWidget);
      expect(find.text('5:30 PM'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Back up to Files'), 200,
          scrollable: find.byType(Scrollable).first);
      expect(find.text('Back up to Files'), findsOneWidget);
    });

    testWidgets('edits each profile field and saves it', (tester) async {
      await tester.runAsync(() => h.book.saveProfile(const Profile(name: 'Nate')));
      await openSettings(tester);

      Future<void> edit(String key, String text) async {
        await tester.tap(find.byKey(Key(key)));
        await settle(tester);
        await tester.enterText(find.byType(TextField).last, text);
        await tester.tap(find.text('Save').last);
        await settle(tester);
      }

      await edit('settings-name', 'Nate Alspaugh');
      await edit('settings-signoff', '— N');
      await edit('settings-domain', 'nate@fleet.example');
      await tester.tap(find.byKey(const Key('settings-start')));
      await settle(tester);
      await tester.enterText(find.byKey(const Key('start-text')), 'Shop yard');
      await tester.tap(find.text('Use where I am now'));
      await settle(tester);
      await tester.tap(find.text('Save').last);
      await settle(tester);

      final p = (await tester.runAsync(h.book.profile))!;
      expect(p.name, 'Nate Alspaugh');
      expect(p.signOff, '— N');
      expect(p.workDomain, 'fleet.example');
      expect(p.startLabel, 'Shop yard');
      expect(p.hasStartSpot, isTrue);
      expect(find.bySemanticsLabel('Name: Nate Alspaugh'), findsOneWidget);
      expect(find.bySemanticsLabel('Work email: @fleet.example'), findsOneWidget);
    });

    testWidgets('calendar choice row picks the calendar for visits', (tester) async {
      await openSettings(tester);
      await tester.tap(find.byKey(const Key('calendar-choice')));
      await settle(tester);
      await tester.tap(find.text('Personal'));
      await settle(tester);
      expect((await tester.runAsync(sync.chosen))!.name, 'Personal');
      expect(find.text('Personal · synced'), findsOneWidget);
    });

    testWidgets('denied contacts show one retry, in the Contacts section', (tester) async {
      h.access.states.updateAll((_, _) => AccessState.allowed);
      h.access.states[Access.contacts] = AccessState.denied;
      h.contacts.state = ContactsAccess.denied;
      await openSettings(tester);
      final retry = find.byKey(const Key('settings-contacts-retry'));
      await tester.scrollUntilVisible(retry, 200, scrollable: find.byType(Scrollable).first);
      expect(find.byKey(const ValueKey('access-off-contacts')), findsNothing);
      await tester.ensureVisible(retry);
      await tester.pump();
      await tester.tap(retry);
      await settle(tester);
      expect(h.contacts.asked, 1);
      expect(retry, findsNothing);
    });

    testWidgets('denied location can be retried from Settings', (tester) async {
      h.access.states.updateAll((_, _) => AccessState.allowed);
      h.access.states[Access.location] = AccessState.denied;
      await openSettings(tester);
      final off = find.byKey(const ValueKey('access-off-location'));
      await tester.scrollUntilVisible(off, 200, scrollable: find.byType(Scrollable).first);
      await tapIn(tester, off, 'Try again');
      expect(h.access.asked, [Access.location]);
      expect(off, findsNothing);
    });

    testWidgets('Settings lists contacts add and push under Calendar', (tester) async {
      await openSettings(tester);
      final add = find.byKey(const Key('settings-contacts-add'));
      await tester.scrollUntilVisible(add, 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('Add from phone contacts'), findsOneWidget);
      expect(find.text('Push to phone contacts'), findsOneWidget);
      final y = tester.getTopLeft(add).dy;
      expect(tester.getTopLeft(find.byKey(const Key('calendar-choice'))).dy, lessThan(y));
    });

    testWidgets('blocked location opens the phone settings from Settings', (tester) async {
      h.access.states.updateAll((_, _) => AccessState.allowed);
      h.access.states[Access.location] = AccessState.blocked;
      await openSettings(tester);
      final row = find.byKey(const Key('settings-access-location'));
      await tester.scrollUntilVisible(row, 200, scrollable: find.byType(Scrollable).first);
      await tester.ensureVisible(row);
      await tester.pump();
      await tester.tap(row);
      await settle(tester);
      expect(h.access.openedSettings, 1);
      expect(h.access.asked, isEmpty);
    });

    testWidgets('the avatar on Your Day opens Settings', (tester) async {
      await tester.runAsync(() => h.book.saveProfile(const Profile(name: 'Nate')));
      await show(tester, const HomeShell());
      expect(find.text('N'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Settings'));
      await settle(tester);
      expect(find.byType(SettingsScreen), findsOneWidget);
    });
  });

  test('profile cleans a typed work email to its domain', () {
    expect(Profile.cleanDomain(' Nate@Acme.COM '), 'acme.com');
    expect(Profile.cleanDomain('acme.com'), 'acme.com');
    expect(const Profile(name: 'Nate Alspaugh').signOffOrName, 'Nate');
    expect(const Profile(name: 'Nate', signOff: '— N').signOffOrName, '— N');
    expect(const WorkHours(start: ClockTime(9, 0), end: ClockTime(8, 0)).valid, isFalse);
  });

  test('a chosen calendar survives in the profile table', () async {
    await sync.choose(const ChosenCalendar(id: '2', name: 'Work'));
    expect((await h.book.profile()).name, '');
    expect((await sync.chosen())!.id, '2');
  });
}
