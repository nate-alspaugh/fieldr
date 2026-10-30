import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import 'checklist_store.dart';
import 'coverage_checklist.dart';
import 'coverage_engine.dart';
import 'design_parts.dart';
import 'design_tokens.dart';
import 'engine_choice.dart';
import 'entry_archive.dart';
import 'judge_model.dart';
import 'lab.dart';
import 'model_config.dart';
import 'diag_log.dart';
import 'people.dart';
import 'recording_control.dart';
import 'sherpa_transcriber.dart';
import 'task_calendar.dart';
import 'tasks.dart';
import 'transcriber.dart';
import 'wav.dart';

class EntryScreen extends StatefulWidget {
  const EntryScreen({super.key});

  @override
  State<EntryScreen> createState() => _EntryScreenState();
}

enum _Phase { idle, preparing, ready, recording }

class _EntryScreenState extends State<EntryScreen> {
  final Transcriber _asr = SherpaTranscriber();
  final JudgeModel _model = JudgeModel();
  late final CoverageEngine _engine = buildEngine(_model);
  final ChecklistStore _store = ChecklistStore();
  late final RecordingControl _control =
      RecordingControl(onStopTapped: _onStopTapped);

  CoverageChecklist? _checklist;
  final Map<ChecklistItem, TextEditingController> _labelControllers = {};
  final Map<ChecklistItem, TextEditingController> _criteriaControllers = {};
  final Map<ChecklistItem, TextEditingController> _examplesControllers = {};

  _Phase _phase = _Phase.idle;
  String _status = 'Tap Set up to download the models. One time, then offline.';

  final List<Spoken> _spoken = [];
  final List<_Snapshot> _snapshots = [];

  final PulledSoFar _pulled = PulledSoFar();
  final List<int> _sentenceEndMs = [];
  List<PulledTask> _book = const [];
  List<Person> _directory = const [];
  List<String> _recentPeople = const [];
  TaskCalendar _calendar = TaskCalendar(DateTime.now());
  int _taskedSentences = 0;
  int _taskedChars = 0;
  int _nextRef = 1;

  Timer? _judgeTimer;
  bool _judging = false;
  bool _watching = false;
  String _checked = '';
  int _judged = 0;
  int? _lastJudgeMs;
  int? _lastLagMs;
  final Stopwatch _clock = Stopwatch();
  int _clockLeadMs = 0;

  static const Duration _judgeInterval = Duration(milliseconds: 250);
  static const int _macReplays = int.fromEnvironment('FN_MAC_REPLAYS');
  static const int _minJudgeChars = 12;
  static const int _bookShown = 8;
  static const int _openShown = 12;

  bool _replaying = false;
  bool _finalising = false;
  int? _finalMs;

  @override
  void initState() {
    super.initState();
    _asr.transcript.addListener(_onTranscript);
    _asr.paused.addListener(_onPausedChanged);
    _asr.onSentence = _rememberSentence;
    _asr.onFirstMicAudio = _zeroClockAtMic;
    _load();
  }

