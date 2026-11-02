import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:field_note_capture/coverage_engine.dart';
import 'package:field_note_capture/note_models.dart';
import 'package:field_note_capture/note_writers.dart';

import 'support/fakes.dart';

class _Writer implements ExampleWriter {
  String? answer = '- stopped by acme trucking\n'
      '2. "met the crew over at delta haulers"\n'
      '* Swung through Ridge Tire.';
  final List<String> prompts = [];
  Completer<void>? hold;

  @override
  Future<String?> ask(String prompt) async {
    prompts.add(prompt);
    await hold?.future;
    return answer;
  }
}

const String drafted = 'stopped by acme trucking\n'
    'met the crew over at delta haulers\n'
    'swung through ridge tire';

void main() {
  late Harness h;
  late _Writer writer;

  setUp(() async {
    h = await Harness.open();
    writer = _Writer();
  });
  tearDown(() => h.close());

  Topic businessName() => h.book.newTopic(
        name: 'Business name',
        meaning: 'The name of the comoany being visited during a stop',
      );

  Future<TalkingPointList> addToList(Topic topic) async {
    final list = (await h.book.lists()).single;
    final next = list.copyWith(topics: [...list.topics, topic]);
    await h.book.saveList(next);
    return next;
  }

  Future<Topic> stored(String name) async =>
      (await h.book.lists()).single.topics.firstWhere((t) => t.name == name);

  test('parse keeps three cleaned example lines and skips echoed headers', () {
    expect(
      TopicExamples.parse(
        'MADE-UP EXAMPLES:\n- stopped by acme trucking\n\n'
        '2. "met the crew over at delta haulers"\n* Swung through Ridge Tire.\n'
        'a fourth one',
      ),
      drafted,
    );
    expect(TopicExamples.parse('TOPIC: Business name\nonly one line'), isNull);
  });

  test('a topic added before the drafter starts gets three examples like the '
      'built-ins, and the topic check shows them', () async {
    await addToList(businessName());

    await TopicExamples(book: h.book, writer: writer).wake();

    final topic = await stored('Business name');
    expect(topic.examples, drafted);
    expect(writer.prompts, hasLength(1));
    expect(writer.prompts.single, contains('TOPIC: Business name'));
    expect(
      writer.prompts.single,
      contains('WHAT IT MEANS: The name of the comoany being visited'),
    );
    expect(writer.prompts.single, contains('talked to the new ops manager'));
    expect(
      Quotes.blockFor(topic.toChecklistItem()),
      contains('MADE-UP EXAMPLES (never in the recap): '
          '"stopped by acme trucking"; "met the crew over at delta haulers"; '
          '"swung through ridge tire"'),
    );
  });

  test('saving a topic never waits on the model; the draft lands after', () async {
    TopicExamples(book: h.book, writer: writer);
    writer.hold = Completer<void>();

    await addToList(businessName());

    expect((await stored('Business name')).examples, isEmpty);
    writer.hold!.complete();
    await pumpEventQueue();
    expect((await stored('Business name')).examples, drafted);
  });

  test('a topic saved while the model is not ready gets examples once it is',
      () async {
    final keeper = TopicExamples(book: h.book, writer: writer);
    writer.answer = null;
    await addToList(businessName());
    await keeper.wake();
    expect((await stored('Business name')).examples, isEmpty);

    writer.answer = drafted;
    await keeper.wake();

    expect((await stored('Business name')).examples, drafted);
  });

  test('examples a topic already has are never redrafted or overwritten',
      () async {
    final contact = await stored('Contact');
    await addToList(businessName());
    final keeper = TopicExamples(book: h.book, writer: writer);
    await keeper.wake();
    final prompts = writer.prompts.length;

    expect(await h.book.fillExamples(contact, 'x\ny\nz'), isFalse);
    expect(
      await h.book.fillExamples(await stored('Business name'), 'x\ny\nz'),
      isFalse,
    );
    await keeper.wake();

    expect((await stored('Contact')).examples, contact.examples);
    expect((await stored('Business name')).examples, drafted);
    expect(prompts, 1);
    expect(writer.prompts, hasLength(prompts));
  });

  test('a list saved from a copy read before the draft keeps the drafted '
      'examples', () async {
    final keeper = TopicExamples(book: h.book, writer: writer);
    final stale = await addToList(businessName());
    await keeper.wake();

    await h.book.saveList(stale);

    expect((await stored('Business name')).examples, drafted);
  });

  test('a reply without three examples stores nothing and is not asked again '
      'until the next start', () async {
    writer.answer = 'MADE-UP EXAMPLES:\nonly one';
    final keeper = TopicExamples(book: h.book, writer: writer);
    await addToList(businessName());
    await keeper.wake();
    await keeper.wake();

    expect((await stored('Business name')).examples, isEmpty);
    expect(writer.prompts, hasLength(1));

    writer.answer = drafted;
    await TopicExamples(book: h.book, writer: writer).wake();
    expect((await stored('Business name')).examples, drafted);
  });
}
