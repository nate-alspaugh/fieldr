import 'dart:io';

import 'package:flutter/services.dart';

import 'diag_log.dart';

class RecordingControl {
  RecordingControl({required void Function() onStopTapped}) {
    if (!_supported) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'stopTapped') return;
      DiagLog.line('FNCONTROL stop tapped on the lock-screen control');
      onStopTapped();
    });
  }

  static const MethodChannel _channel =
      MethodChannel('fieldr/recording_control');

  static bool get _supported => Platform.isAndroid || Platform.isIOS;

  Future<void> show({required bool paused, required Duration elapsed}) async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod<void>('show', {
        'paused': paused,
        'elapsedMs': elapsed.inMilliseconds,
      });
    } catch (e) {
      DiagLog.line('FNCONTROL show failed: $e');
    }
  }

  Future<void> hide() async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod<void>('hide');
    } catch (e) {
      DiagLog.line('FNCONTROL hide failed: $e');
    }
  }

  void dispose() {
    if (_supported) _channel.setMethodCallHandler(null);
  }
}
