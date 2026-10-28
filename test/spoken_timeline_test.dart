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
}
