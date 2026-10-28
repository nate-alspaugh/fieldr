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

  String _context = PromptStore.contextDefault;

  String _briefing = PromptStore.briefingDefault;

  String _finalTemplate = PromptStore.finalPassDefault;

  JudgeScope _scope = JudgeScope.chunk;

  bool _wholeWords = true;

  InferenceChat? _chat;

  int _turns = 0;

  bool get isReady => _model != null;

  String get context => _context;

  String get briefing => _briefing;

  String get finalTemplate => _finalTemplate;

  JudgeScope get scope => _scope;

  bool get wholeWords => _wholeWords;

  Future<void> reloadTemplate() async {
    _context = await PromptStore.load(PromptSlot.context);
    _briefing = await PromptStore.load(PromptSlot.briefing);
    _finalTemplate = await PromptStore.load(PromptSlot.finalPass);
    _scope = await PromptStore.loadScope();
    _wholeWords = await PromptStore.loadWholeWords();
  }

  Future<void> ensureReady({
    void Function(String what, int percent)? onDownload,
  }) async {
    await reloadTemplate();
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
    final brief = assemble(
      _briefing,
      context: _context,
      items: items,
      rule: _scope.rule,
    );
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
    DiagLog.line('FNWATCH briefed scope=${_scope.name} '
        'wholeWords=$_wholeWords ${brief.length} chars '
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
    final prompt = assemble(
      _finalTemplate,
      context: _context,
      items: items,
      transcript: transcript.trim(),
    );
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
      final exact = verbatimFrom(hit.quote, transcript);
      if (exact == null) {
        rejected.add('${hit.label}<-"${_clip(hit.quote)}"');
      } else {
        hits.add(CoverageHit(label: hit.label, quote: exact));
      }
    }
    final kept = dropCollidingQuotes(hits);
    for (final hit in hits) {
      if (!kept.contains(hit)) {
        rejected.add('${hit.label}<-shared"${_clip(hit.quote)}"');
      }
    }
    DiagLog.line('FNFINAL ${sw.elapsedMilliseconds}ms prompt=${prompt.length} '
        'outTok=$outTokens hits=${[for (final h in kept) h.label]} '
        '${rejected.isEmpty ? '' : 'rejected=$rejected '}'
        'raw="${_clip(raw)}"');
    return JudgeVerdict(hits: kept, millis: sw.elapsedMilliseconds);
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
    String soFar = '',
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
    final wide = _scope != JudgeScope.chunk && soFar.trim().isNotEmpty;
    final source = wide ? soFar : newWords;
    final anchored = _scope != JudgeScope.full;
    for (final hit in claimed) {
      final exact = verbatimFrom(hit.quote, source);
      if (exact == null) {
        rejected.add('${hit.label}<-"${_clip(hit.quote)}"');
      } else if (anchored && !quoteIncludesNew(hit.quote, newWords)) {
        rejected.add('${hit.label}<-old"${_clip(hit.quote)}"');
      } else {
        hits.add(CoverageHit(label: hit.label, quote: exact));
      }
    }
    DiagLog.line('FNWATCH scope=${_scope.name} turn=$_turns '
        '${sw.elapsedMilliseconds}ms '
        'ttft=${firstTokenMs - createdMs}ms outTok=$outTokens '
        'ctxTok=${chat.currentTokens} '
        'hits=${[for (final h in hits) h.label]} '
        '${rejected.isEmpty ? '' : 'rejected=$rejected '}'
        'new="${_clip(newWords)}" raw="${_clip(raw)}"');
    return JudgeVerdict(hits: hits, millis: sw.elapsedMilliseconds);
  }

  static String assemble(
    String template, {
    required String context,
    required List<ChecklistItem> items,
    String transcript = '',
    String rule = '',
  }) =>
      template
          .replaceAll('{{context}}', context.trim())
          .replaceAll('{{rule}}', rule)
          .replaceAll('{{items}}', itemsBlockFor(items))
          .replaceAll('{{transcript}}', transcript);

  static String itemsBlockFor(List<ChecklistItem> pending) =>
      [for (final item in pending) blockFor(item)].join('\n\n');

  static String blockFor(ChecklistItem item) {
    final lines = [
      'TOPIC: ${item.label}',
      'WHAT IT MEANS: ${item.criteria}',
    ];
    final examples = item.exampleLines;
    if (examples.isNotEmpty) {
      lines.add('SOUNDS LIKE: ${examples.map((e) => '"$e"').join('; ')}');
    }
    return lines.join('\n');
  }

  static final RegExp _wordChar = RegExp(r'[a-z0-9]');

  static String? verbatimFrom(String quote, String source) {
    if (!quoteIsRealIn(quote, source)) return null;
    final map = <int>[];
    final flat = StringBuffer();
    for (var i = 0; i < source.length; i++) {
      final c = source[i].toLowerCase();
      if (_wordChar.hasMatch(c)) {
        flat.write(c);
        map.add(i);
      }
    }
    final needle = _flatten(quote);
    if (needle.isEmpty) return null;
    final at = flat.toString().indexOf(needle);
    if (at < 0) return null;
    var start = map[at];
    var end = map[at + needle.length - 1] + 1;
    while (start > 0 && _wordChar.hasMatch(source[start - 1].toLowerCase())) {
      start--;
    }
    while (end < source.length && _wordChar.hasMatch(source[end].toLowerCase())) {
      end++;
    }
    final exact = source.substring(start, end).trim();
    return exact.isEmpty ? null : exact;
  }

  static bool isBetterProof(
    String candidate,
    String held,
    ChecklistItem topic,
  ) {
    final next = _flatten(candidate);
    final kept = _flatten(held);
    if (next.isEmpty || next == kept) return false;
    if (next.contains(kept)) return true;
    final vocabulary = _contentWords(
        '${topic.label} ${topic.criteria} ${topic.examples}');
    final gained = _topicWordsIn(candidate, vocabulary);
    return gained >= 2 && gained > _topicWordsIn(held, vocabulary);
  }

  static const Set<String> _fillerWords = {
    'about', 'all', 'also', 'and', 'any', 'are', 'but', 'came', 'can',
    'come', 'could', 'even', 'for', 'from', 'get', 'got', 'had', 'has',
    'have', 'her', 'here', 'him', 'his', 'how', 'its', 'just', 'not', 'one',
    'our', 'out', 'over', 'really', 'she', 'some', 'than', 'that', 'the',
    'their', 'them', 'then', 'there', 'these', 'they', 'this', 'those',
    'very', 'was', 'way', 'were', 'what', 'when', 'who', 'will', 'with',
    'would', 'you', 'your',
  };

  static Set<String> _contentWords(String s) => {
        for (final word in s.toLowerCase().split(RegExp(r'[^a-z0-9]+')))
          if (word.length >= 3 && !_fillerWords.contains(word)) word,
      };

  static int _topicWordsIn(String quote, Set<String> vocabulary) =>
      _contentWords(quote)
          .where((word) => vocabulary
              .any((v) => v.startsWith(word) || word.startsWith(v)))
          .length;

  static List<CoverageHit> dropCollidingQuotes(List<CoverageHit> hits) {
    final flat = [for (final h in hits) _flatten(h.quote)];
    final shared = <int>{};
    for (var i = 0; i < hits.length; i++) {
      for (var j = i + 1; j < hits.length; j++) {
        if (hits[i].label == hits[j].label) continue;
        final a = flat[i];
        final b = flat[j];
        if (a.isEmpty || b.isEmpty) continue;
        if (a.contains(b) || b.contains(a)) {
          shared.add(i);
          shared.add(j);
        }
      }
    }
    return [
      for (var i = 0; i < hits.length; i++)
        if (!shared.contains(i)) hits[i],
    ];
  }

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
