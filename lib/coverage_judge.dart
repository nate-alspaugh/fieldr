import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_gemma/flutter_gemma.dart';
import 'package:path_provider/path_provider.dart';

import 'diag_log.dart';
import 'model_config.dart';
import 'outline.dart';

/// The "judge" half of the eager listener: given the cumulative TEXT transcript
/// and the outline, decide which points the rep has covered. Kept behind an
/// interface so the live check can later swap to on-device embeddings (semantic
/// match, milliseconds) without touching the screen — the design doc's fast-path.
abstract class CoverageJudge {
  bool get isReady;

  Future<void> ensureReady({void Function(int percent)? onDownload});

  /// Returns 0-based index -> short evidence snippet for every covered point.
  Future<Map<int, String?>> judge(String transcript, List<OutlinePoint> outline);

  /// Clear any per-recording state (running scores, consumed position) so a new
  /// debrief starts fresh. No-op for stateless judges.
  void reset() {}

  /// Latest per-point match score (0..1) for live calibration. Empty for judges
  /// that don't expose a continuous score (e.g. the LLM judge).
  Map<int, double> get lastScores => const {};
}

/// Judges coverage with Gemma 4 E2B run over TEXT (not audio). Because the input
/// is the authoritative transcript, grounding is simple and strong: a point only
/// counts if its words are actually present in the transcript, and the transcript
/// only grows — so coverage is monotonic, with none of the window/scroll-out
/// fragility of the old chunked-audio passes.
class GemmaCoverageJudge extends CoverageJudge {
  InferenceModel? _model;

  @override
  bool get isReady => _model != null;

  @override
  Future<void> ensureReady({void Function(int percent)? onDownload}) async {
    final localPath = await _localModelPath();
    final base = FlutterGemma.installModel(
      modelType: ModelType.gemma4,
      fileType: ModelFileType.litertlm,
    );
    var install = localPath != null
        ? base.fromFile(localPath) // preloaded over USB — no download
        : base.fromNetwork(ModelConfig.modelUrl); // public repo — no token
    if (onDownload != null && localPath == null) {
      install = install.withProgress(onDownload);
    }
    await install.install();

    // Text-only judge: no audio modality needed now that the recognizer handles
    // listening, which keeps the model lighter and each pass faster.
    _model = await FlutterGemma.getActiveModel(
      maxTokens: ModelConfig.maxTokens,
      preferredBackend: PreferredBackend.gpu,
    );
  }

  Future<String?> _localModelPath() async {
    final dir = await getExternalStorageDirectory();
    if (dir == null) return null;
    final file = File('${dir.path}/${ModelConfig.localModelFileName}');
    return await file.exists() ? file.path : null;
  }

  @override
  Future<Map<int, String?>> judge(
    String transcript,
    List<OutlinePoint> outline,
  ) async {
    final model = _model;
    if (model == null) throw StateError('Call ensureReady() before judge().');

    final chat = await model.createChat();
    await chat.addQueryChunk(
      Message(text: _prompt(transcript, outline), isUser: true),
    );
    final buffer = StringBuffer();
    await for (final response in chat.generateChatResponseAsync()) {
      if (response is TextResponse) buffer.write(response.token);
    }
    final raw = buffer.toString();
    // Diagnostic — inspect with: adb logcat | grep FNJUDGE
    // ignore: avoid_print
    print('FNJUDGE len=${transcript.length} raw=${raw.replaceAll('\n', ' ')}');
    return _parse(raw, outline.length);
  }

