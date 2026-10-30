import 'package:flutter/foundation.dart';

import 'directory.dart';
import 'directory_store.dart';
import 'people.dart';
import 'tasks.dart';

@immutable
class VisitPlace {
  const VisitPlace({this.business, this.person});

  final Business? business;
  final Person? person;

  String? get company => business?.name ??
      (person?.company.trim().isNotEmpty == true ? person!.company.trim() : null);

  MapSpot? get spot => business?.spot;

  String get address => business?.address.trim().isNotEmpty == true
      ? business!.address.trim()
      : person?.address.trim() ?? '';

  static Future<Map<int, VisitPlace>> of(
    DirectoryStore directory,
    Iterable<PulledTask> tasks,
  ) async {
    final businesses = {
      for (final b in await directory.businesses()) b.id!: b,
    };
    final people = {for (final p in await directory.people()) p.id!: p};
    return {
      for (final t in tasks)
        if (t.id != null)
          t.id!: () {
            final person = people[t.personId];
            return VisitPlace(
              business: businesses[t.businessId ?? person?.businessId],
              person: person,
            );
          }(),
    };
  }
}
