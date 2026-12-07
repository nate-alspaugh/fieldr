import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:record/record.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import 'diag_log.dart';
import 'mic_stream.dart';
import 'model_config.dart';
import 'model_store.dart';
import 'pcm16_decoder.dart';
import 'spoken_timeline.dart';
import 'transcriber.dart';

class SherpaTranscriber implements Transcriber {
  @override
  final ValueNotifier<String> transcript = ValueNotifier<String>('');

  @override
  final ValueNotifier<bool> listening = ValueNotifier<bool>(false);

  @override
  final ValueNotifier<bool> paused = ValueNotifier<bool>(false);

  final AudioRecorder _recorder = AudioRecorder();

  sherpa.OnlineRecognizer? _recognizer;
  sherpa.OnlineStream? _stream;
  StreamSubscription<Uint8List>? _audioSub;
  StreamSubscription<RecordState>? _stateSub;

  final Pcm16Decoder _pcm = Pcm16Decoder();
  final BytesBuilder _take = BytesBuilder(copy: false);
  final SpokenTimeline _timeline = SpokenTimeline();
  int _segmentStartMs = 0;
  int _decodes = 0;
  bool _fromMic = false;
  bool _streaming = false;

  bool _available = false;
  String _committed = '';
  String _partial = '';

  @override
  void Function(String sentence, double atSec)? onSentence;

  @override
  void Function(int bufferMs)? onFirstMicAudio;

  @override
  bool get isAvailable => _available;

  @override
  String get committedText => _committed;

  @override
  String get partialText => _partial.trim();

  @override
  Uint8List get takePcm => _take.toBytes();

  @override
  double get audioSeconds => _take.length / 2 / ModelConfig.sampleRate;

  @override
  int? spokenAtMs(String quote, {bool latest = false}) =>
      _timeline.lastWordSpokenAtMs(quote, latest: latest);

  @override
  List<SpokenWord> get words => _timeline.words;

  @override
  Future<bool> init({
    void Function(String what, int percent)? onDownload,
  }) async {
    try {
      final paths = await ModelStore.ensure(
        ModelConfig.asrFiles,
        onProgress: onDownload,
      );
      sherpa.initBindings();
      _recognizer = sherpa.OnlineRecognizer(
        sherpa.OnlineRecognizerConfig(
          model: sherpa.OnlineModelConfig(
            transducer: sherpa.OnlineTransducerModelConfig(
              encoder: paths['fc-encoder.onnx']!,
              decoder: paths['fc-decoder.onnx']!,
              joiner: paths['fc-joiner.onnx']!,
            ),
            tokens: paths['fc-tokens.txt']!,
            numThreads: ModelConfig.asrThreads,
          ),
          enableEndpoint: ModelConfig.asrEndpoints,
          rule1MinTrailingSilence: 2.4,
          rule2MinTrailingSilence: 1.1,
          rule3MinUtteranceLength: 10,
        ),
      );
      _available = true;
      DiagLog.line('FNASR sherpa ready');
      return true;
    } catch (e) {
      DiagLog.line('FNASR sherpa init failed: $e');
      _available = false;
      return false;
    }
  }