  String _prompt(String transcript, List<OutlinePoint> outline) {
    final points = [
      for (var i = 0; i < outline.length; i++) '${i + 1}. ${outline[i].text}',
    ].join('\n');
    final schema = [
      for (var i = 0; i < outline.length; i++)
        '{"n":${i + 1},"done":true|false,"q":""}',
    ].join(',');
    return '''
You are silently watching a field sales rep dictate a visit debrief. Below is the
running transcript of everything they have said so far (it is still in progress).

TRANSCRIPT:
"""
$transcript
"""

Outline points:
$points

For each point, decide from the TRANSCRIPT ABOVE whether the rep has addressed it:
- "done": true ONLY if the transcript actually discusses that point. Copy a SHORT
  snippet (<= 8 words) straight from the transcript into "q".
- "done": false if it is not in the transcript yet.
Judge ONLY from the transcript text. Do not guess or assume what a sales call
usually covers — if it is not written above, it did not happen.

Reply with ONLY this JSON, no markdown, no fence:
{"points":[$schema]}''';
  }

  /// Parse {"points":[{"n","done","q"}]} into index -> snippet for the done ones.
  /// A parse failure marks nothing, so a malformed reply can't invent coverage.
  Map<int, String?> _parse(String raw, int count) {
    final out = <int, String?>{};
    try {
      final start = raw.indexOf('{');
      final end = raw.lastIndexOf('}');
      if (start < 0 || end <= start) return out;
      final map =
          jsonDecode(raw.substring(start, end + 1)) as Map<String, dynamic>;
      for (final e in (map['points'] as List? ?? const [])) {
        if (e is! Map) continue;
        final n = e['n'] is int ? e['n'] as int : int.tryParse('${e['n']}');
        if (n == null || n < 1 || n > count) continue;
        final done =
            e['done'] == true || '${e['done']}'.toLowerCase() == 'true';
        if (!done) continue;
        final q = (e['q'] as String?)?.trim();
        out[n - 1] = (q == null || q.isEmpty) ? null : q;
      }
    } catch (_) {
      // best-effort; on failure, mark nothing
    }
    return out;
  }
}

/// The FAST-PATH judge: on-device sentence embeddings (Gecko 110M) + cosine
/// similarity. Each coverage point is embedded once; every pass embeds a short
/// trailing window of the live transcript and scores it against the still-
/// pending points. Two properties make this fit the eager listener:
///
///   • Speed — a window embed is tens of ms (vs the LLM judge's seconds), so a
///     check can flip while the rep is still talking, not after they pause.
///   • Honesty — cosine can only match text that is semantically present, so it
///     cannot hallucinate coverage of a point that was never discussed (the old
///     pre-emptive-checkmark failure mode is structurally impossible here).
///
/// Coverage is monotonic/sticky: we keep each point's running-max similarity, so
/// once it crosses [threshold] it stays covered and is no longer scored.
class EmbeddingCoverageJudge extends CoverageJudge {
  EmbeddingCoverageJudge({
    this.threshold = ModelConfig.coverageThreshold,
    this.windowChars = ModelConfig.coverageWindowChars,
    this.calibrate = false,
  });

  /// Cosine bar a point must clear to latch covered. Tunable live.
  double threshold;

  /// Measurement mode: score and LOG every point on every pass (never skipping
  /// covered ones) and NEVER latch a check. Use it to read the raw score curve
  /// and pick a real threshold/rule before turning checks back on.
  final bool calibrate;

  /// Trailing transcript characters embedded per pass (recent speech + partial).
  int windowChars;

  EmbeddingModel? _embedder;

  // Precomputed L2-normalized vector per outline point, and the outline they
  // were built from (a different outline instance re-embeds the points).
  List<List<double>>? _pointVecs;
  List<OutlinePoint>? _vecOutline;

  // Per-recording running state: the best cosine each point has reached and the
  // window text that produced it (surfaced as evidence). Cleared by [reset].
  List<double> _maxSim = const [];
  List<String?> _bestWindow = const [];

  @override
  bool get isReady => _embedder != null;

  @override
  Map<int, double> get lastScores =>
      {for (var i = 0; i < _maxSim.length; i++) i: _maxSim[i]};

  @override
  void reset() {
    for (var i = 0; i < _maxSim.length; i++) {
      _maxSim[i] = 0;
      _bestWindow[i] = null;
    }
  }

