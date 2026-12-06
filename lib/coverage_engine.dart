import 'coverage_checklist.dart';
import 'tasks.dart';

class TopicHit {
  const TopicHit({required this.label, required this.quote});

  final String label;
  final String quote;
}

class CheckResult {
  const CheckResult({
    required this.hits,
    required this.millis,
    this.tasks = TaskReply.none,
  });

  static const CheckResult nothing = CheckResult(hits: [], millis: 0);

  final List<TopicHit> hits;
  final int millis;
  final TaskReply tasks;
}

enum Change { checked, requoted, snapped }

class Applied {
  const Applied(this.change, this.item, this.was);

  final Change change;
  final ChecklistItem item;
  final String? was;
}

List<Applied> applyCheck(
  CoverageChecklist checklist,
  List<TopicHit> hits,
  String transcript,
) {
  final out = <Applied>[];
  for (final hit in hits) {
    final item = checklist.byLabel(hit.label);
    if (item == null) continue;
    final was = item.evidence;
    if (item.status == Coverage.covered) {
      if (was != hit.quote) {
        item.evidence = hit.quote;
        out.add(Applied(Change.requoted, item, was));
      }
      continue;
    }
    item.status = Coverage.covered;
    item.confirmed = false;
    item.evidence = hit.quote;
    out.add(Applied(Change.checked, item, null));
  }
  for (final item in checklist.items) {
    final was = item.evidence;
    if (was == null) continue;
    final exact = Quotes.verbatimFrom(was, transcript);
    if (exact != null && exact != was) {
      item.evidence = exact;
      out.add(Applied(Change.snapped, item, was));
    }
  }
  return out;
}

abstract class CoverageEngine {
  String get name;

  Future<void> begin(List<ChecklistItem> items);

  Future<CheckResult> check(
    String transcript,
    List<ChecklistItem> items, {
    TaskAsk? tasks,
    List<int> sentenceEnds = const [],
  });

  Future<void> end();
}

class Quotes {
  Quotes._();

  static final RegExp _wordChar = RegExp(r'[a-z0-9]');

  static const Set<String> _fillers = {'uh', 'um', 'er', 'ah', 'hmm', 'mm'};

  static const Map<String, String> _numberWords = {
    'zero': '0', 'one': '1', 'two': '2', 'three': '3', 'four': '4',
    'five': '5', 'six': '6', 'seven': '7', 'eight': '8', 'nine': '9',
    'ten': '10', 'eleven': '11', 'twelve': '12', 'thirteen': '13',
    'fourteen': '14', 'fifteen': '15', 'sixteen': '16', 'seventeen': '17',
    'eighteen': '18', 'nineteen': '19', 'twenty': '20', 'thirty': '30',
    'forty': '40', 'fifty': '50', 'sixty': '60', 'seventy': '70',
    'eighty': '80', 'ninety': '90', 'hundred': '100',
    'first': '1st', 'second': '2nd', 'third': '3rd', 'fourth': '4th',
    'fifth': '5th', 'sixth': '6th', 'seventh': '7th', 'eighth': '8th',
    'ninth': '9th', 'tenth': '10th', 'eleventh': '11th', 'twelfth': '12th',
    'thirteenth': '13th', 'fourteenth': '14th', 'fifteenth': '15th',
    'sixteenth': '16th', 'seventeenth': '17th', 'eighteenth': '18th',
    'nineteenth': '19th', 'twentieth': '20th', 'thirtieth': '30th',
  };

  static const Map<String, List<String>> _contractions = {
    'im': ['i', 'am'],
    'ive': ['i', 'have'],
    'ill': ['i', 'will'],
    'id': ['i', 'would'],
    'were': ['we', 'are'],
    'weve': ['we', 'have'],
    'well': ['we', 'will'],
    'theyre': ['they', 'are'],
    'theyve': ['they', 'have'],
    'theyll': ['they', 'will'],
    'hes': ['he', 'is'],
    'shes': ['she', 'is'],
    'its': ['it', 'is'],
    'dont': ['do', 'not'],
    'doesnt': ['does', 'not'],
    'didnt': ['did', 'not'],
    'cant': ['can', 'not'],
    'wont': ['will', 'not'],
    'wouldnt': ['would', 'not'],
    'couldnt': ['could', 'not'],
    'shouldnt': ['should', 'not'],
    'isnt': ['is', 'not'],
    'arent': ['are', 'not'],
    'wasnt': ['was', 'not'],
    'werent': ['were', 'not'],
    'havent': ['have', 'not'],
    'hasnt': ['has', 'not'],
    'hadnt': ['had', 'not'],
    'thats': ['that', 'is'],
    'theres': ['there', 'is'],
    'lets': ['let', 'us'],
  };

  static String flatten(String s) =>
      s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

  static String? verbatimFrom(String quote, String source) {
    final exact = _exactFlattenedSpan(quote, source);
    if (exact != null) return exact;
    return _normalizedTokenSpan(quote, source);
  }

