import 'dev_auto_notes.dart';
import 'diag_log.dart';
import 'directory_store.dart';
import 'note_models.dart';
import 'people.dart';
import 'task_calendar.dart';
import 'task_store.dart';
import 'tasks.dart';

class LiveTasks {
  LiveTasks({this.bookShown = 8, this.openShown = 12});

  final int bookShown;
  final int openShown;

  final PulledSoFar _pulled = PulledSoFar();
  final List<int> _sentenceEndMs = [];
  final List<int> _sentenceEnds = [];
  List<PulledTask> _book = const [];
  List<Person> _directory = const [];
  List<String> _recentPeople = const [];
  TaskCalendar _calendar = TaskCalendar(DateTime.now());
  int _taskedSentences = 0;
  int _taskedChars = 0;
  int _nextRef = 1;

  List<PulledTask> get tasks => _pulled.tasks;

  int get sentences => _sentenceEndMs.length;

  List<int> get sentenceEnds => List.of(_sentenceEnds);

  Future<void> begin(
    TaskStore store, {
    required DateTime noteDay,
    Future<List<Person>>? phoneOnly,
  }) async {
    _calendar = TaskCalendar(noteDay);
    try {
      _directory = [...await store.people(), ...?await phoneOnly];
      _book = await store.openTasks(today: _calendar.today, now: noteDay);
      _recentPeople = await store.recentPeople();
    } catch (e) {
      DiagLog.line('FNTASK book failed: $e');
      _directory = const [];
      _book = const [];
      _recentPeople = const [];
    }
    _nextRef = _book.length + 1;
    DiagLog.line(
      'FNCAL today=${TaskCalendar.iso(_calendar.today)} '
      'people=${_directory.length} openTasks=${_book.length} '
      '${[for (final t in _book) t.promptLine]}',
    );
  }

  void sentenceEnded(int atMs, {required int committedChars}) {
    _sentenceEndMs.add(atMs);
    _sentenceEnds.add(committedChars);
  }

  TaskAsk? ask(String committed) {
    if (sentences <= _taskedSentences) return null;
    if (committed.length <= _taskedChars) return null;
    final newPart = committed.substring(_taskedChars).trim();
    if (newPart.isEmpty) return null;
    final people = NameShortlist.build(
      directory: _directory,
      transcript: committed,
      pickedEarlier: [
        for (final t in _pulled.tasks)
          if (t.person != null) t.person!,
      ],
      recent: _recentPeople,
    );
    final names = {for (final p in people) p.name};
    final fromBook = [
      for (final t in _book.reversed)
        if (!_pulled.tasks.contains(t) &&
            (t.person == null || names.contains(t.person)))
          t,
    ].take(bookShown).toList().reversed;
    final open = [...fromBook, ..._pulled.tasks];
    return TaskAsk(
      calendar: _calendar,
      people: people,
      open: open.length > openShown
          ? open.sublist(open.length - openShown)
          : open,
      newPart: newPart,
    );
  }

  void apply(
    TaskReply reply,
    TaskAsk ask, {
    required int sentences,
    required int committedChars,
    required int landedAt,
    required int? Function(String quote, {bool latest}) spokenAtMs,
    required DateTime now,
  }) {
    _taskedSentences = sentences;
    _taskedChars = committedChars;
    final endedAt = _sentenceEndMs[sentences - 1];
    String timing(String quote) {
      final said = spokenAtMs(quote, latest: true);
      return 'sentenceEndAt=${endedAt}ms shownAt=${landedAt}ms '
          'afterSentence=${landedAt - endedAt}ms'
          '${said == null ? '' : ' saidAt=${said}ms afterSpeech=${landedAt - said}ms'}';
    }

    for (final said in reply.lines) {
      final line =
          DevAutoNotes.wrongWeekday ? DevAutoNotes.withWrongWeekday(said) : said;
      final task = TaskDesk.resolve(
        line: line,
        ask: ask,
        ref: 'T${_nextRef++}',
        quote: line.quote,
        saidAtMs: spokenAtMs(line.quote, latest: true),
        now: now,
      );
      _pulled.add(task);
      DiagLog.line(
        'FNTASK new ${describe(task)} ${timing(line.quote)} '
        'rawDay="${line.day}" rawTime="${line.time}" '
        'rawPerson="${line.person}" rawKind="${line.kind}" '
        'rawChannel="${line.channel}"',
      );
    }
    for (final same in reply.same) {
      final task = ask.open.where((t) => t.ref == same.ref).firstOrNull;
      if (task == null) {
        DiagLog.line(
          'FNTASK rejected unknown ${same.ref} quote="${same.quote}"',
        );
        continue;
      }
      _pulled.merged(
        task,
        TaskSource(
          quote: same.quote,
          saidAtMs: spokenAtMs(same.quote, latest: true),
        ),
      );
      DiagLog.line(
        'FNTASK same ${task.ref} id=${task.id} '
        'quote="${same.quote}" ${timing(same.quote)}',
      );
    }
    for (final why in reply.rejected) {
      DiagLog.line('FNTASK rejected $why');
    }
  }

