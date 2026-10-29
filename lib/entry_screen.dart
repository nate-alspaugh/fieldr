import 'dart:async';
import 'dart:io';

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
import 'sherpa_transcriber.dart';
import 'transcriber.dart';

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

  CoverageChecklist? _checklist;
  final Map<ChecklistItem, TextEditingController> _labelControllers = {};
  final Map<ChecklistItem, TextEditingController> _criteriaControllers = {};
  final Map<ChecklistItem, TextEditingController> _examplesControllers = {};

  _Phase _phase = _Phase.idle;
  String _status = 'Tap Set up to download the models. One time, then offline.';

  final List<Spoken> _spoken = [];
  final List<_Snapshot> _snapshots = [];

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

  bool _replaying = false;
  bool _finalising = false;
  int? _finalMs;

  @override
  void initState() {
    super.initState();
    _asr.transcript.addListener(_onTranscript);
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
    _asr.dispose();
    _model.dispose();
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
    for (var i = 0; i < _macReplays; i++) {
      await _replay();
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
    _checked = '';
    _clockLeadMs = 0;
    checklist.clear();
  }

  Future<void> _beginWatching(CoverageChecklist checklist) async {
    final sw = Stopwatch()..start();
    await _engine.begin(checklist.items);
    _watching = true;
    DiagLog.line('FNENGINE begin engine=${_engine.name} '
        '${sw.elapsedMilliseconds}ms');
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

  Future<void> _stop() async {
    _judgeTimer?.cancel();
    _judgeTimer = null;
    await _asr.stop();
    await _finishEntry();
    final checklist = _checklist;
    await EntryArchive.saveAudio(_asr.takePcm, ModelConfig.sampleRate);
    await EntryArchive.saveSentences(_spoken);
    if (!mounted) return;
    setState(() => _phase = _Phase.ready);
    DiagLog.line('=== ENTRY END judged=$_judged '
        'covered=${checklist?.coveredCount} ===');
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
  }

  void _rememberSentence(String sentence, double atSec) =>
      _spoken.add(Spoken(atSec: atSec, text: sentence));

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
    if (items.isEmpty) return;

    final full = _asr.transcript.value.trim();
    _note(full);
    if (full.isEmpty) return;
    if (!force) {
      if (full == _checked) return;
      if (_delta(full).trim().length < _minJudgeChars) return;
    }

    _judging = true;
    _checked = full;
    try {
      final result = await _engine.check(full, items);
      _judged++;
      if (!mounted) return;
      final landedAt = _nowMs;
      setState(() {
        if (result.millis > 0) _lastJudgeMs = result.millis;
        for (final applied in applyCheck(checklist, result.hits, full)) {
          _logApplied(applied, landedAt);
        }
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

  Future<void> _replay() async {
    final checklist = _checklist;
    if (checklist == null || _replaying) return;
    final pcm = await EntryArchive.loadAudioPcm();
    if (pcm.isEmpty) {
      setState(() => _status = 'No saved recording to replay yet.');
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
    final wholeWords = await EntryArchive.wholeWordsSetting();
    DiagLog.line('=== REPLAY START audio=${seconds.toStringAsFixed(1)}s '
        'engine=${_engine.name} wholeWords=$wholeWords ===');
    await _beginWatching(checklist);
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
    if (!mounted) return;
    setState(() => _replaying = false);
    DiagLog.line('=== REPLAY END judged=$_judged '
        'covered=${checklist.coveredCount} ===');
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
    switch (_phase) {
      case _Phase.idle:
        return PrimaryButton(label: 'Set up', onPressed: _prepare);
      case _Phase.preparing:
        return const PrimaryButton(label: 'Setting up', onPressed: null);
      case _Phase.ready:
        if (_finalising) {
          return const PrimaryButton(
            label: 'Reading it back',
            onPressed: null,
          );
        }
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
