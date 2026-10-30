import 'dart:async';

import 'package:flutter/foundation.dart';

import 'coverage_checklist.dart';
import 'coverage_engine.dart';
import 'diag_log.dart';
import 'directory_book.dart';
import 'entry_archive.dart';
import 'live_tasks.dart';
import 'model_config.dart';
import 'note_book.dart';
import 'note_models.dart';
import 'note_writers.dart';
import 'recording_control.dart';
import 'transcriber.dart';
import 'wav.dart';

enum RecordingPhase {
  idle,
  listening,
  paused,
  callPaused,
  finishing,
  done,
  discarded,
}

class LiveTopic {
  LiveTopic(this.topic) : item = topic.toChecklistItem();

  final Topic topic;
  final ChecklistItem item;
  int? atMs;
  DateTime? checkedAt;

  bool get covered => item.status == Coverage.covered;
  String? get quote => item.evidence;
}

class FollowUpTarget {
  const FollowUpTarget({required this.noteId, required this.positions});

  final String noteId;
  final Map<String, int> positions;
}

class NoteLock {
  const NoteLock({required this.name, this.businessId, this.personId});

  final String name;
  final int? businessId;
  final int? personId;
}

class RecordingSession extends ChangeNotifier {
  RecordingSession({
    required this.speech,
    required this.engine,
    required this.book,
    required this.list,
    this.writer = const NoNoteWriter(),
    this.readPulled = noPulledItems,
    this.lock,
    this.directory,
    this.followUp,
    this.completesTask,
    this.control,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now,
       topics = [for (final t in list?.topics ?? const <Topic>[]) LiveTopic(t)];

  final Transcriber speech;
  final CoverageEngine engine;
  final NoteBook book;
  final TalkingPointList? list;
  final NoteWriter writer;
  final PulledReader readPulled;
  final NoteLock? lock;
  final DirectoryBook? directory;
  final FollowUpTarget? followUp;
  final int? completesTask;
  final RecordingControl? control;
  final DateTime Function() _now;

  final List<LiveTopic> topics;
  final List<PulledItem> _pulled = [];
  final LiveTasks _tasks = LiveTasks();
  final List<Spoken> _sentences = [];
  final Stopwatch _elapsed = Stopwatch();

  static const Duration checkEvery = Duration(milliseconds: 250);
  static const Duration justNowFor = Duration(seconds: 6);
  static const int minNewChars = 12;

  RecordingPhase _phase = RecordingPhase.idle;
  Timer? _checkTimer;
  Timer? _clockTimer;
  bool _judging = false;
  bool _watching = false;
  String _checked = '';
  int _checks = 0;
  String? _matched;
  String? _savedNoteId;

  String? get lockedClient => lock?.name;

  RecordingPhase get phase => _phase;
  bool get hasList => list != null;
  bool get isPaused =>
      _phase == RecordingPhase.paused || _phase == RecordingPhase.callPaused;
  bool get isOpen => _phase == RecordingPhase.listening || isPaused;
  Duration get elapsed => _elapsed.elapsed;
  String? get matchedTopic => _matched;
  String? get savedNoteId => _savedNoteId;

  String get transcript => speech.transcript.value.trim();

  int get wordCount =>
      transcript.isEmpty ? 0 : transcript.split(RegExp(r'\s+')).length;

  String get currentLine {
    final partial = speech.partialText;
    if (partial.isNotEmpty) return partial;
    return _sentences.isEmpty ? '' : _sentences.last.text;
  }

  String get previousLine {
    if (speech.partialText.isNotEmpty) {
      return _sentences.isEmpty ? '' : _sentences.last.text;
    }
    return _sentences.length < 2 ? '' : _sentences[_sentences.length - 2].text;
  }

  List<PulledItem> get pulled => [
    for (final item in _pulled)
      if (!item.undone) item,
    for (final task in _tasks.tasks) LiveTasks.itemOf(task),
  ];

  int get taskCount => pulled.where((p) => p.kind.isTask).length;

  List<LiveTopic> get visibleTopics => [
    for (final t in topics)
      if (_inScope(t.topic.scope)) t,
  ];

  int get coveredCount => visibleTopics.where((t) => t.covered).length;

  LiveTopic? get justNow {
    LiveTopic? newest;
    for (final t in visibleTopics) {
      final at = t.checkedAt;
      if (at == null || _now().difference(at) > justNowFor) continue;
      if (newest == null || at.isAfter(newest.checkedAt!)) newest = t;
    }
    return newest;
  }

  String? get companyName =>
      pulled
          .where((p) => p.kind == PulledKind.company)
          .map((p) => p.title)
          .firstOrNull ??
      lockedClient;

  String? get contactName => pulled
      .where((p) => p.kind == PulledKind.contact)
      .map((p) => p.title)
      .firstOrNull;

  bool _inScope(TopicScope? scope) {
    if (scope == null) return true;
    final want = scope.name.trim().toLowerCase();
    final names = switch (scope.kind) {
      ScopeKind.person => [
        for (final p in pulled)
          if (p.kind == PulledKind.contact) p.title,
      ],
      ScopeKind.client => [
        ?lockedClient,
        for (final p in pulled)
          if (p.kind == PulledKind.company) p.title,
      ],
    };
    return names.any((n) => n.trim().toLowerCase() == want);
  }

  Future<void> start() async {
    if (_phase != RecordingPhase.idle) return;
    speech.transcript.addListener(_onTranscript);
    speech.onSentence = _onSentence;
    speech.paused.addListener(_onMicPaused);
    _phase = RecordingPhase.listening;
    notifyListeners();
    DiagLog.line(
      '=== NOTE START list=${list?.name ?? 'none'} '
      'topics=${topics.length} ===',
    );
    final phoneOnly = directory?.phoneCandidates();
    await engine.begin([for (final t in visibleTopics) t.item]);
    await _tasks.begin(
      book.archive.tasks,
      noteDay: _now(),
      phoneOnly: phoneOnly,
    );
    _watching = true;
    _elapsed
      ..reset()
      ..start();
    await control?.show(paused: false, elapsed: Duration.zero);
    await speech.start();
    _checkTimer = Timer.periodic(checkEvery, (_) => _tick());
    _clockTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => notifyListeners(),
    );
  }

  Future<void> pause() async {
    if (_phase != RecordingPhase.listening) return;
    _enterPause(RecordingPhase.paused);
    await speech.pause();
    DiagLog.line('FNNOTE paused at ${_elapsed.elapsedMilliseconds}ms');
  }

  Future<void> resume() async {
    if (!isPaused) return;
    _leavePause();
    await speech.resume();
    DiagLog.line('FNNOTE resumed');
  }

  void _enterPause(RecordingPhase why) {
    _elapsed.stop();
    _phase = why;
    notifyListeners();
    control?.show(paused: true, elapsed: _elapsed.elapsed);
  }

  void _leavePause() {
    _elapsed.start();
    _phase = RecordingPhase.listening;
    notifyListeners();
    control?.show(paused: false, elapsed: _elapsed.elapsed);
  }

  void _onMicPaused() {
    final micPaused = speech.paused.value;
    if (micPaused && _phase == RecordingPhase.listening) {
      _enterPause(RecordingPhase.callPaused);
      DiagLog.line(
        'FNNOTE paused for a call at '
        '${_elapsed.elapsedMilliseconds}ms',
      );
    } else if (!micPaused && _phase == RecordingPhase.callPaused) {
      _leavePause();
      DiagLog.line('FNNOTE call ended, resumed');
    }
  }

  void pickName(PulledItem item, String choice) {
    final at = _pulled.indexWhere((p) => p.id == item.id);
    if (at < 0) return;
    _pulled[at] = item.copyWith(title: choice, checkThis: false);
    notifyListeners();
  }

  void addPulled(List<PulledItem> items) {
    for (final item in items) {
      final at = _pulled.indexWhere((p) => p.id == item.id);
      if (at < 0) {
        _pulled.add(item);
      } else {
        _pulled[at] = item;
      }
    }
    if (items.isNotEmpty) notifyListeners();
  }

  Future<String?> finish() async {
    if (!isOpen) return null;
    _phase = RecordingPhase.finishing;
    notifyListeners();
    _stopTimers();
    _elapsed.stop();
    await speech.stop();
    await control?.hide();

    final pcm = speech.takePcm;
    if (pcm.isEmpty) {
      await _finalCheck();
      _phase = RecordingPhase.discarded;
      notifyListeners();
      DiagLog.line('=== NOTE END nothing recorded ===');
      return null;
    }
    final target = followUp;
    if (target != null) {
      final audio = await book.archive.saveFollowUp(
        noteId: target.noteId,
        pcm: pcm,
        sentences: List.of(_sentences),
        words: speech.words,
      );
      _savedNoteId = target.noteId;
      await _finalCheck();
      return _recordFollowUp(target, audio);
    }
    final noteId = await book.archive.saveRecording(
      pcm: pcm,
      sentences: List.of(_sentences),
      words: speech.words,
    );
    _savedNoteId = noteId;
    await _finalCheck();
    final tasks = await _saveTasks(noteId);
    final asked = visibleTopics;
    await book.saveRecorded(
      noteId: noteId,
      list: list,
      durationMs: (pcm.length / 2 / ModelConfig.sampleRate * 1000).round(),
      transcript: transcript,
      topics: [
        for (final t in asked)
          TopicResult(
            topicId: t.topic.id,
            name: t.topic.name,
            covered: t.covered,
            quote: t.quote,
            atMs: t.atMs,
          ),
      ],
      pulled: [
        if (lock?.businessId != null &&
            !_pulled.any((p) => p.kind == PulledKind.company))
          PulledItem(
            id: 'lock-$noteId',
            kind: PulledKind.company,
            title: lock!.name,
            detail: 'Recorded from its page',
          ),
        ..._pulled,
        ...tasks,
      ],
    );
    await _linkLock(noteId);
    final visit = completesTask;
    if (visit != null) {
      await book.completeVisit(visit, noteId);
      DiagLog.line('FNTASKDONE id=$visit how=visitRecorded note=$noteId');
    }
    DiagLog.line(
      'FNARCH saved note=$noteId '
      'audio=${pcm.length + wavHeaderBytes}B checks=$_checks '
      'covered=${asked.where((t) => t.covered).length}/${asked.length} '
      'pulled=${pulled.length}',
    );
    _phase = RecordingPhase.done;
    notifyListeners();
    DiagLog.line('=== NOTE END note=$noteId checks=$_checks ===');
    unawaited(_write(noteId));
    return noteId;
  }

  Future<void> _finalCheck() async {
    while (_judging) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    final sw = Stopwatch()..start();
    await _tick(force: true);
    await engine.end();
    _watching = false;
    _detach();
    DiagLog.line(
      'FNSTOP check ${sw.elapsedMilliseconds}ms '
      'engine=${engine.name} transcriptLen=${transcript.length}',
    );
    for (final t in visibleTopics) {
      DiagLog.line(
        'FNSTOP ${t.topic.name} covered=${t.covered} '
        'quote="${t.quote ?? ''}"',
      );
    }
    _tasks.logFinal();
  }

  Future<List<PulledItem>> _saveTasks(
    String noteId, {
    bool append = false,
  }) async {
    try {
      return await _tasks.save(
        book.archive.tasks,
        noteId,
        append: append,
        directory: book.archive.directory,
      );
    } catch (e) {
      DiagLog.line('FNTASK save failed note=$noteId: $e');
      return [for (final task in _tasks.tasks) LiveTasks.itemOf(task)];
    }
  }

  Future<String> _recordFollowUp(FollowUpTarget target, String audio) async {
    for (final t in visibleTopics) {
      final position = target.positions[t.topic.id];
      if (position == null || !t.covered) continue;
      await book.updateTopicHit(
        target.noteId,
        position,
        covered: true,
        quote: t.quote,
      );
      await book.setTopicCovered(target.noteId, position, null);
    }
    await book.appendTranscript(target.noteId, transcript);
    final tasks = await _saveTasks(target.noteId, append: true);
    final have = {
      for (final item
          in (await book.detail(target.noteId))?.pulled ?? const <PulledItem>[])
        item.id,
    };
    await book.addPulled(target.noteId, [
      for (final item in [..._pulled, ...tasks])
        if (!item.undone && !have.contains(item.id)) item,
    ]);
    DiagLog.line(
      'FNFOLLOWUP saved note=${target.noteId} file=$audio '
      'covered=${visibleTopics.where((t) => t.covered).length}/'
      '${visibleTopics.length} pulled=${pulled.length}',
    );
    _phase = RecordingPhase.done;
    notifyListeners();
    return target.noteId;
  }

  Future<void> _linkLock(String noteId) async {
    final locked = lock;
    if (locked == null) return;
    try {
      final store = book.archive.directory;
      if (locked.personId != null) {
        await store.linkNote(noteId, personId: locked.personId);
      }
      final businessId = locked.businessId;
      if (businessId != null) {
        await store.linkNote(noteId, businessId: businessId);
        unawaited(directory?.visitedAt(businessId));
      }
    } catch (e) {
      DiagLog.line('FNPEOPLE lock link failed note=$noteId: $e');
    }
  }

  Future<void> _write(String noteId) async {
    try {
      await writer.write(book, noteId, title: lockedClient);
    } catch (e) {
      DiagLog.line('FNWRITE failed note=$noteId: $e');
      await book.writeSummary(noteId);
    }
  }

  Future<void> discard() async {
    if (_phase == RecordingPhase.done || _phase == RecordingPhase.discarded) {
      return;
    }
    _phase = RecordingPhase.discarded;
    _stopTimers();
    _elapsed.stop();
    _watching = false;
    await speech.stop();
    await control?.hide();
    await engine.end();
    _detach();
    notifyListeners();
    DiagLog.line(
      '=== NOTE DISCARDED after ${_elapsed.elapsedMilliseconds}ms ===',
    );
  }

  void _stopTimers() {
    _checkTimer?.cancel();
    _checkTimer = null;
    _clockTimer?.cancel();
    _clockTimer = null;
  }

  void _detach() {
    speech.paused.removeListener(_onMicPaused);
    speech.transcript.removeListener(_onTranscript);
    speech.onSentence = null;
  }

  void _onTranscript() => notifyListeners();

  void _onSentence(String sentence, double atSec) {
    _sentences.add(Spoken(atSec: atSec, text: sentence));
    _tasks.sentenceEnded(
      _elapsed.elapsedMilliseconds,
      committedChars: speech.committedText.length,
    );
  }

  Future<void> _tick({bool force = false}) async {
    if (_judging || !_watching) return;
    final asked = [for (final t in visibleTopics) t.item];
    final full = transcript;
    if (full.isEmpty) return;
    final committed = speech.committedText;
    final ask = _tasks.ask(committed);
    if (asked.isEmpty && ask == null) return;
    if (!force && ask == null) {
      if (full == _checked) return;
      if (_delta(full).trim().length < minNewChars) return;
    }
    _judging = true;
    _checked = full;
    final sentences = _tasks.sentences;
    try {
      final result = await engine.check(
        full,
        asked,
        tasks: ask,
        sentenceEnds: _tasks.sentenceEnds,
      );
      _checks++;
      final landedAt = _elapsed.elapsedMilliseconds;
      final checklist = CoverageChecklist(
        id: list?.id ?? 'none',
        name: list?.name ?? 'No list',
        items: [for (final t in topics) t.item],
      );
      for (final applied in applyCheck(checklist, result.hits, full)) {
        final live = topics.firstWhere((t) => t.item == applied.item);
        final quote = live.quote ?? '';
        live.atMs = speech.spokenAtMs(quote) ?? live.atMs;
        switch (applied.change) {
          case Change.checked:
            live.checkedAt = _now();
            _matched = live.topic.name;
            final spoken = live.atMs;
            DiagLog.line(
              'FNSPEECHLAG ${live.topic.name} '
              '${spoken == null ? '?' : landedAt - spoken}ms '
              'spokenAt=${spoken}ms tickAt=${landedAt}ms quote="$quote"',
            );
          case Change.requoted:
            DiagLog.line(
              'FNREQUOTE live ${live.topic.name} '
              'was="${applied.was}" now="$quote" tickAt=${landedAt}ms',
            );
          case Change.snapped:
            DiagLog.line(
              'FNSNAP ${live.topic.name} "${applied.was}" -> "$quote"',
            );
        }
      }
      if (ask != null) {
        _tasks.apply(
          result.tasks,
          ask,
          sentences: sentences,
          committedChars: committed.length,
          landedAt: landedAt,
          spokenAtMs: speech.spokenAtMs,
          now: _now(),
        );
      }
      addPulled(readPulled(result));
      notifyListeners();
    } catch (e) {
      DiagLog.line('FNCHECK failed: $e');
    } finally {
      _judging = false;
    }
  }

  String _delta(String full) {
    if (_checked.isEmpty) return full;
    if (full.startsWith(_checked)) return full.substring(_checked.length);
    final overlap = _checked.length > 40
        ? _checked.substring(_checked.length - 40)
        : _checked;
    final at = full.lastIndexOf(overlap);
    if (at >= 0) return full.substring(at + overlap.length);
    return full.length > 120 ? full.substring(full.length - 120) : full;
  }

  bool _disposed = false;

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _stopTimers();
    _detach();
    _tasks.dispose();
    super.dispose();
  }
}
