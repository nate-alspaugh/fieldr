import 'dart:math';

class SpokenWord {
  const SpokenWord({
    required this.text,
    required this.startMs,
    required this.lastTokenMs,
  });

  final String text;
  final int startMs;
  final int lastTokenMs;

  Map<String, Object> toJson() =>
      {'text': text, 'startMs': startMs, 'lastTokenMs': lastTokenMs};
}

class SpokenTimeline {
  final StringBuffer _committedFlat = StringBuffer();
  final List<int> _committedMs = [];
  final List<SpokenWord> _committedWords = [];
  String _partialFlat = '';
  List<int> _partialMs = const [];
  List<SpokenWord> _partialWords = const [];

  List<SpokenWord> get words => [..._committedWords, ..._partialWords];

  static final RegExp _notWordChar = RegExp(r'[^a-z0-9]');

  static final RegExp _wordStart = RegExp('[ \u2581]');

  void reset() {
    _committedFlat.clear();
    _committedMs.clear();
    _committedWords.clear();
    _partialFlat = '';
    _partialMs = const [];
    _partialWords = const [];
  }

  void showPartial(
    List<String> tokens,
    List<double> timestampsSec, {
    required int segmentStartMs,
  }) {
    final flat = StringBuffer();
    final ms = <int>[];
    final words = <SpokenWord>[];
    final count = min(tokens.length, timestampsSec.length);
    for (var i = 0; i < count; i++) {
      final at = segmentStartMs + (timestampsSec[i] * 1000).round();
      final text = tokens[i].replaceAll(_wordStart, '').trim();
      if (text.isNotEmpty) {
        if (words.isNotEmpty && !_wordStart.hasMatch(tokens[i][0])) {
          final head = words.removeLast();
          words.add(SpokenWord(
            text: '${head.text}$text',
            startMs: head.startMs,
            lastTokenMs: at,
          ));
        } else {
          words.add(SpokenWord(text: text, startMs: at, lastTokenMs: at));
        }
      }
      final piece = tokens[i].toLowerCase().replaceAll(_notWordChar, '');
      if (piece.isEmpty) continue;
      flat.write(piece);
      for (var c = 0; c < piece.length; c++) {
        ms.add(at);
      }
    }
    _partialFlat = flat.toString();
    _partialMs = ms;
    _partialWords = words;
  }

  void commitPartial() {
    _committedFlat.write(_partialFlat);
    _committedMs.addAll(_partialMs);
    _committedWords.addAll(_partialWords);
    _partialFlat = '';
    _partialMs = const [];
    _partialWords = const [];
  }

  int? lastWordSpokenAtMs(String quote, {bool latest = false}) {
    final needle = quote.toLowerCase().replaceAll(_notWordChar, '');
    if (needle.isEmpty) return null;
    final flat = '$_committedFlat$_partialFlat';
    final at = latest ? flat.lastIndexOf(needle) : flat.indexOf(needle);
    if (at < 0) return null;
    final last = at + needle.length - 1;
    return last < _committedMs.length
        ? _committedMs[last]
        : _partialMs[last - _committedMs.length];
  }
}
