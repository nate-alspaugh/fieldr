import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Append-only diagnostic log written to the app's private files dir, so the
/// diagnostics survive independently of the `flutter run` console and the
/// device's logcat ring buffer (which rolls fast). The whole file is then
/// readable off-device with a single command — no scrollback hunting, no
/// background capture:
///
///   adb exec-out run-as com.fieldnote.field_note_capture cat files/fnembed.log
///
/// Each app launch truncates and reopens the file, so it always holds just the
/// current session. [line] also echoes to stdout, so it still shows in the
/// `flutter run` console for anyone watching live.
class DiagLog {
  DiagLog._();

  static File? _file;

  /// Open (and truncate) the log. Call once at startup, before any [line].
  static Future<void> init() async {
    try {
      final dir = await getApplicationSupportDirectory();
      final f = File('${dir.path}/fnembed.log');
      f.writeAsStringSync('=== fnembed.log opened ===\n');
      _file = f;
    } catch (_) {
      // Diagnostics are best-effort — never break the app over a log file.
    }
  }

  /// Append one line to the log (and echo it to the console).
  static void line(String s) {
    // ignore: avoid_print
    print(s);
    try {
      _file?.writeAsStringSync('$s\n', mode: FileMode.append, flush: true);
    } catch (_) {}
  }
}
