import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'diag_log.dart';

class PromptStore {
  static const String briefingDefault = '''
You are watching a field sales rep recap a visit. I will feed you their words
as they speak, a few at a time. The text is live: no punctuation, no capitals,
often cut off mid-word.

These are the points they must cover:
{{items}}

After every chunk I send, answer with any point that the words I just sent
prove is covered. Use this shape, one per line:

point name | their exact words

Quote only from the chunk I just sent, word for word, at least three words.
Mentioning a person or a topic is not the same as covering a point. If the new
words prove nothing, answer NONE. Most chunks are NONE. Never repeat a point
you have already named.

Say READY and nothing else.''';

  static const String finalPassDefault = '''
A field sales rep just finished recapping a visit. Here is everything they
said, start to finish:

"""
{{transcript}}
"""

The points they were meant to cover:
{{items}}

Now you have the whole thing. For every point the transcript covers, give
the single best proof - the words that most clearly show it. One per line:

point name | their exact words

Quote word for word from the transcript above. Leave out any point the
transcript does not cover. If none are covered, answer NONE.''';

  static Future<File> _file() async {
    final dir = await getExternalStorageDirectory() ??
        await getApplicationSupportDirectory();
    return File('${dir.path}/prompt.txt');
  }

  static Future<String> load() async {
    try {
      final file = await _file();
      if (file.existsSync()) {
        final raw = file.readAsStringSync();
        if (raw.trim().isNotEmpty) return raw;
      }
    } catch (e) {
      DiagLog.line('FNPROMPT load failed: $e');
    }
    return briefingDefault;
  }

  static Future<void> save(String template) async {
    try {
      final file = await _file();
      file.writeAsStringSync(template);
      DiagLog.line('FNPROMPT saved ${template.length} chars '
          'quoted=${template.contains('words from the text')}');
    } catch (e) {
      DiagLog.line('FNPROMPT save failed: $e');
    }
  }
}
