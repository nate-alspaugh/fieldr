import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'diag_log.dart';

typedef DownloadProgress = void Function(String what, int percent);

class ModelStore {
  ModelStore._();

  static Future<Directory> _dir() async {
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}/models');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  static Future<bool> hasAll(Iterable<String> names) async {
    final dir = await _dir();
    for (final name in names) {
      if (!File('${dir.path}/$name').existsSync()) return false;
    }
    return true;
  }

  static Future<String> pathFor(String name) async =>
      '${(await _dir()).path}/$name';

  static Future<Map<String, String>> ensure(
    Map<String, String> files, {
    DownloadProgress? onProgress,
  }) async {
    final dir = await _dir();
    final paths = <String, String>{};
    for (final entry in files.entries) {
      final file = File('${dir.path}/${entry.key}');
      paths[entry.key] = file.path;
      if (file.existsSync() && file.lengthSync() > 0) {
        DiagLog.line('FNMODEL have ${entry.key} ${file.lengthSync()}B');
        continue;
      }
      await _download(entry.value, file, entry.key, onProgress);
    }
    return paths;
  }

  static Future<void> _download(
    String url,
    File target,
    String name,
    DownloadProgress? onProgress,
  ) async {
    DiagLog.line('FNMODEL fetching $name');
    final partial = File('${target.path}.part');
    final client = http.Client();
    try {
      final response =
          await client.send(http.Request('GET', Uri.parse(url)));
      if (response.statusCode != 200) {
        throw HttpException('HTTP ${response.statusCode} for $name');
      }
      final total = response.contentLength ?? 0;
      var received = 0;
      var lastReported = -1;
      final sink = partial.openWrite();
      await response.stream.forEach((chunk) {
        sink.add(chunk);
        received += chunk.length;
        if (total > 0) {
          final percent = (received * 100 / total).floor();
          if (percent != lastReported) {
            lastReported = percent;
            onProgress?.call(name, percent);
          }
        }
      });
      await sink.flush();
      await sink.close();
      await partial.rename(target.path);
      DiagLog.line('FNMODEL saved $name ${target.lengthSync()}B');
    } catch (e) {
      if (partial.existsSync()) partial.deleteSync();
      DiagLog.line('FNMODEL failed $name: $e');
      rethrow;
    } finally {
      client.close();
    }
  }
}
