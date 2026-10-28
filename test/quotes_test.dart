import 'package:flutter_test/flutter_test.dart';

import 'package:field_note_capture/checklist_source.dart';
import 'package:field_note_capture/coverage_checklist.dart';
import 'package:field_note_capture/coverage_engine.dart';

void main() {
  const clean = 'with rick over at springsteen trucking they are going '
      'through a hard quarter this year it was a good talk though we '
      'opened up our payment plans for them and i am heading back next '
      'wednesday to finish the';

  test('a seam the model invented is healed back to the real words', () {
    expect(Quotes.verbatimFrom('we open ed up our payment plan', clean),
        'we opened up our payment plans');
  });

  test('a quote cut mid-word grows out to the whole word', () {
    expect(Quotes.verbatimFrom('rick over at spr', clean),
        'rick over at springsteen');
  });

  test('a quote that is not in the transcript is refused', () {
    expect(Quotes.verbatimFrom('he signed the contract today', clean), isNull);
    expect(Quotes.verbatimFrom('', clean), isNull);
    expect(Quotes.verbatimFrom('opportunity for me to bring8', clean), isNull);
  });

  test('casing and punctuation in the model reply do not block the match', () {
    expect(Quotes.verbatimFrom('"Opened Up, Our Payment Plans!"', clean),
        'opened up our payment plans');
  });

  test('a one-word quote is the model\'s call, not refused by length', () {
    expect(Quotes.verbatimFrom('wednesday', clean), 'wednesday');
  });

  test('lines, NONE, bullets and leaked tokens all parse', () {
    const known = ['Contact', 'Financing', 'Next visit'];

    expect(Quotes.parseLines('NONE', known), isEmpty);
    final hits = Quotes.parseLines(
        '- Contact | met with rick\nFinancing | payment plan\n'
        'next visit | for next wednesday for me<tool_call|>',
        known);
    expect(hits.map((h) => h.label), ['Contact', 'Financing', 'Next visit']);
    expect(hits.last.quote, 'for next wednesday for me');
  });

  test('a topic named with no quote yields an empty quote', () {
    expect(Quotes.parseLines('NEXT VISIT', const ['Next visit']).single.quote,
        isEmpty);
  });

  test('a topic block shows its meaning and examples', () async {
    final list = (await const BuiltInChecklistSource().load()).first;
    final block = Quotes.blockFor(list.byLabel('Next visit')!);
    expect(block, contains('TOPIC: Next visit'));
    expect(block, contains('MADE-UP EXAMPLES (never in the recap): "will swing over there next thursday"'));
    expect(Quotes.blockFor(ChecklistItem(label: 'Financing')),
        isNot(contains("EXAMPLES")));
  });
}
