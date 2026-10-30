import 'package:flutter_test/flutter_test.dart';

import 'package:field_note_capture/hand_off.dart';
import 'package:field_note_capture/people.dart';
import 'package:field_note_capture/task_drafts.dart';
import 'package:field_note_capture/tasks.dart';

import 'support/fakes.dart';

void main() {
  final thursday = DateTime(2026, 10, 29, 10, 40);

  PulledTask task(TaskKind kind, {String what = 'send the Q4 fleet pricing'}) =>
      PulledTask(
        ref: 'T1',
        kind: kind,
        checkOnIt: false,
        person: 'Karen Liu',
        day: DateTime(2026, 10, 30),
        bucket: TimeBucket.none,
        channel: Channel.email,
        what: what,
        why: 'her budget meeting is Nov 3',
        createdAt: thursday,
        sources: const [
          TaskSource(quote: 'karen needs the q4 fleet pricing by friday'),
        ],
      );

  test('an email reply splits into subject and body', () {
    final d = DraftReplies.message(
      '**SUBJECT:** "Q4 pricing for Riverside"\nHi Karen,\n\nHere it is.\n\nNate<end_of_turn>',
      Channel.email,
    );
    expect(d.subject, 'Q4 pricing for Riverside');
    expect(d.body, 'Hi Karen,\n\nHere it is.\n\nNate');
    expect(d.channel, Channel.email);
  });

  test('a text reply drops wrapping quotes', () {
    final d = DraftReplies.message(
      '"Hi Ana, thanks for this morning. — Nate"',
      Channel.text,
    );
    expect(d.body, 'Hi Ana, thanks for this morning. — Nate');
    expect(d.subject, '');
  });

  test('an order keeps only the fields the rep said, word for word', () {
    const said =
        "i'll be delivering an order over there next tuesday "
        'based off of thirteen new tires for vanessa trucking';
    final reply = DraftReplies.order(
      'ITEM: 11R22.5 drive tires | WORDS: 11R22.5 drive tires\n'
      'QTY: 13 | WORDS: thirteen new tires\n'
      'SHIP TO: Vanessa Trucking | WORDS: "vanessa trucking"\n'
      'NEEDED BY: Tue Nov 3 | WORDS: next tuesday',
      source: said,
      saidOn: thursday,
      known: OrderForm.blank,
    );
    expect(reply.form.item, '', reason: '11R22.5 was never said');
    expect(reply.form.qty, '13');
    expect(reply.form.shipTo, 'Vanessa Trucking');
    expect(reply.form.neededBy, DateTime(2026, 11, 3));
  });

  test('a said weekday wins over a wrong date the AI wrote', () {
    final reply = DraftReplies.order(
      'ITEM: thirteen new steer tires | WORDS: "thirteen new steer tires"\n'
      'NEEDED BY: Mon Nov 3 | WORDS: "by monday"',
      source:
          'bob ordered thirteen new steer tires steve needs it in by monday',
      saidOn: thursday,
      known: const OrderForm(shipTo: 'Vanessa Trucking'),
    );
    expect(reply.form.neededBy, DateTime(2026, 11, 2));
    expect(reply.form.shipTo, 'Vanessa Trucking');
  });

  test('ship to never takes the order taker\'s name', () {
    final reply = DraftReplies.order(
      'ITEM: more of the usual filters | WORDS: more of the usual filters\n'
      'SHIP TO: pria | WORDS: pria',
      source:
          'jenny wants more of the usual filters i will send that order over to pria',
      saidOn: thursday,
      known: OrderForm.blank,
      notPlaces: const ['Priya Shah', 'Steve Moran'],
    );
    expect(reply.form.item, 'more of the usual filters');
    expect(reply.form.shipTo, '');
  });

  test('a quantity already in the item is not listed twice', () {
    final body = OrderDrafts.body(
      const OrderForm(item: 'thirteen new steer tires', qty: 'thirteen'),
      to: 'Steve Moran',
      from: 'Nate',
    );
    expect(body, contains('• Thirteen new steer tires\n'));
    expect(body, isNot(contains('qty')));
  });

  test('an order line the rep never said stays blank', () {
    final reply = DraftReplies.order(
      'ITEM: - | WORDS: -\nQTY: 8 | WORDS: -\nSHIP TO: Riverside | WORDS: riverside\n'
      'NEEDED BY: Mon Dec 1 | WORDS: monday',
      source: 'order drive tires',
      saidOn: thursday,
      known: OrderForm.blank,
    );
    expect(OrderField.values.where(reply.form.said), isEmpty);
  });

  test('the order message lists only the fields that are filled in', () {
    final full = OrderDrafts.body(
      OrderForm(
        item: 'drive tires',
        qty: '8',
        shipTo: 'Riverside Freight Lines',
        neededBy: DateTime(2026, 11, 3),
      ),
      to: 'Jordan Lee',
      from: 'Nate Alspaugh',
    );
    expect(
      full,
      'Hi Jordan, can you put in an order for Riverside Freight Lines?\n\n'
      '• Drive tires, qty 8\n• Ship to Riverside Freight Lines\n'
      '• Needed by Tue Nov 3\n\nThanks! — Nate',
    );
    final bare = OrderDrafts.body(OrderForm.blank, to: '', from: '');
    expect(bare, 'Hi, can you put in an order?\n\nThanks!');
    expect(bare, isNot(contains('WORDS')));
    expect(
      OrderDrafts.subject(const OrderForm(item: 'filters')),
      'Order for filters',
    );
  });

  test('no person and no rep name leave no made-up names', () {
    final noOne = PulledTask(
      ref: 'T1',
      kind: TaskKind.message,
      checkOnIt: false,
      day: DateTime(2026, 10, 30),
      bucket: TimeBucket.none,
      channel: Channel.text,
      what: 'confirm the delivery window',
      why: '',
      createdAt: thursday,
      sources: const [],
    );
    final prompt = DraftPrompts.message(
      DraftFacts(task: noOne, to: null, repName: '', today: thursday),
      Channel.text,
    );
    expect(prompt, contains('starting "Hi,"'));
    expect(prompt, isNot(contains('them')));
    expect(prompt, isNot(contains('— ')));
    expect(prompt, startsWith('A field sales rep needs'));
  });

  test('the message prompt names the person, the task and the sign-off', () {
    final prompt = DraftPrompts.message(
      DraftFacts(
        task: task(TaskKind.message),
        to: const Person(
          name: 'Karen Liu',
          role: 'Shop manager',
          company: 'Riverside Freight Lines',
        ),
        repName: 'Nate Alspaugh',
        today: thursday,
        notePoints: const ['Karen needs Q4 fleet pricing by Friday.'],
      ),
      Channel.email,
    );
    expect(
      prompt,
      contains('Karen Liu, Shop manager at Riverside Freight Lines'),
    );
    expect(prompt, contains('send the Q4 fleet pricing'));
    expect(prompt, contains('"Hi Karen,"'));
    expect(prompt, contains('"Nate"'));
    expect(prompt, contains('SUBJECT'));
    expect(prompt, contains('- Karen needs Q4 fleet pricing by Friday.'));
  });

  test('each tone asks for its own rewrite and keeps the facts', () {
    const draft = TaskDraft(channel: Channel.text, body: 'Hi Ana — Nate');
    for (final tone in Tone.values) {
      final p = DraftPrompts.rewrite(draft, tone);
      expect(p, contains(tone.ask));
      expect(p, contains('Hi Ana — Nate'));
      expect(p, contains('Keep every name, date, number and fact'));
    }
    expect(
      [for (final t in Tone.values) t.label],
      ['Shorter', 'Friendlier', 'More formal'],
    );
  });

  test('hand-off links carry the person and the draft', () {
    expect(HandOff.dial('(555) 010-0111').toString(), 'tel:5550100111');
    expect(
      HandOff.text('555-0112', 'Hi Ana, see you on the 12th.').toString(),
      'sms:5550112?body=Hi%20Ana%2C%20see%20you%20on%20the%2012th.',
    );
    expect(
      HandOff.text('555-0112', 'Hi', apple: true).toString(),
      'sms:5550112&body=Hi',
    );
    final mail = HandOff.email(
      'karen@riverside.com',
      'Q4 pricing',
      'Hi Karen,\n\nNate',
    );
    expect(mail.scheme, 'mailto');
    expect(mail.path, 'karen@riverside.com');
    expect(mail.toString(), contains('subject=Q4%20pricing'));
    expect(mail.toString(), contains('body=Hi%20Karen%2C%0A%0ANate'));
  });

  group('draft session', () {
    test('shows the draft word by word, then saves it once', () async {
      final writer = FakeDraftWriter((_) => 'Hi Ana, thanks for today. — Nate');
      final saved = <TaskDraft>[];
      final s = DraftSession(writer: writer, save: (d) async => saved.add(d));
      final shown = <String>[];
      s.addListener(() => shown.add(s.draft?.body ?? ''));
      await s.write(
        prompt: 'p',
        maxTokens: 90,
        parse: (raw) => DraftReplies.message(raw, Channel.text),
      );
      expect(shown.where((b) => b.isNotEmpty).first, 'Hi');
      expect(shown, contains('Hi Ana, thanks'));
      expect(s.draft!.body, 'Hi Ana, thanks for today. — Nate');
      expect(s.state, DraftState.ready);
      expect(saved.single.body, 'Hi Ana, thanks for today. — Nate');
      expect(s.lastWrite, isNotNull);
    });

    test('with the AI not ready it leaves the draft to the rep', () async {
      final writer = FakeDraftWriter((_) => 'never')..ready = false;
      final s = DraftSession(writer: writer, save: (_) async {});
      await s.write(
        prompt: 'p',
        maxTokens: 90,
        parse: (raw) => DraftReplies.message(raw, Channel.text),
      );
      expect(s.state, DraftState.unavailable);
      expect(s.draft, isNull);
      expect(writer.prompts, isEmpty);
    });

    test('an empty rewrite keeps the draft the rep had', () async {
      final writer = FakeDraftWriter((_) => '   ');
      const kept = TaskDraft(channel: Channel.text, body: 'Hi Ana');
      final s = DraftSession(writer: writer, save: (_) async {}, kept: kept);
      await s.write(
        prompt: 'p',
        maxTokens: 90,
        parse: (raw) => DraftReplies.message(raw, Channel.text),
        tone: Tone.shorter,
      );
      expect(s.draft, kept);
      expect(s.state, DraftState.ready);
      expect(s.tone, isNull);
    });

    test('a hand edit is saved and marked edited', () async {
      final saved = <TaskDraft>[];
      final s = DraftSession(
        writer: FakeDraftWriter((_) => ''),
        save: (d) async => saved.add(d),
      );
      await s.edit(const TaskDraft(channel: Channel.text, body: 'Mine'));
      expect(saved.single.edited, isTrue);
      expect(s.draft!.body, 'Mine');
    });
  });
}
