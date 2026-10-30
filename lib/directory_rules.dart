import 'package:flutter/foundation.dart';

import 'directory.dart';
import 'people.dart';

enum AddressKind { work, home, other }

@immutable
class IncomingContact {
  const IncomingContact({
    this.phoneId,
    required this.card,
    this.addressKind = AddressKind.other,
  });

  final String? phoneId;
  final ContactCard card;
  final AddressKind addressKind;
}

@immutable
class BusinessGuess {
  const BusinessGuess({
    required this.name,
    required this.address,
    required this.emailDomain,
    required this.members,
  });

  final String name;
  final String address;
  final String emailDomain;
  final List<IncomingContact> members;
}

@immutable
class HomeGuess {
  const HomeGuess({required this.address, required this.member});

  final String address;
  final IncomingContact member;
}

@immutable
class Spotted {
  const Spotted({
    required this.workDomain,
    required this.team,
    required this.businesses,
    required this.homes,
    required this.loose,
  });

  final String workDomain;
  final List<IncomingContact> team;
  final List<BusinessGuess> businesses;
  final List<HomeGuess> homes;
  final List<IncomingContact> loose;
}

class BusinessSpotter {
  BusinessSpotter._();

  static const Set<String> personalDomains = {
    'gmail.com',
    'googlemail.com',
    'yahoo.com',
    'hotmail.com',
    'outlook.com',
    'live.com',
    'msn.com',
    'icloud.com',
    'me.com',
    'mac.com',
    'aol.com',
    'comcast.net',
    'proton.me',
    'protonmail.com',
  };

  static final RegExp _unitMark =
      RegExp(r'\b(apt|apartment|unit|suite|ste|#)\s*\w', caseSensitive: false);

  static String domainOf(String email) {
    final at = email.lastIndexOf('@');
    return at < 0 ? '' : email.substring(at + 1).trim().toLowerCase();
  }

  static String workDomainOf(String email) {
    final domain = domainOf(email);
    return personalDomains.contains(domain) ? '' : domain;
  }

  static String companyKey(String company) => company
      .toLowerCase()
      .replaceAll(RegExp('[^a-z0-9 ]'), ' ')
      .split(' ')
      .where((w) => w.isNotEmpty)
      .where((w) => !const {'inc', 'llc', 'co', 'corp', 'ltd', 'company', 'the'}
          .contains(w))
      .join(' ');

  static String addressKey(String address) => address
      .toLowerCase()
      .split(RegExp(r'[,\n]'))
      .first
      .replaceAll(RegExp('[^a-z0-9 ]'), ' ')
      .split(' ')
      .where((w) => w.isNotEmpty)
      .map((w) => const {
            'road': 'rd',
            'street': 'st',
            'avenue': 'ave',
            'drive': 'dr',
            'boulevard': 'blvd',
            'north': 'n',
            'south': 's',
            'east': 'e',
            'west': 'w',
          }[w] ??
          w)
      .join(' ');

  static Spotted spot(List<IncomingContact> contacts, {String workDomain = ''}) {
    final domain = workDomain.trim().toLowerCase().replaceFirst('@', '');
    final team = <IncomingContact>[];
    final groups = <String, List<IncomingContact>>{};
    final names = <String, String>{};
    final rest = <IncomingContact>[];
    for (final c in contacts) {
      if (domain.isNotEmpty && domainOf(c.card.email) == domain) {
        team.add(c);
      } else if (companyKey(c.card.company).isNotEmpty) {
        final key = companyKey(c.card.company);
        (groups[key] ??= []).add(c);
        names[key] ??= c.card.company.trim();
      } else {
        rest.add(c);
      }
    }

    String? keyWhere(bool Function(IncomingContact) same) {
      for (final entry in groups.entries) {
        if (entry.value.any(same)) return entry.key;
      }
      return null;
    }

    final homes = <HomeGuess>[];
    final loose = <IncomingContact>[];
    for (final c in rest) {
      final address = addressKey(c.card.address);
      final mail = workDomainOf(c.card.email);
      final key = (address.isEmpty || c.addressKind == AddressKind.home
              ? null
              : keyWhere((m) => addressKey(m.card.address) == address)) ??
          (mail.isEmpty
              ? null
              : keyWhere((m) => workDomainOf(m.card.email) == mail));
      if (key != null) {
        groups[key]!.add(c);
      } else if (mail.isNotEmpty) {
        (groups[mail] ??= []).add(c);
        names[mail] ??= mail;
      } else if (address.isNotEmpty &&
          (c.addressKind == AddressKind.home ||
              _unitMark.hasMatch(c.card.address))) {
        homes.add(HomeGuess(address: c.card.address.trim(), member: c));
      } else if (address.isNotEmpty && c.addressKind == AddressKind.work) {
        (groups[address] ??= []).add(c);
        names[address] ??= c.card.address.split(RegExp(r'[,\n]')).first.trim();
      } else {
        loose.add(c);
      }
    }

    String firstOf(List<IncomingContact> members, String Function(ContactCard) f) =>
        members.map((m) => f(m.card).trim()).firstWhere(
              (v) => v.isNotEmpty,
              orElse: () => '',
            );

    return Spotted(
      workDomain: domain,
      team: team,
      businesses: [
        for (final entry in groups.entries)
          BusinessGuess(
            name: names[entry.key]!,
            address: firstOf(entry.value, (c) => c.address),
            emailDomain: entry.value
                .map((m) => workDomainOf(m.card.email))
                .firstWhere((d) => d.isNotEmpty, orElse: () => ''),
            members: entry.value,
          ),
      ]..sort((a, b) => b.members.length.compareTo(a.members.length)),
      homes: homes,
      loose: loose,
    );
  }
}

