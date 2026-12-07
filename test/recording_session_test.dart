import 'package:flutter_test/flutter_test.dart';

import 'package:field_note_capture/coverage_engine.dart';
import 'package:field_note_capture/entry_archive.dart';
import 'package:field_note_capture/note_models.dart';
import 'package:field_note_capture/recording_session.dart';
import 'package:field_note_capture/tasks.dart';

import 'support/fakes.dart';

Future<void> waitFor(bool Function() done) async {
  for (var i = 0; i < 100 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 30));
  }
  expect(done(), isTrue);
}

void main() {
  late Harness h;
  late TalkingPointList list;

  setUp(() async {
    h = await Harness.open();
    list = (await h.book.lists()).single;
    h.engine = FakeEngine({
      'Contact': 'met with rick',
      'Financing': 'payment plans',
      'Next visit': 'next wednesday',
    });
  });
  tearDown(() => h.close());

  RecordingSession session({
    TalkingPointList? on,
    List<PulledItem> Function(CheckResult)? pulled,
    String? client,
  }) =>
      RecordingSession(
        speech: h.speech,
        engine: h.engine,
        book: h.book,
        list: on,
        readPulled: pulled ?? (_) => const [],
        lock: client == null ? null : NoteLock(name: client),
      );

  test('topics tick live once a sentence ends, not on unfinished partials',
      () async {
    final s = session(on: list);
    await s.start();
    h.speech.say('met with rick over at springsteen trucking');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(s.coveredCount, 0);
    expect(h.engine.checks, 0);
    h.speech.endSentence();
    await waitFor(() => s.coveredCount == 1);
    final contact = s.visibleTopics.first;
    expect(contact.quote, 'met with rick');
    expect(contact.atMs, 0);
    expect(s.justNow, contact);
    expect(s.matchedTopic, 'Contact');
    await s.discard();
  });

  test('pause stops the mic and the timer while an ended sentence still checks',
      () async {
    final s = session(on: list);
    await s.start();
    h.speech.say('met with rick and we talked payment plans for them');
    h.speech.endSentence();
    await s.pause();
    expect(s.phase, RecordingPhase.paused);
    expect(h.speech.paused.value, isTrue);
    final frozen = s.elapsed;
    await waitFor(() => s.coveredCount == 2);
    expect(s.elapsed, frozen);
    h.speech.say('this is not heard');
    expect(s.transcript.contains('not heard'), isFalse);
    await s.resume();
    expect(h.speech.paused.value, isFalse);
    expect(s.phase, RecordingPhase.listening);
    await s.discard();
  });

  test('a call pauses the note and its end resumes the same note', () async {
    final s = session(on: list);
    await s.start();
    h.speech.say('met with rick');
    h.speech.paused.value = true;
    expect(s.phase, RecordingPhase.callPaused);
    expect(s.isPaused, isTrue);
    final frozen = s.elapsed;
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(s.elapsed, frozen);
    h.speech.paused.value = false;
    expect(s.phase, RecordingPhase.listening);
    await s.pause();
    h.speech.paused.value = false;
    expect(s.phase, RecordingPhase.paused);
    await s.discard();
  });

  test('finish saves a new note folder, its topics and its items', () async {
    final s = session(
      on: list,
      pulled: (_) => const [sampleMessage, sampleCompany],
    );
    await s.start();
    h.speech.say('met with rick at riverside and i will send the q4 pricing by friday');
    h.speech.endSentence();
    await waitFor(() => s.coveredCount == 1);
    final id = await s.finish();
    expect(id, isNotNull);
    expect(s.phase, RecordingPhase.done);
    expect(h.archive.fileOf(id!, EntryArchive.audioFile).existsSync(), isTrue);
    final d = (await h.book.detail(id))!;
    expect(d.topics.map((t) => t.isCovered), [true, false, false]);
    expect(d.topics.first.quote, 'met with rick');
    expect(d.taskCount, 1);
    expect(d.kind, NoteKind.visit);
    expect((await h.archive.sentencesOf(id)).single.text,
        startsWith('met with rick'));
  });

  test('the audio is saved before the last check, so a failed check keeps it',
      () async {
    final failing = EndFailsEngine({'Contact': 'met with rick'});
    final s = RecordingSession(
      speech: h.speech,
      engine: failing,
      book: h.book,
      list: list,
    );
    await s.start();
    h.speech.say('met with rick over at springsteen trucking');
    await expectLater(s.finish(), throwsStateError);
    final notes = await h.archive.notes();
    expect(notes, hasLength(1));
    expect(s.savedNoteId, notes.single.id);
    expect(h.archive.fileOf(notes.single.id, EntryArchive.audioFile).existsSync(),
        isTrue);
  });

  test('discard saves nothing', () async {
    final s = session(on: list);
    await s.start();
    h.speech.say('met with rick');
    await s.discard();
    expect(s.phase, RecordingPhase.discarded);
    expect(await h.archive.notes(), isEmpty);
  });

  test('no list checks once a sentence ends and counts the tasks it reads',
      () async {
    final s = session(pulled: (_) => const [sampleCompany, sampleKaren, sampleMessage]);
    await s.start();
    expect(s.hasList, isFalse);
    h.speech.say('quick note about the tread gauge');
    expect(s.wordCount, 6);
    h.speech.endSentence();
    await waitFor(() => s.taskCount == 1);
    expect(h.engine.asked.first, isEmpty);
    expect(s.companyName, 'Riverside Freight Lines');
    expect(s.contactName, 'Karen Liu');
    final id = await s.finish();
    final d = (await h.book.detail(id!))!;
    expect(d.topics, isEmpty);
    expect(d.listName, isNull);
    expect(d.taskCount, 1);
  });

  test('no list still reads tasks from the last check at Finish', () async {
    final s = session(pulled: (_) => const [sampleMessage]);
    await s.start();
    h.speech.say('call karen');
    final id = await s.finish();
    expect(h.engine.checks, 1);
    expect((await h.book.detail(id!))!.taskCount, 1);
  });

  test('every topic covered skips non-task sentences and checks task-cue sentences',
      () async {
    final s = session(on: list);
    await s.start();
    h.speech.say('met with rick and we talked payment plans until next wednesday');
    h.speech.endSentence();
    await waitFor(() => s.coveredCount == 3);
    final before = h.engine.checks;
    h.speech.say('and then we walked the yard together');
    h.speech.endSentence();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(h.engine.checks, before);
    h.speech.say('i need to email rick the pricing tomorrow');
    h.speech.endSentence();
    await waitFor(() => h.engine.checks > before);
    await s.discard();
  });

  test('filler-only utterances do not burn a live engine check', () async {
    final s = session(on: list);
    await s.start();
    h.speech.say('um');
    h.speech.endSentence();
    h.speech.say('some');
    h.speech.endSentence();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(h.engine.checks, 0);
    await s.discard();
  });

  test('a person-scoped topic is asked only once that person is named',
      () async {
    final scoped = list.copyWith(topics: [
      ...list.topics,
      h.book
          .newTopic(name: 'Roadside downtime', meaning: 'trucks off the road')
          .copyWith(scope: const TopicScope(ScopeKind.person, 'Ana Alvarez')),
    ]);
    final s = session(on: scoped);
    await s.start();
    expect(s.visibleTopics, hasLength(3));
    s.addPulled(const [
      PulledItem(id: 'ana', kind: PulledKind.contact, title: 'Ana Alvarez', detail: 'Matched'),
    ]);
    expect(s.visibleTopics, hasLength(4));
    await s.discard();
  });

  test('a client-scoped topic is asked when the note is locked to that client',
      () async {
    final scoped = list.copyWith(topics: [
      h.book
          .newTopic(name: 'Who makes the call', meaning: 'who signs off')
          .copyWith(scope: const TopicScope(ScopeKind.client, 'Northside Paving')),
    ]);
    expect(session(on: scoped).visibleTopics, isEmpty);
    expect(session(on: scoped, client: 'Northside Paving').visibleTopics,
        hasLength(1));
  });

  test('picking a name clears the check-this flag', () async {
    final s = session(on: list);
    await s.start();
    s.addPulled(const [sampleKaren]);
    s.pickName(sampleKaren, 'Karen Ortiz');
    expect(s.pulled.single.title, 'Karen Ortiz');
    expect(s.pulled.single.checkThis, isFalse);
    await s.discard();
  });

  test('a follow-up adds its own audio file to the same note', () async {
    final first = session(on: list);
    await first.start();
    h.speech.say('met with rick');
    h.speech.endSentence();
    await waitFor(() => first.coveredCount == 1);
    final id = (await first.finish())!;
    final missed = list.copyWith(topics: list.topics.skip(1).toList());
    final follow = RecordingSession(
      speech: h.speech,
      engine: h.engine,
      book: h.book,
      list: missed,
      followUp: FollowUpTarget(
        noteId: id,
        positions: {missed.topics[0].id: 1, missed.topics[1].id: 2},
      ),
    );
    await follow.start();
    h.speech.say('we set them up on payment plans');
    h.speech.endSentence();
    await waitFor(() => follow.coveredCount == 1);
    expect(await follow.finish(), id);
    expect(h.archive.fileOf(id, 'followup-1.wav').existsSync(), isTrue);
    expect(h.archive.fileOf(id, EntryArchive.audioFile).existsSync(), isTrue);
    final d = (await h.book.detail(id))!;
    expect(d.topics.map((t) => t.isCovered), [true, true, false]);
    expect((await h.book.lines(id)).map((l) => l.source),
        [EntryArchive.audioFile, 'followup-1.wav']);
  });

  TaskReply sendPricing(TaskAsk ask) => const TaskReply(lines: [
        TaskLine(
          checkOnIt: false,
          kind: 'message',
          person: '',
          day: '',
          time: '',
          channel: 'email',
          what: 'send the q4 pricing',
          why: 'they asked',
          quote: 'send them the q4 pricing',
        ),
      ]);

  test('a No-list note asks for tasks after a sentence ends and shows them live',
      () async {
    h.engine.replyTasks = sendPricing;
    final s = session();
    await s.start();
    h.speech.say('i need to send them the q4 pricing');
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(h.engine.taskAsks, isEmpty);
    h.speech.endSentence();
    await waitFor(() => s.taskCount == 1);
    expect(h.engine.taskAsks.single.newPart, 'i need to send them the q4 pricing');
    final item = s.pulled.single;
    expect(item.kind, PulledKind.message);
    expect(item.title, 'Send the q4 pricing');
    expect(item.quote, 'send them the q4 pricing');
    expect(item.atMs, 1200);
    expect(item.fields['channel'], 'email');
    await s.discard();
  });

  test('finish keeps pulled tasks in the task store and on the note', () async {
    h.engine.replyTasks = sendPricing;
    final s = session(on: list);
    await s.start();
    h.speech.say('met with rick and i need to send them the q4 pricing');
    h.speech.endSentence();
    await waitFor(() => s.taskCount == 1);
    final id = (await s.finish())!;
    final open = await h.archive.tasks
        .openTasks(today: DateTime.now(), now: DateTime.now());
    expect(open.single.what, 'send the q4 pricing');
    expect(await h.archive.tasks.sourceNotes(open.single.id!), [id]);
    final d = (await h.book.detail(id))!;
    expect(d.taskCount, 1);
    final item = d.livePulled.single;
    expect(item.id, 'task-${open.single.id}-$id');

    await h.book.undoItem(id, item);
    expect(
      await h.archive.tasks.openTasks(today: DateTime.now(), now: DateTime.now()),
      isEmpty,
    );
    await h.book.restoreItem(item);
    expect(
      await h.archive.tasks.openTasks(today: DateTime.now(), now: DateTime.now()),
      hasLength(1),
    );
  });

  test('recording a visit from Your Day marks that visit done, a discard does not',
      () async {
    final visit = PulledTask(
      ref: 'T0',
      kind: TaskKind.visit,
      checkOnIt: false,
      person: 'Dana Whitfield',
      day: DateTime.now(),
      bucket: TimeBucket.none,
      what: 'walk the yard',
      why: '',
      createdAt: DateTime.now(),
      sources: const [],
    );
    await h.book.addTask(visit);
    RecordingSession forVisit() => RecordingSession(
          speech: h.speech,
          engine: h.engine,
          book: h.book,
          list: list,
          completesTask: visit.id,
        );

    final dropped = forVisit();
    await dropped.start();
    h.speech.say('met with rick');
    await dropped.discard();
    expect((await h.archive.tasks.task(visit.id!))!.status, TaskStatus.open);

    final s = forVisit();
    await s.start();
    h.speech.say('met with rick over at springsteen trucking');
    final noteId = (await s.finish())!;
    final done = (await h.archive.tasks.task(visit.id!))!;
    expect(done.status, TaskStatus.done);
    expect(done.doneHow, DoneHow.visitRecorded);
    expect(done.doneNote, noteId);
  });

  test('a follow-up adds its tasks and keeps the note\'s earlier ones',
      () async {
    h.engine.replyTasks = sendPricing;
    final first = session(on: list);
    await first.start();
    h.speech.say('i need to send them the q4 pricing');
    h.speech.endSentence();
    await waitFor(() => first.taskCount == 1);
    final id = (await first.finish())!;
    h.engine.replyTasks = (_) => const TaskReply(lines: [
          TaskLine(
            checkOnIt: false,
            kind: 'call',
            person: '',
            day: '',
            time: '',
            channel: '',
            what: 'call rick about the order',
            why: '',
            quote: 'call rick about the order',
          ),
        ]);
    final follow = RecordingSession(
      speech: h.speech,
      engine: h.engine,
      book: h.book,
      list: list,
      followUp: FollowUpTarget(noteId: id, positions: const {}),
    );
    await follow.start();
    h.speech.say('also call rick about the order');
    h.speech.endSentence();
    await waitFor(() => follow.taskCount == 1);
    await follow.finish();
    final open = await h.archive.tasks
        .openTasks(today: DateTime.now(), now: DateTime.now());
    expect([for (final t in open) t.what],
        unorderedEquals(['send the q4 pricing', 'call rick about the order']));
    for (final t in open) {
      expect(await h.archive.tasks.sourceNotes(t.id!), [id]);
    }
    expect((await h.book.detail(id))!.taskCount, 2);
  });

  test('a past-tense sentence skips live tasks; a task sentence is asked once',
      () async {
    final s = session(on: list);
    await s.start();
    h.speech.say('met with rick');
    h.speech.endSentence();
    await waitFor(() => s.coveredCount == 1);
    expect(h.engine.taskAsks, isEmpty);
    h.speech.say('i need to call rick tomorrow');
    h.speech.endSentence();
    await waitFor(() => h.engine.taskAsks.length == 1);
    h.speech.say('and we talked about payment plans for them');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(h.engine.taskAsks, hasLength(1));
    await s.discard();
  });

  test('a follow-up sentence with day and time refines the live visit task',
      () async {
    var turn = 0;
    h.engine.replyTasks = (_) {
      turn++;
      if (turn == 1) {
        return const TaskReply(lines: [
          TaskLine(
            checkOnIt: false,
            kind: 'visit',
            person: '',
            day: '',
            time: '',
            channel: '',
            what: 'meeting with them',
            why: 'tire order',
            quote: "i'll be meeting with them again next week",
          ),
        ]);
      }
      return const TaskReply(lines: [
        TaskLine(
          checkOnIt: false,
          kind: 'visit',
          person: 'Rick',
          day: 'Tue Dec 8',
          time: '15:00',
          channel: '',
          what: 'follow up on 16-tire order',
          why: 'tire order',
          quote: "i'll be meeting with them again next week tuesday at three pm",
        ),
      ]);
    };
    final s = session(on: list);
    await s.start();
    h.speech.say("i'll be meeting with them again next week");
    h.speech.endSentence();
    await waitFor(() => s.taskCount == 1);
    expect(s.pulled.single.fields['time'], 'Anytime');

    h.speech.say('tuesday at three pm');
    h.speech.endSentence();
    await waitFor(() => s.pulled.single.fields['time'] == '15:00');
    expect(s.taskCount, 1);
    expect(s.pulled.single.title, 'Follow up on 16-tire order');
    expect(s.pulled.single.fields['who'], 'Rick');
    await s.discard();
  });

  test('a follow-up that covers a topic the rep unticked shows it covered',
      () async {
    final first = session(on: list);
    await first.start();
    h.speech.say('met with rick');
    h.speech.endSentence();
    await waitFor(() => first.coveredCount == 1);
    final id = (await first.finish())!;
    await h.book.setTopicCovered(id, 0, false);
    expect((await h.book.detail(id))!.topics.first.isCovered, isFalse);
    final follow = RecordingSession(
      speech: h.speech,
      engine: h.engine,
      book: h.book,
      list: list,
      followUp: FollowUpTarget(noteId: id, positions: {list.topics[0].id: 0}),
    );
    await follow.start();
    h.speech.say('met with rick again today');
    h.speech.endSentence();
    await waitFor(() => follow.coveredCount == 1);
    await follow.finish();
    expect((await h.book.detail(id))!.topics.first.isCovered, isTrue);
  });
}
