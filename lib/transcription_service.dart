import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'transcriber.dart';

/// EAGER LISTENER core: the device's on-device speech recognizer, driven to run
/// CONTINUOUSLY and surface a cumulative transcript that grows word-by-word as the
/// rep talks. This replaces the old chunked-audio approach entirely — there is no
/// fixed-time buffering, no WAV wrapping, no audio handed to the LLM. The platform
/// recognizer (Gboard-quality on Pixel) emits partial hypotheses sub-second; we
/// stitch successive recognizer sessions into one running transcript.
///
/// Android's SpeechRecognizer ends a session on silence or a max duration, so to
/// stay "always on" we COMMIT the finished session's words and immediately start a
/// new one. [transcript] is the whole take so far (committed sessions + the live
/// partial of the current one).
///
/// ARCHITECTURE CONSTRAINT — keep mic capture SWAPPABLE. The platform recognizer
/// OWNS the mic (we get text, not a reusable PCM stream) and depends on Google's
/// speech service. That's the right, fast V1 choice, but it's the LESS portable
/// path for in-car (Android Auto / Automotive), where the system Assistant may
/// monopolize the mic/service. Do NOT bake "the recognizer owns the mic" deep into
/// the app: anything downstream should depend on [transcript], not on this being
/// the source — so we can later swap to own-the-mic (AudioRecord PCM) + a streaming
/// ASR (e.g. Moonshine) without a rewrite. See memory: mic-capture-swappable.
class PlatformTranscriber implements Transcriber {
  final SpeechToText _stt = SpeechToText();

  /// Whole-take transcript so far. Listeners (the UI + the coverage judge trigger)
  /// react to every change.
  @override
  final ValueNotifier<String> transcript = ValueNotifier<String>('');

  /// True while the recognizer is actively capturing (drives the REC indicator).
  @override
  final ValueNotifier<bool> listening = ValueNotifier<bool>(false);

  bool _available = false;
  bool _wantListening = false; // the user's intent, across session restarts
  String _committed = ''; // finalized words from completed sessions
  String _partial = ''; // live words from the current session
  Timer? _restartTimer; // exactly one in-flight restart (kills the collision loop)
  bool _starting = false; // guards against concurrent listen() entry

  @override
  bool get isAvailable => _available;

  /// Text the recognizer has FINALIZED across completed sessions — stable, render
  /// solid.
  @override
  String get committedText => _committed;

  /// The live, still-settling hypothesis for the current utterance — the recognizer
  /// may still rewrite it before it commits, so render it grey/italic.
  @override
  String get partialText => _partial.trim();

  /// One-time setup. Returns false if the device has no usable on-device speech
  /// recognition (itself a finding worth surfacing).
  @override
  Future<bool> init() async {
    _available = await _stt.initialize(
      onStatus: _onStatus,
      onError: _onError,
      // Give the recognizer a beat to finalize words before it reports 'done'.
      finalTimeout: const Duration(milliseconds: 800),
    );
    return _available;
  }

  @override
  Future<void> start() async {
    if (!_available) return;
    _committed = '';
    _partial = '';
    _wantListening = true;
    transcript.value = '';
    await _listen();
  }

  @override
  Future<void> stop() async {
    _wantListening = false;
    _restartTimer?.cancel();
    await _stt.stop();
    _commitPartial();
    listening.value = false;
    _emit();
  }

  Future<void> _listen() async {
    // _starting guards against two callbacks both passing the isListening check
    // before either session has actually started — the collision that produced
    // the error_client death-loop.
    if (!_wantListening || _stt.isListening || _starting) return;
    _starting = true;
    // ignore: avoid_print
    print('FNASR listen() committedLen=${_committed.length}');
    try {
      await _stt.listen(
        onResult: _onResult,
        listenOptions: SpeechListenOptions(
          partialResults: true, // the "eager" part — stream hypotheses as they form
          listenMode: ListenMode.dictation, // long-form, keep going through pauses
          cancelOnError: false,
          autoPunctuation: true,
          listenFor: const Duration(minutes: 5),
          // Finalize a clause after ~4s of silence so committed text flows steadily
          // into the whole transcript. (A longer pause tolerance made the recognizer
          // sit on one open session and update in chunky lurches / stalls — worse
          // than the occasional restart-seam it was meant to avoid.)
          pauseFor: const Duration(seconds: 4),
        ),
      );
    } catch (e) {
      // ignore: avoid_print
      print('FNASR listen() threw $e');
    } finally {
      _starting = false;
    }
    listening.value = _stt.isListening;
  }

  /// Schedule EXACTLY ONE restart. Both the session-end and error callbacks route
  /// through here, so they can never fire two overlapping listen() calls.
  void _scheduleRestart() {
    if (!_wantListening) return;
    _restartTimer?.cancel();
    _restartTimer = Timer(const Duration(milliseconds: 300), _listen);
  }

  void _onResult(SpeechRecognitionResult result) {
    _partial = result.recognizedWords;
    if (result.finalResult) {
      // ignore: avoid_print
      print('FNASR final words="${_partial.trim()}"');
      _commitPartial();
    }
    _emit();
  }

  void _onStatus(String status) {
    listening.value = _stt.isListening;
    // ignore: avoid_print
    print('FNASR status=$status committedLen=${_committed.length} '
        'partialLen=${_partial.trim().length}');
    // A session ended (silence / max duration). If the user is still recording,
    // commit what we got and seamlessly start the next session.
    if ((status == 'done' || status == 'notListening') && _wantListening) {
      _commitPartial();
      _scheduleRestart();
    }
  }

  void _onError(dynamic error) {
    // ignore: avoid_print
    print('FNASR error=$error');
    // Transient recognizer errors are common (e.g. brief no-match / speech timeout
    // on a pause). Keep going if the user still wants to record.
    if (_wantListening) _scheduleRestart();
  }

  void _commitPartial() {
    final p = _partial.trim();
    if (p.isEmpty) return;
    _committed = _committed.isEmpty ? p : '$_committed $p';
    _partial = '';
    // ignore: avoid_print
    print('FNASR commit committedLen=${_committed.length}');
  }

  void _emit() {
    final live = _partial.trim();
    transcript.value = live.isEmpty
        ? _committed
        : (_committed.isEmpty ? live : '$_committed $live');
  }

  @override
  void dispose() {
    _wantListening = false;
    _restartTimer?.cancel();
    _stt.cancel();
    transcript.dispose();
    listening.dispose();
  }
}
