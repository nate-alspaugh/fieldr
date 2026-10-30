import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:field_note_capture/app_services.dart';
import 'package:field_note_capture/app_theme.dart';
import 'package:field_note_capture/backup_tar.dart';
import 'package:field_note_capture/backups.dart';
import 'package:field_note_capture/cloud_backup.dart';
import 'package:field_note_capture/coverage_checklist.dart';
import 'package:field_note_capture/coverage_engine.dart';
import 'package:field_note_capture/directory.dart';
import 'package:field_note_capture/directory_book.dart';
import 'package:field_note_capture/directory_rules.dart';
import 'package:field_note_capture/entry_archive.dart';
import 'package:field_note_capture/model_readiness.dart';
import 'package:field_note_capture/note_book.dart';
import 'package:field_note_capture/note_models.dart';
import 'package:field_note_capture/note_playback.dart';
import 'package:field_note_capture/note_writers.dart';
import 'package:field_note_capture/phone_access.dart';
import 'package:field_note_capture/people.dart';
import 'package:field_note_capture/phone_contacts.dart';
import 'package:field_note_capture/places.dart';
import 'package:field_note_capture/spoken_timeline.dart';
import 'package:field_note_capture/task_drafts.dart';
import 'package:field_note_capture/tasks.dart';
import 'package:field_note_capture/transcriber.dart';

class FakeSpeech implements Transcriber {
  @override
  final ValueNotifier<String> transcript = ValueNotifier('');

  @override
  final ValueNotifier<bool> listening = ValueNotifier(false);

  final List<String> _committed = [];
  String _partial = '';
  final BytesBuilder _pcm = BytesBuilder();
  final List<SpokenWord> _words = [];
  final Map<String, int> spokenAt = {};
  int _clockMs = 0;
  @override
  final ValueNotifier<bool> paused = ValueNotifier(false);
  bool started = false;
  int stops = 0;

  @override
  void Function(String sentence, double atSec)? onSentence;

  @override
  void Function(int bufferMs)? onFirstMicAudio;

  void say(String words) {
    if (paused.value || !started) return;
    _partial = _partial.isEmpty ? words : '$_partial $words';
    for (final w in words.split(' ')) {
      _words.add(SpokenWord(text: w, startMs: _clockMs, lastTokenMs: _clockMs));
      spokenAt.putIfAbsent(w, () => _clockMs);
      _clockMs += 400;
      _pcm.add(Uint8List(12800));
    }
    _emit();
  }

  void endSentence() {
    if (_partial.isEmpty) return;
    _committed.add(_partial);
    final s = _partial;
    _partial = '';
    _emit();
    onSentence?.call(s, _clockMs / 1000);
  }

  void _emit() {
    transcript.value = [..._committed, if (_partial.isNotEmpty) _partial].join(' ');
  }

  @override
  bool get isAvailable => true;

  @override
  String get committedText => _committed.join(' ');

  @override
  String get partialText => _partial;

  @override
  Uint8List get takePcm => _pcm.toBytes();

  @override
  double get audioSeconds => _pcm.length / 32000;

  @override
  int? spokenAtMs(String quote, {bool latest = false}) {
    final first = quote.split(' ').first;
    return spokenAt[first];
  }

  @override
  List<SpokenWord> get words => List.of(_words);

  @override
  Future<bool> init({void Function(String what, int percent)? onDownload}) async =>
      true;

  @override
  Future<void> start() async {
    started = true;
    paused.value = false;
    _committed.clear();
    _partial = '';
    _pcm.clear();
    _words.clear();
    spokenAt.clear();
    _clockMs = 0;
    transcript.value = '';
    listening.value = true;
  }

  @override
  Future<void> streamPcm(Uint8List pcm16) async {}

  @override
  Future<void> pause() async {
    paused.value = true;
    listening.value = false;
  }

  @override
  Future<void> resume() async {
    paused.value = false;
    listening.value = true;
  }

  @override
  Future<void> stop() async {
    endSentence();
    started = false;
    paused.value = false;
    stops++;
    listening.value = false;
  }

