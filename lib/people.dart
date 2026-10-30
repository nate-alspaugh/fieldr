import 'package:flutter/foundation.dart';

enum PersonOrigin { manual, phone, csv, note, seed }

@immutable
class ContactCard {
  const ContactCard({
    required this.name,
    this.company = '',
    this.role = '',
    this.phone = '',
    this.email = '',
    this.address = '',
  });

  final String name;
  final String company;
  final String role;
  final String phone;
  final String email;
  final String address;

  Map<String, String> toJson() => {
        'name': name,
        'company': company,
        'role': role,
        'phone': phone,
        'email': email,
        'address': address,
      };

  factory ContactCard.fromJson(Map<String, dynamic> json) => ContactCard(
        name: json['name'] as String? ?? '',
        company: json['company'] as String? ?? '',
        role: json['role'] as String? ?? '',
        phone: json['phone'] as String? ?? '',
        email: json['email'] as String? ?? '',
        address: json['address'] as String? ?? '',
      );

  List<String> differencesFrom(ContactCard other) {
    final mine = toJson();
    final theirs = other.toJson();
    return [
      for (final key in mine.keys)
        if (mine[key]!.trim() != theirs[key]!.trim()) key,
    ];
  }

  @override
  bool operator ==(Object other) =>
      other is ContactCard && differencesFrom(other).isEmpty;

  @override
  int get hashCode => Object.hashAll(toJson().values.map((v) => v.trim()));
}

@immutable
class Heard {
  const Heard({required this.noteId, required this.quote, this.atMs});

  final String noteId;
  final String quote;
  final int? atMs;
}

@immutable
class Person {
  const Person({
    this.id,
    required this.name,
    this.company = '',
    this.role = '',
    this.teammate = false,
    this.takesOrders = false,
    this.phone = '',
    this.email = '',
    this.address = '',
    this.businessId,
    this.phoneContactId,
    this.pushed,
    this.origin = PersonOrigin.manual,
    this.heard,
  });

  final int? id;
  final String name;
  final String company;
  final String role;
  final bool teammate;
  final bool takesOrders;
  final String phone;
  final String email;
  final String address;
  final int? businessId;
  final String? phoneContactId;
  final ContactCard? pushed;
  final PersonOrigin origin;
  final Heard? heard;

  ContactCard get card => ContactCard(
        name: name,
        company: company,
        role: role,
        phone: phone,
        email: email,
        address: address,
      );

  bool get onPhone => phoneContactId != null;

  Person copyWith({
    int? id,
    String? name,
    String? company,
    String? role,
    bool? teammate,
    bool? takesOrders,
    String? phone,
    String? email,
    String? address,
    int? Function()? businessId,
    String? Function()? phoneContactId,
    ContactCard? Function()? pushed,
  }) =>
      Person(
        id: id ?? this.id,
        name: name ?? this.name,
        company: company ?? this.company,
        role: role ?? this.role,
        teammate: teammate ?? this.teammate,
        takesOrders: takesOrders ?? this.takesOrders,
        phone: phone ?? this.phone,
        email: email ?? this.email,
        address: address ?? this.address,
        businessId: businessId == null ? this.businessId : businessId(),
        phoneContactId:
            phoneContactId == null ? this.phoneContactId : phoneContactId(),
        pushed: pushed == null ? this.pushed : pushed(),
        origin: origin,
        heard: heard,
      );

  String get _reach => phone.isNotEmpty && email.isNotEmpty
      ? 'has phone and email'
      : phone.isNotEmpty
          ? 'phone only'
          : email.isNotEmpty
              ? 'email only'
              : 'no phone or email';

  String get promptLine => teammate
      ? '$name, teammate${takesOrders ? ', takes orders' : ''}'
      : '$name, ${company.isEmpty ? 'customer' : 'customer at $company'}, $_reach';

  factory Person.fromJson(Map<String, dynamic> json) => Person(
        id: json['id'] as int?,
        name: json['name'] as String,
        company: json['company'] as String? ?? '',
        role: json['title'] as String? ?? '',
        teammate: json['role'] == 'teammate' || json['teammate'] == true,
        takesOrders: json['takes_orders'] == true,
        phone: json['phone'] as String? ?? '',
        email: json['email'] as String? ?? '',
        origin: PersonOrigin.seed,
      );
}

class NameShortlist {
  NameShortlist._();

  static const int cap = 10;

  static List<Person> build({
    required List<Person> directory,
    required String transcript,
    List<String> pickedEarlier = const [],
    List<String> recent = const [],
  }) {
    final heard = {
      for (final word in transcript.toLowerCase().split(RegExp('[^a-z]+')))
        if (word.length >= 3) soundKey(word),
    }..removeWhere((k) => k.length < 2);
    bool soundsHeard(String text) => text
        .toLowerCase()
        .split(RegExp('[^a-z]+'))
        .where((w) => w.length >= 3)
        .any((w) => heard.contains(soundKey(w)));

    final out = <Person>[];
    void addAll(Iterable<Person> people) {
      for (final p in people) {
        if (out.length >= cap) return;
        if (!out.contains(p)) out.add(p);
      }
    }

    addAll(directory.where((p) => pickedEarlier.contains(p.name)));
    addAll(directory.where((p) => soundsHeard(p.name)));
    addAll(directory.where((p) => !p.teammate && soundsHeard(p.company)));
    addAll(directory.where((p) => p.teammate && p.takesOrders));
    addAll(directory.where((p) => p.teammate));
    addAll(directory.where((p) => recent.contains(p.name)));
    return out;
  }

  static String soundKey(String word) {
    var w = word.toLowerCase().replaceAll(RegExp('[^a-z]'), '');
    if (w.isEmpty) return '';
    w = w
        .replaceAll(RegExp(r'^kn'), 'n')
        .replaceAll(RegExp(r'^wr'), 'r')
        .replaceAll('ph', 'f')
        .replaceAll('ck', 'k')
        .replaceAll(RegExp('c(?=[eiy])'), 's')
        .replaceAll('c', 'k')
        .replaceAll('q', 'k')
        .replaceAll('x', 'ks')
        .replaceAll('z', 's')
        .replaceAllMapped(RegExp(r'(.)\1+'), (m) => m[1]!);
    final head = 'aeiou'.contains(w[0]) ? 'a' : w[0];
    final tail = w.substring(1).replaceAll(RegExp('[aeiouhwy]'), '');
    return '$head$tail';
  }
}
