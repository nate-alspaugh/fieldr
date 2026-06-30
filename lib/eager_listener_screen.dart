import 'dart:async';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import 'coverage_judge.dart';
import 'diag_log.dart';
import 'mlkit_transcriber.dart';
import 'outline.dart';
import 'transcriber.dart';

/// EAGER LISTENER UI.
///
/// You talk; the on-device recognizer streams a live transcript word-by-word, and
/// a steady coverage tick scores that transcript against the outline with on-device
/// embeddings (cosine similarity). Words appear instantly; a check ticks within a
/// beat of you covering the point — mid-sentence, not only after you pause.
class EagerListenerScreen extends StatefulWidget {
  const EagerListenerScreen({super.key});

  @override
  State<EagerListenerScreen> createState() => _EagerListenerScreenState();
}

enum _Phase { idle, preparing, ready, listening }

class _EagerListenerScreenState extends State<EagerListenerScreen> {
  // The streaming engine, behind the swappable Transcriber seam. ML Kit GenAI
  // on-device streaming ASR (continuous, no session seams). Swap to
  // PlatformTranscriber() to fall back to the patched platform recognizer.
  final Transcriber _asr = MlKitTranscriber();
  // Live coverage via on-device sentence embeddings (the fast-path: cosine match
  // in tens of ms, and it can't hallucinate an undiscussed point). The LLM judge
  // (GemmaCoverageJudge) stays in the codebase as a slower backstop.
  //
  // CALIBRATION RUN: calibrate:true means checks stay OFF on purpose — the judge
  // only logs the per-point score curve so we can pick a real threshold/rule.
  // Set calibrate:false to turn live checks back on.
  final EmbeddingCoverageJudge _judge = EmbeddingCoverageJudge(calibrate: true);
  final List<OutlinePoint> _outline = sampleOutline();

  _Phase _phase = _Phase.idle;
  int _downloadPercent = 0;
  String _status = 'Tap "Load" to start the listener.';

  // Coverage-pass scheduling/telemetry. A steady tick (not a reset-on-every-
  // change debounce) drives judging while listening, so a continuous stream of
  // partials can't keep postponing the check until the next pause.
  Timer? _judgeTimer;
  bool _judgeBusy = false;
  String _lastJudged = '';
  int _judgeCount = 0;
  int? _lastJudgeMs;

  // How often the coverage tick fires while listening. An embed is tens of ms,
  // so this is snappy; the _judgeBusy guard keeps ticks from piling up.
  static const Duration _judgeInterval = Duration(milliseconds: 300);

