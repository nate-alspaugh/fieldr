import 'package:flutter/foundation.dart';

import 'directory.dart';
import 'tasks.dart';

@immutable
class RouteStop {
  const RouteStop({required this.task, required this.name, this.spot});

  final PulledTask task;
  final String name;
  final MapSpot? spot;

  int? get minute => task.at == null ? null : task.at!.hour * 60 + task.at!.minute;
}

@immutable
class PlannedStop {
  const PlannedStop({
    required this.stop,
    required this.to,
    required this.fixed,
    this.legMiles,
  });

  final RouteStop stop;
  final ClockTime to;
  final bool fixed;
  final double? legMiles;

  ClockTime? get from => stop.task.at;

  bool get moved => from != to;
}

@immutable
class NearestPlan {
  const NearestPlan({
    required this.stops,
    required this.milesBefore,
    required this.milesAfter,
  });

  final List<PlannedStop> stops;
  final double milesBefore;
  final double milesAfter;

  double get savedMiles => milesBefore - milesAfter;

  bool get saves => savedMiles >= 0.1;

  bool get changes => stops.any((s) => s.moved);

  List<RouteStop> get order => [for (final s in stops) s.stop];
}

class NearestOrder {
  NearestOrder._();

  static const int fixedWithinMinutes = 60;
  static const int gapMinutes = 60;
  static const int _lastSlot = 23 * 60 + 45;

  static bool isFixed(RouteStop stop, DateTime now) {
    final m = stop.minute;
    if (m == null) return false;
    final nowMinute = now.hour * 60 + now.minute;
    return m >= nowMinute && m < nowMinute + fixedWithinMinutes;
  }

  static List<RouteStop> current(List<RouteStop> stops) {
    final timed = [
      for (final s in stops)
        if (s.minute != null) s,
    ]..sort((a, b) => a.minute!.compareTo(b.minute!));
    return [
      ...timed,
      for (final s in stops)
        if (s.minute == null) s,
    ];
  }

  static NearestPlan plan({
    required List<RouteStop> stops,
    required DateTime now,
    MapSpot? here,
    List<RouteStop>? manual,
  }) {
    final before = current(stops);
    final fixed = [
      for (final s in before)
        if (isFixed(s, now)) s,
    ];
    final loose = [
      for (final s in before)
        if (!isFixed(s, now)) s,
    ];
    final ordered = manual == null
        ? _nearest(loose, from: fixed.lastOrNull?.spot ?? here)
        : [
            for (final s in manual)
              if (loose.contains(s)) s,
          ];
    final slots = _slots(loose, fixed, now);
    final out = <PlannedStop>[];
    var at = here;
    for (final s in fixed) {
      out.add(PlannedStop(
        stop: s,
        to: s.task.at!,
        fixed: true,
        legMiles: _leg(at, s.spot),
      ));
      at = s.spot ?? at;
    }
    for (final (i, s) in ordered.indexed) {
      out.add(PlannedStop(
        stop: s,
        to: slots[i],
        fixed: false,
        legMiles: _leg(at, s.spot),
      ));
      at = s.spot ?? at;
    }
    return NearestPlan(
      stops: out,
      milesBefore: routeMiles(before, from: here),
      milesAfter: routeMiles([for (final p in out) p.stop], from: here),
    );
  }

  static double? _leg(MapSpot? from, MapSpot? to) =>
      from == null || to == null ? null : from.milesTo(to);

  static double routeMiles(List<RouteStop> order, {MapSpot? from}) {
    var total = 0.0;
    var at = from;
    for (final s in order) {
      if (s.spot == null) continue;
      if (at != null) total += at.milesTo(s.spot!);
      at = s.spot;
    }
    return total;
  }

  static List<RouteStop> _nearest(List<RouteStop> stops, {MapSpot? from}) {
    final placed = [
      for (final s in stops)
        if (s.spot != null) s,
    ];
    final out = <RouteStop>[];
    var at = from;
    while (placed.isNotEmpty) {
      var best = placed.first;
      if (at != null) {
        for (final s in placed) {
          if (at.milesTo(s.spot!) < at.milesTo(best.spot!)) best = s;
        }
      }
      out.add(best);
      placed.remove(best);
      at = best.spot;
    }
    return [
      ...out,
      for (final s in stops)
        if (s.spot == null) s,
    ];
  }

  static List<ClockTime> _slots(
    List<RouteStop> loose,
    List<RouteStop> fixed,
    DateTime now,
  ) {
    final nowMinute = now.hour * 60 + now.minute;
    final kept = [
      for (final s in loose)
        if (s.minute != null && s.minute! >= nowMinute) s.minute!,
    ]..sort();
    final latest = [
      ...kept,
      for (final s in fixed) s.minute!,
      ((nowMinute + 14) ~/ 15) * 15 - gapMinutes,
    ].reduce((a, b) => a > b ? a : b);
    final slots = [...kept];
    var next = latest + gapMinutes;
    while (slots.length < loose.length) {
      slots.add(next);
      next += gapMinutes;
    }
    return [
      for (final m in slots)
        ClockTime(m.clamp(0, _lastSlot) ~/ 60, m.clamp(0, _lastSlot) % 60),
    ];
  }
}
