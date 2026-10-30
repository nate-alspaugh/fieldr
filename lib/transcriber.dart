import 'package:flutter/foundation.dart';

import 'spoken_timeline.dart';

abstract class Transcriber {
  ValueNotifier<String> get transcript;

  ValueNotifier<bool> get listening;

  ValueNotifier<bool> get paused;

  bool get isAvailable;

  String get committedText;

  String get partialText;

  Uint8List get takePcm;

  set onSentence(void Function(String sentence, double atSec)? handler);

  set onFirstMicAudio(void Function(int bufferMs)? handler);

  double get audioSeconds;

  int? spokenAtMs(String quote, {bool latest = false});

  List<SpokenWord> get words;

  Future<bool> init({void Function(String what, int percent)? onDownload});

  Future<void> start();

  Future<void> streamPcm(Uint8List pcm16);

  Future<void> pause();

  Future<void> resume();

  Future<void> stop();

  void dispose();
}
