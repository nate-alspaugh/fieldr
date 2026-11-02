import 'dart:io';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'app_paths.dart';
import 'app_services.dart';
import 'app_theme.dart';
import 'diag_log.dart';
import 'feed_transcriber.dart';
import 'note_models.dart';
import 'task_calendar.dart';
import 'tasks.dart';
import 'your_day.dart';
import 'screens/recording_screen.dart';
import 'screens/visit_prep_screen.dart';
import 'visit_prep.dart';
import 'screens/task_page.dart';

class DevAutoNotes {
  DevAutoNotes({
    required this.services,
    required this.feed,
    required this.navigator,
  });

  final AppServices services;
  final FeedTranscriber feed;
  final GlobalKey<NavigatorState> navigator;

  static const String _plan = String.fromEnvironment('FN_AUTO_NOTES');
  static const int holdSeconds = int.fromEnvironment(
    'FN_AUTO_HOLD_SECONDS',
    defaultValue: 15,
  );
  static const Duration _poll = Duration(milliseconds: 250);
  static const Duration _writeTimeout = Duration(minutes: 3);

  static List<String> get clips => [
    for (final c in _plan.split(','))
      if (c.trim().isNotEmpty) c.trim(),
  ];

  static bool get enabled => clips.isNotEmpty;

  static const bool openPages = bool.fromEnvironment('FN_AUTO_PAGES');

  static const String repName = String.fromEnvironment('FN_REP_NAME');

  static const bool wrongWeekday = bool.fromEnvironment('FN_WRONG_WEEKDAY');

  static const bool prepAfter = bool.fromEnvironment('FN_AUTO_PREP');

  static final RegExp _weekday =
      RegExp(r'^(mon|tue|wed|thu|fri|sat|sun)[a-z]*', caseSensitive: false);

  static TaskLine withWrongWeekday(TaskLine line) {
    final m = _weekday.firstMatch(line.day.trim());
    if (m == null) return line;
    final i = TaskCalendar.weekdays
        .indexWhere((w) => w.toLowerCase() == m.group(1)!.toLowerCase());
    final wrong = TaskCalendar.weekdays[(i + 1) % 7];
    final day = '$wrong${line.day.trim().substring(m.end)}';
    DiagLog.line('FNDEVWRONGDAY from="${line.day}" to="$day"');
    return TaskLine(
      checkOnIt: line.checkOnIt,
      kind: line.kind,
      person: line.person,
      day: day,
      time: line.time,
      channel: line.channel,
      what: line.what,
      why: line.why,
      quote: line.quote,
    );
  }

  Future<void> run() async {
    final dir = (await AppPaths.files()).path;
    await services.readiness.start();
    if (!services.readiness.isReady) {
      DiagLog.line(
        '=== AUTO NOTES ABORTED readiness=${services.readiness.error} ===',
      );
      _exit(1);
      return;
    }
    await services.examples?.wake();
    final list = (await services.book.lists())
        .where((l) => l.isDefault)
        .firstOrNull;
    DiagLog.line(
      '=== AUTO NOTES count=${clips.length} list=${list?.name ?? 'none'} ===',
    );
    for (final (i, clip) in clips.indexed) {
      final file = File('$dir/$clip');
      if (!file.existsSync()) {
        DiagLog.line('=== AUTO NOTE ${i + 1} missing $clip ===');
        continue;
      }
      final sha = sha256.convert(await file.readAsBytes());
      DiagLog.line(
        '=== AUTO NOTE ${i + 1}/${clips.length} clip=$clip sha256=$sha ===',
      );
      feed.wavPath = file.path;
      final before = {for (final n in await services.book.summaries()) n.id};
      final opened = navigator.currentState!.push(
        fieldrRoute<void>(
          (_) => RecordingScreen(list: list, finishAfter: () => feed.fed),
          fullscreen: true,
        ),
      );
      final noteId = await _newNote(before);
      final written = await _written(noteId);
      DiagLog.line(
        '=== AUTO NOTE ${i + 1} note=$noteId summary=${written?.name} ===',
      );
      await _logDays(clip, noteId);
      await Future<void>.delayed(const Duration(seconds: holdSeconds));
      navigator.currentState!.popUntil((r) => r.isFirst);
      await opened;
      if (openPages) await _openPages(clip, noteId);
    }
    if (prepAfter) await _prep(dir);
    DiagLog.line('=== AUTO NOTES DONE count=${clips.length} ===');
    _exit(0);
  }

  Future<void> _prep(String dir) async {
    await services.facts?.wake();
    final book = services.book;
    final rows = await book.archive.database.query(
      'tasks',
      columns: ['id'],
      where: "kind = 'visit' AND status = 'open'",
      orderBy: 'id DESC',
      limit: 1,
    );
    if (rows.isEmpty) {
      DiagLog.line('FNPREP no open visit');
      return;
    }
    final taskId = rows.single['id']! as int;
    final opened = navigator.currentState!
        .push(fieldrRoute<void>((_) => VisitPrepScreen(taskId: taskId)));
    final until = DateTime.now().add(_writeTimeout);
    VisitPrep? prep;
    while (DateTime.now().isBefore(until)) {
      await Future<void>.delayed(const Duration(seconds: 1));
      prep = await VisitPrep.load(book, taskId, now: services.now());
      if (prep == null || prep.business == null || prep.tipsFresh) break;
    }
    if (prep != null) {
      final tips = prep.business?.id == null
          ? null
          : await book.archive.remembered.tipsFor(prep.business!.id!);
      DiagLog.line('FNPREP task=$taskId client="${prep.name}" '
          'notes=${prep.notes.length} last="${prep.last?.note.id}" '
          'bullets=${prep.lastBullets} tasks=${prep.tasks.length} '
          'facts=${prep.facts.length} tips=${tips?.tips.length ?? 0}');
      for (final f in prep.facts) {
        DiagLog.line('FNPREP fact note=${f.noteId} person=${f.personId} '
            'business=${f.businessId} text="${f.text}" words="${f.quote}"');
      }
      for (final t in tips?.tips ?? const []) {
        DiagLog.line('FNPREP tip ${t.kind.name} "${t.title}" "${t.detail}"');
      }
    }
    await Future<void>.delayed(const Duration(seconds: 3));
    await _shot('$dir/prep-shot.png');
    final list = _scrollables(navigator.currentContext!).lastOrNull;
    if (list != null) {
      list.position.jumpTo(list.position.maxScrollExtent);
      await Future<void>.delayed(const Duration(seconds: 2));
      await _shot('$dir/prep-shot-end.png');
    }
    await Future<void>.delayed(const Duration(seconds: holdSeconds));
    navigator.currentState!.popUntil((r) => r.isFirst);
    await opened;
  }

