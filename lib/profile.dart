import 'package:flutter/foundation.dart';

import 'tasks.dart';

@immutable
class WorkHours {
  const WorkHours({this.start = defaultStart, this.end = defaultEnd});

  static const ClockTime defaultStart = ClockTime(8, 0);
  static const ClockTime defaultEnd = ClockTime(17, 0);

  final ClockTime start;
  final ClockTime end;

  bool get valid =>
      end.hour * 60 + end.minute > start.hour * 60 + start.minute;

  @override
  bool operator ==(Object other) =>
      other is WorkHours && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);
}

@immutable
class Profile {
  const Profile({
    this.name = '',
    this.signOff = '',
    this.workDomain = '',
    this.startLabel = '',
    this.hasStartSpot = false,
    this.hours = const WorkHours(),
  });

  final String name;
  final String signOff;
  final String workDomain;
  final String startLabel;
  final bool hasStartSpot;
  final WorkHours hours;

  String get firstName => name.trim().split(RegExp(r'\s+')).first;

  String get signOffOrName =>
      signOff.trim().isEmpty ? firstName : signOff.trim();

  static String cleanDomain(String text) {
    final t = text.trim().toLowerCase();
    final at = t.lastIndexOf('@');
    return at < 0 ? t : t.substring(at + 1);
  }

  Profile copyWith({
    String? name,
    String? signOff,
    String? workDomain,
    String? startLabel,
    bool? hasStartSpot,
    WorkHours? hours,
  }) =>
      Profile(
        name: name ?? this.name,
        signOff: signOff ?? this.signOff,
        workDomain: workDomain ?? this.workDomain,
        startLabel: startLabel ?? this.startLabel,
        hasStartSpot: hasStartSpot ?? this.hasStartSpot,
        hours: hours ?? this.hours,
      );

  @override
  bool operator ==(Object other) =>
      other is Profile &&
      other.name == name &&
      other.signOff == signOff &&
      other.workDomain == workDomain &&
      other.startLabel == startLabel &&
      other.hasStartSpot == hasStartSpot &&
      other.hours == hours;

  @override
  int get hashCode =>
      Object.hash(name, signOff, workDomain, startLabel, hasStartSpot, hours);
}
