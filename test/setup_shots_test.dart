import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:field_note_capture/app_services.dart';
import 'package:field_note_capture/calendar_sync.dart';
import 'package:field_note_capture/directory.dart';
import 'package:field_note_capture/note_playback.dart';
import 'package:field_note_capture/phone_access.dart';
import 'package:field_note_capture/profile.dart';
import 'package:field_note_capture/screens/home_shell.dart';
import 'package:field_note_capture/screens/settings_screen.dart';
import 'package:field_note_capture/screens/setup_flow.dart';
import 'package:field_note_capture/visit_calendar.dart';
import 'package:field_note_capture/whereabouts.dart';

import 'support/fake_calendar.dart';
import 'support/fakes.dart';

const String _out = String.fromEnvironment('FN_SHOTS');

Future<void> _fonts() async {
  final root = Platform.environment['FLUTTER_ROOT'] ?? '/opt/homebrew/share/flutter';
  final families = {
    'Figtree': [for (final w in [400, 500, 600, 700]) 'assets/fonts/Figtree-$w.ttf'],
    'GoogleSansCode': [for (final w in [500, 700]) 'assets/fonts/GoogleSansCode-$w.ttf'],
    'MaterialIcons': ['$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf'],
  };
  for (final e in families.entries) {
    final loader = FontLoader(e.key);
    for (final path in e.value) {
      loader.addFont(Future.value(
          ByteData.view(File(path).readAsBytesSync().buffer)));
    }
    await loader.load();
  }
}

class _Here implements Whereabouts {
  const _Here();

  @override
  Future<MapSpot?> here({bool ask = false}) async =>
      const MapSpot(lat: 41.5, lng: -90.6, source: SpotSource.visit);

  @override
  Future<bool> directions({
    required String name,
    MapSpot? spot,
    String address = '',
  }) async =>
      false;
}

