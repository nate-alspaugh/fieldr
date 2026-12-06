import 'dart:typed_data';

import 'package:record/record.dart';

class MicFormat {
  const MicFormat({required this.sampleRate, required this.channels});

  MicFormat.of(RecordConfig config)
      : sampleRate = config.sampleRate,
        channels = config.numChannels;

  final int sampleRate;
  final int channels;

  @override
  String toString() => 'rate=$sampleRate channels=$channels';
}

class MonoPcm16 {
  MonoPcm16({required this.from, required this.toRate});

  final MicFormat from;
  final int toRate;

  final BytesBuilder _partialFrame = BytesBuilder();
  int _lastSample = 0;
  double _nextAt = 0;

  Uint8List convert(Uint8List chunk) {
    if (from.channels == 1 && from.sampleRate == toRate) return chunk;
    final mono = _mixFrames(chunk);
    return _littleEndian(from.sampleRate == toRate ? mono : _resample(mono));
  }

  Int16List _mixFrames(Uint8List chunk) {
    _partialFrame.add(chunk);
    final bytes = _partialFrame.takeBytes();
    final frameBytes = from.channels * 2;
    final whole = bytes.length - bytes.length % frameBytes;
    _partialFrame.add(Uint8List.sublistView(bytes, whole));

    final view = ByteData.sublistView(bytes, 0, whole);
    final mono = Int16List(whole ~/ frameBytes);
    for (var frame = 0; frame < mono.length; frame++) {
      var sum = 0;
      for (var channel = 0; channel < from.channels; channel++) {
        final at = (frame * from.channels + channel) * 2;
        sum += view.getInt16(at, Endian.little);
      }
      mono[frame] = (sum / from.channels).round();
    }
    return mono;
  }

  Int16List _resample(Int16List mono) {
    final step = from.sampleRate / toRate;
    final out = <int>[];
    while (_nextAt.floor() + 1 < mono.length) {
      final i = _nextAt.floor();
      final before = i < 0 ? _lastSample : mono[i];
      final after = mono[i + 1];
      out.add((before + (after - before) * (_nextAt - i)).round());
      _nextAt += step;
    }
    _nextAt -= mono.length;
    if (mono.isNotEmpty) _lastSample = mono.last;
    return Int16List.fromList(out);
  }

  static Uint8List _littleEndian(Int16List samples) {
    final out = ByteData(samples.length * 2);
    for (var i = 0; i < samples.length; i++) {
      out.setInt16(i * 2, samples[i], Endian.little);
    }
    return out.buffer.asUint8List();
  }
}

Future<Stream<Uint8List>> startMonoMic(
  AudioRecorder recorder,
  RecordConfig asked, {
  void Function(MicFormat opened)? onReopened,
}) async {
  var pcm = MonoPcm16(from: MicFormat.of(asked), toRate: asked.sampleRate);
  await recorder.setOnConfigChanged((opened) {
    pcm = MonoPcm16(from: MicFormat.of(opened), toRate: asked.sampleRate);
    onReopened?.call(pcm.from);
  });
  final raw = await recorder.startStream(asked);
  return raw
      .map((chunk) => pcm.convert(chunk))
      .where((mono) => mono.isNotEmpty);
}
