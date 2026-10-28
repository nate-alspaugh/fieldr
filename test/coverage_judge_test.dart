import 'package:flutter_test/flutter_test.dart';

import 'package:field_note_capture/checklist_source.dart';
import 'package:field_note_capture/coverage_checklist.dart';
import 'package:field_note_capture/coverage_judge.dart';

void main() {
  _verbatimTests();

  _collidingQuoteTests();

  _topicBlockTests();

  _betterProofTests();

  test('pending drops ticked items', () async {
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

void _betterProofTests() {
  const known = ['Contact', 'Financing', 'Next visit'];

  Future<CoverageChecklist> topics() async =>
      (await const BuiltInChecklistSource().load()).first;

  test('a checked topic named again still parses, so it can be requoted', () {
    final hits = CoverageJudge.parseLines(
        'contact | met with rick over at springsteen', known);

    expect(hits.single.label, 'Contact');
    expect(hits.single.quote, 'met with rick over at springsteen');
  });

  test('the same proof said more fully replaces the shorter quote', () async {
    final list = await topics();

    expect(
        CoverageJudge.isBetterProof('met with rick over at springsteen',
            'met with rick over', list.byLabel('Contact')!),
        isTrue);
    expect(
        CoverageJudge.isBetterProof('something set up for next wednesday',
            'something set up for next wedne', list.byLabel('Next visit')!),
        isTrue);
  });

  test('a passage in the topic\'s own words replaces one that is not',
      () async {
    final financing = (await topics()).byLabel('Financing')!;

    expect(
        CoverageJudge.isBetterProof(
            'up our payment plans', 'quarter this year', financing),
        isTrue);
  });

  test('a different passage with no more topic words never wins', () async {
    final list = await topics();
    final contact = list.byLabel('Contact')!;
    final financing = list.byLabel('Financing')!;
    const rick = 'met with rick over at springsteen trucking';

    expect(CoverageJudge.isBetterProof('we chatted a bit', rick, contact),
        isFalse);
    expect(
        CoverageJudge.isBetterProof(
            'we chatted a bit more and we have', rick, contact),
        isFalse);
    expect(
        CoverageJudge.isBetterProof(
            'opportunity for me to bring', 'met with rick over', contact),
        isFalse);
    expect(CoverageJudge.isBetterProof('this new order', rick, contact),
        isFalse);
    expect(
        CoverageJudge.isBetterProof(
            'they really liked that', 'up our payment plans', financing),
        isFalse);
    expect(
        CoverageJudge.isBetterProof(
            'that they set up with the pay', 'up our payment plans', financing),
        isFalse);
  });

  test('a piece of the held quote, or the same words, is not better',
      () async {
    final contact = (await topics()).byLabel('Contact')!;
    const held = 'met with rick over at springsteen trucking';

    expect(CoverageJudge.isBetterProof('rick over at springsteen', held, contact),
        isFalse);
    expect(
        CoverageJudge.isBetterProof(
            'Met with Rick over at Springsteen, trucking!', held, contact),
        isFalse);
    expect(CoverageJudge.isBetterProof('', held, contact), isFalse);
  });

  test('the Oct 28 replay keeps the best Contact and Financing quotes',
      () async {
    final list = await topics();
    const replies = [
      'contact | met with rick over',
      'contact | met with rick over at springsteen',
      'contact | met with rick over at springsteen trucking',
      'none',
      'financing | quarter this year<tool_call|>',
      'financing | up our payment plans<tool_call|>',
      'financing | they really liked that',
      'contact | we chatted a bit',
      'contact | we chatted a bit more and we have<tool_call|>',
      'contact | this new order',
    ];
    final held = <String, String>{};
    for (final raw in replies) {
      for (final hit in CoverageJudge.parseLines(raw, known)) {
        final current = held[hit.label];
        if (current == null ||
            CoverageJudge.isBetterProof(
                hit.quote, current, list.byLabel(hit.label)!)) {
          held[hit.label] = hit.quote;
        }
      }
    }

    expect(held['Contact'], 'met with rick over at springsteen trucking');
    expect(held['Financing'], 'up our payment plans');
  });
}

void _topicBlockTests() {
  test('a topic with examples shows them to the model', () {
    final block = CoverageJudge.blockFor(ChecklistItem(
      label: 'Next visit',
      criteria: 'A specific day or time to come back.',
      examples: 'will swing over there next thursday\nback here tuesday morning',
    ));
    expect(block, contains('TOPIC: Next visit'));
    expect(block, contains('WHAT IT MEANS: A specific day or time to come back.'));
    expect(block, contains('SOUNDS LIKE: "will swing over there next thursday"; '
        '"back here tuesday morning"'));
  });

  test('a topic with no examples omits the SOUNDS LIKE line entirely', () {
    final block = CoverageJudge.blockFor(ChecklistItem(
      label: 'Financing',
      criteria: 'How they would pay for it came up.',
    ));
    expect(block, contains('TOPIC: Financing'));
    expect(block, isNot(contains('SOUNDS LIKE')));
  });

  test('blank example lines are dropped, not sent as empty quotes', () {
    final item = ChecklistItem(
      label: 'Contact',
      criteria: 'Who they talked to.',
      examples: 'caught the owner\n\n   \ntalked to the ops manager\n',
    );
    expect(item.exampleLines,
        ['caught the owner', 'talked to the ops manager']);
    expect(CoverageJudge.blockFor(item),
        contains('SOUNDS LIKE: "caught the owner"; "talked to the ops manager"'));
  });
}

void _collidingQuoteTests() {
  test('one phrase cannot be the proof for two different topics', () {
    final kept = CoverageJudge.dropCollidingQuotes(const [
      CoverageHit(label: 'Contact', quote: 'we opened up our payment plans for them'),
      CoverageHit(label: 'Financing', quote: 'opened up our payment plans for them'),
      CoverageHit(label: 'Next visit', quote: 'i am heading back next wednesday'),
    ]);
    expect([for (final h in kept) h.label], ['Next visit']);
  });

  test('distinct quotes all survive', () {
    final hits = const [
      CoverageHit(label: 'Contact', quote: 'rick over at springsteen trucking'),
      CoverageHit(label: 'Financing', quote: 'opened up our payment plans'),
      CoverageHit(label: 'Next visit', quote: 'i am heading back next wednesday'),
    ];
    expect(CoverageJudge.dropCollidingQuotes(hits).length, 3);
  });

  test('punctuation and case do not hide a collision', () {
    final kept = CoverageJudge.dropCollidingQuotes(const [
      CoverageHit(label: 'Contact', quote: 'Payment Plans, for them!'),
      CoverageHit(label: 'Financing', quote: 'payment plans for them'),
    ]);
    expect(kept, isEmpty);
  });
}

void _verbatimTests() {
  const clean = 'with rick over at springsteen trucking they are going '
      'through a hard quarter this year it was a good talk though we '
      'opened up our payment plans for them and i am heading back next '
      'wednesday to finish the';

  test('a seam the model invented is healed back to the real words', () {
    expect(CoverageJudge.verbatimFrom('we open ed up our payment plan', clean),
        'we opened up our payment plans');
  });

  test('a quote cut mid-word grows out to the whole word', () {
    expect(CoverageJudge.verbatimFrom('rick over at spr', clean),
        'rick over at springsteen');
  });

  test('a quote that is not in the transcript is refused', () {
    expect(CoverageJudge.verbatimFrom('he signed the contract today', clean),
        isNull);
  });

  test('an already-exact quote comes back unchanged', () {
    expect(CoverageJudge.verbatimFrom('next wednesday', clean),
        'next wednesday');
  });

  test('casing and punctuation in the model reply do not block the match', () {
    expect(CoverageJudge.verbatimFrom('"Opened Up, Our Payment Plans!"', clean),
        'opened up our payment plans');
  });

  test('the two-word floor still rejects a one-word quote', () {
    expect(CoverageJudge.verbatimFrom('wednesday', clean), isNull);
  });
}