  @override
  void dispose() {
    _judgeTimer?.cancel();
    _asr.onSentence = null;
    _asr.onFirstMicAudio = null;
    _asr.transcript.removeListener(_onTranscript);
    _asr.paused.removeListener(_onPausedChanged);
    _control.hide();
    _control.dispose();
    _asr.dispose();
    _model.dispose();
    _pulled.dispose();
    for (final c in _labelControllers.values) {
      c.dispose();
    }
    for (final c in _criteriaControllers.values) {
      c.dispose();
    }
    for (final c in _examplesControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final list = await _store.load();
    if (!mounted) return;
    setState(() => _checklist = list);
    if (Platform.isMacOS && _macReplays > 0) await _runMacReplays();
  }

  Future<void> _runMacReplays() async {
    await _prepare();
    if (_phase != _Phase.ready) {
      DiagLog.line('=== MAC REPLAYS ABORTED status="$_status" ===');
      exit(1);
    }
    final archive = await EntryArchive.forApp();
    final imported = await archive.importLastEntry();
    final notes = await archive.notes();
    final note = notes.where((n) => n.id == imported.noteId).firstOrNull;
    if (note == null) {
      DiagLog.line('=== MAC REPLAYS ABORTED no imported last-entry.wav ===');
      exit(1);
    }
    DiagLog.line('=== MAC REPLAYS note=${note.id} sha256=${note.audioSha256} '
        'import=${imported.outcome.name} notes=${notes.length} ===');
    for (var i = 0; i < _macReplays; i++) {
      await _replay(note);
    }
    DiagLog.line('=== MAC REPLAYS DONE count=$_macReplays ===');
    exit(0);
  }

  void _onTranscript() {
    if (!mounted) return;
    if (_phase == _Phase.recording || _replaying) setState(() {});
  }

  TextEditingController _labelFor(ChecklistItem item) =>
      _labelControllers.putIfAbsent(
          item, () => TextEditingController(text: item.label));

  TextEditingController _criteriaFor(ChecklistItem item) =>
      _criteriaControllers.putIfAbsent(
          item, () => TextEditingController(text: item.criteria));

  TextEditingController _examplesFor(ChecklistItem item) =>
      _examplesControllers.putIfAbsent(
          item, () => TextEditingController(text: item.examples));

  Future<void> _prepare() async {
    setState(() {
      _phase = _Phase.preparing;
      _status = 'Setting up…';
    });
    try {
      final mic = Platform.isMacOS
          ? PermissionStatus.granted
          : await Permission.microphone.request();
      if (!mic.isGranted) {
        setState(() {
          _phase = _Phase.idle;
          _status = 'Microphone permission denied.';
        });
        return;
      }
      if (Platform.isAndroid) await Permission.notification.request();
      if (!await _asr.init(onDownload: _onDownload)) {
        setState(() {
          _phase = _Phase.idle;
          _status = 'Speech recognition failed to load.';
        });
        return;
      }
      await _model.ensureReady(onDownload: _onDownload);
      setState(() {
        _phase = _Phase.ready;
        _status = 'Ready. Works offline from here on.';
      });
      final checklist = _checklist;
      if (Lab.enabled && checklist != null) await Lab.run(_engine, checklist);
    } catch (e) {
      setState(() {
        _phase = _Phase.idle;
        _status = 'Setup failed: $e';
      });
    }
  }

  void _onDownload(String what, int percent) {
    if (!mounted) return;
    setState(() => _status = 'Downloading $what… $percent%');
  }

  void _resetEntry(CoverageChecklist checklist) {
    _spoken.clear();
    _snapshots.clear();
    _sentenceEndMs.clear();
    _pulled.clear();
    _taskedSentences = 0;
    _taskedChars = 0;
    _checked = '';
    _clockLeadMs = 0;
    checklist.clear();
  }

  Future<void> _beginWatching(
    CoverageChecklist checklist, {
    DateTime? noteDay,
  }) async {
    final sw = Stopwatch()..start();
    await _engine.begin(checklist.items);
    _calendar = TaskCalendar(noteDay ?? DateTime.now());
    try {
      final archive = await EntryArchive.forApp();
      _directory = await archive.tasks.people();
      _book = await archive.tasks
          .openTasks(today: _calendar.today, now: DateTime.now());
      _recentPeople = await archive.tasks.recentPeople();
    } catch (e) {
      DiagLog.line('FNTASK book failed: $e');
      _directory = const [];
      _book = const [];
      _recentPeople = const [];
    }
    _nextRef = _book.length + 1;
    _watching = true;
    DiagLog.line('FNENGINE begin engine=${_engine.name} '
        '${sw.elapsedMilliseconds}ms');
    DiagLog.line('FNCAL today=${TaskCalendar.iso(_calendar.today)} '
        'people=${_directory.length} openTasks=${_book.length} '
        '${[for (final t in _book) t.promptLine]}');
  }

  Future<void> _start() async {
    final checklist = _checklist;
    if (checklist == null) return;
    await _store.save(checklist);
    _resetEntry(checklist);
    setState(() {
      _judged = 0;
      _lastJudgeMs = null;
      _lastLagMs = null;
      _finalMs = null;
      _phase = _Phase.recording;
      _status = 'Listening. Talk through the visit.';
    });
    DiagLog.line('=== ENTRY START items=${checklist.pending.length} ===');
    await _beginWatching(checklist);
    _clock
      ..reset()
      ..start();
    await _control.show(paused: false, elapsed: Duration.zero);
    await _asr.start();
    _judgeTimer?.cancel();
    _judgeTimer = Timer.periodic(_judgeInterval, (_) => _tick());
  }

  void _zeroClockAtMic(int bufferMs) {
    _clock
      ..reset()
      ..start();
    _clockLeadMs = bufferMs;
    DiagLog.line('FNCLOCK zeroed at first mic audio lead=${bufferMs}ms');
  }

  int get _nowMs => _clock.elapsedMilliseconds + _clockLeadMs;

  void _onStopTapped() {
    if (_phase == _Phase.recording && _judgeTimer != null) _stop();
  }

  void _onPausedChanged() {
    if (_phase != _Phase.recording) return;
    final paused = _asr.paused.value;
    _control.show(
      paused: paused,
      elapsed: Duration(milliseconds: (_asr.audioSeconds * 1000).round()),
    );
    if (!mounted) return;
    setState(() => _status = paused
        ? 'Paused for a call. Picks up the same note when it ends.'
        : 'Listening. Talk through the visit.');
  }

  Future<void> _stop() async {
    if (_finalising) return;
    setState(() => _finalising = true);
    _judgeTimer?.cancel();
    _judgeTimer = null;
    await _asr.stop();
    await _control.hide();
    final noteId = await _saveRecording();
    await _finishEntry();
    final checklist = _checklist;
    if (noteId != null) await _saveTasks(noteId);
    if (!mounted) return;
    setState(() => _phase = _Phase.ready);
    DiagLog.line('=== ENTRY END judged=$_judged '
        'covered=${checklist?.coveredCount} ===');
  }

  Future<String?> _saveRecording() async {
    final pcm = _asr.takePcm;
    if (pcm.isEmpty) return null;
    final words = _asr.words;
    try {
      final archive = await EntryArchive.forApp();
      final noteId = await archive.saveRecording(
        pcm: pcm,
        sentences: List.of(_spoken),
        words: words,
      );
      DiagLog.line('FNARCH saved note=$noteId '
          'audio=${pcm.length + wavHeaderBytes}B '
          '${(pcm.length / 2 / ModelConfig.sampleRate).toStringAsFixed(1)}s '
          'sentences=${_spoken.length} words=${words.length}');
      return noteId;
    } catch (e) {
      DiagLog.line('FNARCH save failed: $e');
      return null;
    }
  }

  Future<void> _saveTasks(String noteId) async {
    if (_pulled.count == 0) return;
    try {
      final archive = await EntryArchive.forApp();
      await archive.tasks.saveNote(noteId, _pulled.tasks);
      for (final task in _pulled.tasks) {
        DiagLog.line('FNTASKSAVED ${task.ref} id=${task.id} '
            'notes=${await archive.tasks.sourceNotes(task.id!)}');
      }
    } catch (e) {
      DiagLog.line('FNTASK save failed note=$noteId: $e');
    }
  }

  Future<void> _finishEntry() async {
    final checklist = _checklist;
    while (_judging) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    if (mounted) {
      setState(() {
        _finalising = true;
        _status = 'Reading the whole thing back…';
      });
    }
    final sw = Stopwatch()..start();
    await _tick(force: true);
    sw.stop();
    await _engine.end();
    _watching = false;
    _clock.stop();
    if (checklist == null || !mounted) return;
    final transcript = _asr.transcript.value.trim();
    setState(() {
      _finalMs = sw.elapsedMilliseconds;
      for (final applied in applyCheck(checklist, const [], transcript)) {
        _logApplied(applied, _nowMs);
      }
      for (final item in checklist.items) {
        item.confirmed = true;
      }
      _finalising = false;
      _status = checklist.missed.isEmpty
          ? 'Everything covered.'
          : 'Still missing: '
              '${checklist.missed.map((i) => i.label).join(', ')}';
    });
    DiagLog.line('FNSTOP check ${sw.elapsedMilliseconds}ms '
        'engine=${_engine.name} transcriptLen=${transcript.length}');
    for (final item in checklist.items) {
      DiagLog.line('FNSTOP ${item.label} '
          'covered=${item.status == Coverage.covered} '
          'quote="${item.evidence ?? ''}"');
    }
    DiagLog.line('FNTASKS final count=${_pulled.count}');
    for (final task in _pulled.tasks) {
      DiagLog.line('FNTASKFINAL ${_describe(task)}');
    }
  }

  void _rememberSentence(String sentence, double atSec) {
    _spoken.add(Spoken(atSec: atSec, text: sentence));
    _sentenceEndMs.add(_nowMs);
  }

  TaskAsk? _taskAsk() {
    if (_spoken.length <= _taskedSentences) return null;
    final committed = _asr.committedText;
    if (committed.length <= _taskedChars) return null;
    final newPart = committed.substring(_taskedChars).trim();
    if (newPart.isEmpty) return null;
    final people = NameShortlist.build(
      directory: _directory,
      transcript: committed,
      pickedEarlier: [
        for (final t in _pulled.tasks)
          if (t.person != null) t.person!,
      ],
      recent: _recentPeople,
    );
    final names = {for (final p in people) p.name};
    final fromBook = [
      for (final t in _book.reversed)
        if (!_pulled.tasks.contains(t) &&
            (t.person == null || names.contains(t.person)))
          t,
    ].take(_bookShown).toList().reversed;
    final open = [...fromBook, ..._pulled.tasks];
    return TaskAsk(
      calendar: _calendar,
      people: people,
      open: open.length > _openShown
          ? open.sublist(open.length - _openShown)
          : open,
      newPart: newPart,
    );
  }

  void _applyTasks(TaskReply reply, TaskAsk ask, int landedAt, int sentences) {
    final endedAt = _sentenceEndMs[sentences - 1];
    String timing(String quote) {
      final said = _asr.spokenAtMs(quote);
      return 'sentenceEndAt=${endedAt}ms shownAt=${landedAt}ms '
          'afterSentence=${landedAt - endedAt}ms'
          '${said == null ? '' : ' saidAt=${said}ms afterSpeech=${landedAt - said}ms'}';
    }

    for (final line in reply.lines) {
      final task = TaskDesk.resolve(
        line: line,
        ask: ask,
        ref: 'T${_nextRef++}',
        quote: line.quote,
        saidAtMs: _asr.spokenAtMs(line.quote),
        now: DateTime.now(),
      );
      _pulled.add(task);
      DiagLog.line('FNTASK new ${_describe(task)} ${timing(line.quote)} '
          'rawDay="${line.day}" rawTime="${line.time}" '
          'rawPerson="${line.person}" rawKind="${line.kind}" '
          'rawChannel="${line.channel}"');
    }
    for (final same in reply.same) {
      final task = ask.open.where((t) => t.ref == same.ref).firstOrNull;
      if (task == null) {
        DiagLog.line('FNTASK rejected unknown ${same.ref} quote="${same.quote}"');
        continue;
      }
      _pulled.merged(
        task,
        TaskSource(quote: same.quote, saidAtMs: _asr.spokenAtMs(same.quote)),
      );
      DiagLog.line('FNTASK same ${task.ref} id=${task.id} '
          'quote="${same.quote}" ${timing(same.quote)}');
    }
    for (final why in reply.rejected) {
      DiagLog.line('FNTASK rejected $why');
    }
  }

  static String _describe(PulledTask t) => '${t.ref} id=${t.id} '
      'kind=${t.kind.name} checkOnIt=${t.checkOnIt} '
      'who="${t.person ?? ''}" personId=${t.personId} '
      'day=${TaskCalendar.iso(t.day)} bucket=${t.bucket.name} '
      'time=${t.at ?? 'anytime'} channel=${t.channel?.name ?? '-'} '
      'channelWhy="${t.channelWhy}" what="${t.what}" why="${t.why}" '
      'checkThis=${t.checkThis} '
      'quotes=${[for (final s in t.sources) '"${s.quote}"@${s.saidAtMs}']}';

  void _note(String text) {
    if (_snapshots.isNotEmpty && _snapshots.last.text == text) return;
    _snapshots.add(_Snapshot(_nowMs, text));
  }

  int? _firstSeen(String quote) {
    final needle = Quotes.flatten(quote);
    if (needle.length < 4) return null;
    for (final snap in _snapshots) {
      if (Quotes.flatten(snap.text).contains(needle)) {
        return snap.atMs;
      }
    }
    return null;
  }

  Future<void> _tick({bool force = false}) async {
    if (_judging) return;
    final checklist = _checklist;
    if (checklist == null || !_watching) return;
    final items = [
      for (final item in checklist.items)
        if (!item.isBlank) item,
    ];

    final full = _asr.transcript.value.trim();
    _note(full);
    if (full.isEmpty) return;
    final ask = _taskAsk();
    if (items.isEmpty && ask == null) return;
    if (!force && ask == null) {
      if (full == _checked) return;
      if (_delta(full).trim().length < _minJudgeChars) return;
    }

    _judging = true;
    _checked = full;
    final sentences = _spoken.length;
    final committedChars = _asr.committedText.length;
    try {
      final result = await _engine.check(full, items, tasks: ask);
      _judged++;
      if (ask != null) {
        _taskedSentences = sentences;
        _taskedChars = committedChars;
      }
      if (!mounted) return;
      final landedAt = _nowMs;
      setState(() {
        if (result.millis > 0) _lastJudgeMs = result.millis;
        for (final applied in applyCheck(checklist, result.hits, full)) {
          _logApplied(applied, landedAt);
        }
        if (ask != null) _applyTasks(result.tasks, ask, landedAt, sentences);
      });
    } catch (e) {
      DiagLog.line('FNCHECK failed: $e');
    } finally {
      _judging = false;
    }
  }

  void _logApplied(Applied applied, int landedAt) {
    final item = applied.item;
    final quote = item.evidence ?? '';
    switch (applied.change) {
      case Change.requoted:
        DiagLog.line('FNREQUOTE live ${item.label} '
            'was="${applied.was}" now="$quote" tickAt=${landedAt}ms');
      case Change.snapped:
        DiagLog.line('FNSNAP ${item.label} "${applied.was}" -> "$quote"');
      case Change.checked:
        final said = _firstSeen(quote);
        if (said != null) {
          _lastLagMs = landedAt - said;
          DiagLog.line('FNLAG ${item.label} ${landedAt - said}ms '
              'saidAt=${said}ms tickAt=${landedAt}ms quote="$quote"');
        }
        final spoken = _asr.spokenAtMs(quote);
        if (spoken != null) {
          DiagLog.line('FNSPEECHLAG ${item.label} ${landedAt - spoken}ms '
              'spokenAt=${spoken}ms tickAt=${landedAt}ms quote="$quote"');
        }
    }
  }

  String _delta(String full) {
    if (_checked.isEmpty) return full;
    if (full.startsWith(_checked)) return full.substring(_checked.length);
    final overlap =
        _checked.length > 40 ? _checked.substring(_checked.length - 40) : _checked;
    final at = full.lastIndexOf(overlap);
    if (at >= 0) return full.substring(at + overlap.length);
    return full.length > 120 ? full.substring(full.length - 120) : full;
  }

  Future<void> _replay([Note? chosen]) async {
    final checklist = _checklist;
    if (checklist == null || _replaying) return;
    final EntryArchive archive;
    final List<Note> notes;
    try {
      archive = await EntryArchive.forApp();
      notes = chosen == null ? await archive.notes() : [chosen];
    } catch (e) {
      DiagLog.line('FNARCH notes failed: $e');
      setState(() => _status = 'Saved notes could not be read.');
      return;
    }
    if (!mounted) return;
    if (notes.isEmpty) {
      setState(() => _status = 'No saved recording to replay yet.');
      return;
    }
    final note = chosen ?? await _pickNote(notes);
    if (note == null || !mounted || _replaying) return;
    final Uint8List pcm;
    try {
      pcm = await archive.audioPcm(note);
    } catch (e) {
      DiagLog.line('FNARCH replay read failed note=${note.id}: $e');
      setState(() => _status = 'That note could not be read.');
      return;
    }
    if (!mounted) return;
    if (pcm.isEmpty) {
      setState(() => _status = 'That note has no audio to replay.');
      return;
    }
    final seconds = pcm.length / 2 / ModelConfig.sampleRate;
    _resetEntry(checklist);
    setState(() {
      _replaying = true;
      _judged = 0;
      _lastJudgeMs = null;
      _lastLagMs = null;
      _finalMs = null;
      _status = 'Replaying ${seconds.toStringAsFixed(1)}s of saved audio…';
    });
    DiagLog.line('=== REPLAY START audio=${seconds.toStringAsFixed(1)}s '
        'engine=${_engine.name} '
        'note=${note.id} sha256=${note.audioSha256} ===');
    await _beginWatching(checklist, noteDay: note.createdAt);
    _clock
      ..reset()
      ..start();
    _judgeTimer?.cancel();
    _judgeTimer = Timer.periodic(_judgeInterval, (_) => _tick());
    await _asr.streamPcm(pcm);
    _judgeTimer?.cancel();
    _judgeTimer = null;
    await _asr.stop();
    await _finishEntry();
    await _saveTasks(note.id);
    if (!mounted) return;
    setState(() => _replaying = false);
    DiagLog.line('=== REPLAY END judged=$_judged '
        'covered=${checklist.coveredCount} ===');
  }

  Future<Note?> _pickNote(List<Note> notes) {
    final t = Tokens.of(context);
    return showModalBottomSheet<Note>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: t.scrim,
      builder: (sheetContext) => _NotePicker(
        notes: notes,
        onPick: (note) => Navigator.of(sheetContext).pop(note),
      ),
    );
  }

