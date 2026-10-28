import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'diag_log.dart';

enum JudgeScope {
  chunk(
    'After every chunk I send, answer with any topic that the words I just '
    'sent prove is covered. Quote only from the chunk I just sent, word for '
    'word, at least three words.',
  ),
  anchored(
    'After every chunk I send, answer with any topic that everything said so '
    'far now proves is covered. Quote word for word from anything said so '
    'far, at least three words, and the quote must include some of the words '
    'I just sent.',
  ),
  full(
    'After every chunk I send, answer with any topic that everything said so '
    'far proves is covered. Quote word for word from anything said so far, '
    'at least three words.',
  );

  const JudgeScope(this.rule);

  final String rule;
}

enum PromptSlot {
  context('prompt-context.txt'),
  briefing('prompt.txt'),
  finalPass('prompt-final.txt');

  const PromptSlot(this.fileName);

  final String fileName;

  String get fallback => switch (this) {
        PromptSlot.context => PromptStore.contextDefault,
        PromptSlot.briefing => PromptStore.briefingDefault,
        PromptSlot.finalPass => PromptStore.finalPassDefault,
      };
}

class PromptStore {
  static const String contextDefault =
      'The speaker is a field sales rep recapping a visit to a customer site.';

  static const String briefingDefault = '''
You are a coverage reviewer. I will feed you a transcript a few words at a
time, as it is spoken. The text is live: no punctuation, no capitals, often
cut off mid-word.

{{context}}

These are the topics to listen for:
{{items}}

{{rule}} Mentioning something in passing is not the same as covering the
topic. If the new words prove nothing, answer NONE. Most chunks are NONE.
Never repeat a topic you have already named, unless everything said so far
now gives clearly better proof of it. Then name it again with its single
best proof - the words that most clearly show it.

Answer with nothing but lines in this exact shape:

topic name | their exact words

Say READY and nothing else.''';

  static const String finalPassDefault = '''
A recording just finished. Here is the whole transcript, start to finish:

"""
{{transcript}}
"""

{{context}}

The topics that were meant to come up:
{{items}}

Now you have the whole thing. For every topic the transcript covers, give
the single best proof - the words that most clearly show it. One per line,
and never reuse the same quote for two topics:

topic name | their exact words

Quote word for word from the transcript above. Leave out any topic the
transcript does not cover. If none are covered, answer NONE.''';

  static Future<JudgeScope> loadScope() async {
    try {
      final dir = await getExternalStorageDirectory() ??
          await getApplicationSupportDirectory();
      final file = File('${dir.path}/judge-scope.txt');
      if (file.existsSync()) {
        final want = file.readAsStringSync().trim();
        for (final scope in JudgeScope.values) {
          if (scope.name == want) return scope;
        }
      }
    } catch (e) {
      DiagLog.line('FNPROMPT scope load failed: $e');
    }
    return JudgeScope.full;
  }

  static Future<bool> loadWholeWords() async {
    try {
      final dir = await getExternalStorageDirectory() ??
          await getApplicationSupportDirectory();
      final file = File('${dir.path}/whole-words.txt');
      if (file.existsSync()) {
        return file.readAsStringSync().trim() == 'on';
      }
    } catch (e) {
      DiagLog.line('FNPROMPT wholeWords load failed: $e');
    }
    return false;
  }

  static Future<File> _file(PromptSlot slot) async {
    final dir = await getExternalStorageDirectory() ??
        await getApplicationSupportDirectory();
    return File('${dir.path}/${slot.fileName}');
  }

  static Future<String> load(PromptSlot slot) async {
    try {
      final file = await _file(slot);
      if (file.existsSync()) {
        final raw = file.readAsStringSync();
        if (raw.trim().isNotEmpty) return raw;
      }
    } catch (e) {
      DiagLog.line('FNPROMPT load ${slot.name} failed: $e');
    }
    return slot.fallback;
  }

  static Future<void> save(PromptSlot slot, String template) async {
    try {
      final file = await _file(slot);
      file.writeAsStringSync(template);
      DiagLog.line('FNPROMPT saved ${slot.name} ${template.length} chars');
    } catch (e) {
      DiagLog.line('FNPROMPT save ${slot.name} failed: $e');
    }
  }
}
