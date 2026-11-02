import 'dart:math' as math;

import 'package:flutter/foundation.dart';

enum SpotSource { lookup, visit, pin }

enum BusinessOrigin { contacts, csv, manual, note }

@immutable
class MapSpot {
  const MapSpot({required this.lat, required this.lng, required this.source});

  final double lat;
  final double lng;
  final SpotSource source;

  static const double _earthMiles = 3958.8;

  double milesTo(MapSpot other) {
    double rad(double deg) => deg * math.pi / 180;
    final dLat = rad(other.lat - lat);
    final dLng = rad(other.lng - lng);
    final a = math.pow(math.sin(dLat / 2), 2) +
        math.cos(rad(lat)) *
            math.cos(rad(other.lat)) *
            math.pow(math.sin(dLng / 2), 2);
    return 2 * _earthMiles * math.asin(math.min(1, math.sqrt(a)));
  }

  static String miles(double value) =>
      value < 10 ? '${value.toStringAsFixed(1)} mi' : '${value.round()} mi';
}

@immutable
class Business {
  const Business({
    this.id,
    required this.name,
    this.kind = '',
    this.address = '',
    this.emailDomain = '',
    this.spot,
    this.origin = BusinessOrigin.manual,
    this.originNote,
    required this.createdAt,
  });

  final int? id;
  final String name;
  final String kind;
  final String address;
  final String emailDomain;
  final MapSpot? spot;
  final BusinessOrigin origin;
  final String? originNote;
  final DateTime createdAt;

  Business copyWith({
    int? id,
    String? name,
    String? kind,
    String? address,
    String? emailDomain,
    MapSpot? Function()? spot,
  }) =>
      Business(
        id: id ?? this.id,
        name: name ?? this.name,
        kind: kind ?? this.kind,
        address: address ?? this.address,
        emailDomain: emailDomain ?? this.emailDomain,
        spot: spot == null ? this.spot : spot(),
        origin: origin,
        originNote: originNote,
        createdAt: createdAt,
      );
}

@immutable
class VisitCounts {
  const VisitCounts({required this.people, required this.businesses});

  final Map<int, int> people;
  final Map<int, int> businesses;

  int ofPerson(int id) => people[id] ?? 0;

  int ofBusiness(int id) => businesses[id] ?? 0;
}
