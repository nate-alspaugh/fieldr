import 'package:flutter_edge_ai/flutter_edge_ai.dart';
import 'package:path_provider/path_provider.dart';
import 'dart:io';

import 'coverage_checklist.dart';
import 'diag_log.dart';
import 'model_config.dart';
import 'prompt_store.dart';

class CoverageHit {
  const CoverageHit({required this.label, required this.quote});

  final String label;
  final String quote;
}

class JudgeVerdict {
  const JudgeVerdict({required this.hits, required this.millis});

  final List<CoverageHit> hits;
  final int millis;
}

class CoverageJudge {
  InferenceModel? _model;

  String _template = PromptStore.briefingDefault;

  InferenceChat? _chat;

  int _turns = 0;

  bool get isReady => _model != null;

  String get template => _template;

  Future<void> reloadTemplate() async {
    _template = await PromptStore.load();
  }

  Future<void> ensureReady({
    void Function(String what, int percent)? onDownload,
  }) async {
    _template = await PromptStore.load();
    const small = ModelConfig.useSmallJudge;
    const big = ModelConfig.useBigJudge;
    final fileName = small
        ? ModelConfig.smallJudgeFileName
        : big
            ? ModelConfig.bigJudgeFileName
            : ModelConfig.llmModelFileName;
    final localPath = await _preloadedPath(fileName);
    final base = FlutterEdgeAi.installModel(
      modelType: small ? ModelType.qwen : ModelType.gemma4,
      fileType: ModelFileType.litertlm,
    );
    var install = localPath != null
        ? base.fromFile(localPath)
        : base.fromNetwork(small
            ? ModelConfig.smallJudgeUrl
            : big
                ? ModelConfig.bigJudgeUrl
                : ModelConfig.llmModelUrl);
    if (onDownload != null && localPath == null) {
      install = install.withProgress((p) => onDownload('judge', p));
    }
    await install.install();
    final sw = Stopwatch()..start();
    try {
      _model = await FlutterEdgeAi.getActiveModel(
        maxTokens: ModelConfig.llmMaxTokens,
        preferredBackend: PreferredBackend.gpu,
      );
      DiagLog.line('FNJUDGE ready backend=gpu model=$fileName '
          '${sw.elapsedMilliseconds}ms');
    } on Exception catch (e) {
      DiagLog.line('FNJUDGE gpu declined: $e');
      _model = await FlutterEdgeAi.getActiveModel(
        maxTokens: ModelConfig.llmMaxTokens,
      );
      DiagLog.line('FNJUDGE ready backend=default model=$fileName '
          '${sw.elapsedMilliseconds}ms');
    }
  }

  Future<String?> _preloadedPath(String fileName) async {
    final dir = await getExternalStorageDirectory();
    if (dir == null) return null;
    final file = File('${dir.path}/$fileName');
    return file.existsSync() ? file.path : null;
  }

  Future<void> beginWatching(List<ChecklistItem> items) async {
    final model = _model;
    if (model == null) throw StateError('Call ensureReady() before watching.');
    await endWatching();
    final brief = _template.replaceAll('{{items}}', itemsBlockFor(items));
    final sw = Stopwatch()..start();
    final chat = await model.createChat(maxOutputTokens: 64);
    await chat.addQueryChunk(Message.text(text: brief, isUser: true));
    final ack = StringBuffer();
    await for (final response in chat.generateChatResponseAsync()) {
      if (response is TextResponse) ack.write(response.token);
    }
    sw.stop();
    _chat = chat;
    _turns = 0;
    DiagLog.line('FNWATCH briefed ${brief.length} chars '
        '${sw.elapsedMilliseconds}ms ctxTok=${chat.currentTokens} '
        'said="${_clip(ack.toString())}"');
  }

  Future<JudgeVerdict> finalPass(
    String transcript,
    List<ChecklistItem> items,
  ) async {
    final model = _model;
    if (model == null) throw StateError('Call ensureReady() before finalPass.');
    if (transcript.trim().isEmpty || items.isEmpty) {
      return const JudgeVerdict(hits: [], millis: 0);
    }
    final prompt = PromptStore.finalPassDefault
        .replaceAll('{{transcript}}', transcript.trim())
        .replaceAll('{{items}}', itemsBlockFor(items));
    final sw = Stopwatch()..start();
    final chat = await model.createChat(maxOutputTokens: 160);
    await chat.addQueryChunk(Message.text(text: prompt, isUser: true));
    final buffer = StringBuffer();
    var outTokens = 0;
    await for (final response in chat.generateChatResponseAsync()) {
      if (response is TextResponse) {
        outTokens++;
        buffer.write(response.token);
      }
    }
    sw.stop();
    try {
      await chat.close();
    } catch (_) {}
    final raw = buffer.toString();
    final known = [for (final i in items) i.label];
    final claimed = parseLines(raw, known);
    final hits = <CoverageHit>[];
    final rejected = <String>[];
    for (final hit in claimed) {
      if (quoteIsRealIn(hit.quote, transcript)) {
        hits.add(hit);
      } else {
        rejected.add('${hit.label}<-"${_clip(hit.quote)}"');
      }
    }
    DiagLog.line('FNFINAL ${sw.elapsedMilliseconds}ms prompt=${prompt.length} '
        'outTok=$outTokens hits=${[for (final h in hits) h.label]} '
        '${rejected.isEmpty ? '' : 'rejected=$rejected '}'
        'raw="${_clip(raw)}"');
    return JudgeVerdict(hits: hits, millis: sw.elapsedMilliseconds);
  }