  static String? _exactFlattenedSpan(String quote, String source) {
    final needle = flatten(quote);
    if (needle.isEmpty) return null;
    final map = <int>[];
    final flat = StringBuffer();
    for (var i = 0; i < source.length; i++) {
      final c = source[i].toLowerCase();
      if (_wordChar.hasMatch(c)) {
        flat.write(c);
        map.add(i);
      }
    }
    final at = flat.toString().indexOf(needle);
    if (at < 0) return null;
    var start = map[at];
    var end = map[at + needle.length - 1] + 1;
    while (start > 0 && _wordChar.hasMatch(source[start - 1].toLowerCase())) {
      start--;
    }
    while (
        end < source.length && _wordChar.hasMatch(source[end].toLowerCase())) {
      end++;
    }
    final exact = source.substring(start, end).trim();
    return exact.isEmpty ? null : exact;
  }

  static List<_Tok> _tokenizeWithSpans(String text) {
    final out = <_Tok>[];
    for (final m in RegExp(r"[A-Za-z0-9']+").allMatches(text)) {
      final raw = m.group(0)!.toLowerCase();
      final clean = raw.replaceAll("'", '');
      if (clean.isEmpty) continue;
      final timeMatch = RegExp(r'^(\d+)(am|pm)$').firstMatch(clean);
      if (timeMatch != null) {
        out.add(_Tok(timeMatch.group(1)!, m.start, m.end));
        out.add(_Tok(timeMatch.group(2)!, m.start, m.end));
        continue;
      }
      final expanded = raw.contains("'") ? _contractions[clean] : null;
      if (expanded != null) {
        for (final part in expanded) {
          out.add(_Tok(part, m.start, m.end));
        }
        continue;
      }
      final norm = _numberWords[clean] ?? clean;
      out.add(_Tok(norm, m.start, m.end));
    }
    return out;
  }

  static String? _normalizedTokenSpan(String quote, String source) {
    final qTokens = _tokenizeWithSpans(quote)
        .where((t) => !_fillers.contains(t.word))
        .toList();
    if (qTokens.length < 2) return null;
    final sTokens = _tokenizeWithSpans(source);
    if (sTokens.length < qTokens.length) return null;

    for (var i = 0; i < sTokens.length; i++) {
      if (!_tokensMatch(sTokens[i].word, qTokens[0].word)) continue;
      var sIdx = i;
      var qIdx = 0;
      var skippedNonFillers = 0;
      while (sIdx < sTokens.length && qIdx < qTokens.length) {
        if (_tokensMatch(sTokens[sIdx].word, qTokens[qIdx].word)) {
          qIdx++;
          sIdx++;
          continue;
        }
        if (sIdx + 1 < sTokens.length &&
            _tokensMatch(
                '${sTokens[sIdx].word}${sTokens[sIdx + 1].word}',
                qTokens[qIdx].word)) {
          qIdx++;
          sIdx += 2;
          continue;
        }
        if (_fillers.contains(sTokens[sIdx].word)) {
          sIdx++;
          continue;
        }
        if (skippedNonFillers < 1) {
          skippedNonFillers++;
          sIdx++;
          continue;
        }
        break;
      }
      if (qIdx == qTokens.length) {
        final spanStart = sTokens[i].start;
        final spanEnd = sTokens[sIdx - 1].end;
        final exact = source.substring(spanStart, spanEnd).trim();
        if (exact.isNotEmpty) return exact;
      }
    }
    return null;
  }

  static bool _tokensMatch(String sourceWord, String quoteWord) {
    if (sourceWord == quoteWord) return true;
    if (sourceWord.length >= 4 && quoteWord.length >= 4) {
      if ('${sourceWord}s' == quoteWord || '${quoteWord}s' == sourceWord) {
        return true;
      }
    }
    return false;
  }

  static List<TopicHit> parseLines(String raw, List<String> known) {
    final validLabels = [
      for (final label in known)
        if (label.trim().isNotEmpty) label,
    ];
    if (validLabels.isEmpty || raw.trim().isEmpty) return const [];
    final byLength = List<String>.from(validLabels)
      ..sort((a, b) => b.length.compareTo(a.length));

    final cleaned = raw.replaceAll(_specialToken, ' ');
    final out = <TopicHit>[];

    for (final rawLine in cleaned.split(RegExp(r'\r?\n'))) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;

      final pipes = <int>[];
      for (var i = 0; i < line.length; i++) {
        if (line[i] == '|') pipes.add(i);
      }

      if (pipes.isEmpty) {
        final bare = _stripLinePrefix(line).toLowerCase();
        for (final label in byLength) {
          if (bare == label.trim().toLowerCase()) {
            if (!out.any((h) => h.label == label)) {
              out.add(TopicHit(label: label, quote: ''));
            }
            break;
          }
        }
        continue;
      }

      if (pipes.length == 1) {
        final bar = pipes.single;
        final header = line.substring(0, bar);
        final match = _matchLabelInHeader(header, byLength);
        if (match == null) continue;
        if (out.any((h) => h.label == match.label)) continue;
        final quote = _sanitizeQuote(line.substring(bar + 1), match.label);
        out.add(TopicHit(label: match.label, quote: quote));
        continue;
      }

      final entries = <_PipeEntry>[];
      var segStart = 0;
      for (final bar in pipes) {
        final segment = line.substring(segStart, bar);
        final match = _matchLabelInHeader(segment, byLength, preferLast: true);
        if (match != null) {
          entries.add(_PipeEntry(
            label: match.label,
            headerStart: segStart + match.headerStart,
            pipeAt: bar,
          ));
        }
        segStart = bar + 1;
      }

      for (var i = 0; i < entries.length; i++) {
        final entry = entries[i];
        if (out.any((h) => h.label == entry.label)) continue;
        final stop =
            i + 1 < entries.length ? entries[i + 1].headerStart : line.length;
        final quote = _sanitizeQuote(
          line.substring(entry.pipeAt + 1, stop),
          entry.label,
        );
        out.add(TopicHit(label: entry.label, quote: quote));
      }
    }

