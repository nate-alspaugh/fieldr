import 'package:flutter/foundation.dart';

/// Swappable transcription engine — the "mic" seam.
///
/// Anything downstream (UI, coverage judge) depends ONLY on this interface, never
/// on a concrete recognizer, so we can move between the platform recognizer, an
/// on-device streaming ASR (sherpa-onnx / ML Kit GenAI Speech), or cloud streaming
/// without touching the screen or the judge. See memory: mic-capture-swappable.
abstract class Transcriber {
  /// Whole-take transcript so far (committed + live partial). Fires on every change.
  ValueNotifier<String> get transcript;

  /// True while audio is actively being captured (drives the REC indicator).
  ValueNotifier<bool> get listening;

  /// False if this engine can't run on the device.
  bool get isAvailable;

  /// Finalized, stable text — render solid.
  String get committedText;

  /// Live, still-settling hypothesis — render grey/italic.
  String get partialText;

  /// One-time setup; returns false if the engine is unavailable on this device.
  Future<bool> init();

  /// Begin a fresh take (clears the prior transcript).
  Future<void> start();

  /// End the take.
  Future<void> stop();

  void dispose();
}