  @override
  void dispose() {}
}

class FakeEngine implements CoverageEngine {
  FakeEngine([Map<String, String>? answers]) : answers = answers ?? {};

  final Map<String, String> answers;
  int checks = 0;
  final List<List<String>> asked = [];
  final List<TaskAsk> taskAsks = [];
  TaskReply Function(TaskAsk ask) replyTasks = (_) => TaskReply.none;

  @override
  String get name => 'fake';

  @override
  Future<void> begin(List<ChecklistItem> items) async {}

  @override
  Future<CheckResult> check(
    String transcript,
    List<ChecklistItem> items, {
    TaskAsk? tasks,
    List<int> sentenceEnds = const [],
  }) async {
    checks++;
    asked.add([for (final i in items) i.label]);
    if (tasks != null) taskAsks.add(tasks);
    return CheckResult(
      tasks: tasks == null ? TaskReply.none : replyTasks(tasks),
      hits: [
        for (final item in items)
          if (answers[item.label] case final quote?)
            if (Quotes.verbatimFrom(quote, transcript) case final exact?)
              TopicHit(label: item.label, quote: exact),
      ],
      millis: 1,
    );
  }

  @override
  Future<void> end() async {}
}

class EndFailsEngine extends FakeEngine {
  EndFailsEngine([super.answers]);

  @override
  Future<void> end() async => throw StateError('the last check failed');
}

class FakeAudioOut implements AudioOut {
  final StreamController<Duration> _position = StreamController.broadcast();
  final StreamController<bool> _playing = StreamController.broadcast();
  final StreamController<void> _done = StreamController.broadcast();
  final List<String> calls = [];

  @override
  Stream<Duration> get position => _position.stream;

  @override
  Stream<bool> get playing => _playing.stream;

  @override
  Stream<void> get completed => _done.stream;

  @override
  Future<Duration?> load(String path) async {
    calls.add('load ${path.split('/').last}');
    return const Duration(seconds: 30);
  }

  @override
  Future<void> play() async {
    calls.add('play');
    _playing.add(true);
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
    _playing.add(false);
  }

  @override
  Future<void> seek(Duration at) async {
    calls.add('seek ${at.inMilliseconds}');
    _position.add(at);
  }

  @override
  Future<void> dispose() async {}
}

class FakeTopicWriter implements TopicWriter {
  @override
  Future<TopicDraft> draft(String sentence) async => TopicDraft(
        name: 'Retread program',
        meaning: 'Whether they have tried our retread program.',
      );
}

class FakeBackupFiles implements BackupFiles {
  FakeBackupFiles(this.root);

  final Directory root;
  final List<File> saved = [];
  File? toPick;
  bool cancel = false;
  bool damageSavedCopy = false;

  Directory get folder => Directory('${root.path}/Files')..createSync(recursive: true);

  @override
  Future<Directory> scratch() async =>
      Directory('${root.path}/cache')..createSync(recursive: true);

  @override
  Future<SavedCopy?> save(File file, String name) async {
    if (cancel) return null;
    final copy = await file.copy('${folder.path}/$name');
    if (damageSavedCopy) {
      final bytes = await copy.readAsBytes();
      bytes[bytes.length ~/ 3] ^= 0xFF;
      await copy.writeAsBytes(bytes, flush: true);
    }
    saved.add(copy);
    return SavedCopy(
      name: name,
      bytes: copy.lengthSync(),
      sha256: await sha256OfFile(copy),
    );
  }

  @override
  Future<File?> pick(Directory into) async {
    final source = toPick;
    if (source == null || cancel) return null;
    return source.copy('${into.path}/picked-${source.uri.pathSegments.last}');
  }
}

class FakeCloud implements CloudSwitch {
  bool on = false;
  final List<bool> turns = [];

  @override
  bool get offered => true;

  @override
  Future<bool> isOn() async => on;

  @override
  Future<void> turn(bool value) async {
    turns.add(value);
    on = value;
  }
}

