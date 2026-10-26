import 'dart:async';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import 'checklist_store.dart';
import 'coverage_checklist.dart';
import 'coverage_judge.dart';
import 'design_parts.dart';
import 'design_tokens.dart';
import 'entry_archive.dart';
import 'main.dart';
import 'model_config.dart';
import 'prompt_screen.dart';
import 'prompt_store.dart';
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
  final CoverageJudge _judge = CoverageJudge();
  final ChecklistStore _store = ChecklistStore();

  CoverageChecklist? _checklist;
  final Map<ChecklistItem, TextEditingController> _labelControllers = {};
  final Map<ChecklistItem, TextEditingController> _criteriaControllers = {};

  _Phase _phase = _Phase.idle;
  String _status = 'Tap Set up to download the models. One time, then offline.';

  final List<Spoken> _spoken = [];
  final List<_Snapshot> _snapshots = [];

  Timer? _judgeTimer;
  bool _judging = false;
  String _fed = '';
  int _judged = 0;
  int? _lastJudgeMs;
  int? _lastLagMs;
  final Stopwatch _clock = Stopwatch();

  static const Duration _judgeInterval = Duration(milliseconds: 250);
  static const int _minJudgeChars = 12;

  bool _replaying = false;
  bool _finalising = false;
  int? _finalMs;

  @override
  void initState() {
    super.initState();
    _asr.transcript.addListener(_onTranscript);
    _asr.onSentence = _rememberSentence;
    _load();
  }

  @override
  void dispose() {
    _judgeTimer?.cancel();
    _asr.onSentence = null;
    _asr.transcript.removeListener(_onTranscript);
    _asr.dispose();
    _judge.dispose();
    for (final c in _labelControllers.values) {
      c.dispose();
    }
    for (final c in _criteriaControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final list = await _store.load();
    if (!mounted) return;
    setState(() => _checklist = list);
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

  Future<void> _prepare() async {
    setState(() {
      _phase = _Phase.preparing;
      _status = 'Setting up…';
    });
    try {
      final mic = await Permission.microphone.request();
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
      await _judge.ensureReady(onDownload: _onDownload);
      setState(() {
        _phase = _Phase.ready;
        _status = 'Ready. Works offline from here on.';
      });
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

  Future<void> _start() async {
    final checklist = _checklist;
    if (checklist == null) return;
    await _store.save(checklist);
    await _judge.reloadTemplate();
    _spoken.clear();
    _snapshots.clear();
    _fed = '';
    checklist.clear();
    setState(() {
      _judged = 0;
      _lastJudgeMs = null;
      _lastLagMs = null;
      _phase = _Phase.recording;
      _status = 'Listening. Talk through the visit.';
    });
    DiagLog.line('=== ENTRY START items=${checklist.pending.length} ===');
    await _judge.beginWatching(checklist.items);
    _clock
      ..reset()
      ..start();
    await _asr.start();
    _judgeTimer?.cancel();
    _judgeTimer = Timer.periodic(_judgeInterval, (_) => _tick());
  }

  Future<void> _stop() async {
    _judgeTimer?.cancel();
    _judgeTimer = null;
    await _asr.stop();
    await _tick(force: true);
    await _judge.endWatching();
    _clock.stop();
    final checklist = _checklist;
    await EntryArchive.saveAudio(_asr.takePcm, ModelConfig.sampleRate);
    await EntryArchive.saveSentences(_spoken);
    if (!mounted) return;
    setState(() => _phase = _Phase.ready);
    await _runFinalPass(_asr.transcript.value);
    DiagLog.line('=== ENTRY END judged=$_judged '
        'covered=${checklist?.coveredCount} ===');
  }

  void _rememberSentence(String sentence, double atSec) =>
      _spoken.add(Spoken(atSec: atSec, text: sentence));

  void _note(String text) {
    if (_snapshots.isNotEmpty && _snapshots.last.text == text) return;
    _snapshots.add(_Snapshot(_clock.elapsedMilliseconds, text));
  }

  int? _firstSeen(String quote) {
    final needle = CoverageJudge.flattenFor(quote);
    if (needle.length < 4) return null;
    for (final snap in _snapshots) {
      if (CoverageJudge.flattenFor(snap.text).contains(needle)) {
        return snap.atMs;
      }
    }
    return null;
  }

  Future<void> _tick({bool force = false}) async {
    if (_judging) return;
    final checklist = _checklist;
    if (checklist == null || !_judge.isWatching) return;
    final pending = checklist.pending;
    if (pending.isEmpty) return;

    final full = _asr.transcript.value.trim();
    _note(full);
    final fresh = _delta(full);
    if (fresh.trim().length < _minJudgeChars && !force) return;
    if (fresh.trim().isEmpty) return;

    _judging = true;
    _fed = full;
    try {
      final verdict = await _judge.feed(
        fresh,
        [for (final p in pending) p.label],
      );
      _judged++;
      if (!mounted) return;
      final landedAt = _clock.elapsedMilliseconds;
      setState(() {
        _lastJudgeMs = verdict.millis;
        for (final hit in verdict.hits) {
          final item = checklist.byLabel(hit.label);
          if (item == null || item.status == Coverage.covered) continue;
          item.status = Coverage.covered;
          item.confirmed = false;
          item.evidence = hit.quote;
          final said = _firstSeen(hit.quote);
          if (said != null) {
            _lastLagMs = landedAt - said;
            DiagLog.line('FNLAG ${hit.label} ${landedAt - said}ms '
                'saidAt=${said}ms tickAt=${landedAt}ms quote="${hit.quote}"');
          }
        }
      });
    } catch (e) {
      DiagLog.line('FNWATCH failed: $e');
    } finally {
      _judging = false;
    }
  }

  String _delta(String full) {
    if (_fed.isEmpty) return full;
    if (full.startsWith(_fed)) return full.substring(_fed.length);
    final overlap = _fed.length > 40 ? _fed.substring(_fed.length - 40) : _fed;
    final at = full.lastIndexOf(overlap);
    if (at >= 0) return full.substring(at + overlap.length);
    return full.length > 120 ? full.substring(full.length - 120) : full;
  }

  Future<void> _runFinalPass(String transcript) async {
    final checklist = _checklist;
    DiagLog.line('FNFINAL start transcriptLen=${transcript.trim().length} '
        'items=${checklist?.length}');
    if (checklist == null) return;
    setState(() {
      _finalising = true;
      _status = 'Reading the whole thing back…';
    });
    try {
      final verdict = await _judge.finalPass(transcript, checklist.items);
      if (!mounted) return;
      setState(() {
        _finalMs = verdict.millis;
        for (final hit in verdict.hits) {
          final item = checklist.byLabel(hit.label);
          if (item == null) continue;
          if (item.status != Coverage.covered) {
            DiagLog.line('FNFINAL added ${hit.label} "${hit.quote}"');
          } else if (item.evidence != hit.quote) {
            DiagLog.line('FNFINAL requoted ${hit.label} '
                'was="${item.evidence}" now="${hit.quote}"');
          }
          item.status = Coverage.covered;
          item.evidence = hit.quote;
          item.confirmed = true;
        }
        for (final item in checklist.items) {
          if (item.status == Coverage.covered && !item.confirmed) {
            DiagLog.line('FNFINAL kept unconfirmed ${item.label} '
                '"${item.evidence}"');
            item.confirmed = true;
          }
        }
      });
    } catch (e) {
      DiagLog.line('FNFINAL failed: $e');
      if (mounted) {
        setState(() {
          for (final item in checklist.items) {
            item.confirmed = true;
          }
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _finalising = false;
          _status = checklist.missed.isEmpty
              ? 'Everything covered.'
              : 'Still missing: '
                  '${checklist.missed.map((i) => i.label).join(', ')}';
        });
      }
    }
  }

  Future<void> _editPrompt() async {
    final current = _judge.isReady ? _judge.template : await PromptStore.load();
    if (!mounted) return;
    final saved = await Navigator.of(context).push<bool>(
      patchRoute<bool>(
        Tokens.of(context),
        (_) => PromptScreen(
          initial: current,
          itemsBlock: CoverageJudge.itemsBlockFor(
            _checklist?.pending ?? const [],
          ),
          sampleSentence: _spoken.isEmpty
              ? 'met with rick over at springsteen trucking'
              : _spoken.first.text,
        ),
      ),
    );
    if (saved == true) {
      await _judge.reloadTemplate();
      if (mounted) setState(() => _status = "Gemma's instructions updated.");
    }
  }

  Future<void> _replay() async {
    final checklist = _checklist;
    if (checklist == null || _replaying) return;
    await _judge.reloadTemplate();
    final pcm = await EntryArchive.loadAudioPcm();
    if (pcm.isEmpty) {
      setState(() => _status = 'No saved recording to replay yet.');
      return;
    }
    final seconds = pcm.length / 2 / ModelConfig.sampleRate;
    _spoken.clear();
    _snapshots.clear();
    _fed = '';
    checklist.clear();
    setState(() {
      _replaying = true;
      _judged = 0;
      _lastJudgeMs = null;
      _lastLagMs = null;
      _status = 'Replaying ${seconds.toStringAsFixed(1)}s of saved audio…';
    });
    DiagLog.line('=== REPLAY START audio=${seconds.toStringAsFixed(1)}s ===');
    await _judge.beginWatching(checklist.items);
    _clock
      ..reset()
      ..start();
    _judgeTimer?.cancel();
    _judgeTimer = Timer.periodic(_judgeInterval, (_) => _tick());
    await _asr.streamPcm(pcm);
    _judgeTimer?.cancel();
    _judgeTimer = null;
    await _asr.stop();
    await _tick(force: true);
    await _judge.endWatching();
    while (_judging) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    _clock.stop();
    if (!mounted) return;
    setState(() => _replaying = false);
    await _runFinalPass(_asr.transcript.value);
    DiagLog.line('=== REPLAY END judged=$_judged '
        'covered=${checklist.coveredCount} ===');
  }

  void _addItem() {
    final checklist = _checklist;
    if (checklist == null) return;
    setState(() => checklist.items.add(ChecklistItem(label: '', criteria: '')));
  }

  void _removeItem(ChecklistItem item) {
    final checklist = _checklist;
    if (checklist == null) return;
    setState(() {
      checklist.items.remove(item);
      _labelControllers.remove(item)?.dispose();
      _criteriaControllers.remove(item)?.dispose();
    });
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
          SizedBox(width: t.s8),
          IconPill(
            icon: Icons.tune,
            semanticLabel: "Gemma's instructions",
            onPressed: _replaying ? null : _editPrompt,
          ),
          SizedBox(width: t.s8),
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
                        const MicroLabel('what to cover'),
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
        if (_finalMs != null) 'final ${_finalMs}ms',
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
            Padding(
              padding: EdgeInsets.fromLTRB(t.s16, t.s12, t.s16, t.s16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: EdgeInsets.only(top: _editable ? 18 : 5),
                    child: Jewel(
                      family: ticked ? t.affirmative : t.neutral,
                      label: ticked ? 'covered' : 'not covered yet',
                    ),
                  ),
                  SizedBox(width: t.s12),
                  Expanded(child: _itemBody(item, provisional)),
                  if (_editable) _removeButton(item),
                ],
              ),
            ),
            if (ticked && item.evidence != null)
              _evidenceBand(item, provisional),
          ],
        ),
      ),
    );
  }

  Widget _itemBody(ChecklistItem item, bool provisional) {
    final t = Tokens.of(context);
    if (_editable) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _labelFor(item),
            onChanged: (v) => item.label = v,
            style: t.identity,
            decoration: const InputDecoration(hintText: 'What to cover'),
          ),
          SizedBox(height: t.s8),
          TextField(
            controller: _criteriaFor(item),
            onChanged: (v) => item.criteria = v,
            maxLines: null,
            style: t.secondary,
            decoration: const InputDecoration(
              hintText: 'What counts as covering it',
            ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnimatedDefaultTextStyle(
          duration: motion(context, t.standard),
          curve: t.curve,
          style: t.identity.copyWith(color: provisional ? t.ink2 : t.ink),
          child: Text(item.label),
        ),
        if (item.criteria.trim().isNotEmpty) ...[
          SizedBox(height: t.s4),
          Text(item.criteria, style: t.secondary),
        ],
      ],
    );
  }

  Widget _removeButton(ChecklistItem item) {
    final t = Tokens.of(context);
    return Pressable(
      onPressed: () => _removeItem(item),
      builder: (context, pressed) => SizedBox(
        width: t.tapTarget,
        height: t.tapTarget,
        child: Semantics(
          button: true,
          label: 'remove ${item.label}',
          child: Center(
            child: Icon(
              Icons.close,
              size: 16,
              color: pressed ? t.ink2 : t.faint,
            ),
          ),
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
