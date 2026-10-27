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

  static const int llmMaxTokens = 2048;

  static const bool useSmallJudge = false;

  static const bool useBigJudge = false;

  static const String llmModelFileName = 'gemma-4-E2B-it.litertlm';

  static const String llmModelUrl =
      'https://huggingface.co/litert-community/gemma-4-E2B-it-litert-lm/resolve/main/gemma-4-E2B-it.litertlm';

  static const String bigJudgeFileName = 'gemma-4-E4B-it.litertlm';

  static const String bigJudgeUrl =
      'https://huggingface.co/litert-community/gemma-4-E4B-it-litert-lm/resolve/main/$bigJudgeFileName';

  static const String smallJudgeFileName =
      'qwen3_0.6b_nothink_q4_block32_ekv1280.litertlm';

  static const String smallJudgeUrl =
      'https://huggingface.co/litert-community/Qwen3-0.6B-int4/resolve/main/$smallJudgeFileName';
}
