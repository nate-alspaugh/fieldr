import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:field_note_capture/directory.dart';
import 'package:field_note_capture/people.dart';
import 'package:field_note_capture/screens/call_task_page.dart';
import 'package:field_note_capture/screens/message_task_page.dart';
import 'package:field_note_capture/screens/order_task_page.dart';
import 'package:field_note_capture/screens/task_page.dart';
import 'package:field_note_capture/screens/visit_prep_screen.dart';
import 'package:field_note_capture/tasks.dart';

import 'support/fakes.dart';

void main() {
  late Harness h;
  late int karen;
  late int ana;
  late int ana2;
  late int maya;
  late int jordan;
  late int riverside;

  const emailDraft =
      'SUBJECT: Q4 pricing for Riverside Freight Lines\n'
      'Hi Karen,\n\nHere is our Q4 fleet pricing before your Nov 3 budget '
      'meeting.\n\nNate';
  const textDraft =
      'Hi Ana, thanks for the time this morning. See you on the '
      '12th. — Nate';
  const shorter = 'Hi Ana, thanks! See you the 12th. — Nate';
  const orderDraft =
      'ITEM: drive tires | WORDS: drive tires\n'
      'QTY: 8 | WORDS: eight more\n'
      'SHIP TO: - | WORDS: -\n'
      'NEEDED BY: Mon Dec 1 | WORDS: before winter';

  String reply(String prompt) {
    if (prompt.contains('Rewrite it to be')) return shorter;
    if (prompt.contains('place an order')) return orderDraft;
    if (prompt.contains('an email')) return emailDraft;
    return textDraft;
  }

  setUp(() async {
    h = await Harness.open();
    h.drafts = FakeDraftWriter(reply);
    await h.book.setRepName('Nate Alspaugh');
    final dir = h.archive.directory;
    riverside = await dir.saveBusiness(
      Business(name: 'Riverside Freight Lines', createdAt: h.now),
    );
    karen = await dir.savePerson(
      Person(
        name: 'Karen Liu',
        role: 'Shop manager',
        company: 'Riverside Freight Lines',
        businessId: riverside,
        phone: '555-0101',
        email: 'karen@riverside.com',
      ),
    );
    ana = await dir.savePerson(
      Person(
        name: 'Ana Alvarez',
        role: 'Fleet manager',
        company: 'Riverside Freight Lines',
        businessId: riverside,
        phone: '555-0102',
      ),
    );
    ana2 = await dir.savePerson(
      const Person(
        name: 'Ana Ortiz',
        company: 'Oakwood',
        email: 'ana@oakwood.com',
      ),
    );
    maya = await dir.savePerson(
      const Person(
        name: 'Maya Chen',
        role: 'Territory manager',
        teammate: true,
        phone: '555-0111',
      ),
    );
    jordan = await dir.savePerson(
      const Person(
        name: 'Jordan Lee',
        role: 'Order desk',
        teammate: true,
        takesOrders: true,
        phone: '555-0120',
        email: 'jordan@team.com',
      ),
    );
  });

  tearDown(() => h.close());

  Future<String> visitNote() async {
    final id = await h.recordedNote(
      sentences: const [
        'swapped eight drive tires today',
        'they will need eight more before winter',
        'karen needs the q4 fleet pricing by friday',
      ],
      pulled: const [sampleCompany],
    );
    await h.book.writeSummary(
      id,
      title: 'Riverside visit',
      bullets: const [
        'Karen needs Q4 fleet pricing by Friday for the Nov 3 budget meeting.',
        'Swapped 8 drive tires today. They’ll need 8 more before winter.',
      ],
    );
    return id;
  }

  Future<PulledTask> addTask(
    TaskKind kind, {
    required String person,
    required int? personId,
    Channel? channel,
    String channelWhy = '',
    String what = 'send the Q4 fleet pricing',
    String why =
        'Karen asked for Q4 fleet pricing before their budget meeting on Nov 3.',
    DateTime? day,
    String? noteId,
    String quote = 'karen needs the q4 fleet pricing by friday',
  }) async {
    final t = PulledTask(
      ref: 'T1',
      kind: kind,
      checkOnIt: false,
      person: person,
      personId: personId,
      day: day ?? DateTime(2026, 10, 30),
      bucket: TimeBucket.none,
      channel: channel,
      channelWhy: channelWhy,
      what: what,
      why: why,
      createdAt: h.now,
      sources: noteId == null
          ? const []
          : [TaskSource(quote: quote, saidAtMs: 8000)],
    );
    if (noteId == null) {
      await h.archive.tasks.add(t);
    } else {
      await h.archive.tasks.saveNote(noteId, [t]);
    }
    return t;
  }

  Future<void> open(WidgetTester tester, PulledTask task) async {
    tester.view.physicalSize = const Size(1170, 9000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(h.app(taskPageFor(task)));
    await settle(tester);
  }

  Future<PulledTask> reread(PulledTask t) async =>
      (await h.archive.tasks.task(t.id!))!;

  Future<void> tapVisible(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pump();
    await tester.tap(f);
    await settle(tester);
  }

  test('each kind opens its own page', () {
    PulledTask of(TaskKind k) => PulledTask(
      ref: 'T1',
      id: 1,
      kind: k,
      checkOnIt: false,
      day: DateTime(2026, 10, 30),
      bucket: TimeBucket.none,
      what: 'x',
      why: '',
      createdAt: DateTime(2026),
      sources: const [],
    );
    expect(taskPageFor(of(TaskKind.call)), isA<CallTaskPage>());
    expect(taskPageFor(of(TaskKind.message)), isA<MessageTaskPage>());
    expect(taskPageFor(of(TaskKind.order)), isA<OrderTaskPage>());
    expect(taskPageFor(of(TaskKind.other)), isA<TaskPage>());
    expect(taskPageFor(of(TaskKind.visit)), isA<VisitPrepScreen>());
  });

  group('14 message email', () {
    testWidgets('writes the draft word by word, opens Mail, then asks Sent?', (
      tester,
    ) async {
      final writer = h.drafts as FakeDraftWriter;
      final hold = Completer<void>();
      writer
        ..hold = hold
        ..holdAfterWords = 4;
      final task = (await tester.runAsync(
        () async => addTask(
          TaskKind.message,
          person: 'Karen Liu',
          personId: karen,
          channel: Channel.email,
          channelWhy: 'Karen wants a sheet she can forward',
          noteId: await visitNote(),
        ),
      ))!;
      await open(tester, task);

      expect(find.text('Message'), findsOneWidget);
      expect(find.text('Karen Liu'), findsOneWidget);
      expect(
        find.text('Shop manager · Riverside Freight Lines'),
        findsOneWidget,
      );
      expect(find.text('MESSAGE'), findsOneWidget);
      expect(find.text('Picked from your Riverside note'), findsOneWidget);
      expect(find.text('WHY THIS MESSAGE'), findsOneWidget);
      expect(find.text('Due Fri, Oct 30'), findsOneWidget);
      expect(find.byKey(const Key('note-summary')), findsOneWidget);
      expect(find.text('Open full note'), findsOneWidget);
      expect(find.byKey(const Key('send-as-email')), findsOneWidget);
      expect(
        find.text('Email picked because Karen wants a sheet she can forward.'),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.more_horiz), findsNothing);

      expect(find.byKey(const Key('draft-writing')), findsOneWidget);
      final partial = tester
          .widget<TextField>(find.byKey(const Key('draft-subject')))
          .controller!
          .text;
      expect(partial, isNotEmpty);
      expect(emailDraft, contains(partial));
      hold.complete();
      await settle(tester);

      expect(find.byKey(const Key('draft-writing')), findsNothing);
      expect(
        find.text('Q4 pricing for Riverside Freight Lines'),
        findsOneWidget,
      );
      expect(find.text('Tap to edit'), findsOneWidget);
      expect(writer.seen.length, greaterThan(5));
      final saved = (await tester.runAsync(() => reread(task)))!;
      expect(saved.draft!.subject, 'Q4 pricing for Riverside Freight Lines');
      expect(saved.draft!.body, startsWith('Hi Karen,'));

      expect(find.byKey(const Key('return-prompt')), findsNothing);
      await tester.tap(find.text('Open in Mail'));
      await settle(tester);
      final mail = h.opened.single;
      expect(mail.scheme, 'mailto');
      expect(mail.path, 'karen@riverside.com');
      expect(
        mail.queryParameters['subject'],
        'Q4 pricing for Riverside Freight Lines',
      );
      expect(
        mail.queryParameters['body'],
        startsWith('Hi Karen,\n\nHere is our'),
      );

      expect(find.text('Sent?'), findsOneWidget);
      await tester.tap(find.text('Sent'));
      await settle(tester);
      final sent = (await tester.runAsync(() => reread(task)))!;
      expect(sent.done, isTrue);
      expect(sent.doneHow, DoneHow.sent);
    });

    testWidgets('a saved draft reopens as it was, with no new writing', (
      tester,
    ) async {
      final writer = h.drafts as FakeDraftWriter;
      final task = (await tester.runAsync(() async {
        final t = await addTask(
          TaskKind.message,
          person: 'Karen Liu',
          personId: karen,
          channel: Channel.email,
          noteId: await visitNote(),
        );
        await h.archive.tasks.saveDraft(
          t.id!,
          const TaskDraft(
            channel: Channel.email,
            subject: 'Mine',
            body: 'My own words',
            edited: true,
          ),
        );
        return t;
      }))!;
      await open(tester, task);
      expect(writer.prompts, isEmpty);
      expect(find.text('My own words'), findsOneWidget);
      expect(find.text('Mine'), findsOneWidget);
    });
  });

  group('17 message text', () {
    testWidgets('tone menu rewrites; Open Messages carries number and draft; '
        'Not yet keeps it open', (tester) async {
      final writer = h.drafts as FakeDraftWriter;
      final task = (await tester.runAsync(
        () async => addTask(
          TaskKind.message,
          person: 'Ana Alvarez',
          personId: ana,
          channel: Channel.text,
          channelWhy: 'for a quick thank-you',
          what: 'say thanks for today',
          why:
              'Say thanks for today’s visit and confirm you’ll be back Nov 12.',
          day: DateTime(2026, 10, 29),
          noteId: await visitNote(),
        ),
      ))!;
      await open(tester, task);
      expect(find.text('Anytime today'), findsOneWidget);
      expect(find.byKey(const Key('send-as-text')), findsOneWidget);
      expect(find.text('Text picked for a quick thank-you.'), findsOneWidget);
      expect(find.text(textDraft), findsOneWidget);

      await tapVisible(tester, find.byKey(const Key('tone-menu')));
      expect(find.text('Shorter'), findsOneWidget);
      expect(find.text('Friendlier'), findsOneWidget);
      expect(find.text('More formal'), findsOneWidget);
      await tester.tap(find.text('Shorter'));
      await settle(tester);
      expect(writer.prompts.last, contains('shorter'));
      expect(writer.prompts.last, contains(textDraft));
      expect(find.text(shorter), findsOneWidget);

      await tester.tap(find.text('Open Messages'));
      await settle(tester);
      final sms = h.opened.single.toString();
      expect(sms, startsWith('sms:5550102?body='));
      expect(Uri.decodeComponent(sms.split('body=').last), shorter);
      expect(find.text('Sent?'), findsOneWidget);
      await tester.tap(find.text('Not yet'));
      await settle(tester);
      expect(find.byKey(const Key('return-prompt')), findsNothing);
      final after = (await tester.runAsync(() => reread(task)))!;
      expect(after.done, isFalse);
      expect(after.handedOffAt, isNull);
    });

    testWidgets('no phone number falls back to email', (tester) async {
      final task = (await tester.runAsync(
        () async => addTask(
          TaskKind.message,
          person: 'Ana Ortiz',
          personId: ana2,
          channel: Channel.text,
          noteId: await visitNote(),
        ),
      ))!;
      await open(tester, task);
      expect(find.byKey(const Key('send-as-email')), findsOneWidget);
      expect(
        find.text('No number for Ana, switched to email.'),
        findsOneWidget,
      );
      expect(find.text('Open in Mail'), findsOneWidget);
      await tester.tap(find.text('Open in Mail'));
      await settle(tester);
      expect(h.opened.single.path, 'ana@oakwood.com');
    });

    testWidgets('a message with no one named says so and opens Messages '
        'with only the draft', (tester) async {
      final task = (await tester.runAsync(() async {
        final t = PulledTask(
          ref: 'T1',
          kind: TaskKind.message,
          checkOnIt: false,
          day: DateTime(2026, 10, 30),
          bucket: TimeBucket.none,
          channel: Channel.text,
          what: 'confirm the delivery window',
          why: '',
          createdAt: h.now,
          sources: const [],
        );
        await h.archive.tasks.add(t);
        return t;
      }))!;
      await open(tester, task);
      expect(
        find.text('No one was named. Pick who in Messages.'),
        findsOneWidget,
      );
      expect((h.drafts as FakeDraftWriter).prompts.single, contains('"Hi,"'));
      await tester.tap(find.text('Open Messages'));
      await settle(tester);
      expect(h.opened.single.toString(), startsWith('sms:?body=Hi%20Ana'));
    });

    testWidgets('a hand-added message hides the note summary card', (
      tester,
    ) async {
      final task = (await tester.runAsync(
        () => addTask(
          TaskKind.message,
          person: 'Ana Alvarez',
          personId: ana,
          channel: Channel.text,
        ),
      ))!;
      await open(tester, task);
      expect(find.text('Added by you'), findsOneWidget);
      expect(find.byKey(const Key('note-summary')), findsNothing);
      expect(find.text('Open full note'), findsNothing);
    });

    testWidgets('with the AI not ready the rep writes it by hand', (
      tester,
    ) async {
      (h.drafts as FakeDraftWriter).ready = false;
      final task = (await tester.runAsync(
        () => addTask(
          TaskKind.message,
          person: 'Ana Alvarez',
          personId: ana,
          channel: Channel.text,
        ),
      ))!;
      await open(tester, task);
      expect(
        find.text('The AI is still getting ready. Write your message here.'),
        findsOneWidget,
      );
      await tester.enterText(find.byKey(const Key('draft-body')), 'Hi Ana!');
      await tester.tap(find.text('Open Messages'));
      await settle(tester);
      expect(h.opened.single.toString(), 'sms:5550102?body=Hi%20Ana!');
      final saved = (await tester.runAsync(() => reread(task)))!;
      expect(saved.draft!.body, 'Hi Ana!');
      expect(saved.draft!.edited, isTrue);
    });
  });

  group('09 order', () {
    testWidgets('a fixed form with unsaid fields blank, an editable draft, '
        'no tone menu', (tester) async {
      final task = (await tester.runAsync(
        () async => addTask(
          TaskKind.order,
          person: 'Karen Liu',
          personId: karen,
          what: 'order drive tires for Riverside',
          why: 'they need eight more before winter',
          quote: 'they will need eight more before winter',
          noteId: await visitNote(),
        ),
      ))!;
      await open(tester, task);
      expect(find.text('Order'), findsOneWidget);
      expect(find.text('Jordan Lee'), findsOneWidget);
      expect(find.text('Order desk · your team'), findsOneWidget);
      expect(find.text('ORDER'), findsOneWidget);
      expect(find.byKey(const Key('note-summary')), findsOneWidget);
      expect(find.text('What to order'), findsOneWidget);
      expect(find.text('drive tires'), findsOneWidget);
      expect(find.text('8'), findsOneWidget);
      expect(find.text('Riverside Freight Lines'), findsWidgets);
      expect(
        find.byKey(const Key('order-neededBy-add')),
        findsOneWidget,
        reason: '"before winter" is not a day, so Needed by stays blank',
      );
      expect(find.byKey(const Key('tone-menu')), findsNothing);
      expect(find.text('Shorter'), findsNothing);
      expect(find.text('Tap to edit'), findsNothing);
      expect(find.byIcon(Icons.more_horiz), findsNothing);
      final body = tester
          .widget<TextField>(find.byKey(const Key('draft-body')))
          .controller!
          .text;
      expect(
        body,
        'Hi Jordan, can you put in an order for Riverside Freight Lines?\n\n'
        '• Drive tires, qty 8\n• Ship to Riverside Freight Lines\n\n'
        'Thanks! — Nate',
      );

      final saved = (await tester.runAsync(() => reread(task)))!;
      expect(saved.order!.item, 'drive tires');
      expect(saved.order!.qty, '8');
      expect(saved.order!.shipTo, 'Riverside Freight Lines');
      expect(saved.order!.neededBy, isNull);
      expect(saved.order!.teammateId, jordan);

      await tester.enterText(
        find.byKey(const Key('draft-body')),
        'Jordan, 8 drive tires please',
      );
      await tester.tap(find.text('Open Messages'));
      await settle(tester);
      expect(
        h.opened.single.toString(),
        'sms:5550120?body=Jordan%2C%208%20drive%20tires%20please',
      );
      expect(find.text('Sent?'), findsOneWidget);
    });

    testWidgets('editing a field updates the draft without a new AI call', (
      tester,
    ) async {
      final writer = h.drafts as FakeDraftWriter;
      final task = (await tester.runAsync(
        () async => addTask(
          TaskKind.order,
          person: 'Jordan Lee',
          personId: jordan,
          what: 'order drive tires',
          why: '',
          quote: 'they will need eight more drive tires',
          noteId: await visitNote(),
        ),
      ))!;
      await open(tester, task);
      expect(writer.prompts, hasLength(1));
      await tester.tap(find.byKey(const Key('order-neededBy')));
      await settle(tester);
      await tester.enterText(
        find.byKey(const Key('order-sheet-ship')),
        'Oakwood Yard',
      );
      await tester.tap(find.byKey(const Key('order-sheet-save')));
      await settle(tester);
      expect(writer.prompts, hasLength(1));
      final body = tester
          .widget<TextField>(find.byKey(const Key('draft-body')))
          .controller!
          .text;
      expect(body, contains('• Ship to Oakwood Yard'));
      final saved = (await tester.runAsync(() => reread(task)))!;
      expect(saved.order!.shipTo, 'Oakwood Yard');
      expect(saved.draft!.edited, isFalse);
      expect(saved.draft!.body, body);
    });

    testWidgets('nothing said leaves every field to Add', (tester) async {
      (h.drafts as FakeDraftWriter).reply = (_) =>
          'ITEM: 11R22.5 drive tires | WORDS: 11R22.5 drive tires\n'
          'QTY: - | WORDS: -\nSHIP TO: Riverside | WORDS: riverside\n'
          'NEEDED BY: Mon Dec 1 | WORDS: Mon, Dec 1';
      final task = (await tester.runAsync(
        () => addTask(
          TaskKind.order,
          person: 'Jordan Lee',
          personId: jordan,
          what: 'place an order',
          why: '',
        ),
      ))!;
      await open(tester, task);
      for (final f in OrderField.values) {
        expect(
          find.byKey(Key('order-${f.name}-add')),
          findsOneWidget,
          reason: '${f.label} was never said',
        );
      }
      expect(find.byKey(const Key('note-summary')), findsNothing);
      expect(find.text('11R22.5 drive tires'), findsNothing);
    });
  });

  testWidgets('09 an order for a teammate ships to the note\'s business', (
    tester,
  ) async {
    final task = (await tester.runAsync(() async {
      final note = await visitNote();
      await h.archive.directory.linkNote(note, businessId: riverside);
      return addTask(
        TaskKind.order,
        person: 'Jordan Lee',
        personId: jordan,
        what: 'order drive tires',
        why: '',
        noteId: note,
      );
    }))!;
    await open(tester, task);
    final saved = (await tester.runAsync(() => reread(task)))!;
    expect(saved.order!.shipTo, 'Riverside Freight Lines');
    expect(saved.order!.teammateId, jordan);
  });

  group('18 call', () {
    testWidgets('Call opens the dialer with the number; Called? marks it done; '
        'no chat button, no record-the-call', (tester) async {
      final task = (await tester.runAsync(
        () async => addTask(
          TaskKind.call,
          person: 'Maya Chen',
          personId: maya,
          channel: Channel.call,
          channelWhy: 'handoffs go faster live',
          what: 'hand off the north territory',
          why:
              'Hand off the north territory accounts before Maya takes over on Monday.',
          day: DateTime(2026, 10, 29),
          noteId: await visitNote(),
        ),
      ))!;
      await open(tester, task);
      expect(find.text('Call'), findsOneWidget);
      expect(find.text('Territory manager · your team'), findsOneWidget);
      expect(find.text('CALL'), findsOneWidget);
      expect(
        find.text('A call, because handoffs go faster live.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('message-instead')), findsOneWidget);
      expect(find.text('WHY THIS CALL'), findsOneWidget);
      expect(find.byKey(const Key('note-summary')), findsOneWidget);
      expect(find.text('Start a note'), findsOneWidget);
      expect(find.text('Start a call note'), findsNothing);
      expect(find.textContaining('Record the call'), findsNothing);
      expect(find.byIcon(Icons.chat_bubble_outline), findsNothing);
      expect(find.byIcon(Icons.more_horiz), findsNothing);

      await tester.tap(find.text('Call Maya'));
      await settle(tester);
      expect(h.opened.single.toString(), 'tel:5550111');
      expect(find.text('Called?'), findsOneWidget);
      await tester.tap(find.text('Called'));
      await settle(tester);
      final done = (await tester.runAsync(() => reread(task)))!;
      expect(done.doneHow, DoneHow.called);
    });

    testWidgets('a quick note\'s card shows its own title and time', (
      tester,
    ) async {
      final task = (await tester.runAsync(() async {
        final note = await h.recordedNote(
          sentences: const ['the north territory moves to maya on monday'],
          at: DateTime(2026, 10, 29, 9, 12),
        );
        await h.book.writeSummary(
          note,
          title: 'Quick note in the car',
          bullets: const ['The north territory moves to Maya on Monday.'],
        );
        return addTask(
          TaskKind.call,
          person: 'Maya Chen',
          personId: maya,
          channel: Channel.call,
          noteId: note,
        );
      }))!;
      await open(tester, task);
      expect(find.text('Picked from your quick note'), findsOneWidget);
      expect(find.text('Quick note in the car · 9:12 AM'), findsOneWidget);
    });

    testWidgets('Message instead turns it into a message page', (tester) async {
      final task = (await tester.runAsync(
        () => addTask(
          TaskKind.call,
          person: 'Maya Chen',
          personId: maya,
          channel: Channel.call,
          what: 'hand off the north territory',
        ),
      ))!;
      await open(tester, task);
      await tester.tap(find.byKey(const Key('message-instead')));
      await settle(tester);
      expect(find.byType(MessageTaskPage), findsOneWidget);
      expect(find.text('Open Messages'), findsOneWidget);
      final changed = (await tester.runAsync(() => reread(task)))!;
      expect(changed.kind, TaskKind.message);
      expect(changed.channel, Channel.text);
      expect(changed.draft!.body, textDraft);
    });
  });

  testWidgets('a wrong weekday shows Check the day with Move on a task page', (
    tester,
  ) async {
    final task = (await tester.runAsync(() async {
      final t = PulledTask(
        ref: 'T1',
        kind: TaskKind.call,
        checkOnIt: false,
        person: 'Maya Chen',
        personId: maya,
        day: DateTime(2026, 10, 29),
        bucket: TimeBucket.none,
        channel: Channel.call,
        what: 'call maya',
        why: '',
        checkThis: true,
        createdAt: h.now,
        sources: const [],
      );
      await h.archive.tasks.add(t);
      return t;
    }))!;
    await open(tester, task);
    expect(find.textContaining('didn’t match the calendar'), findsOneWidget);
    expect(find.text('Move'), findsOneWidget);
  });
}
