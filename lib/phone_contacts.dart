import 'dart:convert';
import 'dart:io';

import 'package:flutter_contacts/flutter_contacts.dart' as fc;

import 'directory_rules.dart';
import 'people.dart';

enum ContactsAccess { granted, denied, blocked }

abstract class PhoneContacts {
  Future<ContactsAccess> check();

  Future<ContactsAccess> ask();

  Future<List<IncomingContact>> all();

  Future<String> save(ContactCard card, {String? phoneId});

  Future<void> openSettings();
}

class NoPhoneContacts implements PhoneContacts {
  const NoPhoneContacts();

  @override
  Future<ContactsAccess> check() async => ContactsAccess.denied;

  @override
  Future<ContactsAccess> ask() async => ContactsAccess.denied;

  @override
  Future<List<IncomingContact>> all() async => const [];

  @override
  Future<String> save(ContactCard card, {String? phoneId}) =>
      throw StateError('no phone contacts here');

  @override
  Future<void> openSettings() async {}
}

class DevPhoneContacts implements PhoneContacts {
  DevPhoneContacts(this.file);

  final File file;

  static const String fileName = 'dev-phone-contacts.json';

  List<Map<String, dynamic>> _read() => [
        for (final json in jsonDecode(file.readAsStringSync()) as List)
          (json as Map).cast<String, dynamic>(),
      ];

  @override
  Future<ContactsAccess> check() async => ContactsAccess.granted;

  @override
  Future<ContactsAccess> ask() async => ContactsAccess.granted;

  @override
  Future<List<IncomingContact>> all() async => [
        for (final json in _read())
          IncomingContact(
            phoneId: json['id'] as String,
            card: ContactCard.fromJson(json),
            addressKind: AddressKind.values.byName(
              json['address_kind'] as String? ?? AddressKind.other.name,
            ),
          ),
      ];

  @override
  Future<String> save(ContactCard card, {String? phoneId}) async {
    final rows = _read();
    final id = phoneId ?? 'dev-${DateTime.now().microsecondsSinceEpoch}';
    rows.removeWhere((r) => r['id'] == id);
    rows.add({'id': id, ...card.toJson()});
    file.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(rows));
    return id;
  }

  @override
  Future<void> openSettings() async {}
}

class DevicePhoneContacts implements PhoneContacts {
  const DevicePhoneContacts();

  static const Set<fc.ContactProperty> _fields = {
    fc.ContactProperty.name,
    fc.ContactProperty.phone,
    fc.ContactProperty.email,
    fc.ContactProperty.organization,
    fc.ContactProperty.address,
  };

  static ContactsAccess _of(fc.PermissionStatus status) => switch (status) {
        fc.PermissionStatus.granted ||
        fc.PermissionStatus.limited =>
          ContactsAccess.granted,
        fc.PermissionStatus.permanentlyDenied ||
        fc.PermissionStatus.restricted =>
          ContactsAccess.blocked,
        _ => ContactsAccess.denied,
      };

  @override
  Future<ContactsAccess> check() async =>
      _of(await fc.FlutterContacts.permissions.check(fc.PermissionType.readWrite));

  @override
  Future<ContactsAccess> ask() async => _of(
      await fc.FlutterContacts.permissions.request(fc.PermissionType.readWrite));

  @override
  Future<List<IncomingContact>> all() async => [
        for (final c in await fc.FlutterContacts.getAll(properties: _fields))
          if (c.id != null) _incoming(c),
      ];

  static IncomingContact _incoming(fc.Contact c) {
    final work = c.addresses
        .where((a) => a.label.label == fc.AddressLabel.work)
        .firstOrNull;
    final address = work ?? c.addresses.firstOrNull;
    final org = c.organizations.firstOrNull;
    return IncomingContact(
      phoneId: c.id,
      card: ContactCard(
        name: c.displayName ?? '',
        company: org?.name ?? '',
        role: org?.jobTitle ?? '',
        phone: c.phones.firstOrNull?.number ?? '',
        email: c.emails.firstOrNull?.address ?? '',
        address: _line(address),
      ),
      addressKind: address == null
          ? AddressKind.other
          : switch (address.label.label) {
              fc.AddressLabel.work => AddressKind.work,
              fc.AddressLabel.home => AddressKind.home,
              _ => AddressKind.other,
            },
    );
  }

  static String _line(fc.Address? a) {
    if (a == null) return '';
    final formatted = a.formatted?.trim() ?? '';
    if (formatted.isNotEmpty) return formatted.replaceAll('\n', ', ');
    return [a.street, a.city, a.state, a.postalCode]
        .whereType<String>()
        .where((s) => s.trim().isNotEmpty)
        .join(', ');
  }

  static List<T> _first<T>(List<T> have, T? fresh) =>
      fresh == null ? have : [fresh, ...have.skip(1)];

  @override
  Future<String> save(ContactCard card, {String? phoneId}) async {
    final parts = card.name.trim().split(RegExp(r'\s+'));
    final name = fc.Name(
      first: parts.first,
      last: parts.length > 1 ? parts.skip(1).join(' ') : null,
    );
    final phone = card.phone.isEmpty ? null : fc.Phone(number: card.phone);
    final email = card.email.isEmpty
        ? null
        : fc.Email(address: card.email, label: const fc.Label(fc.EmailLabel.work));
    final org = card.company.isEmpty && card.role.isEmpty
        ? null
        : fc.Organization(name: card.company, jobTitle: card.role);
    final address = card.address.isEmpty
        ? null
        : fc.Address(
            formatted: card.address,
            street: card.address,
            label: const fc.Label(fc.AddressLabel.work),
          );
    final have = phoneId == null
        ? null
        : await fc.FlutterContacts.get(phoneId, properties: _fields);
    if (have == null) {
      return fc.FlutterContacts.create(fc.Contact(
        name: name,
        phones: [?phone],
        emails: [?email],
        organizations: [?org],
        addresses: [?address],
      ));
    }
    await fc.FlutterContacts.update(have.copyWith(
      name: name,
      phones: _first(have.phones, phone),
      emails: _first(have.emails, email),
      organizations: _first(have.organizations, org),
      addresses: _first(have.addresses, address),
    ));
    return have.id!;
  }

  @override
  Future<void> openSettings() => fc.FlutterContacts.permissions.openSettings();
}
