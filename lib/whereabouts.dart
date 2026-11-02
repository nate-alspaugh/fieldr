import 'dart:io';

import 'package:geolocator/geolocator.dart';

import 'diag_log.dart';
import 'directory.dart';

abstract class Whereabouts {
  Future<MapSpot?> here({bool ask = false});
}

class NoWhereabouts implements Whereabouts {
  const NoWhereabouts();

  @override
  Future<MapSpot?> here({bool ask = false}) async => null;
}

class PhoneWhereabouts implements Whereabouts {
  const PhoneWhereabouts();

  @override
  Future<MapSpot?> here({bool ask = false}) async {
    if (!Platform.isAndroid && !Platform.isIOS) return null;
    try {
      var access = await Geolocator.checkPermission();
      if (access == LocationPermission.denied && ask) {
        access = await Geolocator.requestPermission();
      }
      if (access == LocationPermission.denied ||
          access == LocationPermission.deniedForever) {
        return null;
      }
      var fix = await Geolocator.getLastKnownPosition();
      if (fix == null || DateTime.now().difference(fix.timestamp).inMinutes >= 10) {
        try {
          fix = await Geolocator.getCurrentPosition(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.medium,
              timeLimit: Duration(seconds: 8),
            ),
          );
        } catch (e) {
          DiagLog.line('FNWHERE no fresh fix: $e');
        }
      }
      if (fix == null) return null;
      return MapSpot(lat: fix.latitude, lng: fix.longitude, source: SpotSource.visit);
    } catch (e) {
      DiagLog.line('FNWHERE no position: $e');
      return null;
    }
  }
}
