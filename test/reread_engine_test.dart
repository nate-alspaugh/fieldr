import 'package:flutter_edge_ai/flutter_edge_ai.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:field_note_capture/coverage_checklist.dart';
import 'package:field_note_capture/engines/reread_engine.dart';
import 'package:field_note_capture/judge_model.dart';

class _Session implements InferenceModelSession {
  _Session(this.calls, this.reply);

  final List<String> calls;
  final String reply;

  @override
  Future<void> addQueryChunk(Message message) async => calls.add('ask');

  @override
  Stream<String> getResponseAsync() => Stream.value(reply);

  @override
  Future<int> sizeInTokens(String text) async {
    calls.add('tokenize');
    return 7;
  }

  @override
  Future<void> close() async => calls.add('close');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Model extends JudgeModel {
  _Model(this.reply);

  final String reply;
  final List<String> calls = [];

  @override
  Future<InferenceModelSession> openSession({
    required int maxOutputTokens,
  }) async {
    calls.add('open');
    return _Session(calls, reply);
  }
}

void main() {
  const transcript = 'we opened up our payment plans for them';
  final items = [ChecklistItem(label: 'Financing', criteria: 'payment terms')];

  test('a check hands back its hits before the prompt is tokenized', () async {
    final model = _Model('Financing | opened up our payment plans');
    final engine = RereadEngine(model);
    await engine.begin(items);

    final result = await engine.check(transcript, items);

    expect([for (final hit in result.hits) hit.quote],
        ['opened up our payment plans']);
    expect(model.calls, ['open', 'ask']);

    await engine.end();
    expect(model.calls, ['open', 'ask', 'tokenize', 'close']);
  });

  test('the next check opens its session only after the last one closed',
      () async {
    final model = _Model('NONE');
    final engine = RereadEngine(model);
    await engine.begin(items);

    await engine.check(transcript, items);
    await engine.check(transcript, items);
    await engine.end();

    expect(model.calls, [
      'open', 'ask', 'tokenize', 'close',
      'open', 'ask', 'tokenize', 'close',
    ]);
  });
}
