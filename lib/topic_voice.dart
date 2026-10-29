import 'package:flutter/foundation.dart';

import 'diag_log.dart';
import 'note_writers.dart';
import 'transcriber.dart';

enum VoicePhase { listening, writing, preview, heardNothing }

class TopicVoiceController extends ChangeNotifier {
  TopicVoiceController({required this.speech, required this.writer});

  final Transcriber speech;
  final TopicWriter writer;

  VoicePhase _phase = VoicePhase.listening;
  TopicDraft? _draft;
  String _heard = '';
  bool _disposed = false;

  VoicePhase get phase => _phase;
  TopicDraft? get draft => _draft;
  String get heard =>
      _phase == VoicePhase.listening ? speech.transcript.value.trim() : _heard;

  Future<void> listen() async {
    _phase = VoicePhase.listening;
    _draft = null;
    _notify();
    speech.transcript.addListener(_notify);
    await speech.start();
  }

  Future<void> stop() async {
    if (_phase != VoicePhase.listening) return;
    await speech.stop();
    speech.transcript.removeListener(_notify);
    _heard = speech.transcript.value.trim();
    if (_heard.isEmpty) {
      _phase = VoicePhase.heardNothing;
      _notify();
      return;
    }
    _phase = VoicePhase.writing;
    _notify();
    try {
      _draft = await writer.draft(_heard);
    } catch (e) {
      DiagLog.line('FNTOPICVOICE failed: $e');
      _draft = TopicDraft(name: _heard, meaning: _heard);
    }
    _phase = VoicePhase.preview;
    _notify();
  }

  void edit({String? name, String? meaning}) {
    final d = _draft;
    if (d == null) return;
    _draft = TopicDraft(name: name ?? d.name, meaning: meaning ?? d.meaning);
    _notify();
  }

  Future<void> cancel() async {
    speech.transcript.removeListener(_notify);
    if (_phase == VoicePhase.listening) await speech.stop();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    speech.transcript.removeListener(_notify);
    super.dispose();
  }
}
