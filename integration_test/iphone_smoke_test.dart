import 'dart:io';

import 'package:field_note_capture/app_paths.dart';
import 'package:field_note_capture/feed_transcriber.dart';
import 'package:field_note_capture/main.dart' as app;
import 'package:field_note_capture/model_config.dart';
import 'package:field_note_capture/screens/app_root.dart';
import 'package:field_note_capture/screens/recording_screen.dart';
import 'package:field_note_capture/wav.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

bool _shows(String text) => find.text(text).evaluate().isNotEmpty;

Future<void> _waitUntil(
  WidgetTester tester,
  String what,
  bool Function() done, {
  Duration timeout = const Duration(minutes: 2),
}) async {
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 500));
    if (done()) return;
  }
  throw TestFailure('Timed out after $timeout waiting for $what');
}

Future<void> _waitFor(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(minutes: 2),
}) =>
    _waitUntil(
      tester,
      '$finder',
      () => finder.evaluate().isNotEmpty,
      timeout: timeout,
    );

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'sets up, records a fed clip copy on New Note, finishes and opens Summary',
    timeout: const Timeout(Duration(hours: 1)),
    (tester) async {
      expect(
        FeedTranscriber.wavFromEnvironment,
        isNotEmpty,
        reason: 'run with --dart-define=FN_FEED_WAV=smoke-clip.wav',
      );
      final clip = File(
        '${(await AppPaths.files()).path}/'
        '${FeedTranscriber.wavFromEnvironment}',
      );
      expect(
        clip.existsSync(),
        isTrue,
        reason: 'put a copy of a saved clip at ${clip.path}',
      );
      final clipLength = Duration(
        milliseconds:
            ((clip.lengthSync() - wavHeaderBytes) /
                    2 /
                    ModelConfig.sampleRate *
                    1000)
                .round(),
      );

      app.main();
      await _waitFor(tester, find.byType(SplashScreen));
      await _waitUntil(
        tester,
        'setup or the tabs',
        () => _shows('Get started') || _shows('New note'),
      );

      Future<void> tapText(String text) async {
        await _waitFor(tester, find.text(text));
        await tester.ensureVisible(find.text(text));
        await tester.pump();
        await tester.tap(find.text(text));
        await tester.pump(const Duration(milliseconds: 500));
      }

      if (_shows('Get started')) {
        await tapText('Get started');
        await _waitFor(tester, find.byKey(const Key('setup-name')));
        await tester.enterText(find.byKey(const Key('setup-name')), 'Smoke');
        await tester.pump();
        await tapText('Continue');
        await _waitFor(tester, find.text('About your work'));
        await tester.enterText(
          find.byKey(const Key('setup-domain')),
          'smoke@fieldr.test',
        );
        await tester.enterText(find.byKey(const Key('setup-start')), 'Home');
        await tester.pump();
        await tapText('Continue');
        await tapText('Allow all');
        await _waitUntil(
          tester,
          'every permission answered',
          () => _shows('Continue') && !_shows('Allow all'),
          timeout: const Duration(minutes: 30),
        );
        await tapText('Continue');
        await tapText('Download now');
        await tapText('Skip for now');
        await tapText('Finish setup');
      }

      await _waitFor(tester, find.text('New note'));
      await _waitFor(
        tester,
        find.textContaining('Tap to start'),
        timeout: const Duration(minutes: 45),
      );
      final record = find.bySemanticsLabel('Start recording');
      await tester.ensureVisible(record);
      await tester.pump();
      await tester.tap(record);
      final recording = Stopwatch()..start();

      await _waitFor(tester, find.byType(RecordingScreen));
      await _waitUntil(
        tester,
        'words from the clip',
        () => !_shows('Start talking. We’re listening.'),
        timeout: clipLength + const Duration(seconds: 30),
      );
      await _waitUntil(
        tester,
        'the rest of the clip',
        () => recording.elapsed > clipLength + const Duration(seconds: 5),
        timeout: clipLength + const Duration(minutes: 1),
      );

      await tester.tap(find.bySemanticsLabel('Finish note'));
      await _waitFor(
        tester,
        find.text('Summary'),
        timeout: const Duration(minutes: 10),
      );
      expect(find.text('Saved to Entries'), findsOneWidget);
    },
  );
}
