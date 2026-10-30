import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:field_note_capture/entry_archive.dart';
import 'package:field_note_capture/note_book.dart';

import 'package:field_note_capture/app_services.dart';
import 'package:field_note_capture/note_models.dart';
import 'package:field_note_capture/screens/brief_screens.dart';
import 'package:field_note_capture/screens/visit_prep_screen.dart';
import 'package:field_note_capture/tasks.dart';

import 'support/fakes.dart';
import 'support/step9_seed.dart';

const String _out = String.fromEnvironment('FN_SHOTS');
const String _prepDb = String.fromEnvironment('FN_PREP_DB');
const int _prepTask = int.fromEnvironment('FN_PREP_TASK');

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

void main() {
  late Harness h;
  const key = Key('shot');

  setUpAll(_fonts);
  setUp(() async => h = await Harness.open());
  tearDown(() => h.close());

  Future<void> shoot(
    WidgetTester tester,
    String name,
    Widget screen,
    DateTime now, {
    double height = 915,
  }) async {
    tester.view.physicalSize = Size(412 * 2.625, height * 2.625);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(RepaintBoundary(
      key: key,
      child: h.app(screen, services: servicesAt(h, now)),
    ));
    await settle(tester, rounds: 40);
    final boundary =
        tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.625);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$_out/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  testWidgets('08 Visit Prep', (tester) async {
    final s = (await tester.runAsync(() => seedRiverside(h)))!;
    await shoot(tester, 'app-08-visit-prep', VisitPrepScreen(taskId: s.visit.id!),
        DateTime(2026, 10, 29, 10, 12),
        height: 2020);
  }, skip: _out.isEmpty);

  testWidgets('21 Morning Brief', (tester) async {
    await tester.runAsync(() async {
      final s = await seedRiverside(h);
      await seedDay(h, s);
      await h.book.setRepName('Nate');
    });
    final at = DateTime(2026, 10, 29, 7, 30);
    await shoot(tester, 'app-21-morning-brief', MorningBriefScreen(at: at), at,
        height: 1080);
  }, skip: _out.isEmpty);

  testWidgets('22 End of Day', (tester) async {
    await tester.runAsync(() async {
      final s = await seedRiverside(h);
      await seedDay(h, s);
      final tasks = h.archive.tasks;
      for (final t in await tasks.onDay(seedToday)) {
        if (t.kind == TaskKind.message && t.person == 'Karen Liu') continue;
        final how = switch (t.kind) {
          TaskKind.call => DoneHow.called,
          TaskKind.message => DoneHow.sent,
          _ => DoneHow.tick,
        };
        await tasks.markDone(t.id!, how);
      }
      await tasks.markDone(s.visit.id!, DoneHow.visitRecorded,
          noteId: s.lastNote);
      PulledItem company(String name) => PulledItem(
          id: 'co-$name', kind: PulledKind.company, title: name, detail: '');
      for (final (place, at) in [
        ('Northside Paving', DateTime(2026, 10, 27, 11)),
        ('Riverside Freight Lines', DateTime(2026, 10, 29, 11, 10)),
      ]) {
        await h.recordedNote(
          at: at,
          sentences: ['visit at $place'],
          pulled: [company(place)],
          topics: [
            const TopicResult(
                topicId: 'tp-retread', name: 'Retread program', covered: false),
          ],
        );
      }
      await h.recordedNote(
        at: DateTime(2026, 10, 29, 15),
        sentences: const ['oakwood loader rental'],
        topics: [
          for (var i = 0; i < 16; i++)
            TopicResult(topicId: 'x$i', name: 'Topic $i', covered: i < 15),
        ],
      );
    });
    final at = DateTime(2026, 10, 29, 17, 42);
    await shoot(tester, 'app-22-end-of-day', EndOfDayScreen(at: at), at,
        height: 1240);
  }, skip: _out.isEmpty);

  testWidgets('08 Visit Prep from a Mac replay database copy', (tester) async {
    final home = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('fieldr-prep-db-')))!;
    addTearDown(() => home.deleteSync(recursive: true));
    final copy = '${home.path}/replay.db';
    File(_prepDb).copySync(copy);
    final archive = (await tester.runAsync(() => EntryArchive.open(
          factory: databaseFactoryFfiNoIsolate,
          path: copy,
          root: Directory('${home.path}/files')..createSync(),
        )))!;
    addTearDown(() => tester.runAsync(archive.close));
    final book = NoteBook(archive);
    final now = DateTime(2026, 10, 29, 22, 8);
    tester.view.physicalSize = const Size(412 * 2.625, 1500 * 2.625);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final services = servicesAt(h, now);
    await tester.pumpWidget(RepaintBoundary(
      key: key,
      child: h.app(
        VisitPrepScreen(taskId: _prepTask),
        services: AppServices(
          book: book,
          readiness: services.readiness,
          speech: services.speech,
          engine: services.engine,
          playback: services.playback,
          askMic: services.askMic,
          topicWriter: services.topicWriter,
          now: () => now,
        ),
      ),
    ));
    await settle(tester, rounds: 40);
    final boundary =
        tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.625);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$_out/mac-replay-08-visit-prep.png')
          .writeAsBytesSync(png!.buffer.asUint8List());
    });
  }, skip: _out.isEmpty || _prepDb.isEmpty);
}