  // Keeps the transcript box following the live tail.
  final ScrollController _transcriptScroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _asr.transcript.addListener(_onTranscript);
  }

  @override
  void dispose() {
    _judgeTimer?.cancel();
    _asr.transcript.removeListener(_onTranscript);
    _asr.dispose();
    _transcriptScroll.dispose();
    super.dispose();
  }

  Future<void> _prepare() async {
    setState(() {
      _phase = _Phase.preparing;
      _downloadPercent = 0;
      _status = 'Setting up speech + model…';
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
      final speechOk = await _asr.init();
      if (!speechOk) {
        setState(() {
          _phase = _Phase.idle;
          _status = 'On-device speech recognition is unavailable on this device.';
        });
        return;
      }
      await _judge.ensureReady(onDownload: (p) {
        setState(() {
          _downloadPercent = p;
          _status = 'Downloading embedder… $p%';
        });
      });
      setState(() {
        _phase = _Phase.ready;
        _status = 'Ready. Tap record and talk — the outline ticks as you cover it.';
      });
    } catch (e) {
      setState(() {
        _phase = _Phase.idle;
        _status = 'Load failed: $e';
      });
    }
  }

  Future<void> _toggleRecord() async {
    if (_phase == _Phase.listening) {
      await _stop();
      return;
    }
    // Fresh debrief: clear the outline AND the judge's running similarity scores.
    _judge.reset();
    DiagLog.line('=== RECORD START ===');
    setState(() {
      for (final p in _outline) {
        p.status = Coverage.pending;
        p.evidence = null;
      }
      _lastJudged = '';
      _judgeCount = 0;
      _lastJudgeMs = null;
      _phase = _Phase.listening;
      _status = 'Listening… talk through the visit.';
    });
    await _asr.start();
    // Drive coverage on a steady tick while listening (see _judgeInterval).
    _judgeTimer?.cancel();
    _judgeTimer = Timer.periodic(_judgeInterval, (_) => _runJudge());
  }

  Future<void> _stop() async {
    DiagLog.line('=== RECORD STOP ===');
    _judgeTimer?.cancel();
    await _asr.stop();
    // One last pass over the complete transcript so nothing said at the very end
    // is missed.
    await _runJudge(force: true);
    if (!mounted) return;
    setState(() {
      _phase = _Phase.ready;
      _status = 'Stopped. ${_coveredCount()}/${_outline.length} points covered.';
    });
  }

  void _onTranscript() {
    if (!mounted) return;
    setState(() {}); // repaint the live transcript
    // Follow the live tail to the bottom of the transcript box.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_transcriptScroll.hasClients) {
        _transcriptScroll.jumpTo(_transcriptScroll.position.maxScrollExtent);
      }
    });
    // Coverage scoring is driven by the periodic tick started in _toggleRecord,
    // not by each transcript change — so a check can land mid-sentence instead
    // of waiting for a speech pause.
  }

  Future<void> _runJudge({bool force = false}) async {
    if (_judgeBusy || !_judge.isReady) return;
    final transcript = _asr.transcript.value.trim();
    if (!force) {
      if (transcript.length < 12) return;
      if (transcript == _lastJudged) return; // nothing new since last pass
    }
    _judgeBusy = true;
    final sw = Stopwatch()..start();
    try {
      final covered = await _judge.judge(transcript, _outline);
      sw.stop();
      _lastJudged = transcript;
      if (!mounted) return;
      setState(() {
        // Monotonic: once a point is covered it stays covered (the transcript only
        // grows, so re-judging never legitimately un-covers it).
        covered.forEach((i, snippet) {
          if (_outline[i].status == Coverage.pending) {
            _outline[i].status = Coverage.covered;
            _outline[i].evidence = snippet;
          }
        });
        _judgeCount++;
        _lastJudgeMs = sw.elapsedMilliseconds;
        if (_phase == _Phase.listening) {
          _status = 'Listening… ${_coveredCount()}/${_outline.length} covered · '
              'check #$_judgeCount (${_lastJudgeMs}ms)';
        }
      });
    } catch (_) {
      // ignore a failed pass; the next tick retries
    } finally {
      _judgeBusy = false;
    }
  }

  int _coveredCount() =>
      _outline.where((p) => p.status == Coverage.covered).length;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Field Note · eager listener')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _statusCard(),
          const SizedBox(height: 16),
          Text('Outline coverage',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          for (var i = 0; i < _outline.length; i++) _outlineTile(i, _outline[i]),
          const SizedBox(height: 16),
          Text('Live transcript',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          _transcriptCard(),
          const SizedBox(height: 88),
        ],
      ),
      floatingActionButton: _fab(),
    );
  }

  Widget _statusCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_phase == _Phase.preparing && _downloadPercent > 0) ...[
              LinearProgressIndicator(value: _downloadPercent / 100),
              const SizedBox(height: 12),
            ],
            if (_phase == _Phase.listening) ...[
              Row(
                children: const [
                  Icon(Icons.fiber_manual_record, color: Colors.red, size: 14),
                  SizedBox(width: 6),
                  Text('LISTENING', style: TextStyle(fontWeight: FontWeight.bold)),
                ],
              ),
              const SizedBox(height: 8),
            ],
            Text(_status),
          ],
        ),
      ),
    );
  }

  Widget _outlineTile(int i, OutlinePoint p) {
    final (IconData icon, Color color) = switch (p.status) {
      Coverage.covered => (Icons.check_circle, Colors.green),
      Coverage.unsure => (Icons.help_outline, Colors.orange),
      Coverage.pending => (Icons.circle_outlined, Colors.grey),
    };
    // While listening, show each still-pending point's live similarity climbing
    // toward the threshold — the calibration readout. Covered points show the
    // transcript snippet that matched.
    final score = _judge.lastScores[i];
    final Widget? subtitle;
    if (p.evidence != null) {
      subtitle = Text('"${p.evidence}"',
          style: const TextStyle(fontStyle: FontStyle.italic));
    } else if (_phase == _Phase.listening &&
        p.status == Coverage.pending &&
        score != null) {
      subtitle = Text(
        'match ${score.toStringAsFixed(2)} / need ${_judge.threshold.toStringAsFixed(2)}',
        style: TextStyle(
          color: score >= _judge.threshold ? Colors.green : Colors.grey,
        ),
      );
    } else {
      subtitle = null;
    }
    return ListTile(
      leading: Icon(icon, color: color),
      title: Text(p.text),
      subtitle: subtitle,
      dense: true,
    );
  }

  Widget _transcriptCard() {
    final committed = _asr.committedText.trim();
    final partial = _asr.partialText;
    final hasAny = committed.isNotEmpty || partial.isNotEmpty;
    // Small body text in a height-capped, scrollable box so the whole note stays
    // viewable (auto-follows the live tail; scroll up to read back).
    const base = TextStyle(fontSize: 14, height: 1.4);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 200),
          child: SingleChildScrollView(
            controller: _transcriptScroll,
            child: hasAny
                // Committed words are solid; the still-settling tail is grey/italic
                // so a recognizer rewrite reads as "still deciding", not a glitch.
                ? Text.rich(
                    TextSpan(
                      style: base,
                      children: [
                        if (committed.isNotEmpty) TextSpan(text: committed),
                        if (committed.isNotEmpty && partial.isNotEmpty)
                          const TextSpan(text: ' '),
                        if (partial.isNotEmpty)
                          TextSpan(
                            text: partial,
                            style: base.copyWith(
                              color: Colors.grey,
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                      ],
                    ),
                  )
                : Text(
                    _phase == _Phase.listening
                        ? '…'
                        : 'Your words will appear here as you talk.',
                    style: base.copyWith(color: Colors.grey),
                  ),
          ),
        ),
      ),
    );
  }

  Widget _fab() {
    switch (_phase) {
      case _Phase.idle:
        return FloatingActionButton.extended(
          onPressed: _prepare,
          icon: const Icon(Icons.download),
          label: const Text('Load'),
        );
      case _Phase.preparing:
        return const FloatingActionButton.extended(
          onPressed: null,
          icon: SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          label: Text('Working…'),
        );
      case _Phase.ready:
      case _Phase.listening:
        final listening = _phase == _Phase.listening;
        return FloatingActionButton.extended(
          onPressed: _toggleRecord,
          backgroundColor: listening ? Colors.red : null,
          icon: Icon(listening ? Icons.stop : Icons.mic),
          label: Text(listening ? 'Stop' : 'Record debrief'),
        );
    }
  }
}
