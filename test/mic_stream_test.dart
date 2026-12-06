import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:record/record.dart';

import 'package:field_note_capture/mic_stream.dart';

const asked = RecordConfig(
  encoder: AudioEncoder.pcm16bits,
  sampleRate: 16000,
  numChannels: 1,
);

class FakeMic extends RecordPlatform {
  FakeMic({required this.opens});

  final RecordConfig Function(RecordConfig asked) opens;
  final StreamController<Uint8List> chunks = StreamController<Uint8List>();
  void Function(RecordConfig config)? _onConfigChanged;

  @override
  Future<void> create(String recorderId) async {}

  @override
  Future<void> dispose(String recorderId) async {}

  @override
  Stream<RecordState> onStateChanged(String recorderId) =>
      const Stream<RecordState>.empty();

  @override
  void setOnConfigChanged(
    String recorderId,
    void Function(RecordConfig config)? handler,
  ) =>
      _onConfigChanged = handler;

  @override
  Future<Stream<Uint8List>> startStream(
    String recorderId,
    RecordConfig config,
  ) async {
    final opened = opens(config);
    if (opened.sampleRate != config.sampleRate ||
        opened.numChannels != config.numChannels) {
      _onConfigChanged?.call(opened);
    }
    return chunks.stream;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      super.noSuchMethod(invocation);
}

Int16List speech(int samples, {int rate = 16000, double hz = 220}) =>
    Int16List.fromList([
      for (var i = 0; i < samples; i++)
        (9000 * sin(2 * pi * hz * i / rate)).round(),
    ]);

Uint8List le16(Iterable<int> samples) {
  final list = samples.toList();
  final out = ByteData(list.length * 2);
  for (var i = 0; i < list.length; i++) {
    out.setInt16(i * 2, list[i], Endian.little);
  }
  return out.buffer.asUint8List();
}

Int16List samplesOf(Uint8List bytes) {
  final view = ByteData.sublistView(bytes);
  return Int16List.fromList([
    for (var i = 0; i + 1 < bytes.length; i += 2)
      view.getInt16(i, Endian.little),
  ]);
}

List<Uint8List> unevenChunks(Uint8List bytes) {
  const sizes = [3, 1001, 6, 640, 7];
  final out = <Uint8List>[];
  var off = 0;
  var k = 0;
  while (off < bytes.length) {
    final end = min(off + sizes[k++ % sizes.length], bytes.length);
    out.add(Uint8List.sublistView(bytes, off, end));
    off = end;
  }
  return out;
}

void main() {
  late RecordPlatform realPlatform;

  setUp(() => realPlatform = RecordPlatform.instance);
  tearDown(() => RecordPlatform.instance = realPlatform);

  Future<Uint8List> record(FakeMic mic, List<Uint8List> sent) async {
    RecordPlatform.instance = mic;
    final heard = await startMonoMic(AudioRecorder(), asked);
    final got = heard.toList();
    for (final chunk in sent) {
      mic.chunks.add(chunk);
    }
    await mic.chunks.close();
    final out = BytesBuilder();
    for (final chunk in await got) {
      out.add(chunk);
    }
    return out.takeBytes();
  }

  test('a mic the platform reopened as stereo is kept as mono at real length',
      () async {
    final voice = speech(16000 * 3);
    final stereo = le16([
      for (final s in voice) ...[s, s],
    ]);
    final mic = FakeMic(opens: (c) => c.copyWith(numChannels: 2));

    final kept = await record(mic, unevenChunks(stereo));

    expect(kept.length / 2 / 16000, 3.0);
    expect(samplesOf(kept), voice);
  });

  test('two different channels are mixed into one, not dropped', () async {
    final mic = FakeMic(opens: (c) => c.copyWith(numChannels: 2));

    final kept = await record(mic, [
      le16([1000, 3000, -2000, 0, 0, 500]),
    ]);

    expect(samplesOf(kept), [2000, -1000, 250]);
  });

  test('a mic the platform reopened at 44.1 kHz is brought to 16 kHz',
      () async {
    final mic = FakeMic(opens: (c) => c.copyWith(sampleRate: 44100));
    final sent = le16(speech(44100 * 2, rate: 44100));

    final kept = samplesOf(await record(mic, unevenChunks(sent)));

    expect(kept.length, closeTo(16000 * 2, 1));
    final expected = speech(kept.length);
    for (var i = 0; i < kept.length; i++) {
      expect(kept[i], closeTo(expected[i], 4), reason: 'sample $i');
    }
  });

  test('a mic opened as asked passes its bytes through untouched', () async {
    final mic = FakeMic(opens: (c) => c);
    final sent = le16(speech(16000));

    final kept = await record(mic, unevenChunks(sent));

    expect(kept, sent);
  });
}
