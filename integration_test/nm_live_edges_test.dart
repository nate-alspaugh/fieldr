import 'dart:io';

import 'package:field_note_capture/app_paths.dart';
import 'package:field_note_capture/main.dart' as app;
import 'package:field_note_capture/screens/app_root.dart';
import 'package:field_note_capture/screens/recording_screen.dart';
import 'package:field_note_capture/screens/summary_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

bool _shows(String text) => find.text(text).evaluate().isNotEmpty;

void _step(String what) => debugPrint('NMSTEP $what');

Future<void> _hold(WidgetTester tester, [int seconds = 3]) async {
  for (var i = 0; i < seconds * 4; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
}

Future<void> _waitUntil(
  WidgetTester tester,
  String what,
  bool Function() done, {
  Duration timeout = const Duration(minutes: 2),
  bool Function()? never,
}) async {
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 250));
    if (never != null && never()) {
      throw TestFailure('Saw a forbidden state while waiting for $what');
    }
    if (done()) return;
  }
  throw TestFailure('Timed out after $timeout waiting for $what');
}

Future<void> _startRecording(WidgetTester tester) async {
  await _waitUntil(
    tester,
    'Tap to start',
    () => find.textContaining('Tap to start').evaluate().isNotEmpty,
    timeout: const Duration(minutes: 10),
  );
  final record = find.bySemanticsLabel('Start recording');
  await tester.ensureVisible(record);
  await tester.pump();
  await tester.tap(record);
  await _waitUntil(
    tester,
    'the Recording screen',
    () => find.byType(RecordingScreen).evaluate().isNotEmpty,
  );
  await _waitUntil(
    tester,
    'words from the clip',
    () => !_shows('Start talking. We’re listening.'),
    timeout: const Duration(seconds: 40),
  );
}

Future<void> _backToTabs(WidgetTester tester) async {
  await tester.tap(find.bySemanticsLabel('Back').first);
  await _waitUntil(
    tester,
    'the tabs after Back',
    () =>
        _shows('New note') &&
        find.byType(SummaryScreen).evaluate().isEmpty,
  );
  expect(find.byType(RecordingScreen, skipOffstage: false), findsNothing);
  await _hold(tester, 2);
}

