import 'dart:async';

import 'judge_model.dart';

class JudgeGate implements Judge {
  JudgeGate(this._inner);

  final Judge _inner;
  Future<void> _free = Future<void>.value();

  @override
  Future<JudgeTurn> open({required int maxOutputTokens}) async {
    final wait = _free;
    final release = Completer<void>();
    _free = release.future;
    await wait;
    try {
      return _GatedTurn(
        await _inner.open(maxOutputTokens: maxOutputTokens),
        release,
      );
    } catch (_) {
      release.complete();
      rethrow;
    }
  }
}

class _GatedTurn implements JudgeTurn {
  _GatedTurn(this._turn, this._release);

  final JudgeTurn _turn;
  final Completer<void> _release;

  @override
  Future<int> sizeInTokens(String prompt) => _turn.sizeInTokens(prompt);

  @override
  Future<Reply> ask(
    String prompt, {
    void Function(String piece)? onPiece,
  }) =>
      _turn.ask(prompt, onPiece: onPiece);

  @override
  Future<void> close() async {
    try {
      await _turn.close();
    } finally {
      if (!_release.isCompleted) _release.complete();
    }
  }
}