  void _addItem() {
    final checklist = _checklist;
    if (checklist == null) return;
    setState(() => checklist.items.add(ChecklistItem(label: '', criteria: '')));
  }

  bool get _editable =>
      _phase != _Phase.recording && !_replaying && !_finalising;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final checklist = _checklist;
    return Scaffold(
      appBar: AppBar(
        title: const Text('fieldr'),
        titleSpacing: t.s16,
        actions: [
          if (_lastJudgeMs != null)
            Center(
              child: Text(_timing(), style: t.meta, textAlign: TextAlign.right),
            ),
          SizedBox(width: t.s16),
        ],
        bottom: PreferredSize(
          preferredSize: Size.fromHeight(t.hairline),
          child: SizedBox(
            height: t.hairline,
            width: double.infinity,
            child: ColoredBox(color: t.line),
          ),
        ),
      ),
      body: checklist == null
          ? const Center(child: CircularProgressIndicator())
          : SafeArea(
              child: Column(
                children: [
                  Expanded(
                    child: ListView(
                      padding: EdgeInsets.all(t.gutter),
                      children: [
                        const MicroLabel('topic coverage'),
                        SizedBox(height: t.labelGap),
                        for (final item in checklist.items) _itemCard(item),
                        if (_editable)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: GhostTap(
                              icon: Icons.add,
                              label: 'add something',
                              onPressed: _addItem,
                            ),
                          ),
                        if (_pulled.count > 0) _pulledSoFar(),
                        if (_phase == _Phase.recording || _replaying)
                          _liveWell(),
                      ],
                    ),
                  ),
                  _actionBar(),
                ],
              ),
            ),
    );
  }

  String _timing() => [
        '${_lastJudgeMs}ms',
        if (_lastLagMs != null) 'lag ${_lastLagMs}ms',
        if (_finalMs != null) 'stop ${_finalMs}ms',
      ].join('\n');

  Widget _itemCard(ChecklistItem item) {
    final t = Tokens.of(context);
    final ticked = item.status == Coverage.covered;
    final provisional = ticked && !item.confirmed;
    return Padding(
      padding: EdgeInsets.only(bottom: t.s12),
      child: Plane(
        fill: t.surface,
        radius: BorderRadius.circular(t.rLg),
        shadows: provisional ? t.e2 : t.e3,
        rim: t.rimAlpha,
        duration: t.standard,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Pressable(
              onPressed: _editable ? () => _openSheet(item) : null,
              builder: (context, pressed) => Padding(
                padding: EdgeInsets.fromLTRB(t.s16, t.s12, t.s12, t.s12),
                child: Row(
                  children: [
                    Jewel(
                      family: ticked ? t.affirmative : t.neutral,
                      label: ticked ? 'covered' : 'not covered yet',
                    ),
                    SizedBox(width: t.s12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          AnimatedDefaultTextStyle(
                            duration: motion(context, t.standard),
                            curve: t.curve,
                            style: t.identity.copyWith(
                              color: provisional ? t.ink2 : t.ink,
                            ),
                            child: Text(
                              item.label.trim().isEmpty
                                  ? 'Untitled topic'
                                  : item.label,
                            ),
                          ),
                          if (item.criteria.trim().isNotEmpty)
                            Text(
                              item.criteria,
                              style: t.caption,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                        ],
                      ),
                    ),
                    if (_editable)
                      Icon(Icons.chevron_right, size: 18, color: t.faint),
                  ],
                ),
              ),
            ),
            if (ticked && item.evidence != null)
              _evidenceBand(item, provisional),
          ],
        ),
      ),
    );
  }

  Future<void> _openSheet(ChecklistItem item) async {
    final t = Tokens.of(context);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: t.scrim,
      builder: (sheetContext) => _TopicSheet(
        item: item,
        label: _labelFor(item),
        criteria: _criteriaFor(item),
        examples: _examplesFor(item),
        onRemove: () {
          Navigator.of(sheetContext).pop();
          _removeWithUndo(item);
        },
      ),
    );
    if (mounted) setState(() {});
  }

  void _removeWithUndo(ChecklistItem item) {
    final checklist = _checklist;
    if (checklist == null) return;
    final at = checklist.items.indexOf(item);
    if (at < 0) return;
    setState(() => checklist.items.removeAt(at));
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text('Removed ${item.label}'),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () =>
                setState(() => checklist.items.insert(at, item)),
          ),
        ),
      );
  }

  Widget _evidenceBand(ChecklistItem item, bool provisional) {
    final t = Tokens.of(context);
    return Plane(
      fill: t.band,
      radius: BorderRadius.vertical(bottom: Radius.circular(t.rLg)),
      shadows: t.e0,
      duration: t.standard,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: t.hairline,
            width: double.infinity,
            child: ColoredBox(color: t.line),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(t.s16, t.s12, t.s16, t.s16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                MicroLabel(provisional ? 'heard' : 'quoted'),
                SizedBox(height: t.labelGap),
                AnimatedDefaultTextStyle(
                  duration: motion(context, t.standard),
                  curve: t.curve,
                  style: t.data
                      .copyWith(color: provisional ? t.muted : t.ink2),
                  child: Text('"${item.evidence}"'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _pulledSoFar() {
    final t = Tokens.of(context);
    return Padding(
      padding: EdgeInsets.only(top: t.s12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MicroLabel('pulled so far · ${_pulled.count}'),
          SizedBox(height: t.labelGap),
          for (final task in _pulled.tasks) _pulledRow(task),
        ],
      ),
    );
  }

  Widget _pulledRow(PulledTask task) {
    final t = Tokens.of(context);
    final when = [
      TaskCalendar.label(task.day),
      task.at?.toString() ?? 'Anytime',
      if (task.channel != null) task.channel!.name,
      if (task.checkThis) 'check this',
    ].join(' · ');
    return Padding(
      padding: EdgeInsets.only(bottom: t.s8),
      child: Plane(
        fill: t.surface,
        radius: BorderRadius.circular(t.rLg),
        shadows: t.e2,
        rim: t.rimAlpha,
        padding: EdgeInsets.fromLTRB(t.s16, t.s12, t.s16, t.s12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              [
                if (task.checkOnIt) 'Check on',
                task.kind.label,
                if (task.person != null) task.person!,
              ].join(' · '),
              style: t.bodyStrong,
            ),
            Text(task.what, style: t.body),
            Text(when, style: t.caption),
            SizedBox(height: t.s8),
            Text(
              '"${task.sources.last.quote}"',
              style: t.data.copyWith(color: t.ink2),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  Widget _liveWell() {
    final t = Tokens.of(context);
    final live = _asr.transcript.value.trim();
    return Padding(
      padding: EdgeInsets.only(top: t.s12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const MicroLabel('what i am hearing'),
          SizedBox(height: t.labelGap),
          Well(
            dotField: live.isEmpty,
            child: live.isEmpty
                ? SizedBox(
                    height: 96,
                    child: Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.graphic_eq, size: 40, color: t.faint),
                          SizedBox(height: t.s8),
                          Text('listening', style: t.secondary),
                        ],
                      ),
                    ),
                  )
                : Text(live, style: t.body),
          ),
        ],
      ),
    );
  }

  Widget _actionBar() {
    final t = Tokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: t.hairline,
          width: double.infinity,
          child: ColoredBox(color: t.line),
        ),
        Padding(
          padding: EdgeInsets.all(t.gutter),
          child: Column(
            children: [
              Text(_status, textAlign: TextAlign.center, style: t.secondary),
              SizedBox(height: t.s12),
              _button(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _button() {
    if (_finalising) {
      return const PrimaryButton(label: 'Reading it back', onPressed: null);
    }
    switch (_phase) {
      case _Phase.idle:
        return PrimaryButton(label: 'Set up', onPressed: _prepare);
      case _Phase.preparing:
        return const PrimaryButton(label: 'Setting up', onPressed: null);
      case _Phase.ready:
        return Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            PrimaryButton(
              label: 'Record',
              icon: Icons.mic,
              onPressed: _replaying ? null : _start,
            ),
            SizedBox(width: Tokens.of(context).s12),
            SecondaryButton(
              label: 'Replay',
              icon: Icons.replay,
              onPressed: _replaying ? null : _replay,
            ),
          ],
        );
      case _Phase.recording:
        return PrimaryButton(
          label: 'Stop',
          icon: Icons.stop,
          onPressed: _stop,
        );
    }
  }
}

class _NotePicker extends StatelessWidget {
  const _NotePicker({required this.notes, required this.onPick});

  final List<Note> notes;
  final ValueChanged<Note> onPick;

  static String _two(int n) => n.toString().padLeft(2, '0');

  static String _when(DateTime at) =>
      '${at.year}-${_two(at.month)}-${_two(at.day)} '
      '${_two(at.hour)}:${_two(at.minute)}';

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Plane(
      fill: t.surface,
      radius: BorderRadius.vertical(top: Radius.circular(t.r2Xl)),
      shadows: t.e4,
      rim: t.rimAlpha,
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.7,
          ),
          child: Padding(
            padding: EdgeInsets.fromLTRB(t.s20, t.s20, t.s20, t.s12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const MicroLabel('replay a saved note'),
                SizedBox(height: t.labelGap),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final note in notes) _row(t, note),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _row(Tokens t, Note note) => Pressable(
        onPressed: () => onPick(note),
        builder: (context, pressed) => SizedBox(
          height: t.tapTarget + t.s12,
          child: Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(note.title, style: t.bodyStrong),
                    Text(
                      '${_when(note.createdAt)} · '
                      '${note.audioSeconds.toStringAsFixed(1)}s',
                      style: t.caption,
                    ),
                  ],
                ),
              ),
              Icon(Icons.replay, size: 18, color: t.faint),
            ],
          ),
        ),
      );
}

