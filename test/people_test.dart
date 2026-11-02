import 'package:flutter_test/flutter_test.dart';

import 'package:field_note_capture/people.dart';

void main() {
  const karen = Person(name: 'Karen Holt', company: 'Delta Freight');
  const caryn = Person(name: 'Caryn Holte', company: 'Ridgeline Tire');
  const tom = Person(name: 'Tom Becker', company: 'Highline Paving');
  const steve = Person(name: 'Steve Moran', teammate: true, takesOrders: true);
  const alan = Person(name: 'Alan Cho', teammate: true);
  const directory = [karen, caryn, tom, steve, alan];

  test('names that sound alike share a key', () {
    expect(NameShortlist.soundKey('karen'), NameShortlist.soundKey('Caryn'));
    expect(NameShortlist.soundKey('holt'), NameShortlist.soundKey('Holte'));
    expect(NameShortlist.soundKey('marcus'), NameShortlist.soundKey('markus'));
    expect(NameShortlist.soundKey('karen'), isNot(NameShortlist.soundKey('tom')));
  });

  test('a heard name adds every alike-sounding person; the AI picks (T9 b)', () {
    final list = NameShortlist.build(
      directory: directory,
      transcript: 'talked with karen about tread wear',
    );
    expect(list.take(2), [karen, caryn]);
    expect(list, isNot(contains(tom)));
  });

  test('a named company adds its people', () {
    final list = NameShortlist.build(
      directory: directory,
      transcript: 'stopped by highline paving this morning',
    );
    expect(list.first, tom);
  });

  test('order teammates come before other teammates', () {
    final list = NameShortlist.build(directory: directory, transcript: 'hello');
    expect(list, [steve, alan]);
  });

  test('people picked earlier in the note lead the list', () {
    final list = NameShortlist.build(
      directory: directory,
      transcript: 'talked with karen',
      pickedEarlier: const ['Tom Becker'],
    );
    expect(list.first, tom);
  });

  test('the shortlist is capped', () {
    final many = [
      for (var i = 0; i < 30; i++) Person(name: 'Karen $i', company: 'Co $i'),
    ];
    expect(
      NameShortlist.build(directory: many, transcript: 'karen').length,
      NameShortlist.cap,
    );
  });
}
