import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:field_note_capture/pcm16_decoder.dart';

void main() {
  test('decodes little-endian signed samples to the -1..1 range', () {
    final decoder = Pcm16Decoder();

    final samples = decoder.decode(Uint8List.fromList([
      0x00, 0x00,
      0x00, 0x80,
      0xFF, 0x7F,
    ]));

    expect(samples, hasLength(3));
    expect(samples[0], 0.0);
    expect(samples[1], -1.0);
    expect(samples[2], closeTo(1.0, 0.0001));
  });

  test('a chunk that is a misaligned view of a bigger buffer still decodes', () {
    final backing = Uint8List(16);
    backing[5] = 0x00;
    backing[6] = 0x80;
    final view = Uint8List.sublistView(backing, 5, 7);

    expect(view.offsetInBytes.isOdd, isTrue);
    expect(Pcm16Decoder().decode(view), [-1.0]);
  });

  test('an odd-length chunk carries its last byte into the next chunk', () {
    final decoder = Pcm16Decoder();

    final first = decoder.decode(Uint8List.fromList([0x00, 0x00, 0x00]));
    final second = decoder.decode(Uint8List.fromList([0x80]));

    expect(first, hasLength(1));
    expect(first[0], 0.0);
    expect(second, hasLength(1));
    expect(second[0], -1.0);
  });

  test('reset drops a pending carry byte so a new entry starts clean', () {
    final decoder = Pcm16Decoder();
    decoder.decode(Uint8List.fromList([0x11]));

    decoder.reset();
    final samples = decoder.decode(Uint8List.fromList([0x00, 0x80]));

    expect(samples, [-1.0]);
  });
}
