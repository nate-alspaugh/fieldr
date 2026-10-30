import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'diag_log.dart';
import 'spoken_timeline.dart';
import 'transcriber.dart';
import 'wav.dart';

class FeedTranscriber implements Transcriber {
  FeedTranscriber(this._inner, this.wavPath);

  final Transcriber _inner;
  String wavPath;
  Future<void> _fed = Future<void>.value();

  Future<void> get fed => _fed;

  static const String wavFromEnvironment = String.fromEnvironment(
    'FN_FEED_WAV',
  );

  @override
  ValueNotifier<String> get transcript => _inner.transcript;

  @override
  ValueNotifier<bool> get listening => _inner.listening;

  @override
  ValueNotifier<bool> get paused => _inner.paused;

  @override
  bool get isAvailable => _inner.isAvailable;

  @override
  String get committedText => _inner.committedText;

  @override
  String get partialText => _inner.partialText;

  @override
  Uint8List get takePcm => _inner.takePcm;

  @override
  set onSentence(void Function(String sentence, double atSec)? handler) =>
      _inner.onSentence = handler;

  @override
  set onFirstMicAudio(void Function(int bufferMs)? handler) =>
      _inner.onFirstMicAudio = handler;

  @override
  double get audioSeconds => _inner.audioSeconds;

  @override
  int? spokenAtMs(String quote, {bool latest = false}) =>
      _inner.spokenAtMs(quote, latest: latest);

  @override
  List<SpokenWord> get words => _inner.words;

  @override
  Future<bool> init({void Function(String what, int percent)? onDownload}) =>
      _inner.init(onDownload: onDownload);

  @override
  Future<void> start() async {
    final file = File(wavPath);
    final bytes = await file.readAsBytes();
    DiagLog.line(
      'FNFEED streaming $wavPath ${bytes.length}B in place of the mic',
    );
    _fed = _inner.streamPcm(Uint8List.sublistView(bytes, wavHeaderBytes));
  }

  @override
  Future<void> streamPcm(Uint8List pcm16) => _inner.streamPcm(pcm16);

  @override
  Future<void> pause() async {}

  @override
  Future<void> resume() async {}

  @override
  Future<void> stop() => _inner.stop();

  @override
  void dispose() => _inner.dispose();
}
