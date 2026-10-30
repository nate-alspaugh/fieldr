import 'coverage_checklist.dart';
import 'coverage_engine.dart';
import 'diag_log.dart';

class Lab {
  Lab._();

  static const bool enabled = bool.fromEnvironment('FN_LAB');

  static const Map<String, List<String>> clips = {
    '35s': [
      'met with rick over at springsteen trucking they are going through '
          'a hard quarter this year',
      'it was a good opportunity for me to bring up our payment plans and '
          'they really liked that so',
      'from there we chatted a bit more and we have something set up for '
          'next wednesday for me to drop off this new order that they set up '
          'with the payment plan',
    ],
    '11s': [
      'with rick over at springsteen trucking they are going through a '
          'hard quarter this year it was a good talk though we opened up our '
          'payment plans for them and i am heading back next wednesday to '
          'finish the',
    ],
  };

  static const int step = 4;

  static Future<void> run(
    CoverageEngine engine,
    CoverageChecklist checklist,
  ) async {
    for (final clip in clips.entries) {
      final words = clip.value.join(' ').split(' ');
      var at = -1;
      final ends = [for (final sentence in clip.value) at += sentence.length + 1];
      checklist.clear();
      final items = [
        for (final item in checklist.items)
          if (!item.isBlank) item,
      ];
      await engine.begin(items);
      DiagLog.line('=== LAB START clip=${clip.key} engine=${engine.name} ===');
      var total = 0;
      var checks = 0;
      for (var n = step; ; n += step) {
        final last = n >= words.length;
        final transcript = words.take(last ? words.length : n).join(' ');
        final result = await engine.check(transcript, items, sentenceEnds: [
          for (final end in ends)
            if (end <= transcript.length) end,
        ]);
        total += result.millis;
        checks++;
        for (final applied in applyCheck(checklist, result.hits, transcript)) {
          DiagLog.line('LAB ${applied.change.name} words=${last ? words.length : n} '
              '${applied.item.label} was="${applied.was ?? ''}" '
              'now="${applied.item.evidence}"');
        }
        if (last) break;
      }
      for (final item in checklist.items) {
        DiagLog.line('LAB END clip=${clip.key} ${item.label} '
            'covered=${item.status == Coverage.covered} '
            'quote="${item.evidence ?? ''}"');
      }
      await engine.end();
      DiagLog.line('=== LAB DONE clip=${clip.key} checks=$checks '
          'avg=${checks == 0 ? 0 : total ~/ checks}ms ===');
    }
    checklist.clear();
  }
}
