import 'dart:io';

import 'package:path_provider/path_provider.dart';

class AppPaths {
  AppPaths._();

  static Future<Directory> files() async {
    if (Platform.isAndroid) {
      final external = await getExternalStorageDirectory();
      if (external != null) return external;
    }
    final support = await getApplicationSupportDirectory();
    if (!support.existsSync()) support.createSync(recursive: true);
    return support;
  }

  static Future<String> database() async {
    final support = await getApplicationSupportDirectory();
    if (!support.existsSync()) support.createSync(recursive: true);
    return '${support.path}/fieldr.db';
  }
}
