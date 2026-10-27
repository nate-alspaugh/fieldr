import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:field_note_capture/wav.dart';

void main() {
  String tagAt(Uint8List b, int offset, int length) =>
      String.fromCharCodes(b.sublist(offset, offset + length));

  test('writes a 44-byte header a player can read', () {
    final pcm = Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8]);

    final wav = wavFromPcm16(pcm, sampleRate: 22050);
    final head = ByteData.view(wav.buffer);

    expect(wav.length, 44 + pcm.length);
    expect(tagAt(wav, 0, 4), 'RIFF');
    expect(tagAt(wav, 8, 4), 'WAVE');
    expect(tagAt(wav, 12, 4), 'fmt ');
    expect(tagAt(wav, 36, 4), 'data');
    expect(head.getUint32(4, Endian.little), 36 + pcm.length);
    expect(head.getUint16(22, Endian.little), 1);
    expect(head.getUint32(40, Endian.little), pcm.length);
  });

  test('carries the synthesizer rate through instead of assuming 16k', () {
    final a = wavFromPcm16(Uint8List(4), sampleRate: 22050);
    final b = wavFromPcm16(Uint8List(4), sampleRate: 24000);

    expect(ByteData.view(a.buffer).getUint32(24, Endian.little), 22050);
    expect(ByteData.view(b.buffer).getUint32(24, Endian.little), 24000);
    expect(ByteData.view(a.buffer).getUint32(28, Endian.little), 22050 * 2);
  });

  test('the samples land after the header, unmodified', () {
    final pcm = Uint8List.fromList([0x00, 0x80, 0xFF, 0x7F]);

    final wav = wavFromPcm16(pcm, sampleRate: 22050);

    expect(wav.sublist(44), pcm);
  });
}
