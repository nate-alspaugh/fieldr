import 'package:flutter_test/flutter_test.dart';

import 'package:field_note_capture/directory.dart';
import 'package:field_note_capture/nearest_order.dart';
import 'package:field_note_capture/tasks.dart';

void main() {
  final now = DateTime(2026, 10, 29, 11, 13);
  var ids = 0;

  MapSpot spot(double lat, double lng) =>
      MapSpot(lat: lat, lng: lng, source: SpotSource.lookup);

  const here = MapSpot(lat: 41.0, lng: -87.0, source: SpotSource.visit);

  RouteStop stop(String name, {ClockTime? at, MapSpot? spot}) => RouteStop(
        name: name,
        spot: spot,
        task: PulledTask(
          ref: 'T0',
          id: ++ids,
          kind: TaskKind.visit,
          checkOnIt: false,
          day: DateTime(2026, 10, 29),
          bucket: at == null ? TimeBucket.none : TimeBucket.saidTime,
          at: at,
          what: '',
          why: '',
          createdAt: now,
          sources: const [],
        ),
      );

  test('visits go nearest first from where the rep is, and take the '
      'existing times in that order', () {
    final far = stop('Far', at: const ClockTime(13, 0), spot: spot(41.1, -87.0));
    final near =
        stop('Near', at: const ClockTime(15, 0), spot: spot(41.01, -87.0));
    final mid = stop('Mid', at: const ClockTime(14, 0), spot: spot(41.05, -87.0));

    final plan = NearestOrder.plan(stops: [far, near, mid], now: now, here: here);

    expect([for (final s in plan.stops) s.stop.name], ['Near', 'Mid', 'Far']);
    expect([for (final s in plan.stops) s.to], const [
      ClockTime(13, 0),
      ClockTime(14, 0),
      ClockTime(15, 0),
    ]);
    expect(plan.stops.first.moved, isTrue);
    expect(plan.stops[1].moved, isFalse);
    expect(plan.changes, isTrue);
  });

  test('the miles saved are the straight-line route before minus after', () {
    final far = stop('Far', at: const ClockTime(13, 0), spot: spot(41.1, -87.0));
    final near =
        stop('Near', at: const ClockTime(15, 0), spot: spot(41.01, -87.0));

    final plan = NearestOrder.plan(stops: [far, near], now: now, here: here);

    final before = here.milesTo(far.spot!) + far.spot!.milesTo(near.spot!);
    final after = here.milesTo(near.spot!) + near.spot!.milesTo(far.spot!);
    expect(plan.milesBefore, closeTo(before, 1e-9));
    expect(plan.milesAfter, closeTo(after, 1e-9));
    expect(plan.savedMiles, closeTo(before - after, 1e-9));
    expect(plan.savedMiles, closeTo(0.09 * 69.09, 0.05));
    expect(plan.saves, isTrue);
    expect(plan.stops.first.legMiles, closeTo(here.milesTo(near.spot!), 1e-9));
  });

  test('a day already in nearest order saves nothing and changes nothing', () {
    final a = stop('A', at: const ClockTime(13, 0), spot: spot(41.01, -87.0));
    final b = stop('B', at: const ClockTime(14, 0), spot: spot(41.05, -87.0));
    final plan = NearestOrder.plan(stops: [b, a], now: now, here: here);
    expect(plan.saves, isFalse);
    expect(plan.changes, isFalse);
  });

  test('a visit within the hour keeps its time and goes first', () {
    final soon = stop('Oakwood',
        at: const ClockTime(11, 45), spot: spot(41.2, -87.0));
    final later =
        stop('Northside', at: const ClockTime(14, 30), spot: spot(41.01, -87.0));
    final plan =
        NearestOrder.plan(stops: [later, soon], now: now, here: here);
    expect(plan.stops.first.stop.name, 'Oakwood');
    expect(plan.stops.first.fixed, isTrue);
    expect(plan.stops.first.moved, isFalse);
    expect(plan.stops.last.fixed, isFalse);
  });

  test('Anytime visits get times after the last time, an hour apart', () {
    final timed =
        stop('Timed', at: const ClockTime(14, 0), spot: spot(41.01, -87.0));
    final any1 = stop('Any one', spot: spot(41.02, -87.0));
    final any2 = stop('Any two', spot: spot(41.03, -87.0));
    final plan =
        NearestOrder.plan(stops: [any2, timed, any1], now: now, here: here);
    expect([for (final s in plan.stops) s.stop.name],
        ['Timed', 'Any one', 'Any two']);
    expect([for (final s in plan.stops) s.to], const [
      ClockTime(14, 0),
      ClockTime(15, 0),
      ClockTime(16, 0),
    ]);
  });

  test('with only Anytime visits, times start at the next quarter hour', () {
    final a = stop('A', spot: spot(41.01, -87.0));
    final b = stop('B', spot: spot(41.02, -87.0));
    final plan = NearestOrder.plan(stops: [b, a], now: now, here: here);
    expect([for (final s in plan.stops) s.to],
        const [ClockTime(11, 15), ClockTime(12, 15)]);
  });

  test('a visit whose time has passed takes a new time, not a past one', () {
    final late =
        stop('Late', at: const ClockTime(9, 0), spot: spot(41.01, -87.0));
    final later =
        stop('Later', at: const ClockTime(15, 0), spot: spot(41.05, -87.0));
    final plan = NearestOrder.plan(stops: [late, later], now: now, here: here);
    expect([for (final s in plan.stops) s.stop.name], ['Late', 'Later']);
    expect(plan.stops.first.to, const ClockTime(15, 0));
    expect(plan.stops.last.to, const ClockTime(16, 0));
  });

  test('a visit with no map position goes last and shows no miles', () {
    final lost = stop('No address', at: const ClockTime(13, 0));
    final known =
        stop('Known', at: const ClockTime(15, 0), spot: spot(41.01, -87.0));
    final plan = NearestOrder.plan(stops: [lost, known], now: now, here: here);
    expect([for (final s in plan.stops) s.stop.name], ['Known', 'No address']);
    expect(plan.stops.last.legMiles, isNull);
  });

  test('a hand-dragged order keeps the times in order and counts its miles',
      () {
    final a = stop('A', at: const ClockTime(13, 0), spot: spot(41.01, -87.0));
    final b = stop('B', at: const ClockTime(14, 0), spot: spot(41.05, -87.0));
    final c = stop('C', at: const ClockTime(15, 0), spot: spot(41.1, -87.0));
    final plan = NearestOrder.plan(
      stops: [a, b, c],
      now: now,
      here: here,
      manual: [c, a, b],
    );
    expect([for (final s in plan.stops) s.stop.name], ['C', 'A', 'B']);
    expect([for (final s in plan.stops) s.to], const [
      ClockTime(13, 0),
      ClockTime(14, 0),
      ClockTime(15, 0),
    ]);
    expect(plan.saves, isFalse);
    expect(plan.savedMiles, lessThan(0));
  });

  test('without a location the route starts at the first stop', () {
    final a = stop('A', at: const ClockTime(13, 0), spot: spot(41.0, -87.0));
    final far = stop('Far', at: const ClockTime(14, 0), spot: spot(41.5, -87.0));
    final b = stop('B', at: const ClockTime(15, 0), spot: spot(41.01, -87.0));
    final plan = NearestOrder.plan(stops: [a, far, b], now: now);
    expect([for (final s in plan.stops) s.stop.name], ['A', 'B', 'Far']);
    expect(plan.stops.first.legMiles, isNull);
    expect(plan.saves, isTrue);
  });
}
