import 'package:flutter/foundation.dart';

@immutable
class Person {
  const Person({
    this.id,
    required this.name,
    this.company = '',
    this.teammate = false,
    this.takesOrders = false,
    this.phone = '',
    this.email = '',
  });

  final int? id;
  final String name;
  final String company;
  final bool teammate;
  final bool takesOrders;
  final String phone;
  final String email;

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
        teammate: json['role'] == 'teammate' || json['teammate'] == true,
        takesOrders: json['takes_orders'] == true,
        phone: json['phone'] as String? ?? '',
        email: json['email'] as String? ?? '',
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
