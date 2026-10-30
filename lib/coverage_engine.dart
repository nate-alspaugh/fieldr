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

  static String flatten(String s) =>
      s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

  static String? verbatimFrom(String quote, String source) {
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

  static List<TopicHit> parseLines(String raw, List<String> known) {
    final found = <_Mark>[];
    final lower = raw.toLowerCase();
    for (final label in known) {
      final needle = label.toLowerCase();
      var from = 0;
      while (true) {
        final at = lower.indexOf(needle, from);
        if (at < 0) break;
        found.add(_Mark(label, at, at + needle.length));
        from = at + needle.length;
      }
    }
    if (found.isEmpty) return const [];
    found.sort((a, b) => a.start.compareTo(b.start));

    final out = <TopicHit>[];
    for (var i = 0; i < found.length; i++) {
      final mark = found[i];
      if (out.any((h) => h.label == mark.label)) continue;
      final stop = i + 1 < found.length ? found[i + 1].start : raw.length;
      var tail = raw.substring(mark.end, stop);
      final bar = tail.indexOf('|');
      tail = bar < 0 ? '' : tail.substring(bar + 1);
      out.add(TopicHit(label: mark.label, quote: _cleanQuote(tail)));
    }
    return out;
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

  static String itemsBlockFor(List<ChecklistItem> items) =>
      [for (final item in items) blockFor(item)].join('\n\n');

  static String blockFor(ChecklistItem item) {
    final lines = [
      'TOPIC: ${item.label}',
      'WHAT IT MEANS: ${item.criteria}',
    ];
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

class _Mark {
  const _Mark(this.label, this.start, this.end);

  final String label;
  final int start;
  final int end;
}
