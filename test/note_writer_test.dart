import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:field_note_capture/judge_gate.dart';
import 'package:field_note_capture/judge_model.dart';
import 'package:field_note_capture/note_models.dart';
import 'package:field_note_capture/note_writers.dart';

import 'support/fakes.dart';

class _Turn implements JudgeTurn {
  _Turn(this.judge);

  final _Judge judge;

  @override
  Future<int> sizeInTokens(String prompt) async => prompt.length ~/ 4;

  @override
  Future<Reply> ask(
    String prompt, {
    void Function(String piece)? onPiece,
  }) async {
    judge.prompts.add(prompt);
    await judge.hold?.future;
    return Reply(text: judge.answer, millis: 5, firstTokenMs: 1, outTokens: 20);
  }

  @override
  Future<void> close() async => judge.opened--;
}

class _Judge implements Judge {
  String answer = '';
  final List<String> prompts = [];
  int opened = 0;
  int mostOpen = 0;
  Completer<void>? hold;

  @override
  Future<JudgeTurn> open({required int maxOutputTokens}) async {
    opened++;
    if (opened > mostOpen) mostOpen = opened;
    return _Turn(this);
  }
}

void main() {
  test('parse reads a title and up to four bullets', () {
    final w = GemmaNoteWriter.parse('''
TITLE: "Springsteen Trucking financing"
- Met with Rick at Springsteen Trucking.
* Talked about payment plans.
1. Next visit is Wednesday.
- one
- two''');
    expect(w.title, 'Springsteen Trucking financing');
    expect(w.bullets, [
      'Met with Rick at Springsteen Trucking.',
      'Talked about payment plans.',
      'Next visit is Wednesday.',
      'one',
    ]);
  });

  late Harness h;
  setUp(() async => h = await Harness.open());
  tearDown(() => h.close());

  Future<String> recorded() async {
    final id = await h.archive.saveRecording(
      pcm: Uint8List(3200),
      sentences: const [],
      words: const [],
    );
    await h.book.saveRecorded(
      noteId: id,
      list: null,
      durationMs: 100,
      transcript: 'met with rick over at springsteen trucking',
      topics: const [],
      pulled: const [],
    );
    return id;
  }

  test('write fills the title and bullets behind the placeholders', () async {
    final judge = _Judge()
      ..answer = 'TITLE: Rick at Springsteen\n- Met with Rick.';
    final id = await recorded();
    expect((await h.book.detail(id))!.titlePending, isTrue);
    await GemmaNoteWriter(judge).write(h.book, id);
    final d = (await h.book.detail(id))!;
    expect(d.title, 'Rick at Springsteen');
    expect(d.bullets, ['Met with Rick.']);
    expect(d.summaryState, SummaryState.written);
    expect(judge.prompts.first, contains('springsteen trucking'));
    expect(judge.prompts.first, contains('TITLE:'));
    expect(judge.prompts.last, contains('Which customer company'));
  });

  test('generic company names like "trucking" are filtered out of shortlist',
      () {
    expect(GemmaNoteWriter.hasDistinctiveCompanyWord('trucking'), isFalse);
    expect(GemmaNoteWriter.hasDistinctiveCompanyWord('Tire Services LLC'), isFalse);
    expect(GemmaNoteWriter.hasDistinctiveCompanyWord('Wonton Trucking'), isTrue);
    expect(GemmaNoteWriter.hasDistinctiveCompanyWord('Canyon Logistics'), isTrue);
    expect(
      GemmaNoteWriter.companyMatchesSaid('Springsteen Trucking', 'Nessa Trucking'),
      isFalse,
    );
    expect(
      GemmaNoteWriter.companyMatchesSaid('Vanessa Trucking', 'Nessa Trucking'),
      isTrue,
    );
    expect(
      GemmaNoteWriter.companyMatchesSaid('Summit Rentals', 'Jenny had summed rentals'),
      isTrue,
    );
  });

  test('parsePolished reads cleaned lines and skips hallucinated lengths', () {
    const originals = [
      TranscriptLine(
        index: 0,
        startMs: 0,
        text: 'met with rick over at wanton truckee',
        heard: 'met with rick over at wanton truckee',
      ),
      TranscriptLine(
        index: 1,
        startMs: 4000,
        text: 'or want in the order for sixteen tires',
        heard: 'or want in the order for sixteen tires',
      ),
    ];
    final updates = GemmaNoteWriter.parsePolished('''
L1: Met with Rick over at Wonton Trucking.
L2: Are wanting an order for 16 tires.
''', originals);
    expect(updates, {
      0: 'Met with Rick over at Wonton Trucking.',
      1: 'Are wanting an order for 16 tires.',
    });
  });

  test(
    'a note started from a company page keeps that title and skips the AI title',
    () async {
      final judge = _Judge()..answer = '- Met with Rick.';
      final id = await recorded();
      await GemmaNoteWriter(
        judge,
      ).write(h.book, id, title: 'Springsteen Trucking');
      final d = (await h.book.detail(id))!;
      expect(d.title, 'Springsteen Trucking');
      expect(judge.prompts.single, isNot(contains('TITLE:')));
    },
  );

  test('the gate lets one turn at a time reach the model', () async {
    final judge = _Judge()..hold = Completer<void>();
    final gate = JudgeGate(judge);
    final first = await gate.open(maxOutputTokens: 8);
    final asking = first.ask('a');
    var secondOpened = false;
    final second = gate.open(maxOutputTokens: 8).then((t) {
      secondOpened = true;
      return t;
    });
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(secondOpened, isFalse);
    judge.hold!.complete();
    await asking;
    await first.close();
    await (await second).close();
    expect(secondOpened, isTrue);
    expect(judge.mostOpen, 1);
  });
}