Directory _newestNote(String files) {
  final dirs = Directory('$files/notes').listSync().whereType<Directory>().toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  return dirs.last;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'live edges on the running app',
    timeout: const Timeout(Duration(minutes: 40)),
    (tester) async {
      final files = (await AppPaths.files()).path;

      app.main();
      await _waitUntil(
        tester,
        'splash',
        () => find.byType(SplashScreen).evaluate().isNotEmpty,
      );
      _step('splash');
      await _waitUntil(
        tester,
        'setup or the tabs',
        () => _shows('Get started') || _shows('New note'),
      );
      if (_shows('Get started')) {
        _step('setup welcome');
        await _hold(tester);
        await tester.tap(find.text('Get started'));
        await _waitUntil(
          tester,
          'name field',
          () => find.byKey(const Key('setup-name')).evaluate().isNotEmpty,
        );
        await tester.enterText(find.byKey(const Key('setup-name')), 'Edge');
        _step('setup name');
        await _hold(tester);
        await tester.tap(find.text('Continue'));
        await _waitUntil(tester, 'mic', () => _shows('Allow microphone'));
        _step('setup mic');
        await _hold(tester);
        await tester.tap(find.text('Allow microphone'));
        await _waitUntil(tester, 'download ask', () => _shows('Download now'));
        _step('setup download ask');
        await _hold(tester);
        await tester.tap(find.text('Download now'));
      }
      await _waitUntil(tester, 'New note', () => _shows('New note'));
      _step('new note');
      await _hold(tester);

      _step('A: start, open discard dialog, then lock-screen Stop');
      await _startRecording(tester);
      await _hold(tester, 2);
      await tester.tap(find.bySemanticsLabel('Discard').first);
      await _waitUntil(
        tester,
        'discard dialog',
        () => _shows('Discard this note?'),
      );
      _step('A: discard dialog open');
      await _hold(tester, 2);
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        'fieldr/recording_control',
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('stopTapped'),
        ),
        null,
      );
      await _waitUntil(
        tester,
        'Summary after lock-screen Stop',
        () => find.byType(SummaryScreen).evaluate().isNotEmpty,
        timeout: const Duration(minutes: 3),
      );
      await _hold(tester, 2);
      expect(_shows('Discard this note?'), isFalse);
      expect(find.byType(RecordingScreen, skipOffstage: false), findsNothing);
      _step('A: summary open, dialog gone, recording screen gone');
      await _hold(tester);

      final noteA = _newestNote(files);
      _step('A: note ${noteA.path.split('/').last}');
      final stray = File('${noteA.path}/followup-1.wav');
      final strayBytes = [0x6e, 0x6d, 0x2d, 0x73, 0x74, 0x72, 0x61, 0x79];
      stray.writeAsBytesSync(strayBytes);
      _step('D: stray followup-1.wav placed with no database row');

      final followUp = find.bySemanticsLabel('Record follow-up');
      await _waitUntil(
        tester,
        'Record follow-up',
        () => followUp.evaluate().isNotEmpty,
      );
      await tester.ensureVisible(followUp.first);
      await tester.pump();
      await tester.tap(followUp.first);
      await _waitUntil(
        tester,
        'follow-up sheet words',
        () =>
            _shows('Recording a follow-up') &&
            !_shows('Start talking. We’re listening.'),
        timeout: const Duration(seconds: 40),
      );
      _step('D: follow-up sheet recording');
      await _hold(tester, 3);
      await tester.tap(find.bySemanticsLabel('Add to this note').first);
      await _waitUntil(
        tester,
        'follow-up toast',
        () => _shows('Follow-up added to this note.'),
        timeout: const Duration(minutes: 3),
        never: () =>
            _shows('The follow-up couldn’t be saved.') ||
            _shows('Saved the follow-up, but couldn’t finish adding it.'),
      );
      _step('D: follow-up added toast');
      await _hold(tester, 2);
      expect(stray.readAsBytesSync(), strayBytes);
      expect(File('${noteA.path}/followup-2.wav').existsSync(), isTrue);
      _step('D: saved as followup-2.wav, stray untouched');
      await _backToTabs(tester);
      _step('A: Back lands on the tabs');

      _step('B: double Finish');
      await _startRecording(tester);
      await _hold(tester, 2);
      final finish = find.bySemanticsLabel('Finish note');
      await tester.tap(finish);
      await tester.tap(finish);
      await _waitUntil(
        tester,
        'Summary after a double Finish',
        () => find.byType(SummaryScreen).evaluate().isNotEmpty,
        timeout: const Duration(minutes: 3),
        never: () => _shows('Nothing was recorded.'),
      );
      await _hold(tester, 2);
      expect(_shows('Nothing was recorded.'), isFalse);
      _step('B: summary open, no Nothing was recorded toast');
      await _hold(tester);
      await _backToTabs(tester);

      _step('C: No list note');
      await tester.tap(find.text('No list'));
      await _waitUntil(
        tester,
        'No list picked',
        () => find.textContaining('No list').evaluate().length > 1,
      );
      await _hold(tester, 2);
      await _startRecording(tester);
      await _hold(tester, 18);
      _step('C: recording a No list note');
      await tester.tap(find.bySemanticsLabel('Finish note'));
      await _waitUntil(
        tester,
        'Summary for the No list note',
        () => find.byType(SummaryScreen).evaluate().isNotEmpty,
        timeout: const Duration(minutes: 3),
      );
      _step('C: summary open');
      await _hold(tester, 4);
      await _backToTabs(tester);
      _step('done');
    },
  );
}
