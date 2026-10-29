import 'dart:io';

import 'package:flutter_edge_ai/flutter_edge_ai.dart';
import 'package:path_provider/path_provider.dart';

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

class JudgeModel {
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
    final dir = Platform.isAndroid
        ? await getExternalStorageDirectory()
        : await getApplicationSupportDirectory();
    if (dir == null) return null;
    final file = File('${dir.path}/$fileName');
    return file.existsSync() ? file.path : null;
  }

  Future<InferenceModelSession> openSession({required int maxOutputTokens}) {
    final model = _model;
    if (model == null) throw StateError('Call ensureReady() first.');
    return model.createSession(topK: 1, maxOutputTokens: maxOutputTokens);
  }

  static Future<Reply> ask(InferenceModelSession session, String text) async {
    final sw = Stopwatch()..start();
    await session.addQueryChunk(Message.text(text: text, isUser: true));
    final buffer = StringBuffer();
    var firstTokenMs = 0;
    var outTokens = 0;
    await for (final token in session.getResponseAsync()) {
      if (outTokens == 0) firstTokenMs = sw.elapsedMilliseconds;
      outTokens++;
      buffer.write(token);
    }
    return Reply(
      text: buffer.toString(),
      millis: sw.elapsedMilliseconds,
      firstTokenMs: firstTokenMs,
      outTokens: outTokens,
    );
  }

  void dispose() {
    _model?.close();
    _model = null;
  }
}
