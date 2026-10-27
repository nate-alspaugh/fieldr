import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'checklist_source.dart';
import 'coverage_checklist.dart';
import 'diag_log.dart';

class ChecklistStore {
  static const String _fileName = 'checklist.json';

  Future<File> _file() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/$_fileName');
  }

  Future<CoverageChecklist> load() async {
    final seed = (await const BuiltInChecklistSource().load()).first;
    try {
      final file = await _file();
      if (file.existsSync()) {
        final raw = file.readAsStringSync();
        if (raw.trim().isNotEmpty) {
          final list = CoverageChecklist.fromJson(
            jsonDecode(raw) as Map<String, dynamic>,
          );
          if (list.id == seed.id) {
            DiagLog.line('FNLIST loaded items=${list.length}');
            return list;
          }
          DiagLog.line('FNLIST stale ${list.id}, reseeding ${seed.id}');
        }
      }
    } catch (e) {
      DiagLog.line('FNLIST load failed: $e');
    }
    DiagLog.line('FNLIST seeded ${seed.id} items=${seed.length}');
    return seed;
  }

  Future<void> save(CoverageChecklist checklist) async {
    try {
      final file = await _file();
      file.writeAsStringSync(jsonEncode(checklist.toJson()));
      DiagLog.line('FNLIST saved items=${checklist.length}');
    } catch (e) {
      DiagLog.line('FNLIST save failed: $e');
    }
  }
}
