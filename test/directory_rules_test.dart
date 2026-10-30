import 'package:flutter_test/flutter_test.dart';

import 'package:field_note_capture/directory.dart';
import 'package:field_note_capture/directory_rules.dart';
import 'package:field_note_capture/people.dart';

IncomingContact contact(
  String id,
  String name, {
  String company = '',
  String email = '',
  String address = '',
  AddressKind kind = AddressKind.other,
}) =>
    IncomingContact(
      phoneId: id,
      card: ContactCard(
        name: name,
        company: company,
        email: email,
        address: address,
      ),
      addressKind: kind,
    );

void main() {
  group('business spotting from contact fields', () {
    final contacts = [
      contact('1', 'Maya Chen', email: 'maya@summittire.com'),
      contact('2', 'Jordan Lee', email: 'JLee@SummitTire.com'),
      contact('3', 'Ana Alvarez',
          company: 'Riverside Freight Lines, Inc.',
          address: '1420 River Road',
          kind: AddressKind.work),
      contact('4', 'Karen Liu', address: '1420 River Rd', kind: AddressKind.work),
      contact('5', 'Tom Reyes', email: 'tom@riversidefreight.com'),
      contact('6', 'Dale Ortiz',
          company: 'Riverside Freight Lines', email: 'dale@riversidefreight.com'),
      contact('7', 'Priya Oakes', company: 'Oakwood Aggregates', address: '88 Oak St'),
      contact('8', 'Jamie Brooks', address: '412 Elm Ct, Apt 3'),
      contact('9', 'Mom', email: 'mom@gmail.com'),
      contact('10', 'Sam Moore', email: 'sam@northsidepaving.com'),
    ];

    final spotted = BusinessSpotter.spot(contacts, workDomain: '@summittire.com');

    test('same work email as the rep makes a teammate', () {
      expect([for (final c in spotted.team) c.card.name], ['Maya Chen', 'Jordan Lee']);
    });

    test('company, work address and email domain group people under one business',
        () {
      final riverside = spotted.businesses.first;
      expect(riverside.name, 'Riverside Freight Lines, Inc.');
      expect([for (final m in riverside.members) m.card.name],
          unorderedEquals(['Ana Alvarez', 'Dale Ortiz', 'Karen Liu', 'Tom Reyes']));
      expect(riverside.address, '1420 River Road');
      expect(riverside.emailDomain, 'riversidefreight.com');
    });

    test('a work email domain alone is a business guess; personal mail is not',
        () {
      expect(spotted.businesses.map((b) => b.name),
          containsAll(['Oakwood Aggregates', 'northsidepaving.com']));
      expect(spotted.businesses.map((b) => b.name), isNot(contains('gmail.com')));
      expect([for (final c in spotted.loose) c.card.name], ['Mom']);
    });

    test('an address with an apartment looks like a home', () {
      expect(spotted.homes.single.member.card.name, 'Jamie Brooks');
      expect(spotted.homes.single.address, '412 Elm Ct, Apt 3');
    });

    test('no work domain means nobody is a teammate by email', () {
      expect(BusinessSpotter.spot(contacts).team, isEmpty);
    });
  });

  group('push to phone diff', () {
    test('new app contacts and changed fields since the last push', () {
      const pushed = ContactCard(name: 'Karen Liu', phone: '555-0101');
      final plan = PushPlan.of(const [
        Person(id: 1, name: 'Ana Alvarez', phone: '555-0100', company: 'Riverside'),
        Person(
          id: 2,
          name: 'Karen Liu',
          phone: '555-0199',
          email: 'karen@riverside.com',
          phoneContactId: 'p2',
          pushed: pushed,
        ),
        Person(
          id: 3,
          name: 'Tom Reyes',
          phoneContactId: 'p3',
          pushed: ContactCard(name: 'Tom Reyes'),
        ),
      ]);
      expect(plan, hasLength(2));
      expect(plan[0].isNew, isTrue);
      expect(plan[0].fields, ['name', 'company', 'phone']);
      expect(plan[1].isNew, isFalse);
      expect(plan[1].fields, ['phone', 'email']);
    });
  });

  group('CSV import, columns matched once', () {
    const text = '﻿First Name,Last Name,Organization,Job Title,'
        'Mobile Phone,E-mail Address,Notes\r\n'
        'Ana,Alvarez,Riverside Freight Lines,Fleet manager,555-0100,'
        'ana@riverside.com,"likes ""early"" calls, mornings"\r\n'
        ',,,,,,\r\n'
        'Priya,Oakes,Oakwood Aggregates,,555-0110,,\n';

    test('headers are suggested, unknown columns are skipped', () {
      final table = CsvTable.parse(text);
      expect(table.headers.first, 'First Name');
      expect(table.rows, hasLength(2));
      expect(table.rows.first.last, 'likes "early" calls, mornings');
      expect(table.suggest(), [
        CsvField.firstName,
        CsvField.lastName,
        CsvField.company,
        CsvField.role,
        CsvField.phone,
        CsvField.email,
        CsvField.skip,
      ]);
    });

    test('the rep\'s match turns every row into a contact card', () {
      final table = CsvTable.parse(text);
      final cards = table.cards(table.suggest());
      expect(cards.first,
          const ContactCard(
            name: 'Ana Alvarez',
            company: 'Riverside Freight Lines',
            role: 'Fleet manager',
            phone: '555-0100',
            email: 'ana@riverside.com',
          ));
      expect(cards.last.name, 'Priya Oakes');
    });

    test('any delimiter and a single name column', () {
      final table = CsvTable.parse('Name;Phone\nJordan Lee;555-0120\n');
      expect(table.suggest(), [CsvField.name, CsvField.phone]);
      expect(table.cards([CsvField.name, CsvField.skip]).single,
          const ContactCard(name: 'Jordan Lee'));
    });
  });

  group('pinned is automatic', () {
    test("today's first, then most visited, five at most, never unvisited", () {
      final pins = Pinned.pick(const [
        PinCandidate(label: 'Ana', visits: 9, today: false, personId: 1),
        PinCandidate(label: 'Riverside', visits: 2, today: true, businessId: 1),
        PinCandidate(label: 'Maya', visits: 5, today: false, personId: 2),
        PinCandidate(label: 'Oakwood', visits: 7, today: true, businessId: 2),
        PinCandidate(label: 'Jordan', visits: 5, today: false, personId: 3),
        PinCandidate(label: 'Nobody', visits: 0, today: false, personId: 4),
        PinCandidate(label: 'Priya', visits: 1, today: false, personId: 5),
      ]);
      expect([for (final p in pins) p.label],
          ['Oakwood', 'Riverside', 'Ana', 'Jordan', 'Maya']);
    });
  });

  test('distance shows only when both ends have a position', () {
    const here = MapSpot(lat: 39.74, lng: -104.99, source: SpotSource.visit);
    const there = MapSpot(lat: 39.75, lng: -104.99, source: SpotSource.lookup);
    expect(Distance.label(here, there), '0.7 mi');
    expect(Distance.label(null, there), isNull);
    expect(Distance.label(here, null), isNull);
  });
}
