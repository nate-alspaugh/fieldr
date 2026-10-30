import 'package:flutter_test/flutter_test.dart';

import 'package:field_note_capture/spoken_timeline.dart';

void main() {
  test('a quote is timed by when its last word was spoken', () {
    final timeline = SpokenTimeline()
      ..showPartial(
        ['▁met', '▁with', '▁ri', 'ck', '▁over'],
        [0.40, 0.72, 1.00, 1.12, 1.48],
        segmentStartMs: 0,
      );

    expect(timeline.lastWordSpokenAtMs('met with rick'), 1120);
    expect(timeline.lastWordSpokenAtMs('Met with Rick over'), 1480);
  });

  test('a later sentence is timed from where it starts in the audio', () {
    final timeline = SpokenTimeline()
      ..showPartial(['▁met', '▁with', '▁rick'], [0.40, 0.72, 1.00],
          segmentStartMs: 0)
      ..commitPartial()
      ..showPartial(['▁next', '▁wed', 'nes', 'day'], [0.20, 0.60, 0.80, 0.96],
          segmentStartMs: 9700);

    expect(timeline.lastWordSpokenAtMs('next wednesday'), 10660);
    expect(timeline.lastWordSpokenAtMs('with rick next'), 9900);
  });

  test('words said twice are timed by their first or their latest mention', () {
    final timeline = SpokenTimeline()
      ..showPartial(['▁by', '▁fri', 'day'], [0.40, 0.72, 0.90],
          segmentStartMs: 0)
      ..commitPartial()
      ..showPartial(['▁email', '▁her', '▁by', '▁fri', 'day'],
          [0.20, 0.40, 0.60, 0.80, 0.96],
          segmentStartMs: 9700);

    expect(timeline.lastWordSpokenAtMs('by friday'), 900);
    expect(timeline.lastWordSpokenAtMs('by friday', latest: true), 10660);
  });

  test('a revised partial replaces the old guess instead of piling up', () {
    final timeline = SpokenTimeline()
      ..showPartial(['▁rick', '▁over', '▁at', '▁spr'], [0.1, 0.4, 0.7, 0.9],
          segmentStartMs: 0)
      ..showPartial(['▁rick', '▁over', '▁at', '▁spring', 'steen'],
          [0.1, 0.4, 0.7, 0.9, 1.2],
          segmentStartMs: 0);

    expect(timeline.lastWordSpokenAtMs('at springsteen'), 1200);
  });

  test('words that were never heard have no time', () {
    final timeline = SpokenTimeline()
      ..showPartial(['▁met', '▁with', '▁rick'], [0.40, 0.72, 1.00],
          segmentStartMs: 0);

    expect(timeline.lastWordSpokenAtMs('next wednesday'), isNull);
    expect(timeline.lastWordSpokenAtMs(''), isNull);

    timeline.reset();
    expect(timeline.lastWordSpokenAtMs('met with rick'), isNull);
  });

  test('word times join a word\'s pieces and run across sentences', () {
    final timeline = SpokenTimeline()
      ..showPartial([' met', ' with', ' ri', 'ck'], [0.40, 0.72, 1.00, 1.12],
          segmentStartMs: 0)
      ..commitPartial()
      ..showPartial(['▁next', '▁wed', 'nes', 'day'], [0.20, 0.60, 0.80, 0.96],
          segmentStartMs: 9700);

    expect(
      [for (final w in timeline.words) w.toJson()],
      [
        {'text': 'met', 'startMs': 400, 'lastTokenMs': 400},
        {'text': 'with', 'startMs': 720, 'lastTokenMs': 720},
        {'text': 'rick', 'startMs': 1000, 'lastTokenMs': 1120},
        {'text': 'next', 'startMs': 9900, 'lastTokenMs': 9900},
        {'text': 'wednesday', 'startMs': 10300, 'lastTokenMs': 10660},
      ],
    );

    timeline.reset();
    expect(timeline.words, isEmpty);
  });
}