class FakePhoneAccess implements PhoneAccess {
  FakePhoneAccess({Map<Access, AccessState>? answers})
      : answers = answers ?? {for (final a in Access.values) a: AccessState.allowed};

  final Map<Access, AccessState> answers;
  final Map<Access, AccessState> states = {
    for (final a in Access.values) a: AccessState.notAsked,
  };
  final List<Access> asked = [];
  int openedSettings = 0;

  @override
  Future<AccessState> state(Access access) async => states[access]!;

  @override
  Future<AccessState> ask(Access access) async {
    asked.add(access);
    return states[access] = answers[access]!;
  }

  @override
  Future<void> openSettings() async => openedSettings++;
}

class FakeDraftWriter implements DraftWriter {
  FakeDraftWriter(this.reply);

  String Function(String prompt) reply;
  @override
  bool ready = true;
  final List<String> prompts = [];
  final List<String> seen = [];
  Completer<void>? hold;
  int holdAfterWords = 1;

  @override
  Future<String> write(
    String prompt, {
    required int maxTokens,
    required void Function(String soFar) onText,
  }) async {
    prompts.add(prompt);
    final text = reply(prompt);
    final pieces = RegExp(r'\S+\s*').allMatches(text).map((m) => m[0]!);
    var soFar = '';
    for (final (i, piece) in pieces.indexed) {
      soFar += piece;
      seen.add(soFar);
      onText(soFar);
      final wait = hold;
      if (wait != null && i + 1 == holdAfterWords) {
        hold = null;
        await wait.future;
      }
      await Future<void>.delayed(Duration.zero);
    }
    return text;
  }
}

class Harness {
  Harness._(this.home, this.archive, this.book);

  final Directory home;
  final EntryArchive archive;
  final NoteBook book;
  final FakeSpeech speech = FakeSpeech();
  final FakeAudioOut audio = FakeAudioOut();
  late final FakeBackupFiles files = FakeBackupFiles(home);
  final FakeCloud cloud = FakeCloud();
  FakePhoneAccess access = FakePhoneAccess();
  late FakeEngine engine = FakeEngine();
  MicAccess mic = MicAccess.granted;
  Readiness startState = Readiness.ready;
  late final ModelReadiness readiness = ModelReadiness(
    prepareSpeech: (p) async {},
    prepareModel: (p) async {},
  );
  final DateTime now = DateTime(2026, 10, 29, 10, 40);
  List<PulledItem> Function(CheckResult) readPulled = noPulledItems;
  final FakePhoneContacts contacts = FakePhoneContacts();
  final FakePlaces places = FakePlaces();
  late final DirectoryBook directory = DirectoryBook(
    book: book,
    contacts: contacts,
    places: places,
    now: () => now,
  );
  DraftWriter drafts = const NoDraftWriter();
  final List<Uri> opened = [];
  bool opens = true;

  static bool _ffi = false;