  static List<ScrollableState> _scrollables(BuildContext context) {
    final out = <ScrollableState>[];
    void visit(Element e) {
      if (e is StatefulElement && e.state is ScrollableState) {
        out.add(e.state as ScrollableState);
      }
      e.visitChildren(visit);
    }

    (context as Element).visitChildren(visit);
    return out;
  }

  Future<void> _shot(String path) async {
    try {
      final view = WidgetsBinding.instance.renderViews.first;
      final layer = view.debugLayer! as OffsetLayer;
      final image = await layer
          .toImage(Offset.zero & view.flutterView.physicalSize)
          .timeout(const Duration(seconds: 20));
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      await File(path).writeAsBytes(png!.buffer.asUint8List());
      DiagLog.line('FNPREP shot=$path');
    } catch (e) {
      DiagLog.line('FNPREP shot failed: $e');
    }
  }

  Future<void> _logDays(String clip, String noteId) async {
    final store = services.book.tasks;
    final rows = await services.book.archive.database.query(
      'task_sources',
      columns: ['task_id'],
      distinct: true,
      where: 'note_id = ?',
      whereArgs: [noteId],
    );
    for (final row in rows) {
      final task = await store.task(row['task_id']! as int);
      if (task == null) continue;
      DiagLog.line(
        'FNDAY clip=$clip id=${task.id} kind=${task.kind.name} '
        'checkOnIt=${task.checkOnIt} who="${task.person ?? ''}" '
        'what="${task.what}" day=${TaskCalendar.iso(task.day)} '
        'time=${task.at ?? 'anytime'} bucket=${task.bucket.name} '
        'checkThis=${task.checkThis} notes=${task.sources.length} '
        'place="${DayPlan.place(task, services.now())}"',
      );
    }
  }

  Future<void> _openPages(String clip, String noteId) async {
    final store = services.book.tasks;
    for (final id in await _taskIds(noteId)) {
      final task = await store.task(id);
      if (task == null ||
          task.kind == TaskKind.visit ||
          task.kind == TaskKind.other) {
        continue;
      }
      final page = taskPageFor(task);
      final sw = Stopwatch()..start();
      final shown = navigator.currentState!.push(
        fieldrRoute<void>((_) => page),
      );
      DiagLog.line(
        'FNPAGE open clip=$clip id=$id kind=${task.kind.name} '
        'page=${page.runtimeType} who="${task.person ?? ''}"',
      );
      final until = DateTime.now().add(_writeTimeout);
      var saved = await store.task(id);
      while (task.kind != TaskKind.call &&
          saved?.draft == null &&
          DateTime.now().isBefore(until)) {
        await Future<void>.delayed(_poll);
        saved = await store.task(id);
      }
      final order = saved?.order;
      DiagLog.line(
        'FNPAGE drafted clip=$clip id=$id kind=${task.kind.name} '
        'ms=${sw.elapsedMilliseconds} channel=${saved?.draft?.channel.name} '
        'subject="${saved?.draft?.subject ?? ''}" '
        'body="${(saved?.draft?.body ?? '').replaceAll('\n', ' / ')}"'
        '${order == null ? '' : ' item="${order.item}" qty="${order.qty}" '
                  'shipTo="${order.shipTo}" neededBy=${order.neededBy == null ? '-' : TaskCalendar.iso(order.neededBy!)} '
                  'teammate=${order.teammateId}'}',
      );
      await Future<void>.delayed(const Duration(seconds: holdSeconds));
      navigator.currentState!.popUntil((r) => r.isFirst);
      await shown;
    }
  }

  Future<List<int>> _taskIds(String noteId) async => [
    for (final row in await services.book.archive.database.query(
      'task_sources',
      columns: ['task_id'],
      distinct: true,
      where: 'note_id = ?',
      whereArgs: [noteId],
    ))
      row['task_id']! as int,
  ];

  Future<String> _newNote(Set<String> before) async {
    while (true) {
      await Future<void>.delayed(_poll);
      for (final n in await services.book.summaries()) {
        if (!before.contains(n.id)) return n.id;
      }
    }
  }

  Future<SummaryState?> _written(String noteId) async {
    final until = DateTime.now().add(_writeTimeout);
    while (DateTime.now().isBefore(until)) {
      final rows = await services.book.archive.database.query(
        'note_meta',
        columns: ['summary_state'],
        where: 'note_id = ?',
        whereArgs: [noteId],
      );
      final state = rows.isEmpty
          ? null
          : SummaryState.values.byName(rows.single['summary_state']! as String);
      if (state != null && state != SummaryState.writing) return state;
      await Future<void>.delayed(_poll);
    }
    return null;
  }

  void _exit(int code) {
    if (Platform.isMacOS) exit(code);
  }
}
