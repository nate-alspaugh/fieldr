import 'dart:typed_data';

class Pcm16Decoder {
  int? _carry;

  void reset() => _carry = null;

  Float32List decode(Uint8List bytes) {
    final hasCarry = _carry != null;
    final sampleCount = (bytes.length + (hasCarry ? 1 : 0)) ~/ 2;
    final out = Float32List(sampleCount);

    var byteIndex = 0;
    for (var i = 0; i < sampleCount; i++) {
      final low = (i == 0 && hasCarry) ? _carry! : bytes[byteIndex++];
      final high = bytes[byteIndex++];
      var value = (high << 8) | low;
      if (value >= 0x8000) value -= 0x10000;
      out[i] = value / 32768.0;
    }
    _carry = byteIndex < bytes.length ? bytes[byteIndex] : null;
    return out;
  }
}
