import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'diag_log.dart';
import 'transcriber.dart';

/// EAGER LISTENER engine: ML Kit GenAI on-device streaming speech recognition,
/// bridged from native Android (see MainActivity.kt). Unlike the platform
/// SpeechRecognizer, this is a continuous stream — partial hypotheses flow in and
/// finalize without the per-utterance stop/start seams. We stitch finalized
/// segments into [committedText] and keep the live hypothesis in [partialText].
class MlKitTranscriber implements Transcriber {
  static const MethodChannel _method = MethodChannel('fieldnote/asr');
  static const EventChannel _events = EventChannel('fieldnote/asr/events');

  @override
  final ValueNotifier<String> transcript = ValueNotifier<String>('');

  @override
  final ValueNotifier<bool> listening = ValueNotifier<bool>(false);

  bool _available = false;
  String _committed = '';
  String _partial = '';
  StreamSubscription<dynamic>? _sub;

  @override
  bool get isAvailable => _available;

  @override
  String get committedText => _committed;

  @override
  String get partialText => _partial.trim();

  @override
  Future<bool> init() async {
    _sub ??= _events.receiveBroadcastStream().listen(_onEvent);
    try {
      // 'available' | 'downloading' | 'unavailable'
      final status = await _method.invokeMethod<String>('init');
      _available = status == 'available' || status == 'downloading';
      return _available;
    } catch (e) {
      DiagLog.line('FNASR mlkit init failed: $e');
      _available = false;
      return false;
    }
  }

  @override
  Future<void> start() async {
    _committed = '';
    _partial = '';
    transcript.value = '';
    await _method.invokeMethod('start');
    listening.value = true;
  }

  @override
  Future<void> stop() async {
    await _method.invokeMethod('stop');
    _commitPartial();
    listening.value = false;
    _emit();
  }

  void _onEvent(dynamic event) {
    if (event is! Map) return;
    final type = event['type'];
    DiagLog.line('FNASR mlkit type=$type text="${event['text'] ?? ''}"');
    switch (type) {
      case 'partial':
        _partial = (event['text'] as String?) ?? '';
        _emit();
        break;
      case 'final':
        _partial = (event['text'] as String?) ?? _partial;
        _commitPartial();
        _emit();
        break;
      case 'status':
        if (event['status'] == 'available') _available = true;
        break;
      case 'completed':
        listening.value = false;
        break;
      case 'error':
        // best-effort; surfaced in the log for the spike
        break;
    }
  }

  void _commitPartial() {
    final p = _partial.trim();
    if (p.isEmpty) return;
    _committed = _committed.isEmpty ? p : '$_committed $p';
    _partial = '';
  }

  void _emit() {
    final live = _partial.trim();
    transcript.value = live.isEmpty
        ? _committed
        : (_committed.isEmpty ? live : '$_committed $live');
  }

  @override
  void dispose() {
    _sub?.cancel();
    _method.invokeMethod('dispose');
    transcript.dispose();
    listening.dispose();
  }
}
