import 'package:geocoding/geocoding.dart' as geo;
import 'package:geolocator/geolocator.dart';

import 'diag_log.dart';
import 'directory.dart';

abstract class Places {
  Future<MapSpot?> lookup(String address);

  Future<MapSpot?> here(SpotSource source);

  Future<MapSpot?> lastKnown();
}

class NoPlaces implements Places {
  const NoPlaces();

  @override
  Future<MapSpot?> lookup(String address) async => null;

  @override
  Future<MapSpot?> here(SpotSource source) async => null;

  @override
  Future<MapSpot?> lastKnown() async => null;
}

class DevicePlaces implements Places {
  DevicePlaces({this.lookupOff = false, this.gpsOff = false});

  final bool lookupOff;
  final bool gpsOff;

  static const Duration fixWithin = Duration(seconds: 12);
  static const Duration lookupWithin = Duration(seconds: 10);

  @override
  Future<MapSpot?> lookup(String address) async {
    if (lookupOff || address.trim().isEmpty) return null;
    try {
      final coder = geo.Geocoding();
      if (!await coder.isPresent().timeout(lookupWithin)) {
        DiagLog.line('FNPLACE lookup missing on this phone');
        return null;
      }
      final hits = await coder.locationFromAddress(address).timeout(lookupWithin);
      final hit = hits.firstOrNull;
      DiagLog.line('FNPLACE lookup hits=${hits.length}');
      return hit == null
          ? null
          : MapSpot(
              lat: hit.latitude,
              lng: hit.longitude,
              source: SpotSource.lookup,
            );
    } catch (e) {
      DiagLog.line('FNPLACE lookup failed: $e');
      return null;
    }
  }

  Future<bool> _allowed() async {
    if (gpsOff) return false;
    if (!await Geolocator.isLocationServiceEnabled()) return false;
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    return permission == LocationPermission.whileInUse ||
        permission == LocationPermission.always;
  }

  @override
  Future<MapSpot?> here(SpotSource source) async {
    try {
      if (!await _allowed()) return null;
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(timeLimit: fixWithin),
      );
      return MapSpot(lat: p.latitude, lng: p.longitude, source: source);
    } catch (e) {
      DiagLog.line('FNPLACE here failed: $e');
      return null;
    }
  }

  @override
  Future<MapSpot?> lastKnown() async {
    if (gpsOff) return null;
    try {
      if (await Geolocator.checkPermission() == LocationPermission.denied) {
        return null;
      }
      final p = await Geolocator.getLastKnownPosition() ??
          await Geolocator.getCurrentPosition(
            locationSettings: const LocationSettings(timeLimit: fixWithin),
          );
      return MapSpot(lat: p.latitude, lng: p.longitude, source: SpotSource.visit);
    } catch (e) {
      DiagLog.line('FNPLACE last known failed: $e');
      return null;
    }
  }
}