    return out;
  }

  static final RegExp _prefixTag =
      RegExp(r'(?:^|\s)(?:point|topic)\s*:\s*$', caseSensitive: false);

  static String _stripLinePrefix(String line) {
    var s = line.trim();
    s = s.replaceFirst(RegExp(r'^[-*•]+\s*'), '');
    s = s.replaceFirst(RegExp(r'^(?:point|topic)\s*:\s*', caseSensitive: false), '');
    return s.trim();
  }

  static _HeaderMatch? _matchLabelInHeader(
    String header,
    List<String> labelsByLength, {
    bool preferLast = false,
  }) {
    final lower = header.toLowerCase();
    _HeaderMatch? best;
    for (final label in labelsByLength) {
      final needle = label.toLowerCase().trim();
      if (needle.isEmpty) continue;
      final at = preferLast ? lower.lastIndexOf(needle) : lower.indexOf(needle);
      if (at < 0) continue;
      final beforeOk = at == 0 || !_wordChar.hasMatch(lower[at - 1]);
      final end = at + needle.length;
      final afterOk = end == lower.length || !_wordChar.hasMatch(lower[end]);
      if (!beforeOk || !afterOk) continue;

      var headerStart = at;
      final before = header.substring(0, at);
      final tag = _prefixTag.firstMatch(before);
      if (tag != null) {
        headerStart = tag.start;
      }

      if (best == null) {
        best = _HeaderMatch(label: label, at: at, headerStart: headerStart);
      } else if (preferLast) {
        if (at > best.at || (at == best.at && label.length > best.label.length)) {
          best = _HeaderMatch(label: label, at: at, headerStart: headerStart);
        }
      }
      if (!preferLast) return best;
    }
    return best;
  }

  static String _sanitizeQuote(String rawTail, String label) {
    final q = _cleanQuote(rawTail);
    if (q.isEmpty) return '';
    if (flatten(q) == flatten(label)) return '';
    return q;
  }

  static final RegExp _specialToken = RegExp(r'<\|?[a-z_]+\|?>');

  static String _cleanQuote(String s) {
    var q = s.replaceAll(_specialToken, ' ').trim();
    while (q.isNotEmpty && '"\'`*-–—:.,'.contains(q[0])) {
      q = q.substring(1).trim();
    }
    while (q.isNotEmpty && '"\'`*.,'.contains(q[q.length - 1])) {
      q = q.substring(0, q.length - 1).trim();
    }
    final brk = q.indexOf('\n');
    return (brk < 0 ? q : q.substring(0, brk)).trim();
  }

  static String itemsBlockFor(List<ChecklistItem> items) => [
        for (final item in items)
          if (!item.isBlank) blockFor(item),
      ].join('\n\n');

  static String blockFor(ChecklistItem item) {
    final lines = ['TOPIC: ${item.label.trim()}'];
    final criteria = item.criteria.trim();
    if (criteria.isNotEmpty &&
        criteria.toLowerCase() != item.label.trim().toLowerCase()) {
      lines.add('WHAT IT MEANS: $criteria');
    }
    final examples = item.exampleLines;
    if (examples.isNotEmpty) {
      lines.add('MADE-UP EXAMPLES (never in the recap): '
          '${examples.map((e) => '"$e"').join('; ')}');
    }
    return lines.join('\n');
  }

  static bool reachesEnd(String quote, String transcript) {
    final q = flatten(quote);
    return q.isNotEmpty && flatten(transcript).endsWith(q);
  }

  static String clip(String s) {
    final one = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    return one.length <= 240 ? one : '${one.substring(0, 240)}…';
  }
}

class _Tok {
  const _Tok(this.word, this.start, this.end);

  final String word;
  final int start;
  final int end;
}

class _HeaderMatch {
  const _HeaderMatch({
    required this.label,
    required this.at,
    required this.headerStart,
  });

  final String label;
  final int at;
  final int headerStart;
}

class _PipeEntry {
  const _PipeEntry({
    required this.label,
    required this.headerStart,
    required this.pipeAt,
  });

  final String label;
  final int headerStart;
  final int pipeAt;
}
