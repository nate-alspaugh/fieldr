import 'package:flutter/foundation.dart';

import 'diag_log.dart';
import 'model_config.dart';

typedef Prepare = Future<void> Function(
  void Function(String what, int percent) onProgress,
);

enum Readiness { notStarted, downloading, ready, failed }

class ModelReadiness extends ChangeNotifier {
  ModelReadiness({required this.prepareSpeech, required this.prepareModel});

  final Prepare prepareSpeech;
  final Prepare prepareModel;

  static const double _speechShare = 0.06;

  Readiness _state = Readiness.notStarted;
  int _percent = 0;
  String? _error;
  Future<void>? _running;

  Readiness get state => _state;
  int get percent => _percent;
  String? get error => _error;
  bool get isReady => _state == Readiness.ready;

  Future<void> start() => _running ??= _run();

  Future<void> retry() {
    if (_state != Readiness.failed) return start();
    _running = null;
    return start();
  }

  Future<void> _run() async {
    _state = Readiness.downloading;
    _error = null;
    notifyListeners();
    final speechFiles = ModelConfig.asrFiles.keys.toList();
    try {
      await prepareSpeech((what, p) {
        final done = speechFiles.indexOf(what).clamp(0, speechFiles.length);
        _report(((done + p / 100) / speechFiles.length) * _speechShare);
      });
      _report(_speechShare);
      await prepareModel(
        (what, p) => _report(_speechShare + (1 - _speechShare) * p / 100),
      );
      _percent = 100;
      _state = Readiness.ready;
      DiagLog.line('FNREADY ready');
    } catch (e) {
      _state = Readiness.failed;
      _error = '$e';
      _running = null;
      DiagLog.line('FNREADY failed: $e');
    }
    notifyListeners();
  }

  void _report(double share) {
    final next = (share * 100).floor().clamp(0, 99);
    if (next == _percent) return;
    _percent = next;
    notifyListeners();
  }
}