  Future<void> endWatching() async {
    final chat = _chat;
    _chat = null;
    if (chat == null) return;
    try {
      await chat.close();
    } catch (_) {}
  }

  bool get isWatching => _chat != null;

  static bool quoteIncludesNew(String quote, String freshWords) {
    final q = _flatten(quote);
    if (q.isEmpty) return false;
    for (final word in freshWords.trim().split(RegExp(r'\s+'))) {
      final w = _flatten(word);
      if (w.length >= 3 && q.contains(w)) return true;
    }
    return false;
  }

  Future<JudgeVerdict> feed(
    String newWords,
    List<String> known, {
    String freshWords = '',
  }) async {
    final chat = _chat;
    if (chat == null) throw StateError('Call beginWatching() before feed().');
    if (newWords.trim().isEmpty || known.isEmpty) {
      return const JudgeVerdict(hits: [], millis: 0);
    }
    final sw = Stopwatch()..start();
    await chat.addQueryChunk(Message.text(text: newWords, isUser: true));
    final createdMs = sw.elapsedMilliseconds;
    final buffer = StringBuffer();
    var firstTokenMs = 0;
    var outTokens = 0;
    await for (final response in chat.generateChatResponseAsync()) {
      if (response is TextResponse) {
        if (outTokens == 0) firstTokenMs = sw.elapsedMilliseconds;
        outTokens++;
        buffer.write(response.token);
      }
    }
    sw.stop();
    _turns++;
    final raw = buffer.toString();
    final claimed = parseLines(raw, known);
    final hits = <CoverageHit>[];
    final rejected = <String>[];
    final fresh = freshWords.isEmpty ? newWords : freshWords;
    for (final hit in claimed) {
      if (!quoteIsRealIn(hit.quote, newWords)) {
        rejected.add('${hit.label}<-"${_clip(hit.quote)}"');
      } else if (!quoteIncludesNew(hit.quote, fresh)) {
        rejected.add('${hit.label}<-old"${_clip(hit.quote)}"');
      } else {
        hits.add(hit);
      }
    }
    DiagLog.line('FNWATCH turn=$_turns ${sw.elapsedMilliseconds}ms '
        'ttft=${firstTokenMs - createdMs}ms outTok=$outTokens '
        'ctxTok=${chat.currentTokens} '
        'hits=${[for (final h in hits) h.label]} '
        '${rejected.isEmpty ? '' : 'rejected=$rejected '}'
        'new="${_clip(newWords)}" raw="${_clip(raw)}"');
    return JudgeVerdict(hits: hits, millis: sw.elapsedMilliseconds);
  }

  static String itemsBlockFor(List<ChecklistItem> pending) => [
        for (final item in pending)
          'POINT: ${item.label}\nCOUNTS AS: ${item.criteria}',
      ].join('\n\n');

  static List<CoverageHit> parseLines(String raw, List<String> known) {
    final found = <_Mark>[];
    final lower = raw.toLowerCase();
    for (final label in known) {
      final needle = label.toLowerCase();
      var from = 0;
      while (true) {
        final at = lower.indexOf(needle, from);
        if (at < 0) break;
        found.add(_Mark(label, at, at + needle.length));
        from = at + needle.length;
      }
    }
    if (found.isEmpty) return const [];
    found.sort((a, b) => a.start.compareTo(b.start));

    final out = <CoverageHit>[];
    for (var i = 0; i < found.length; i++) {
      final mark = found[i];
      if (out.any((h) => h.label == mark.label)) continue;
      final stop = i + 1 < found.length ? found[i + 1].start : raw.length;
      var tail = raw.substring(mark.end, stop);
      final bar = tail.indexOf('|');
      tail = bar < 0 ? '' : tail.substring(bar + 1);
      out.add(CoverageHit(label: mark.label, quote: _cleanQuote(tail)));
    }
    return out;
  }

  static final RegExp _specialToken = RegExp(r'<\|?[a-z_]+\|?>');

  static String _cleanQuote(String s) {
    var q = s.replaceAll(_specialToken, ' ').trim();
    while (q.isNotEmpty && '"\'`*-–—:.,'.contains(q[0])) {
      q = q.substring(1).trim();
    }
    while (q.isNotEmpty && '"\'`*.,'.contains(q[q.length - 1])) {
      q = q.substring(0, q.length - 1).trim();
    }
    final brk = q.indexOf('\n');
    return (brk < 0 ? q : q.substring(0, brk)).trim();
  }

  static String flattenFor(String s) => _flatten(s);

  static String _flatten(String s) =>
      s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

  static bool quoteIsRealIn(String quote, String source) {
    final words = quote.trim().split(RegExp(r'\s+'))
        .where((w) => w.trim().isNotEmpty)
        .length;
    if (words < 2) return false;
    final q = _flatten(quote);
    if (q.length < 10) return false;
    return _flatten(source).contains(q);
  }

  static String _clip(String s) {
    final one = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    return one.length <= 240 ? one : '${one.substring(0, 240)}…';
  }

  void dispose() {
    _chat?.close();
    _chat = null;
    _model?.close();
    _model = null;
  }
}

class _Mark {
  const _Mark(this.label, this.start, this.end);

  final String label;
  final int start;
  final int end;
}
