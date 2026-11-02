import 'package:flutter_test/flutter_test.dart';

import 'package:field_note_capture/people.dart';
import 'package:field_note_capture/task_calendar.dart';
import 'package:field_note_capture/tasks.dart';

void main() {
  final thursday = DateTime(2026, 10, 29, 17, 30);
  final calendar = TaskCalendar(thursday);

  const dana = Person(
      id: 1, name: 'Dana Whitfield', company: 'Granite Haulers', phone: '1', email: 'd@x');
  const tom = Person(id: 2, name: 'Tom Becker', company: 'Highline Paving', email: 't@x');
  const steve = Person(id: 3, name: 'Steve Moran', teammate: true, takesOrders: true);

  TaskAsk ask() => TaskAsk(
        calendar: calendar,
        people: const [dana, tom, steve],
        open: const [],
        newPart: 'i need to email her the retread pricing by friday',
      );

  PulledTask resolve(TaskLine line) => TaskDesk.resolve(
        line: line,
        ask: ask(),
        ref: 'T1',
        quote: line.quote,
        saidAtMs: 900,
        now: thursday,
      );

  TaskLine line({
    String kind = 'message',
    String person = 'P1',
    String day = '',
    String time = '',
    String channel = '',
    bool checkOnIt = false,
  }) =>
      TaskLine(
        checkOnIt: checkOnIt,
        kind: kind,
        person: person,
        day: day,
        time: time,
        channel: channel,
        what: 'send the retread pricing',
        why: 'she asked for it',
        quote: 'email her the retread pricing by friday',
      );

  group('calendar the AI picks from', () {
    test('lists 14 days from the note day, marking today, tomorrow and weeks', () {
      final lines = calendar.block.split('\n');
      expect(lines, hasLength(14));
      expect(lines.first, 'Thu Oct 29 (today)');
      expect(lines[1], 'Fri Oct 30 (tomorrow)');
      expect(lines[4], 'Mon Nov 2 (this coming monday)');
      expect(lines[11], 'Mon Nov 9 (a week later)');
    });

    test('a copied calendar day is taken when its weekday agrees', () {
      expect(calendar.pick('Fri Oct 30').date, DateTime(2026, 10, 30));
      expect(calendar.pick('Wed Nov 4 (this coming wednesday)').date,
          DateTime(2026, 11, 4));
    });

    test('a weekday that disagrees with the date is caught and gives no date', () {
      final pick = calendar.pick('Thu Oct 30');
      expect(pick.date, isNull);
      expect(pick.mismatch, isTrue);
    });

    test('a date outside the calendar is not trusted', () {
      expect(calendar.pick('Fri Dec 25').mismatch, isTrue);
    });

    test('a bare weekday answer is the coming one, never today', () {
      expect(calendar.pick('thursday').date, DateTime(2026, 11, 5));
      expect(calendar.pick('friday').date, DateTime(2026, 10, 30));
      expect(calendar.pick('tues').date, DateTime(2026, 11, 3));
    });

    test('a word that only starts like a weekday or month is not a day', () {
      for (final said in ['next month', 'end of the month', 'decide 3']) {
        final pick = calendar.pick(said);
        expect(pick.date, isNull, reason: said);
        expect(pick.mismatch, isTrue, reason: said);
      }
    });

    test('no day said is no date and no flag', () {
      expect(calendar.pick('').date, isNull);
      expect(calendar.pick('').mismatch, isFalse);
    });
  });

  group('day and time rules', () {
    test('"by friday" lands on friday itself (R19 Q-B4)', () {
      expect(resolve(line(day: 'Fri Oct 30')).day, DateTime(2026, 10, 30));
    });

    test('no day goes on the note day under Anytime (R19 Q-B7)', () {
      final task = resolve(line());
      expect(task.day, DateTime(2026, 10, 29));
      expect(task.anytime, isTrue);
      expect(task.bucket, TimeBucket.none);
    });

    test('the AI names a bucket and the app maps it to a fixed time (R19 Q-B6)', () {
      expect(resolve(line(time: 'before lunch')).at, const ClockTime(10, 0));
      expect(resolve(line(time: 'afternoon')).at, const ClockTime(14, 0));
      expect(resolve(line(time: 'end of day')).at, const ClockTime(16, 0));
    });

    test('a said clock time is kept as said (R19 Q-B5)', () {
      final task = resolve(line(time: '15:00'));
      expect(task.bucket, TimeBucket.saidTime);
      expect(task.at, const ClockTime(15, 0));
      expect(resolve(line(time: '9 am')).at, const ClockTime(9, 0));
      expect(resolve(line(time: 'three p m')).at, const ClockTime(15, 0));
    });

    test('a weekday mismatch falls back to the note day and flags the task', () {
      final task = resolve(line(day: 'Thu Oct 30'));
      expect(task.day, DateTime(2026, 10, 29));
      expect(task.checkThis, isTrue);
    });
  });

  group('people and channels', () {
    test('a P number picks that shortlist person', () {
      final task = resolve(line(person: 'P2'));
      expect(task.person, 'Tom Becker');
      expect(task.personId, 2);
    });

    test('a first name the AI writes resolves when one shortlist person has it', () {
      expect(resolve(line(person: 'tom')).personId, 2);
      expect(resolve(line(person: 'Dana')).person, 'Dana Whitfield');
    });

    test('a name not on the shortlist is kept as a new person', () {
      final task = resolve(line(person: 'Jordan'));
      expect(task.person, 'Jordan');
      expect(task.personId, isNull);
    });

    test('the AI picks the channel and the reason rides along (R18 Q-B2)', () {
      final task = resolve(line(channel: 'email, she wants it in writing'));
      expect(task.channel, Channel.email);
      expect(task.channelWhy, 'she wants it in writing');
    });

    test('text with no phone number on file switches to email (R18 Q-B3)', () {
      final task = resolve(line(person: 'P2', channel: 'text quick reminder'));
      expect(task.channel, Channel.email);
      expect(task.channelWhy, contains('no phone number'));
    });

    test('a visit or order carries no channel', () {
      expect(resolve(line(kind: 'visit', channel: 'call')).channel, isNull);
    });

    test('anything outside the five kinds becomes Other (R18 Q-B1)', () {
      expect(resolve(line(kind: 'reminder')).kind, TaskKind.other);
      expect(TaskKind.fromWord('Text'), TaskKind.message);
    });
  });

  group('reading the AI task lines', () {
    test('labelled parts parse in any order, with or without the TASK head', () {
      final parsed = TaskLines.parse(
          'TASK | words: call her monday at nine | kind: call | person: P2 | '
          'day: Mon Nov 2 | time: 09:00 | channel: call, she prefers it | '
          'what: lease renewal | why: renewal is due\n'
          'order | words: put that order in by monday | kind: order | '
          'what: thirteen new steer tires | person: P3');
      expect(parsed.lines, hasLength(2));
      expect(parsed.lines.first.day, 'Mon Nov 2');
      expect(parsed.lines.first.quote, 'call her monday at nine');
      expect(parsed.lines.last.kind, 'order');
      expect(parsed.lines.last.day, isEmpty);
    });

    test('an unlabelled line is unreadable, never read by field position', () {
      const shifted = 'get that order placed | order | order | P2 | '
          'Tue Nov 3 | - | get that order placed | ships by tuesday';
      final parsed = TaskLines.parse(
          'task: send dane of that retread pricing by friday | message | '
          'dane | friday | - | email | retread pricing | -\n'
          '$shifted\n'
          'Contact | met with rick');
      expect(parsed.lines, isEmpty);
      expect(parsed.bad, hasLength(2));
      expect(TaskLines.isTaskLine(shifted), isTrue);
      expect(TaskLines.isTaskLine('Contact | met with rick'), isFalse);
    });

    test('a check kind or CHECK head marks someone else\'s promise (R20 Q-B10)', () {
      final parsed = TaskLines.parse(
          'TASK | words: she will send me the po | kind: check | what: po came\n'
          'CHECK | words: he will mail it | kind: other | what: check came');
      expect(parsed.lines.map((l) => l.checkOnIt), [true, true]);
    });

    test('SAME points a repeat at a listed task (R20 Q-B9)', () {
      final parsed = TaskLines.parse('SAME | task: T2 | words: send dana that pricing');
      expect(parsed.same.single.ref, 'T2');
      expect(parsed.same.single.quote, 'send dana that pricing');
    });

    test('a line with nothing to do or no proving words is refused', () {
      final parsed = TaskLines.parse(
          'TASK | words: met with rick | kind: visit | what: -\n'
          'TASK | kind: call | what: call him\n'
          'NO TASK');
      expect(parsed.lines, isEmpty);
      expect(parsed.bad, hasLength(2));
    });
  });

  test('pulled so far lists each task once and counts tasks only', () {
    final pulled = PulledSoFar();
    final task = resolve(line());
    pulled.add(task);
    pulled.merged(task, const TaskSource(quote: 'send dana that pricing'));
    expect(pulled.count, 1);
    expect(pulled.tasks.single.sources, hasLength(2));
  });
}