  static Future<Harness> open() async {
    if (!_ffi) {
      sqfliteFfiInit();
      _ffi = true;
    }
    final home = await Directory.systemTemp.createTemp('fieldr-ui-test-');
    final files = Directory('${home.path}/files')..createSync();
    final archive = await EntryArchive.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${home.path}/fieldr.db',
      root: files,
    );
    final book = NoteBook(archive);
    await book.ensureSeeded();
    return Harness._(home, archive, book);
  }

  Future<void> close() async {
    await archive.close();
    await home.delete(recursive: true);
  }

  AppServices services() => AppServices(
        book: book,
        readiness: readiness,
        speech: speech,
        engine: engine,
        playback: NotePlayback(audio),
        askMic: () async => mic,
        topicWriter: FakeTopicWriter(),
        readPulled: (r) => readPulled(r),
        directory: directory,
        files: files,
        cloud: cloud,
        access: access,
        drafts: drafts,
        openUri: (uri) async {
          opened.add(uri);
          return opens;
        },
        now: () => now,
      );

  Widget app(Widget home, {AppServices? services}) => MaterialApp(
        theme: fieldrTheme(),
        debugShowCheckedModeBanner: false,
        builder: (context, child) =>
            Services(services: services ?? this.services(), child: child!),
        home: home,
      );

  Future<String> recordedNote({
    TalkingPointList? list,
    List<TopicResult> topics = const [],
    List<PulledItem> pulled = const [],
    List<String> sentences = const ['met with rick over at springsteen trucking'],
    DateTime? at,
    int seed = 0,
  }) async {
    final words = <SpokenWord>[];
    var ms = 0;
    final spoken = <Spoken>[];
    for (final s in sentences) {
      for (final w in s.split(' ')) {
        words.add(SpokenWord(text: w, startMs: ms, lastTokenMs: ms));
        ms += 400;
      }
      spoken.add(Spoken(atSec: ms / 1000, text: s));
    }
    final id = await archive.saveRecording(
      pcm: Uint8List.fromList(
        List.generate(32000 * 4, (i) => seed == 0 ? 0 : (i * seed + seed) % 251),
      ),
      sentences: spoken,
      words: words,
      at: at ?? now.subtract(const Duration(minutes: 6)),
    );
    await book.saveRecorded(
      noteId: id,
      list: list,
      durationMs: 252000,
      transcript: sentences.join(' '),
      topics: topics,
      pulled: pulled,
    );
    return id;
  }
}

Future<void> settle(WidgetTester tester, {int rounds = 20}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

const PulledItem sampleCompany = PulledItem(
  id: 'p-company',
  kind: PulledKind.company,
  title: 'Riverside Freight Lines',
  detail: 'Matched in Directory',
  quote: 'over at riverside freight',
  atMs: 12000,
);

const PulledItem sampleKaren = PulledItem(
  id: 'p-karen',
  kind: PulledKind.contact,
  title: 'Karen Liu',
  detail: '2 Karens match · check above',
  quote: 'karen asked if i can send',
  atMs: 62000,
  checkThis: true,
  choices: ['Karen Liu', 'Karen Ortiz'],
  fields: {'heard': 'Karen'},
);

const PulledItem sampleMessage = PulledItem(
  id: 'p-message',
  kind: PulledKind.message,
  title: 'Send Karen Q4 pricing',
  detail: 'On Your Day · Friday',
  quote: 'send the q4 pricing by friday',
  atMs: 149000,
  fields: {'channel': 'email', 'to': 'Karen Liu'},
);

const PulledItem sampleVisit = PulledItem(
  id: 'p-visit',
  kind: PulledKind.visit,
  title: 'Visit Riverside again',
  detail: 'On Calendar · Nov 12',
  quote: 'come back on the 12th',
  atMs: 154000,
  fields: {'date': 'Thu, Nov 12', 'time': '10:00 AM'},
);

class FakePhoneContacts implements PhoneContacts {
  FakePhoneContacts([List<IncomingContact>? contacts])
      : contacts = contacts ?? [];

  final List<IncomingContact> contacts;
  ContactsAccess state = ContactsAccess.granted;
  ContactsAccess afterAsk = ContactsAccess.granted;
  final Map<String, ContactCard> saved = {};
  int asked = 0;

  @override
  Future<ContactsAccess> check() async => state;

  @override
  Future<ContactsAccess> ask() async {
    asked++;
    return state = afterAsk;
  }

  @override
  Future<List<IncomingContact>> all() async => contacts;

  @override
  Future<String> save(ContactCard card, {String? phoneId}) async {
    final id = phoneId ?? 'phone-${saved.length + 1}';
    saved[id] = card;
    return id;
  }

  @override
  Future<void> openSettings() async {}
}

class FakePlaces implements Places {
  final Map<String, MapSpot> addresses = {};
  MapSpot? gps;
  final List<String> looked = [];

  @override
  Future<MapSpot?> lookup(String address) async {
    looked.add(address);
    return addresses[address];
  }

  @override
  Future<MapSpot?> here(SpotSource source) async => gps == null
      ? null
      : MapSpot(lat: gps!.lat, lng: gps!.lng, source: source);

  @override
  Future<MapSpot?> lastKnown() async => gps;
}