@immutable
class PushChange {
  const PushChange({required this.person, required this.fields});

  final Person person;
  final List<String> fields;

  bool get isNew => !person.onPhone;
}

class PushPlan {
  PushPlan._();

  static List<PushChange> of(List<Person> people) => [
        for (final p in people)
          if (!p.onPhone)
            PushChange(
              person: p,
              fields: [
                for (final e in p.card.toJson().entries)
                  if (e.value.trim().isNotEmpty) e.key,
              ],
            )
          else if (p.pushed != null && p.card != p.pushed)
            PushChange(person: p, fields: p.card.differencesFrom(p.pushed!)),
      ];
}

enum CsvField { skip, name, firstName, lastName, company, role, phone, email, address }

class CsvTable {
  CsvTable._(this.headers, this.rows);

  final List<String> headers;
  final List<List<String>> rows;

  static CsvTable parse(String text) {
    final body = text.startsWith('﻿') ? text.substring(1) : text;
    final comma = ',;\t'.split('').reduce((best, d) =>
        _firstLine(body).split(d).length > _firstLine(body).split(best).length
            ? d
            : best);
    final records = <List<String>>[];
    var field = StringBuffer();
    var record = <String>[];
    var quoted = false;
    for (var i = 0; i < body.length; i++) {
      final ch = body[i];
      if (quoted) {
        if (ch == '"') {
          if (i + 1 < body.length && body[i + 1] == '"') {
            field.write('"');
            i++;
          } else {
            quoted = false;
          }
        } else {
          field.write(ch);
        }
      } else if (ch == '"') {
        quoted = true;
      } else if (ch == comma) {
        record.add(field.toString());
        field = StringBuffer();
      } else if (ch == '\n' || ch == '\r') {
        if (ch == '\r' && i + 1 < body.length && body[i + 1] == '\n') i++;
        record.add(field.toString());
        field = StringBuffer();
        if (record.any((f) => f.trim().isNotEmpty)) records.add(record);
        record = <String>[];
      } else {
        field.write(ch);
      }
    }
    record.add(field.toString());
    if (record.any((f) => f.trim().isNotEmpty)) records.add(record);
    if (records.isEmpty) return CsvTable._(const [], const []);
    final headers = [for (final h in records.first) h.trim()];
    return CsvTable._(headers, [
      for (final r in records.skip(1))
        [for (var i = 0; i < headers.length; i++) i < r.length ? r[i].trim() : ''],
    ]);
  }

  static String _firstLine(String text) {
    final end = text.indexOf(RegExp('[\r\n]'));
    return end < 0 ? text : text.substring(0, end);
  }

  String get signature => headers.map((h) => h.toLowerCase()).join('|');

  static const Map<CsvField, List<String>> _hints = {
    CsvField.name: ['full name', 'name', 'display name', 'contact'],
    CsvField.firstName: ['first name', 'first', 'given name', 'firstname'],
    CsvField.lastName: ['last name', 'last', 'surname', 'family name', 'lastname'],
    CsvField.company: ['company', 'organization', 'organisation', 'business', 'account', 'employer'],
    CsvField.role: ['title', 'job title', 'role', 'position'],
    CsvField.phone: ['phone', 'mobile', 'cell', 'telephone', 'phone number', 'work phone'],
    CsvField.email: ['email', 'e-mail', 'email address', 'mail'],
    CsvField.address: ['address', 'street', 'work address', 'business address', 'location'],
  };

  List<CsvField> suggest() {
    final used = <CsvField>{};
    return [
      for (final h in headers)
        () {
          final low = h.toLowerCase().replaceAll(RegExp(r'[_\-.]'), ' ').trim();
          for (final exact in [true, false]) {
            for (final entry in _hints.entries) {
              if (used.contains(entry.key)) continue;
              final hit = entry.value.any((hint) =>
                  exact ? low == hint : low.split(' ').contains(hint.split(' ').first));
              if (hit) {
                used.add(entry.key);
                return entry.key;
              }
            }
          }
          return CsvField.skip;
        }(),
    ];
  }

  List<ContactCard> cards(List<CsvField> match) {
    final out = <ContactCard>[];
    for (final row in rows) {
      String of(CsvField f) {
        final i = match.indexOf(f);
        return i < 0 ? '' : row[i];
      }

      final name = of(CsvField.name).isNotEmpty
          ? of(CsvField.name)
          : '${of(CsvField.firstName)} ${of(CsvField.lastName)}'.trim();
      if (name.isEmpty) continue;
      out.add(ContactCard(
        name: name,
        company: of(CsvField.company),
        role: of(CsvField.role),
        phone: of(CsvField.phone),
        email: of(CsvField.email),
        address: of(CsvField.address),
      ));
    }
    return out;
  }
}

@immutable
class PinCandidate {
  const PinCandidate({
    required this.label,
    required this.visits,
    required this.today,
    this.personId,
    this.businessId,
  });

  final String label;
  final int visits;
  final bool today;
  final int? personId;
  final int? businessId;

  bool get isBusiness => businessId != null;
}

class Pinned {
  Pinned._();

  static const int cap = 5;

  static List<PinCandidate> pick(List<PinCandidate> all) {
    final eligible = all.where((c) => c.today || c.visits > 0).toList()
      ..sort((a, b) {
        if (a.today != b.today) return a.today ? -1 : 1;
        final byVisits = b.visits.compareTo(a.visits);
        return byVisits != 0 ? byVisits : a.label.compareTo(b.label);
      });
    return eligible.take(cap).toList();
  }
}

class Distance {
  Distance._();

  static String? label(MapSpot? from, MapSpot? to) =>
      from == null || to == null ? null : MapSpot.miles(from.milesTo(to));
}
