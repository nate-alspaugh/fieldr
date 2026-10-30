import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:field_note_capture/app_services.dart';
import 'package:field_note_capture/model_readiness.dart';
import 'package:field_note_capture/note_book.dart';
import 'package:field_note_capture/note_models.dart';
import 'package:field_note_capture/screens/app_root.dart';
import 'package:field_note_capture/screens/entries_screen.dart';
import 'package:field_note_capture/screens/home_shell.dart';
import 'package:field_note_capture/screens/list_editor_screen.dart';
import 'package:field_note_capture/screens/new_note_screen.dart';
import 'package:field_note_capture/screens/recording_screen.dart';
import 'package:field_note_capture/screens/setup_flow.dart';
import 'package:field_note_capture/screens/summary_screen.dart';
import 'package:field_note_capture/screens/topic_voice_sheet.dart';
import 'package:field_note_capture/screens/transcript_screen.dart';
import 'package:field_note_capture/topic_voice.dart';

import 'support/fakes.dart';

void main() {
  late Harness h;

  setUp(() async {
    h = await Harness.open();
  });

  tearDown(() => h.close());

  Future<void> show(WidgetTester tester, Widget screen, {AppServices? services}) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(h.app(screen, services: services));
    await settle(tester);
  }

  Future<void> scrollTo(WidgetTester tester, Finder f) async {
    await tester.scrollUntilVisible(f, 200, scrollable: find.byType(Scrollable).first);
    await tester.pump();
  }

  group('00 splash and shell', () {
    testWidgets('splash shows the logo and tagline on black', (tester) async {
      await show(tester, const SplashScreen());
      expect(find.text('Your day in the field, handled.'), findsOneWidget);
      expect(find.bySemanticsLabel('fieldr'), findsOneWidget);
      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
      expect(scaffold.backgroundColor, const Color(0xFF000000));
    });

    testWidgets('first launch goes from splash to setup', (tester) async {
      await show(tester, const AppRoot(minSplash: Duration(milliseconds: 10)));
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Get started'), findsOneWidget);
    });

    testWidgets('a set-up phone goes from splash, through the first morning '
        'open\'s brief, to the four tabs', (tester) async {
      await h.book.markSetupDone();
      await show(tester, const AppRoot(minSplash: Duration(milliseconds: 10)));
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      await settle(tester);
      expect(find.text('Good morning.'), findsOneWidget);
      await tester.tap(find.text('Get going'));
      await settle(tester);
      for (final tab in ['Today', 'Record', 'Directory', 'Entries']) {
        expect(find.text(tab), findsOneWidget);
      }
      expect(find.text('Your day'), findsOneWidget);
      await tester.tap(find.text('Record'));
      await settle(tester);
      expect(find.text('New note'), findsOneWidget);
    });

    testWidgets('tabs switch between Record and Entries', (tester) async {
      await show(tester, const HomeShell());
      await tester.tap(find.text('Entries'));
      await settle(tester);
      expect(find.text('Talking point lists'), findsOneWidget);
    });
  });

  group('setup v1', () {
    testWidgets('welcome, name, mic denied, then download later', (tester) async {
      var done = false;
      h.mic = MicAccess.denied;
      await show(tester, SetupFlow(onDone: () => done = true));
      await tester.tap(find.text('Get started'));
      await settle(tester);
      expect(find.text('What should we call you?'), findsOneWidget);
      final cont = find.ancestor(of: find.text('Continue'), matching: find.byType(AnimatedOpacity));
      expect(tester.widget<AnimatedOpacity>(cont).opacity, lessThan(1));
      await tester.enterText(find.byKey(const Key('setup-name')), 'Nate');
      await tester.pump();
      await tester.tap(find.text('Continue'));
      await settle(tester);
      expect(await tester.runAsync(h.book.repName), 'Nate');
      await tester.tap(find.text('Allow microphone'));
      await settle(tester);
      expect(find.textContaining('can’t record without the microphone'), findsOneWidget);
      await tester.tap(find.text('Not now'));
      await settle(tester);
      expect(find.text('Download the AI now, on Wi-Fi?'), findsOneWidget);
      await tester.tap(find.text('Later'));
      await settle(tester);
      expect(done, isTrue);
      expect(await tester.runAsync(h.book.downloadChoice), DownloadChoice.later);
      expect(h.readiness.state, Readiness.notStarted);
    });

    testWidgets('download now starts the background download', (tester) async {
      var done = false;
      await show(tester, SetupFlow(onDone: () => done = true));
      await tester.tap(find.text('Get started'));
      await settle(tester);
      await tester.enterText(find.byKey(const Key('setup-name')), 'Nate');
      await tester.pump();
      await tester.tap(find.text('Continue'));
      await settle(tester);
      await tester.tap(find.text('Allow microphone'));
      await settle(tester);
      await tester.tap(find.text('Download now'));
      await settle(tester);
      expect(done, isTrue);
      expect(h.readiness.state, Readiness.ready);
    });
  });

  group('16 new note', () {
    testWidgets('starts on the default list and offers No list', (tester) async {
      await tester.runAsync(h.readiness.start);
      await show(tester, Scaffold(body: NewNoteScreen(onEditLists: () {})));
      expect(find.text('Fleet visits'), findsOneWidget);
      expect(find.text('DEFAULT'), findsOneWidget);
      expect(find.text('3 topics'), findsOneWidget);
      expect(find.textContaining('works with no signal'), findsNothing);
      expect(find.text('Tap to start · Fleet visits loaded'), findsOneWidget);
      await scrollTo(tester, find.text('No list'));
      await tester.tap(find.text('No list'));
      await tester.pump();
      expect(find.text('Tap to start · No list'), findsOneWidget);
    });

    testWidgets('shows Getting ready NN% while the AI downloads', (tester) async {
      final gate = Completer<void>();
      final readiness = ModelReadiness(
        prepareSpeech: (p) async {},
        prepareModel: (p) {
          p('judge', 40);
          return gate.future;
        },
      );
      final base = h.services();
      final services = AppServices(
        book: base.book,
        readiness: readiness,
        speech: base.speech,
        engine: base.engine,
        playback: base.playback,
        askMic: base.askMic,
        topicWriter: base.topicWriter,
        now: base.now,
      );
      unawaited(readiness.start());
      await show(tester, Scaffold(body: NewNoteScreen(onEditLists: () {})), services: services);
      expect(readiness.percent, 43);
      expect(find.text('Getting ready… 43%'), findsOneWidget);
      gate.complete();
      await settle(tester);
      expect(find.text('Tap to start · Fleet visits loaded'), findsOneWidget);
    });

    testWidgets('when the rep said Later, Record offers the download', (tester) async {
      await show(tester, Scaffold(body: NewNoteScreen(onEditLists: () {})));
      await scrollTo(tester, find.text('Download now'));
      expect(find.text('The AI isn’t downloaded yet.'), findsOneWidget);
      await tester.tap(find.text('Download now'));
      await settle(tester);
      expect(h.readiness.isReady, isTrue);
    });
  });

  group('02 recording', () {
    Future<TalkingPointList> listOf() async =>
        (await tester2(h)).single;

    testWidgets('topics tick with quote and time; no Undo, no more button', (tester) async {
      h.engine = FakeEngine({'Contact': 'met with rick'});
      final list = await tester.runAsync(listOf);
      await show(tester, RecordingScreen(list: list));
      expect(find.text('0 of 3 covered'), findsOneWidget);
      expect(find.text('Fleet visits list'), findsOneWidget);
      h.speech.say('met with rick over at springsteen trucking');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('1 of 3 covered'), findsOneWidget);
      expect(find.text('Just now · “met with rick”'), findsOneWidget);
      expect(find.text('Matched “Contact”'), findsOneWidget);
      expect(find.text('Not mentioned yet'), findsNWidgets(2));
      expect(find.text('0:00'), findsOneWidget);
      expect(find.byIcon(Icons.undo), findsNothing);
      expect(find.byIcon(Icons.more_horiz), findsNothing);
      expect(find.text('0 tasks so far'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('pause shows the banner, stops the timer and offers Resume', (tester) async {
      final list = await tester.runAsync(listOf);
      await show(tester, RecordingScreen(list: list));
      await tester.pump(const Duration(seconds: 2));
      await tester.tap(find.bySemanticsLabel('Pause').first);
      await tester.pump();
      expect(find.text('Paused'), findsWidgets);
      expect(find.textContaining('Topics still check off'), findsOneWidget);
      expect(h.speech.paused.value, isTrue);
      final shown = tester.widget<Text>(find.byKey(const Key('record-timer'))).data;
      await tester.pump(const Duration(seconds: 3));
      expect(tester.widget<Text>(find.byKey(const Key('record-timer'))).data, shown);
      await tester.tap(find.bySemanticsLabel('Resume').first);
      await tester.pump();
      expect(h.speech.paused.value, isFalse);
      expect(find.text('Recording'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('X asks before discarding', (tester) async {
      final list = await tester.runAsync(listOf);
      await show(tester, Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => RecordingScreen(list: list)),
          ),
          child: const Text('open'),
        ),
      ));
      await tester.tap(find.text('open'));
      await settle(tester);
      await tester.tap(find.bySemanticsLabel('Discard').first);
      await tester.pumpAndSettle();
      expect(find.text('Discard this note?'), findsOneWidget);
      await tester.tap(find.text('Keep recording'));
      await tester.pumpAndSettle();
      expect(find.byType(RecordingScreen), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Discard').first);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('discard-confirm')));
      await settle(tester);
      await tester.pumpAndSettle();
      expect(find.byType(RecordingScreen), findsNothing);
      expect(await tester.runAsync(h.archive.notes), isEmpty);
    });

    Future<void> openRecording(WidgetTester tester, TalkingPointList? list) async {
      await show(tester, Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => RecordingScreen(list: list)),
          ),
          child: const Text('open'),
        ),
      ));
      await tester.tap(find.text('open'));
      await settle(tester);
    }

    testWidgets('a second Finish tap in the same frame still opens the Summary', (tester) async {
      final list = await tester.runAsync(listOf);
      await openRecording(tester, list);
      h.speech.say('met with rick over at springsteen trucking');
      await tester.tap(find.bySemanticsLabel('Finish note'));
      await tester.tap(find.bySemanticsLabel('Finish note'));
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Nothing was recorded.'), findsNothing);
      expect(find.byType(SummaryScreen), findsOneWidget);
      expect(await tester.runAsync(h.archive.notes), hasLength(1));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('Stop on the lock screen while the discard dialog is open opens the Summary', (tester) async {
      final list = await tester.runAsync(listOf);
      await openRecording(tester, list);
      h.speech.say('met with rick over at springsteen trucking');
      await tester.tap(find.bySemanticsLabel('Discard').first);
      await tester.pumpAndSettle();
      expect(find.text('Discard this note?'), findsOneWidget);
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        'fieldr/recording_control',
        const StandardMethodCodec().encodeMethodCall(const MethodCall('stopTapped')),
        null,
      );
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Discard this note?'), findsNothing);
      expect(find.byType(SummaryScreen), findsOneWidget);
      expect(find.byType(RecordingScreen, skipOffstage: false), findsNothing);
      expect(await tester.runAsync(h.archive.notes), hasLength(1));
      await tester.tap(find.bySemanticsLabel('Back').first);
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('open'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a failed last check still opens the saved note', (tester) async {
      h.engine = EndFailsEngine();
      final list = await tester.runAsync(listOf);
      await openRecording(tester, list);
      h.speech.say('met with rick over at springsteen trucking');
      await tester.tap(find.bySemanticsLabel('Finish note'));
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Saved the recording, but couldn’t finish the note.'), findsOneWidget);
      expect(find.byType(RecordingScreen), findsNothing);
      expect(find.byType(SummaryScreen), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('No list header: timer, words, tasks, company, contact', (tester) async {
      h.readPulled = (_) => const [sampleCompany, sampleKaren, sampleMessage];
      await show(tester, const RecordingScreen(list: null));
      h.speech.say('quick note about the tread gauge');
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('No list'), findsOneWidget);
      expect(find.text('words'), findsOneWidget);
      expect(find.text('6'), findsOneWidget);
      expect(find.text('Company'), findsOneWidget);
      expect(find.text('Contact'), findsOneWidget);
      expect(find.textContaining('covered'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a flagged best match is tappable to pick the right person', (tester) async {
      h.engine = FakeEngine({'Contact': 'karen asked'});
      h.readPulled = (_) => const [sampleKaren, sampleMessage];
      final list = await tester.runAsync(listOf);
      await show(tester, RecordingScreen(list: list));
      h.speech.say('karen asked if i can send the q4 pricing by friday');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('1 task so far'), findsOneWidget);
      await scrollTo(tester, find.text('2 Karens match · check above'));
      expect(find.text('“send the q4 pricing by friday”  2:29'), findsOneWidget);
      await scrollTo(tester, find.text('Karen Liu'));
      await tester.tap(find.text('Karen Liu'));
      await tester.pumpAndSettle();
      expect(find.text('Which Karen did you mean?'), findsOneWidget);
      await tester.tap(find.text('Karen Ortiz'));
      await tester.pump();
      await tester.tap(find.text('Use Karen Ortiz'));
      await tester.pumpAndSettle();
      expect(find.text('Karen Ortiz'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('03 summary', () {
    Future<String> riverside() => h.recordedNote(
          list: null,
          topics: const [
            TopicResult(topicId: 't1', name: 'Roadside downtime', covered: true, quote: 'blowouts on the long hauls', atMs: 48000),
            TopicResult(topicId: 't2', name: 'Retread program', covered: false),
          ],
          pulled: const [sampleCompany, sampleKaren, sampleMessage, sampleVisit],
          sentences: const [
            'blowouts on the long hauls are still their biggest worry',
            'karen asked if i can send the q4 pricing by friday',
          ],
        );

    testWidgets('placeholders while the title and summary are written', (tester) async {
      final id = await tester.runAsync(riverside);
      await show(tester, SummaryScreen(noteId: id!));
      expect(find.byKey(const Key('summary-writing')), findsOneWidget);
      expect(find.text('Writing the summary…'), findsOneWidget);
      expect(find.text('Saved to Entries'), findsOneWidget);
      expect(find.byIcon(Icons.ios_share), findsNothing);
      expect(find.byIcon(Icons.share), findsNothing);
      await tester.runAsync(() => h.book.writeSummary(id, title: 'Riverside visit', bullets: ['Blowouts are the worry.']));
      await settle(tester);
      expect(find.text('Riverside visit'), findsWidgets);
      expect(find.text('Blowouts are the worry.'), findsOneWidget);
      expect(find.text('1/2'), findsOneWidget);
    });

    testWidgets('bullets can be edited', (tester) async {
      final id = await tester.runAsync(riverside);
      await tester.runAsync(() => h.book.writeSummary(id!, bullets: ['First line.']));
      await show(tester, SummaryScreen(noteId: id!));
      await tester.tap(find.text('Edit'));
      await tester.pump();
      await tester.enterText(find.byKey(const Key('bullet-0')), 'Fixed line.');
      await tester.tap(find.text('Save'));
      await settle(tester);
      expect(find.text('Fixed line.'), findsOneWidget);
      final d = await tester.runAsync(() => h.book.detail(id));
      expect(d!.bullets, ['Fixed line.']);
    });

    testWidgets('tasks-only count, which-name card, undo, words and time', (tester) async {
      final id = await tester.runAsync(riverside);
      await show(tester, SummaryScreen(noteId: id!));
      expect(find.textContaining('2 tasks · added automatically'), findsOneWidget);
      await scrollTo(tester, find.text('Which Karen did you mean?'));
      expect(find.text('BEST MATCH'), findsOneWidget);
      expect(find.text('Use Karen Liu for 1 item'), findsOneWidget);
      await tester.tap(find.text('Use Karen Liu for 1 item'));
      await settle(tester);
      expect(find.text('Using Karen Liu for 1 item'), findsOneWidget);
      expect(find.text('Which Karen did you mean?'), findsNothing);
      await scrollTo(tester, find.text('Send Karen Q4 pricing'));
      expect(find.text('“send the q4 pricing by friday”  2:29'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Undo Send Karen Q4 pricing'));
      await settle(tester);
      expect(find.text('Removed Send Karen Q4 pricing'), findsOneWidget);
      expect(find.text('Send Karen Q4 pricing'), findsNothing);
      final log = await tester.runAsync(h.book.undoLog);
      expect(log!.single['item_title'], 'Send Karen Q4 pricing');
    });

    testWidgets('tapping an item opens its quick edit sheet', (tester) async {
      final id = await tester.runAsync(riverside);
      await show(tester, SummaryScreen(noteId: id!));
      await scrollTo(tester, find.text('Visit Riverside again'));
      await tester.tap(find.text('Visit Riverside again'));
      await tester.pumpAndSettle();
      expect(find.text('VISIT · ADDED FROM YOUR NOTE'), findsOneWidget);
      expect(find.text('Heard at 2:34'), findsOneWidget);
      expect(find.text('Thu, Nov 12'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Play this moment').first);
      await settle(tester);
      expect(h.audio.calls, containsAllInOrder(['load audio.wav', 'seek 154000', 'play']));
      await tester.tap(find.text('Done'));
      await settle(tester);
      await tester.pumpAndSettle();
      expect(find.text('VISIT · ADDED FROM YOUR NOTE'), findsNothing);
    });

    testWidgets('a missed topic offers a follow-up; topics can be unticked', (tester) async {
      final id = await tester.runAsync(riverside);
      await show(tester, SummaryScreen(noteId: id!));
      await scrollTo(tester, find.text('Record follow-up'));
      expect(find.text('You skipped “Retread program”'), findsOneWidget);
      await scrollTo(tester, find.text('What you said'));
      await scrollTo(tester, find.text('Not mentioned'));
      expect(find.text('“blowouts on the long hauls are still their biggest worry”'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Mark not covered'));
      await settle(tester);
      final d = await tester.runAsync(() => h.book.detail(id));
      expect(d!.topics.first.isCovered, isFalse);
    });

    testWidgets('the … menu renames, and delete asks about tasks', (tester) async {
      final id = await tester.runAsync(riverside);
      await show(tester, Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => SummaryScreen(noteId: id!)),
          ),
          child: const Text('open'),
        ),
      ));
      await tester.tap(find.text('open'));
      await settle(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('More').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rename'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'Riverside visit');
      await tester.tap(find.text('Save'));
      await settle(tester);
      await tester.pumpAndSettle();
      expect(find.text('Riverside visit'), findsWidgets);
      await tester.tap(find.bySemanticsLabel('More').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(find.text('Delete this note?'), findsOneWidget);
      expect(find.textContaining('It has 2 tasks'), findsOneWidget);
      await tester.tap(find.byKey(const Key('delete-keep-tasks')));
      await settle(tester);
      await tester.pumpAndSettle();
      expect(find.byType(SummaryScreen), findsNothing);
      final notes = await tester.runAsync(h.book.summaries);
      expect(notes, isEmpty);
    });
  });

  group('transcript', () {
    testWidgets('times, proof highlights, tap to play, edit a line', (tester) async {
      final id = await tester.runAsync(() => h.recordedNote(
            topics: const [
              TopicResult(topicId: 't1', name: 'Contact', covered: true, quote: 'met with karen lou', atMs: 0),
            ],
            pulled: const [
              PulledItem(id: 'k', kind: PulledKind.contact, title: 'Karen Liu', detail: 'Matched', quote: 'karen lou'),
            ],
            sentences: const ['met with karen lou', 'she wants pricing by friday'],
          ));
      await show(tester, TranscriptScreen(noteId: id!));
      expect(find.text('0:00'), findsOneWidget);
      expect(find.text('0:01'), findsOneWidget);
      final rich = tester.widgetList<RichText>(find.byType(RichText)).firstWhere(
            (r) => r.text.toPlainText().contains('met with karen lou'),
          );
      final spans = <TextSpan>[];
      rich.text.visitChildren((s) {
        if (s is TextSpan && s.style?.backgroundColor != null) spans.add(s);
        return true;
      });
      expect(spans.single.text, 'met with karen lou');
      await tester.tap(find.text('she wants pricing by friday'));
      await settle(tester);
      expect(h.audio.calls, containsAllInOrder(['load audio.wav', 'seek 1600', 'play']));
      await tester.tap(find.bySemanticsLabel('Edit lines').first);
      await tester.pump();
      await tester.tap(find.text('met with karen lou'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'met with Karen Liu');
      await tester.tap(find.text('Save'));
      await settle(tester, rounds: 12);
      await tester.pumpAndSettle();
      expect(find.text('Line updated. 1 matching item changed.'), findsOneWidget);
      await settle(tester);
      expect(find.text('Edited · heard “met with karen lou”'), findsOneWidget);
      final d = await tester.runAsync(() => h.book.detail(id));
      expect(d!.pulled.single.quote, 'met with Karen Liu');
    });
  });

  group('15 entries', () {
    testWidgets('empty: lists on top, an empty state below', (tester) async {
      await show(tester, const Scaffold(body: EntriesScreen()));
      expect(find.text('0 entries'), findsOneWidget);
      expect(find.text('Fleet visits'), findsOneWidget);
      expect(find.text('Default list'), findsOneWidget);
      expect(find.textContaining('Every visit'), findsNothing);
      await scrollTo(tester, find.text('No entries yet'));
      expect(find.text('No entries yet'), findsOneWidget);
    });

    testWidgets('rows, search and filters', (tester) async {
      await tester.runAsync(() async {
        await h.recordedNote(
          sentences: const ['talked retreads with the shop'],
          pulled: const [sampleCompany, sampleMessage],
          topics: const [TopicResult(topicId: 'a', name: 'Contact', covered: true)],
        );
        await h.recordedNote(
          sentences: const ['remember the tread gauge'],
          at: DateTime(2026, 10, 27, 9),
        );
      });
      await show(tester, const Scaffold(body: EntriesScreen()));
      expect(find.text('2 entries'), findsOneWidget);
      await scrollTo(tester, find.text('TODAY'));
      expect(find.text('TODAY'), findsOneWidget);
      expect(find.text('1 pulled'), findsOneWidget);
      expect(find.text('1/1'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('entries-search')), 'tread gauge');
      await settle(tester);
      expect(find.text('1 pulled'), findsNothing);
      await tester.enterText(find.byKey(const Key('entries-search')), '');
      await settle(tester);
      await tester.tap(find.text('Visits'));
      await settle(tester);
      expect(find.text('1 pulled'), findsOneWidget);
      expect(find.text('THIS WEEK'), findsNothing);
    });
  });

  group('04 list editor', () {
    testWidgets('no listen-for words; default switch; topic edit card with scope', (tester) async {
      final list = (await tester.runAsync(() => tester2(h)))!.single;
      await show(tester, ListEditorScreen(list: list));
      expect(find.textContaining('Listens for'), findsNothing);
      expect(find.textContaining('Stop when everything'), findsNothing);
      expect(find.text('Default list'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
      await tester.tap(find.text('Financing'));
      await tester.pumpAndSettle();
      expect(find.text('Edit topic'), findsOneWidget);
      expect(find.text('WHAT IT MEANS'), findsOneWidget);
      await tester.tap(find.text('Every note'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Only with a person…'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'Ana Alvarez');
      await tester.tap(find.text('Use'));
      await tester.pumpAndSettle();
      expect(find.text('Only with Ana Alvarez'), findsOneWidget);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.text('Only with Ana Alvarez'), findsOneWidget);
    });

    testWidgets('suggested topics add; more than 8 shows a soft warning', (tester) async {
      final list = (await tester.runAsync(() => tester2(h)))!.single;
      await show(tester, ListEditorScreen(list: list));
      for (var i = 0; i < 6; i++) {
        await scrollTo(tester, find.byKey(const Key('add-topic')));
        await tester.enterText(find.byKey(const Key('add-topic')), 'Topic $i');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
      }
      await scrollTo(tester, find.textContaining('That’s a lot to listen for'));
      expect(find.textContaining('That’s a lot to listen for'), findsOneWidget);
      await scrollTo(tester, find.text('Pricing'));
      await tester.tap(find.text('Pricing'));
      await tester.pump();
      await tester.scrollUntilVisible(find.text('Save'), -300, scrollable: find.byType(Scrollable).first);
      await tester.tap(find.text('Save'));
      await settle(tester);
      final saved = (await tester.runAsync(() => tester2(h)))!.single;
      expect(saved.topics, hasLength(10));
      expect(saved.topics.last.name, 'Pricing');
    });
  });

  group('11 topic by voice', () {
    testWidgets('listen, then a name and meaning to edit, then add', (tester) async {
      VoiceTopic? added;
      await show(tester, Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            added = await showModalBottomSheet<VoiceTopic>(
              context: context,
              isScrollControlled: true,
              builder: (_) => TopicVoiceSheet(
                controller: TopicVoiceController(
                  speech: h.speech,
                  writer: FakeTopicWriter(),
                ),
              ),
            );
          },
          child: const Text('open'),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Listening for a topic'), findsOneWidget);
      h.speech.say('ask whether they tried our retread program');
      await tester.pump();
      expect(find.text('“ask whether they tried our retread program”'), findsOneWidget);
      expect(find.textContaining('Ticks off when you say'), findsNothing);
      await tester.tap(find.text('Done talking'));
      await tester.pumpAndSettle();
      expect(find.text('Retread program'), findsOneWidget);
      expect(find.text('Whether they have tried our retread program.'), findsOneWidget);
      expect(find.text('Every note'), findsOneWidget);
      await tester.tap(find.text('Add topic'));
      await tester.pumpAndSettle();
      expect(added!.name, 'Retread program');
    });
  });
}

Future<List<TalkingPointList>> tester2(Harness h) => h.book.lists();