void main() {
  late Harness h;
  late FakePhoneCalendar phone;
  const key = Key('shot');

  setUpAll(_fonts);
  setUp(() async {
    h = await Harness.open();
    phone = FakePhoneCalendar();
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
        files: h.files,
        cloud: h.cloud,
        access: h.access,
        whereabouts: const _Here(),
        calendar: CalendarSync(book: h.book, phone: phone, now: () => h.now),
        now: () => h.now,
      );

  Future<void> open(WidgetTester tester, Widget screen, {double height = 915}) async {
    tester.view.physicalSize = Size(412 * 2.625, height * 2.625);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(RepaintBoundary(
      key: key,
      child: h.app(screen, services: services()),
    ));
    await settle(tester, rounds: 40);
  }

  Future<void> snap(WidgetTester tester, String name) async {
    await settle(tester, rounds: 30);
    final boundary =
        tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.625);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$_out/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text).last);
    await tester.pump();
    await tester.tap(find.text(text).last);
    await settle(tester);
  }

  Future<void> toAccess(WidgetTester tester) async {
    await tapText(tester, 'Get started');
    await tester.enterText(find.byKey(const Key('setup-name')), 'Nate Alspaugh');
    await tester.pump();
    await tapText(tester, 'Continue');
    await tester.enterText(find.byKey(const Key('setup-domain')), 'nate@ridgeline-tire.com');
    await tester.enterText(find.byKey(const Key('setup-start')), 'Home');
    await tester.pump();
    await tapText(tester, 'Continue');
  }

  testWidgets('setup, all granted', (tester) async {
    await open(tester, SetupFlow(onDone: () {}));
    await snap(tester, 'app-setup-0-welcome');
    await tapText(tester, 'Get started');
    await tester.enterText(find.byKey(const Key('setup-name')), 'Nate Alspaugh');
    await tester.pump();
    FocusManager.instance.primaryFocus?.unfocus();
    await snap(tester, 'app-setup-1-name');
    await tapText(tester, 'Continue');
    await tester.enterText(find.byKey(const Key('setup-domain')), 'nate@ridgeline-tire.com');
    await tester.enterText(find.byKey(const Key('setup-start')), 'Home');
    await tester.pump();
    await tapText(tester, 'Use where I am now');
    FocusManager.instance.primaryFocus?.unfocus();
    await snap(tester, 'app-setup-2-work');
    await tapText(tester, '8:00 AM – 5:00 PM');
    await snap(tester, 'app-setup-2-work-hours-sheet');
    await tapText(tester, 'Save');
    await tapText(tester, 'Continue');
    await snap(tester, 'app-setup-3-access');
    await tapText(tester, 'Allow all');
    await snap(tester, 'app-setup-3-access-all-on');
    await tapText(tester, 'Continue');
    await snap(tester, 'app-setup-4-download');
    await tapText(tester, 'Download now');
    await snap(tester, 'app-setup-5-contacts');
    await tapText(tester, 'Skip for now');
    await tapText(tester, 'Work');
    await snap(tester, 'app-setup-6-calendar');
  }, skip: _out.isEmpty);

  testWidgets('setup, some off', (tester) async {
    h.access = FakePhoneAccess(answers: {
      Access.microphone: AccessState.allowed,
      Access.contacts: AccessState.denied,
      Access.calendar: AccessState.denied,
      Access.location: AccessState.blocked,
      Access.notifications: AccessState.allowed,
    });
    await open(tester, SetupFlow(onDone: () {}), height: 1180);
    await toAccess(tester);
    await tapText(tester, 'Allow all');
    await snap(tester, 'app-setup-3-access-some-off');
    await tapText(tester, 'Continue');
    await tapText(tester, 'Later');
    await snap(tester, 'app-setup-5-contacts-off');
    await tapText(tester, 'Skip for now');
    await snap(tester, 'app-setup-6-calendar-off');
  }, skip: _out.isEmpty);

  testWidgets('setup, microphone off', (tester) async {
    h.access = FakePhoneAccess(answers: {
      for (final a in Access.values)
        a: a == Access.microphone ? AccessState.denied : AccessState.allowed,
    });
    await open(tester, SetupFlow(onDone: () {}));
    await toAccess(tester);
    await tapText(tester, 'Allow all');
    await snap(tester, 'app-setup-3-access-mic-off');
  }, skip: _out.isEmpty);

  Future<void> seedProfile(WidgetTester tester) => tester.runAsync(() async {
        await h.book.saveProfile(const Profile(
          name: 'Nate Alspaugh',
          workDomain: 'ridgeline-tire.com',
        ));
        await h.book.setStart('Home');
        await CalendarSync(book: h.book, phone: phone, now: () => h.now)
            .choose(const ChosenCalendar(id: '2', name: 'Work'));
      });

  testWidgets('Settings', (tester) async {
    await seedProfile(tester);
    h.access.states.updateAll((_, _) => AccessState.allowed);
    await open(tester, const SettingsScreen(), height: 2000);
    await snap(tester, 'app-settings-full');
  }, skip: _out.isEmpty);

  testWidgets('Settings, phone size', (tester) async {
    await seedProfile(tester);
    h.access.states.updateAll((_, _) => AccessState.allowed);
    h.access.states[Access.contacts] = AccessState.denied;
    h.access.states[Access.location] = AccessState.blocked;
    await open(tester, const SettingsScreen());
    await snap(tester, 'app-settings-top');
    await tester.scrollUntilVisible(
        find.byKey(const ValueKey('access-off-location')), 300,
        scrollable: find.byType(Scrollable).first);
    await snap(tester, 'app-settings-access-off');
  }, skip: _out.isEmpty);

  testWidgets('Your Day avatar', (tester) async {
    await seedProfile(tester);
    await open(tester, const HomeShell());
    await snap(tester, 'app-your-day-avatar');
  }, skip: _out.isEmpty);
}
