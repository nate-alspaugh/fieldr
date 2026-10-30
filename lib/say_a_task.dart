import 'package:flutter/foundation.dart';

import 'coverage_engine.dart';
import 'diag_log.dart';
import 'people.dart';
import 'task_calendar.dart';
import 'task_store.dart';
import 'tasks.dart';
import 'transcriber.dart';

enum SayPhase { idle, listening, finding, found, noTask }

class SayATask extends ChangeNotifier {
  SayATask({
    required this.speech,
    required this.engine,
    required this.store,
    required this.now,
  });

  final Transcriber speech;
  final CoverageEngine engine;
  final TaskStore store;
  final DateTime Function() now;

  SayPhase _phase = SayPhase.idle;
  PulledTask? _task;
  String _heard = '';
  bool _disposed = false;

  SayPhase get phase => _phase;
  PulledTask? get task => _task;
  String get heard =>
      _phase == SayPhase.listening ? speech.transcript.value.trim() : _heard;

  Future<void> listen() async {
    if (_phase == SayPhase.listening || _phase == SayPhase.finding) return;
    _phase = SayPhase.listening;
    _task = null;
    _notify();
    speech.transcript.addListener(_notify);
    await speech.start();
  }

  Future<void> stop() async {
    if (_phase != SayPhase.listening) return;
    await speech.stop();
    speech.transcript.removeListener(_notify);
    _heard = speech.transcript.value.trim();
    if (_heard.isEmpty) {
      _phase = SayPhase.noTask;
      _notify();
      return;
    }
    _phase = SayPhase.finding;
    _notify();
    _task = await find(_heard);
    _phase = _task == null ? SayPhase.noTask : SayPhase.found;
    _notify();
  }

  Future<PulledTask?> find(String sentence) async {
    final at = now();
    try {
      final people = NameShortlist.build(
        directory: await store.people(),
        transcript: sentence,
        pickedEarlier: const [],
        recent: await store.recentPeople(),
      );
      final ask = TaskAsk(
        calendar: TaskCalendar(at),
        people: people,
        open: const [],
        newPart: sentence,
      );
      final result = await engine.check(sentence, const [], tasks: ask);
      final line = result.tasks.lines.firstOrNull;
      DiagLog.line(
        'FNSAYTASK heard="$sentence" lines=${result.tasks.lines.length} '
        'rejected=${result.tasks.rejected}',
      );
      if (line == null) return null;
      final task = TaskDesk.resolve(
        line: line,
        ask: ask,
        ref: 'T1',
        quote: line.quote,
        saidAtMs: null,
        now: at,
      );
      DiagLog.line(
        'FNSAYTASK task kind=${task.kind.name} who="${task.person ?? ''}" '
        'day=${TaskCalendar.iso(task.day)} time=${task.at ?? 'anytime'} '
        'checkThis=${task.checkThis} rawDay="${line.day}" rawTime="${line.time}"',
      );
      return task;
    } catch (e) {
      DiagLog.line('FNSAYTASK failed: $e');
      return null;
    }
  }

  Future<void> cancel() async {
    speech.transcript.removeListener(_notify);
    if (_phase == SayPhase.listening) await speech.stop();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    speech.transcript.removeListener(_notify);
    super.dispose();
  }
}
