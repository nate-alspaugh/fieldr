import 'dart:io';

import 'package:flutter_edge_ai/flutter_edge_ai.dart';

import 'app_paths.dart';
import 'diag_log.dart';
import 'model_config.dart';

class Reply {
  const Reply({
    required this.text,
    required this.millis,
    required this.firstTokenMs,
    required this.outTokens,
  });

  final String text;
  final int millis;
  final int firstTokenMs;
  final int outTokens;
}

abstract class JudgeTurn {
  Future<int> sizeInTokens(String prompt);

  Future<Reply> ask(String prompt, {void Function(String piece)? onPiece});

  Future<void> close();
}

abstract class Judge {
  Future<JudgeTurn> open({required int maxOutputTokens});
}

class JudgeModel implements Judge {
  InferenceModel? _model;

  bool get isReady => _model != null;

  Future<void> ensureReady({
    void Function(String what, int percent)? onDownload,
  }) async {
    if (_model != null) return;
    const fileName = ModelConfig.llmModelFileName;
    final localPath = await _preloadedPath(fileName);
    if (localPath == null && Platform.isMacOS) {
      throw StateError('Copy $fileName into the app support folder first.');
    }
    final base = FlutterEdgeAi.installModel(
      modelType: ModelType.gemma4,
      fileType: ModelFileType.litertlm,
    );
    var install = localPath != null
        ? base.fromFile(localPath)
        : base.fromNetwork(ModelConfig.llmModelUrl);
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
    final dir = await AppPaths.files();
    final file = File('${dir.path}/$fileName');
    return file.existsSync() ? file.path : null;
  }

  @override
  Future<JudgeTurn> open({required int maxOutputTokens}) async {
    final model = _model;
    if (model == null) throw StateError('Call ensureReady() first.');
    return _SessionTurn(
      await model.createSession(topK: 1, maxOutputTokens: maxOutputTokens),
    );
  }

  void dispose() {
    _model?.close();
    _model = null;
  }
}

class _SessionTurn implements JudgeTurn {
  _SessionTurn(this._session);

  final InferenceModelSession _session;

  @override
  Future<int> sizeInTokens(String prompt) => _session.sizeInTokens(prompt);

  @override
  Future<void> close() => _session.close();

  @override
  Future<Reply> ask(
    String text, {
    void Function(String piece)? onPiece,
  }) async {
    final session = _session;
    final sw = Stopwatch()..start();
    await session.addQueryChunk(Message.text(text: text, isUser: true));
    final buffer = StringBuffer();
    var firstTokenMs = 0;
    var outTokens = 0;
    await for (final token in session.getResponseAsync()) {
      if (outTokens == 0) firstTokenMs = sw.elapsedMilliseconds;
      outTokens++;
      buffer.write(token);
      onPiece?.call(token);
    }
    return Reply(
      text: buffer.toString(),
      millis: sw.elapsedMilliseconds,
      firstTokenMs: firstTokenMs,
      outTokens: outTokens,
    );
  }
}
