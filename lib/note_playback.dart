import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import 'diag_log.dart';

abstract class AudioOut {
  Stream<Duration> get position;
  Stream<bool> get playing;
  Stream<void> get completed;
  Future<Duration?> load(String path);
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration at);
  Future<void> dispose();
}

class JustAudioOut implements AudioOut {
  final AudioPlayer _player = AudioPlayer();

  @override
  Stream<Duration> get position => _player.positionStream;

  @override
  Stream<bool> get playing => _player.playingStream;

  @override
  Stream<void> get completed => _player.processingStateStream
      .where((s) => s == ProcessingState.completed);

  @override
  Future<Duration?> load(String path) => _player.setFilePath(path);

  @override
  Future<void> play() async {
    unawaited(_player.play());
  }

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(Duration at) => _player.seek(at);

  @override
  Future<void> dispose() => _player.dispose();
}

class NotePlayback extends ChangeNotifier {
  NotePlayback(this._out) {
    _subs = [
      _out.position.listen((p) {
        _position = p;
        notifyListeners();
      }),
      _out.playing.listen((p) {
        _playing = p;
        notifyListeners();
      }),
      _out.completed.listen((_) async {
        await _out.pause();
        await _out.seek(Duration.zero);
      }),
    ];
  }

  final AudioOut _out;
  late final List<StreamSubscription<Object?>> _subs;

  String? _path;
  Duration _position = Duration.zero;
  Duration _length = Duration.zero;
  bool _playing = false;
  String? _error;

  Duration get position => _position;
  Duration get length => _length;
  bool get playing => _playing;
  bool get started => _position > Duration.zero || _playing;
  String? get error => _error;
  String? get path => _path;

  Future<bool> _ensure(String path) async {
    if (_path == path) return true;
    try {
      _length = await _out.load(path) ?? Duration.zero;
      _path = path;
      _error = null;
      return true;
    } catch (e) {
      _error = 'This recording could not be played.';
      DiagLog.line('FNPLAY load failed $path: $e');
      notifyListeners();
      return false;
    }
  }

  Future<void> toggle(String path) async {
    if (_playing && _path == path) {
      await _out.pause();
      return;
    }
    if (!await _ensure(path)) return;
    await _out.play();
  }

  Future<void> playFrom(String path, Duration at) async {
    if (!await _ensure(path)) return;
    await _out.seek(at);
    await _out.play();
  }

  Future<void> stop() => _out.pause();

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _out.dispose();
    super.dispose();
  }
}
