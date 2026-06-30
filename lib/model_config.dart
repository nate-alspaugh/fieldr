/// On-device model provisioning constants.
///
/// The model is pushed onto the device over USB (instant first launch); if it is
/// not found, the app falls back to a one-time token-free download (~2.59 GB) from
/// the PUBLIC litert-community repo. Used by [GemmaCoverageJudge].
class ModelConfig {
  ModelConfig._();

  /// Filename of the model pushed into the app's external files dir.
  static const String localModelFileName = 'gemma-4-E2B-it.litertlm';

  /// Fallback download URL (public repo — no token, no license click).
  static const String modelUrl =
      'https://huggingface.co/litert-community/gemma-4-E2B-it-litert-lm/resolve/main/gemma-4-E2B-it.litertlm';

  /// Context window. The transcript + outline + reply fit comfortably in 4096.
  static const int maxTokens = 4096;

  // ── Live coverage fast-path: on-device sentence embeddings ────────────────
  // Gecko 110M (English), 256-token quantized build — small + fast, runs on the
  // same LiteRT runtime as Gemma. Public litert-community repo: no token, no
  // license click (same hosting as the model above). install() is idempotent,
  // so this ~109 MB pair downloads once and is skipped on later launches.
  static const String embedderModelUrl =
      'https://huggingface.co/litert-community/Gecko-110m-en/resolve/main/Gecko_256_quant.tflite';
  static const String embedderTokenizerUrl =
      'https://huggingface.co/litert-community/Gecko-110m-en/resolve/main/sentencepiece.model';

  /// Cosine bar a coverage point must clear (against a transcript window) to
  /// latch covered. Starting point — calibrated live on device.
  static const double coverageThreshold = 0.6;

  /// How many trailing transcript characters each pass embeds (recent speech +
  /// the live partial). Short enough to stay a sharp, single-topic match.
  static const int coverageWindowChars = 220;
}
