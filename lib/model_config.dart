class ModelConfig {
  ModelConfig._();

  static const String asrRepo =
      'https://huggingface.co/csukuangfj/sherpa-onnx-nemo-streaming-fast-conformer-transducer-en-480ms-int8/resolve/main';

  static const Map<String, String> asrFiles = {
    'fc-encoder.onnx': '$asrRepo/encoder.int8.onnx',
    'fc-decoder.onnx': '$asrRepo/decoder.int8.onnx',
    'fc-joiner.onnx': '$asrRepo/joiner.int8.onnx',
    'fc-tokens.txt': '$asrRepo/tokens.txt',
  };

  static const int sampleRate = 16000;

  static const int asrThreads = 4;

  static const int asrChunkShiftMs = 560;

  static const bool asrEndpoints =
      bool.fromEnvironment('FN_ASR_ENDPOINTS', defaultValue: true);

  static const int llmMaxTokens = 4096;

  static const String llmModelFileName = 'gemma-4-E2B-it.litertlm';

  static const String llmModelUrl =
      'https://huggingface.co/litert-community/gemma-4-E2B-it-litert-lm/resolve/main/gemma-4-E2B-it.litertlm';
}
