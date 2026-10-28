import 'dart:math';

class SpokenTimeline {
  final StringBuffer _committedFlat = StringBuffer();
  final List<int> _committedMs = [];
  String _partialFlat = '';
  List<int> _partialMs = const [];

  static final RegExp _notWordChar = RegExp(r'[^a-z0-9]');

  void reset() {
    _committedFlat.clear();
    _committedMs.clear();
    _partialFlat = '';
    _partialMs = const [];
  }

  void showPartial(
    List<String> tokens,
    List<double> timestampsSec, {
    required int segmentStartMs,
  }) {
    final flat = StringBuffer();
    final ms = <int>[];
    final count = min(tokens.length, timestampsSec.length);
    for (var i = 0; i < count; i++) {
      final piece = tokens[i].toLowerCase().replaceAll(_notWordChar, '');
      if (piece.isEmpty) continue;
      final at = segmentStartMs + (timestampsSec[i] * 1000).round();
      flat.write(piece);
      for (var c = 0; c < piece.length; c++) {
        ms.add(at);
      }
    }
    _partialFlat = flat.toString();
    _partialMs = ms;
  }

  void commitPartial() {
    _committedFlat.write(_partialFlat);
    _committedMs.addAll(_partialMs);
    _partialFlat = '';
    _partialMs = const [];
  }

  int? lastWordSpokenAtMs(String quote) {
    final needle = quote.toLowerCase().replaceAll(_notWordChar, '');
    if (needle.isEmpty) return null;
    final flat = '$_committedFlat$_partialFlat';
    final at = flat.indexOf(needle);
    if (at < 0) return null;
    final last = at + needle.length - 1;
    return last < _committedMs.length
        ? _committedMs[last]
        : _partialMs[last - _committedMs.length];
  }
}
