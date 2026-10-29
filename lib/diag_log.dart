import 'dart:io';

import 'package:path_provider/path_provider.dart';

class DiagLog {
  DiagLog._();

  static File? _file;

  static String? path;

  static Future<void> init() async {
    try {
      final dir =
          (Platform.isAndroid ? await getExternalStorageDirectory() : null) ??
              await getApplicationSupportDirectory();
      final f = File('${dir.path}/fieldr.log');
      f.writeAsStringSync(
        '=== fieldr.log opened ${DateTime.now().toIso8601String()} ===\n',
      );
      _file = f;
      path = f.path;
    } catch (_) {}
  }

  static void line(String s) {
    // ignore: avoid_print
    print(s);
    try {
      _file?.writeAsStringSync(
        '${DateTime.now().toIso8601String()} $s\n',
        mode: FileMode.append,
        flush: true,
      );
    } catch (_) {}
  }
}
