import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:field_note_capture/entry_archive.dart';
import 'package:field_note_capture/people.dart';
import 'package:field_note_capture/tasks.dart';

void main() {
  late Directory home;
  late EntryArchive archive;
  final thursday = DateTime(2026, 10, 29, 9);

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    home = await Directory.systemTemp.createTemp('fieldr-tasks-test-');
    archive = await EntryArchive.open(
      factory: databaseFactoryFfi,
      path: '${home.path}/fieldr.db',
      root: Directory('${home.path}/files')..createSync(),
    );
  });

  tearDown(() async {
    await archive.close();
    await home.delete(recursive: true);
  });

  Future<String> note(int n) => archive.saveRecording(
        pcm: Uint8List(320),
        sentences: const [],
        words: const [],
        at: thursday.add(Duration(minutes: n)),
      );

  PulledTask pricing(String quote) => PulledTask(
        ref: 'T1',
        kind: TaskKind.message,
        checkOnIt: false,
        person: 'Dana Whitfield',
        day: DateTime(2026, 10, 30),
        bucket: TimeBucket.none,
        channel: Channel.email,
        what: 'send the retread pricing',
        why: 'she asked for it',
        createdAt: thursday,
        sources: [TaskSource(quote: quote, saidAtMs: 8400)],
      );

  test('a saved task keeps its fields, quote and word time', () async {
    final first = await note(1);
    await archive.tasks.saveNote(first, [pricing('email her the retread pricing by friday')]);

    final open = await archive.tasks
        .openTasks(today: DateTime(2026, 10, 29), now: thursday);

    expect(open, hasLength(1));
    final task = open.single;
    expect(task.ref, 'T1');
    expect(task.kind, TaskKind.message);
    expect(task.day, DateTime(2026, 10, 30));
    expect(task.anytime, isTrue);
    expect(task.channel, Channel.email);
    expect(task.sources.single.quote, 'email her the retread pricing by friday');
    expect(task.sources.single.saidAtMs, 8400);
    expect(task.sources.single.noteId, first);
  });

  test('a task said again in a second note lists both notes (R20 Q-B9)', () async {
    final first = await note(1);
    await archive.tasks.saveNote(first, [pricing('email her the retread pricing by friday')]);
    final open = await archive.tasks
        .openTasks(today: DateTime(2026, 10, 29), now: thursday);

    final second = await note(2);
    final pulled = PulledSoFar()
      ..merged(open.single, const TaskSource(quote: 'send dana that retread pricing'));
    await archive.tasks.saveNote(second, pulled.tasks);

    expect(await archive.tasks.sourceNotes(open.single.id!),
        unorderedEquals([first, second]));
    final again = await archive.tasks
        .openTasks(today: DateTime(2026, 10, 29), now: thursday);
    expect(again, hasLength(1));
    expect(again.single.sources, hasLength(2));
  });

  test('saving the same note twice adds no duplicate source', () async {
    final first = await note(1);
    final task = pricing('email her the retread pricing by friday');
    await archive.tasks.saveNote(first, [task]);
    await archive.tasks.saveNote(first, [task]);
    expect((await archive.tasks
            .openTasks(today: DateTime(2026, 10, 29), now: thursday))
        .single
        .sources, hasLength(1));
  });

  test('a replayed note replaces its tasks and keeps merges from other notes',
      () async {
    final today = DateTime(2026, 10, 29);
    final first = await note(1);
    await archive.tasks
        .saveNote(first, [pricing('email her the retread pricing by friday')]);

    expect(
        await archive.tasks
            .openTasks(today: today, now: thursday, exceptNote: first),
        isEmpty);
    await archive.tasks
        .saveNote(first, [pricing('email her the retread pricing by friday')]);
    final once = await archive.tasks.openTasks(today: today, now: thursday);
    expect(once, hasLength(1));

    final second = await note(2);
    for (var replay = 0; replay < 2; replay++) {
      final book = await archive.tasks
          .openTasks(today: today, now: thursday, exceptNote: second);
      final pulled = PulledSoFar()
        ..merged(book.single,
            const TaskSource(quote: 'send dana that retread pricing'));
      await archive.tasks.saveNote(second, pulled.tasks);
    }

    final after = await archive.tasks.openTasks(today: today, now: thursday);
    expect(after, hasLength(1));
    expect(await archive.tasks.sourceNotes(after.single.id!),
        unorderedEquals([first, second]));
    expect(after.single.sources, hasLength(2));
  });

  test('people are seeded once and read back with their flags', () async {
    const steve = Person(name: 'Steve Moran', teammate: true, takesOrders: true);
    expect(await archive.directory.seedPeople(const [steve]), 1);
    expect(await archive.directory.seedPeople(const [steve]), 0);
    final people = await archive.tasks.people();
    expect(people.single.name, 'Steve Moran');
    expect(people.single.takesOrders, isTrue);
  });

  test('a task page keeps its draft, order form and Sent? state', () async {
    final first = await note(1);
    await archive.tasks.saveNote(first, [pricing('email her the retread pricing by friday')]);
    final id = (await archive.tasks.onDay(DateTime(2026, 10, 30))).single.id!;
    final fresh = (await archive.tasks.task(id))!;
    expect(fresh.draft, isNull);
    expect(fresh.order, isNull);
    expect(fresh.handedOffAt, isNull);

    const draft = TaskDraft(
      channel: Channel.email,
      subject: 'Retread pricing',
      body: 'Hi Dana,\n\nHere it is.\n\nNate',
      edited: true,
    );
    final order = OrderForm(
      item: 'drive tires',
      qty: '8',
      neededBy: DateTime(2026, 11, 3),
      teammateId: 4,
    );
    await archive.tasks.saveDraft(id, draft);
    await archive.tasks.saveOrder(id, order);
    await archive.tasks.setHandedOff(id, thursday);
    final kept = (await archive.tasks.task(id))!;
    expect(kept.draft, draft);
    expect(kept.order, order);
    expect(kept.order!.said(OrderField.shipTo), isFalse);
    expect(kept.order!.text(OrderField.neededBy), 'Tue Nov 3');
    expect(kept.handedOffAt, thursday);

    await archive.tasks.markDone(id, DoneHow.sent);
    final sent = (await archive.tasks.task(id))!;
    expect(sent.done, isTrue);
    expect(sent.doneHow, DoneHow.sent);
    expect(sent.handedOffAt, isNull);
    expect(sent.draft, draft);
  });

  test('Message instead turns a call into a message and drops its draft', () async {
    final first = await note(1);
    final call = PulledTask(
      ref: 'T1',
      kind: TaskKind.call,
      checkOnIt: false,
      person: 'Maya Chen',
      day: DateTime(2026, 10, 30),
      bucket: TimeBucket.none,
      channel: Channel.call,
      channelWhy: 'handoffs go faster live',
      what: 'hand off the north territory',
      why: 'she takes over Monday',
      createdAt: thursday,
      sources: const [TaskSource(quote: 'call maya about the handoff')],
    );
    await archive.tasks.saveNote(first, [call]);
    await archive.tasks.saveDraft(
        call.id!, const TaskDraft(channel: Channel.text, body: 'old'));
    await archive.tasks.switchToMessage(call.id!, Channel.text);
    final message = (await archive.tasks.task(call.id!))!;
    expect(message.kind, TaskKind.message);
    expect(message.channel, Channel.text);
    expect(message.channelWhy, '');
    expect(message.draft, isNull);
    expect(message.sources.single.quote, 'call maya about the handoff');
  });
}