class _Snapshot {
  const _Snapshot(this.atMs, this.text);

  final int atMs;
  final String text;
}

class _TopicSheet extends StatefulWidget {
  const _TopicSheet({
    required this.item,
    required this.label,
    required this.criteria,
    required this.examples,
    required this.onRemove,
  });

  final ChecklistItem item;
  final TextEditingController label;
  final TextEditingController criteria;
  final TextEditingController examples;
  final VoidCallback onRemove;

  @override
  State<_TopicSheet> createState() => _TopicSheetState();
}

class _TopicSheetState extends State<_TopicSheet> {
  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final corners = BorderRadius.vertical(top: Radius.circular(t.r2Xl));
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Plane(
        fill: t.surface,
        radius: corners,
        shadows: t.e4,
        rim: t.rimAlpha,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.fromLTRB(t.s20, t.s12, t.s20, t.s20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: SizedBox(
                    width: 32,
                    height: 4,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: t.line,
                        borderRadius: BorderRadius.circular(t.rFull),
                      ),
                    ),
                  ),
                ),
                SizedBox(height: t.s20),
                const MicroLabel('topic'),
                SizedBox(height: t.s8),
                TextField(
                  controller: widget.label,
                  onChanged: (v) => setState(() => widget.item.label = v),
                  style: t.identity,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(hintText: 'Next visit'),
                ),
                SizedBox(height: t.s16),
                const MicroLabel('what it means'),
                SizedBox(height: t.s8),
                TextField(
                  controller: widget.criteria,
                  onChanged: (v) => widget.item.criteria = v,
                  maxLines: null,
                  style: t.body.copyWith(color: t.ink),
                  decoration: const InputDecoration(
                    hintText: 'A day, date or time was named',
                    helperMaxLines: 3,
                    helperText: 'Name the words you expect to hear. '
                        'Concrete beats abstract.',
                  ),
                ),
                SizedBox(height: t.s16),
                const MicroLabel('sounds like'),
                SizedBox(height: t.s8),
                TextField(
                  controller: widget.examples,
                  onChanged: (v) => widget.item.examples = v,
                  maxLines: null,
                  style: t.data.copyWith(color: t.ink2),
                  decoration: const InputDecoration(
                    hintText: 'will swing over there next thursday',
                    helperMaxLines: 2,
                    helperText: 'One phrase per line.',
                  ),
                ),
                SizedBox(height: t.s24),
                Row(
                  children: [
                    Pressable(
                      onPressed: widget.onRemove,
                      builder: (context, pressed) => Plane(
                        fill: pressed ? t.destructive.wash : t.surface,
                        radius: BorderRadius.circular(t.rMd),
                        border: Border.all(
                          color: t.destructive.dark.withValues(alpha: 0.35),
                          width: t.hairline,
                        ),
                        shadows: pressed ? t.e0 : t.e1,
                        duration: t.press,
                        padding: EdgeInsets.symmetric(horizontal: t.s20),
                        child: SizedBox(
                          height: t.tapTarget,
                          child: Center(
                            child: Text(
                              'Remove',
                              style: t.bodyStrong
                                  .copyWith(color: t.destructive.dark),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const Spacer(),
                    PrimaryButton(
                      label: 'Done',
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
