import 'package:flutter/foundation.dart';

import 'tasks.dart';

@immutable
class Fact {
  const Fact({
    this.id,
    required this.noteId,
    this.personId,
    this.businessId,
    required this.text,
    required this.quote,
    this.atMs,
    required this.createdAt,
  }) : assert((personId == null) != (businessId == null));

  final int? id;
  final String noteId;
  final int? personId;
  final int? businessId;
  final String text;
  final String quote;
  final int? atMs;
  final DateTime createdAt;
}

enum FactRunOutcome { written, nothingNew, noSubject, skipped }

enum TipKind {
  timing,
  person,
  avoid,
  idea;

  static TipKind fromWord(String word) {
    final w = word.trim().toLowerCase();
    for (final kind in values) {
      if (w == kind.name) return kind;
    }
    return TipKind.idea;
  }
}

@immutable
class ClientTip {
  const ClientTip({
    required this.kind,
    required this.title,
    required this.detail,
  });

  final TipKind kind;
  final String title;
  final String detail;

  Map<String, String> toJson() =>
      {'kind': kind.name, 'title': title, 'detail': detail};

  factory ClientTip.fromJson(Map<String, dynamic> json) => ClientTip(
        kind: TipKind.fromWord(json['kind'] as String? ?? ''),
        title: json['title'] as String? ?? '',
        detail: json['detail'] as String? ?? '',
      );

  @override
  bool operator ==(Object other) =>
      other is ClientTip &&
      other.kind == kind &&
      other.title == title &&
      other.detail == detail;

  @override
  int get hashCode => Object.hash(kind, title, detail);
}

@immutable
class TipsFor {
  const TipsFor({required this.notesKey, required this.tips});

  final String notesKey;
  final List<ClientTip> tips;

  static String keyOf(Iterable<String> noteIds) =>
      (noteIds.toList()..sort()).join(',');
}

enum BriefKind { morning, endOfDay }

@immutable
class BriefTimes {
  const BriefTimes({
    this.morning = defaultMorning,
    this.endOfDay = defaultEndOfDay,
    this.on = true,
  });

  static const ClockTime defaultMorning = ClockTime(7, 30);
  static const ClockTime defaultEndOfDay = ClockTime(17, 30);
  static const ClockTime morningEnds = ClockTime(12, 0);
  static const ClockTime eveningStarts = ClockTime(17, 0);

  final ClockTime morning;
  final ClockTime endOfDay;
  final bool on;

  ClockTime of(BriefKind kind) =>
      kind == BriefKind.morning ? morning : endOfDay;

  BriefTimes copyWith({ClockTime? morning, ClockTime? endOfDay, bool? on}) =>
      BriefTimes(
        morning: morning ?? this.morning,
        endOfDay: endOfDay ?? this.endOfDay,
        on: on ?? this.on,
      );

  @override
  bool operator ==(Object other) =>
      other is BriefTimes &&
      other.morning == morning &&
      other.endOfDay == endOfDay &&
      other.on == on;

  @override
  int get hashCode => Object.hash(morning, endOfDay, on);
}

@immutable
class StartPlace {
  const StartPlace({required this.lat, required this.lng, this.label = ''});

  final double lat;
  final double lng;
  final String label;
}
