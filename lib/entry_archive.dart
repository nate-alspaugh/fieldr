import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import 'diag_log.dart';
import 'wav.dart';

class Spoken {
  const Spoken({required this.atSec, required this.text});

  final double atSec;
  final String text;
}

class EntryArchive {
  static Future<Directory> _dir() async =>
      (Platform.isAndroid ? await getExternalStorageDirectory() : null) ??
      await getApplicationSupportDirectory();

  static Future<void> saveAudio(Uint8List pcm, int sampleRate) async {
    if (pcm.isEmpty) return;
    try {
      final dir = await _dir();
      final file = File('${dir.path}/last-entry.wav');
      file.writeAsBytesSync(wavFromPcm16(pcm, sampleRate: sampleRate));
      DiagLog.line('FNARCH wav ${file.lengthSync()}B '
          '${(pcm.length / 2 / sampleRate).toStringAsFixed(1)}s');
    } catch (e) {
      DiagLog.line('FNARCH wav failed: $e');
    }
  }

  static Future<Uint8List> loadAudioPcm() async {
    try {
      final dir = await _dir();
      final file = File('${dir.path}/last-entry.wav');
      if (!file.existsSync()) return Uint8List(0);
      final bytes = file.readAsBytesSync();
      if (bytes.length <= 44) return Uint8List(0);
      return Uint8List.sublistView(bytes, 44);
    } catch (e) {
      DiagLog.line('FNARCH audio load failed: $e');
      return Uint8List(0);
    }
  }

  static Future<void> saveSentences(List<Spoken> sentences) async {
    try {
      final dir = await _dir();
      final file = File('${dir.path}/last-entry.json');
      file.writeAsStringSync(jsonEncode(
        [for (final s in sentences) {'at': s.atSec, 'text': s.text}],
      ));
      DiagLog.line('FNARCH sentences ${sentences.length} '
          'span=${sentences.isEmpty ? 0 : sentences.last.atSec.toStringAsFixed(1)}s');
    } catch (e) {
      DiagLog.line('FNARCH sentences failed: $e');
    }
  }

  static Future<bool> wholeWordsSetting() async {
    try {
      final dir = await _dir();
      final file = File('${dir.path}/whole-words.txt');
      return file.existsSync() && file.readAsStringSync().trim() == 'on';
    } catch (e) {
      DiagLog.line('FNARCH whole-words read failed: $e');
      return false;
    }
  }

  static Future<List<Spoken>> loadSentences() async {
    try {
      final dir = await _dir();
      final file = File('${dir.path}/last-entry.json');
      if (!file.existsSync()) return const [];
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is! List) return const [];
      final out = <Spoken>[];
      for (final entry in decoded) {
        if (entry is Map) {
          out.add(Spoken(
            atSec: (entry['at'] as num?)?.toDouble() ?? 0,
            text: '${entry['text']}',
          ));
        } else {
          out.add(Spoken(atSec: out.length * 5.0, text: '$entry'));
        }
      }
      return out;
    } catch (e) {
      DiagLog.line('FNARCH load failed: $e');
      return const [];
    }
  }
}