  @override
  Future<void> start() async {
    final recognizer = _recognizer;
    if (recognizer == null) return;
    if (!await _recorder.hasPermission()) {
      DiagLog.line('FNASR mic permission refused');
      return;
    }
    _reset(recognizer);
    _fromMic = true;

    final audio = await startMonoMic(
      _recorder,
      const RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: ModelConfig.sampleRate,
        numChannels: 1,
        echoCancel: false,
        noiseSuppress: false,
        audioInterruption: AudioInterruptionMode.pauseResume,
      ),
      onReopened: (opened) => DiagLog.line('FNASR mic opened as $opened, '
          'kept as rate=${ModelConfig.sampleRate} channels=1'),
    );
    _audioSub = audio.listen(_onAudio, onError: (Object e) {
      DiagLog.line('FNASR audio stream error: $e');
    });
    _stateSub = _recorder.onStateChanged().listen(_onRecordState);
    listening.value = true;
    DiagLog.line('FNASR listening');
  }

  void _onRecordState(RecordState state) {
    final nowPaused = state == RecordState.pause;
    if (state == RecordState.stop || nowPaused == paused.value) return;
    if (nowPaused) {
      _endSegment();
      _emit();
    }
    paused.value = nowPaused;
    DiagLog.line('FNASR ${nowPaused ? 'paused' : 'resumed'} '
        'at=${audioSeconds.toStringAsFixed(2)}s');
  }

  @override
  Future<void> pause() => _recorder.pause();

  @override
  Future<void> resume() => _recorder.resume();

  void _reset(sherpa.OnlineRecognizer recognizer) {
    _committed = '';
    _partial = '';
    _pcm.reset();
    _take.clear();
    _timeline.reset();
    _segmentStartMs = 0;
    _decodes = 0;
    _fromMic = false;
    transcript.value = '';
    _stream?.free();
    _stream = recognizer.createStream();
  }

  @override
  Future<void> streamPcm(Uint8List pcm16) async {
    final recognizer = _recognizer;
    if (recognizer == null) return;
    _reset(recognizer);
    listening.value = true;
    DiagLog.line('FNASR streaming ${pcm16.length}B '
        '${(pcm16.length / 2 / ModelConfig.sampleRate).toStringAsFixed(1)}s '
        'at real-time pace');
    const chunkBytes = 3200;
    final pace = Stopwatch()..start();
    _streaming = true;
    for (var off = 0; _streaming && off < pcm16.length; off += chunkBytes) {
      final end =
          off + chunkBytes > pcm16.length ? pcm16.length : off + chunkBytes;
      _onAudio(Uint8List.sublistView(pcm16, off, end));
      final audioMs = (end / 2 / ModelConfig.sampleRate * 1000).round();
      final behind = audioMs - pace.elapsedMilliseconds;
      if (behind > 0) {
        await Future<void>.delayed(Duration(milliseconds: behind));
      }
    }
    pace.stop();
    _streaming = false;
  }

  @override
  Future<void> stop() async {
    _streaming = false;
    await _stateSub?.cancel();
    _stateSub = null;
    paused.value = false;
    await _audioSub?.cancel();
    _audioSub = null;
    await _recorder.stop();
    final recognizer = _recognizer;
    final stream = _stream;
    if (recognizer != null && stream != null) {
      stream.inputFinished();
      while (recognizer.isReady(stream)) {
        recognizer.decode(stream);
        _decodes++;
      }
      _show(recognizer.getResult(stream));
      _commitPartial();
    }
    listening.value = false;
    _emit();
    DiagLog.line('FNASR stopped committedLen=${_committed.length}');
  }

  void _onAudio(Uint8List bytes) {
    final recognizer = _recognizer;
    final stream = _stream;
    if (recognizer == null || stream == null) return;

    if (_fromMic && _take.length == 0) {
      onFirstMicAudio
          ?.call((bytes.length / 2 / ModelConfig.sampleRate * 1000).round());
    }
    _take.add(bytes);
    final samples = _pcm.decode(bytes);
    if (samples.isEmpty) return;
    stream.acceptWaveform(
      samples: samples,
      sampleRate: ModelConfig.sampleRate,
    );
    while (recognizer.isReady(stream)) {
      recognizer.decode(stream);
      _decodes++;
    }
    _show(recognizer.getResult(stream));
    if (recognizer.isEndpoint(stream)) _endSegment();
    _emit();
  }

  void _endSegment() {
    final recognizer = _recognizer;
    final stream = _stream;
    if (recognizer == null || stream == null) return;
    _commitPartial();
    recognizer.reset(stream);
    _segmentStartMs = _decodes * ModelConfig.asrChunkShiftMs;
    final receivedMs = (audioSeconds * 1000).round();
    DiagLog.line('FNASR segment decodes=$_decodes '
        'startMs=$_segmentStartMs receivedMs=$receivedMs '
        'tailMs=${receivedMs - _segmentStartMs}');
  }

  void _show(sherpa.OnlineRecognizerResult result) {
    _partial = result.text;
    _timeline.showPartial(
      result.tokens,
      result.timestamps,
      segmentStartMs: _segmentStartMs,
    );
  }

  void _commitPartial() {
    final p = _partial.trim();
    if (p.isEmpty) return;
    _committed = _committed.isEmpty ? p : '$_committed $p';
    _partial = '';
    _timeline.commitPartial();
    final at = audioSeconds;
    DiagLog.line('FNASR sentence at=${at.toStringAsFixed(2)}s "$p"');
    onSentence?.call(p, at);
  }

  void _emit() {
    final live = _partial.trim();
    transcript.value = live.isEmpty
        ? _committed
        : (_committed.isEmpty ? live : '$_committed $live');
  }

  @override
  void dispose() {
    _stateSub?.cancel();
    _audioSub?.cancel();
    _recorder.dispose();
    _stream?.free();
    _recognizer?.free();
    transcript.dispose();
    listening.dispose();
    paused.dispose();
  }
}
