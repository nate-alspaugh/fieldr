import 'package:flutter_test/flutter_test.dart';

import 'package:field_note_capture/checklist_source.dart';
import 'package:field_note_capture/coverage_checklist.dart';
import 'package:field_note_capture/coverage_judge.dart';

void main() {
  test('pending drops ticked items so the judge stops being asked', () async {
    final list = (await const BuiltInChecklistSource().load()).first;
    expect(list.pending, hasLength(3));

    list.items.first.status = Coverage.covered;

    expect(list.pending, hasLength(2));
    expect(list.pending.map((i) => i.label), isNot(contains('Decision-maker')));
  });

  test('pending ignores rows the user left blank', () async {
    final list = (await const BuiltInChecklistSource().load()).first;
    list.items.add(ChecklistItem(label: '   ', criteria: ''));

    expect(list.items, hasLength(4));
    expect(list.pending, hasLength(3));
  });

  test('byLabel matches what the model echoes back, ignoring case', () async {
    final list = (await const BuiltInChecklistSource().load()).first;

    expect(list.byLabel('financing')?.label, 'Financing');
    expect(list.byLabel('  NEXT VISIT  ')?.label, 'Next visit');
    expect(list.byLabel('invented thing'), isNull);
  });

  test('a quote the rep never said cannot tick anything', () {
    const said = 'so i brought up financing for them and the payment plan';

    expect(CoverageJudge.quoteIsRealIn('brought up financing', said), isTrue);
    expect(CoverageJudge.quoteIsRealIn('Brought  up, FINANCING!', said), isTrue);
    expect(CoverageJudge.quoteIsRealIn('up financing for them', said), isTrue);
    expect(CoverageJudge.quoteIsRealIn('next tuesday for them', said), isFalse);
    expect(CoverageJudge.quoteIsRealIn('', said), isFalse);
    expect(CoverageJudge.quoteIsRealIn('the', said), isFalse);
  });

  test('a one-word fragment cannot carry a tick on its own', () {
    expect(CoverageJudge.quoteIsRealIn('order', 'order'), isFalse);
    expect(CoverageJudge.quoteIsRealIn('next tuesday', 'order'), isFalse);
  });

  test('two points on separate lines both land', () {
    const known = ['Contact', 'Financing', 'Next visit'];
    const raw = 'Contact | met with rick\nFinancing | payment plan';

    final hits = CoverageJudge.parseLines(raw, known);

    expect(hits.map((h) => h.label), ['Contact', 'Financing']);
    expect(hits.first.quote, 'met with rick');
  });

  test('one broken line loses only itself, not the whole reply', () {
    const known = ['Contact', 'Financing'];
    const raw = 'Contact | met with rick\n{"garbage\nFinancing | payment plan';

    expect(CoverageJudge.parseLines(raw, known).map((h) => h.label),
        ['Contact', 'Financing']);
  });

  test('NONE, bullets and a label with its description all behave', () {
    const known = ['Contact', 'Next visit'];

    expect(CoverageJudge.parseLines('NONE', known), isEmpty);
    expect(
        CoverageJudge.parseLines('- Contact | met rick', known).single.label,
        'Contact');
    expect(
        CoverageJudge
            .parseLines('Next visit — A specific day | next wednesday', known)
            .single
            .label,
        'Next visit');
  });

  test('a reply that echoes my field names still parses', () {
    const known = ['Contact', 'Financing', 'Next visit'];
    const raw = 'POINT: Contact | Rick over at springsteen trucking';

    final hits = CoverageJudge.parseLines(raw, known);

    expect(hits.single.label, 'Contact');
    expect(hits.single.quote, 'Rick over at springsteen trucking');
  });

  test('three points crammed onto one line all land', () {
    const known = ['Contact', 'Financing', 'Next visit'];
    const raw = 'POINT: Contact | "we have something set up" '
        'POINT: Financing | "payment plan" '
        'POINT: Next visit | "next wednesday"';

    final hits = CoverageJudge.parseLines(raw, known);

    expect(hits.map((h) => h.label), ['Contact', 'Financing', 'Next visit']);
    expect(hits.last.quote, 'next wednesday');
  });

  test('a tick with no quote is refused, not waved through', () {
    const said = 'met with rick over at springsteen trucking';

    expect(CoverageJudge.quoteIsRealIn('', said), isFalse);
    expect(CoverageJudge.quoteIsRealIn('Next visit', said), isFalse);
    expect(CoverageJudge.quoteIsRealIn('rick', said), isFalse);
    expect(CoverageJudge.quoteIsRealIn('rick over', said), isFalse);
    expect(CoverageJudge.quoteIsRealIn('met with rick', said), isTrue);
  });

  test('the echoed-label reply yields an empty quote and so no tick', () {
    const known = ['Next visit'];
    final hits = CoverageJudge.parseLines('Next visit | Next visit', known);

    expect(hits.single.quote, isEmpty);
    expect(CoverageJudge.quoteIsRealIn(hits.single.quote, 'anything'), isFalse);
  });



  test('a leaked model token does not poison the quote', () {
    const known = ['Next visit'];
    const raw = 'next visit | for next wednesday for me<tool_call|>';

    final hit = CoverageJudge.parseLines(raw, known).single;

    expect(hit.quote, 'for next wednesday for me');
    expect(
        CoverageJudge.quoteIsRealIn(
            hit.quote, 'something set up for next wednesday for me'),
        isTrue);
  });


  test('a short but precise quote counts, a short vague one does not', () {
    const said = 'we have something set up for next wednesday to drop the order';

    expect(CoverageJudge.quoteIsRealIn('next wednesday', said), isTrue);
    expect(CoverageJudge.quoteIsRealIn('the order', said), isFalse);
    expect(CoverageJudge.quoteIsRealIn('order', said), isFalse);
  });
}