  @override
  Future<void> ensureReady({void Function(int percent)? onDownload}) async {
    var builder = FlutterGemma.installEmbedder()
        .modelFromNetwork(ModelConfig.embedderModelUrl)
        .tokenizerFromNetwork(ModelConfig.embedderTokenizerUrl);
    if (onDownload != null) builder = builder.withModelProgress(onDownload);
    await builder.install();
    _embedder = await FlutterGemma.getActiveEmbedder(
      preferredBackend: PreferredBackend.gpu,
    );
    // Warm the delegate once so the first real pass isn't a ~1s init stall.
    await _embedder!
        .generateEmbedding('warm up', taskType: TaskType.retrievalQuery);
  }

  Future<void> _ensurePointVecs(List<OutlinePoint> outline) async {
    if (_pointVecs != null && identical(_vecOutline, outline)) return;
    final raw = await _embedder!.generateEmbeddings(
      [for (final p in outline) p.criteria],
      taskType: TaskType.retrievalDocument,
    );
    _pointVecs = [for (final v in raw) _normalize(v)];
    _vecOutline = outline;
    _maxSim = List<double>.filled(outline.length, 0);
    _bestWindow = List<String?>.filled(outline.length, null);
  }

  @override
  Future<Map<int, String?>> judge(
    String transcript,
    List<OutlinePoint> outline,
  ) async {
    if (_embedder == null) throw StateError('Call ensureReady() before judge().');
    await _ensurePointVecs(outline);

    final window = _trailingWindow(transcript);
    if (window.isNotEmpty) {
      final qv = _normalize(
        await _embedder!
            .generateEmbedding(window, taskType: TaskType.retrievalQuery),
      );
      final dbg = <String>[];
      for (var i = 0; i < outline.length; i++) {
        // Normal mode skips already-covered points (sticky). Calibrate mode
        // scores everything so the curve keeps logging past a latch.
        if (!calibrate && outline[i].status == Coverage.covered) {
          dbg.add('p$i=✓');
          continue;
        }
        final sim = _dot(qv, _pointVecs![i]); // both normalized → cosine
        if (sim > _maxSim[i]) {
          _maxSim[i] = sim;
          _bestWindow[i] = window;
        }
        dbg.add('p$i=${sim.toStringAsFixed(2)}/${_maxSim[i].toStringAsFixed(2)}');
      }
      final tail = window.length > 40
          ? '…${window.substring(window.length - 40)}'
          : window;
      // Diagnostic — readable off-device via DiagLog (see lib/diag_log.dart).
      DiagLog.line('FNEMBED thr=$threshold win="$tail" ${dbg.join(' ')}');
    }

    // Measurement mode never latches a check — it only logs the curve.
    if (calibrate) return const {};

    final out = <int, String?>{};
    for (var i = 0; i < outline.length; i++) {
      if (i < _maxSim.length && _maxSim[i] >= threshold) {
        out[i] = _evidence(_bestWindow[i]);
      }
    }
    return out;
  }

  /// The last [windowChars] of the transcript, started at a word boundary so we
  /// never embed a half word.
  String _trailingWindow(String transcript) {
    final t = transcript.trim();
    if (t.length <= windowChars) return t;
    final cut = t.length - windowChars;
    final sp = t.indexOf(' ', cut);
    return (sp < 0 ? t.substring(cut) : t.substring(sp + 1)).trim();
  }

  String? _evidence(String? window) {
    if (window == null) return null;
    final w = window.trim();
    const max = 60;
    return w.length <= max ? w : '…${w.substring(w.length - max)}';
  }

  static List<double> _normalize(List<double> v) {
    var sumSq = 0.0;
    for (final x in v) {
      sumSq += x * x;
    }
    if (sumSq <= 0) return List<double>.from(v);
    final inv = 1.0 / math.sqrt(sumSq);
    return [for (final x in v) x * inv];
  }

  static double _dot(List<double> a, List<double> b) {
    final n = a.length < b.length ? a.length : b.length;
    var s = 0.0;
    for (var i = 0; i < n; i++) {
      s += a[i] * b[i];
    }
    return s;
  }
}