  void logFinal() {
    DiagLog.line('FNTASKS final count=${_pulled.count}');
    for (final task in _pulled.tasks) {
      DiagLog.line('FNTASKFINAL ${describe(task)}');
    }
  }

  Future<List<PulledItem>> save(
    TaskStore store,
    String noteId, {
    bool append = false,
    DirectoryStore? directory,
  }) async {
    if (_pulled.count == 0) return const [];
    if (directory != null) await _adoptPhonePicks(directory, noteId);
    if (append) {
      await store.appendToNote(noteId, _pulled.tasks);
    } else {
      await store.saveNote(noteId, _pulled.tasks);
    }
    if (directory != null) await directory.linkTasks(noteId, _pulled.tasks);
    for (final task in _pulled.tasks) {
      DiagLog.line(
        'FNTASKSAVED ${task.ref} id=${task.id} '
        'notes=${await store.sourceNotes(task.id!)}',
      );
    }
    return [for (final task in _pulled.tasks) itemOf(task, noteId: noteId)];
  }

  Future<void> _adoptPhonePicks(DirectoryStore directory, String noteId) async {
    final adopted = <String, Person>{};
    for (final task in _pulled.tasks) {
      if (task.personId != null || task.person == null) continue;
      final pick = _directory
          .where((p) => p.id == null && p.name == task.person)
          .firstOrNull;
      if (pick == null) continue;
      final said = task.sources.lastOrNull;
      final person = adopted[pick.phoneContactId ?? pick.name] ??= await directory.adopt(
        pick,
        heard: said == null
            ? null
            : Heard(noteId: noteId, quote: said.quote, atMs: said.saidAtMs),
      );
      task
        ..personId = person.id
        ..businessId = person.businessId;
      DiagLog.line(
        'FNPEOPLE adopted phone contact "${person.name}" as ${person.id} '
        'for ${task.ref}',
      );
    }
  }

  void dispose() => _pulled.dispose();

  static PulledItem itemOf(PulledTask task, {String? noteId}) {
    final said = task.sources.last;
    return PulledItem(
      id: task.id == null || noteId == null
          ? 'live-${task.ref}'
          : 'task-${task.id}-$noteId',
      kind: PulledKind.values.byName(task.kind.name),
      title: [
        if (task.checkOnIt) 'Check on:',
        _capitalized(task.what),
      ].join(' '),
      detail: [
        ?task.person,
        TaskCalendar.label(task.day),
        task.at?.toString() ?? 'Anytime',
        if (task.checkThis) 'check this',
      ].join(' · '),
      quote: said.quote,
      atMs: said.saidAtMs,
      checkThis: task.checkThis,
      fields: {
        'who': task.person ?? '',
        'day': TaskCalendar.label(task.day),
        'time': task.at?.toString() ?? 'Anytime',
        if (task.channel != null) 'channel': task.channel!.name,
        'why': task.why,
      },
    );
  }

  static int? taskIdOf(PulledItem item) {
    final m = RegExp(r'^task-(\d+)-').firstMatch(item.id);
    return m == null ? null : int.parse(m.group(1)!);
  }

  static String _capitalized(String s) {
    final t = s.trim();
    return t.isEmpty ? t : t[0].toUpperCase() + t.substring(1);
  }

  static String describe(PulledTask t) =>
      '${t.ref} id=${t.id} '
      'kind=${t.kind.name} checkOnIt=${t.checkOnIt} '
      'who="${t.person ?? ''}" personId=${t.personId} businessId=${t.businessId} '
      'day=${TaskCalendar.iso(t.day)} bucket=${t.bucket.name} '
      'time=${t.at ?? 'anytime'} channel=${t.channel?.name ?? '-'} '
      'channelWhy="${t.channelWhy}" what="${t.what}" why="${t.why}" '
      'checkThis=${t.checkThis} '
      'quotes=${[for (final s in t.sources) '"${s.quote}"@${s.saidAtMs}']}';
}
