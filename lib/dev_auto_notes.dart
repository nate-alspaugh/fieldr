import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/widgets.dart';

import 'app_paths.dart';
import 'app_services.dart';
import 'app_theme.dart';
import 'diag_log.dart';
import 'feed_transcriber.dart';
import 'note_models.dart';
import 'screens/recording_screen.dart';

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
      await Future<void>.delayed(const Duration(seconds: holdSeconds));
      navigator.currentState!.popUntil((r) => r.isFirst);
      await opened;
    }
    DiagLog.line('=== AUTO NOTES DONE count=${clips.length} ===');
    _exit(0);
  }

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
