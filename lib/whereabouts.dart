import 'dart:io';

import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';

import 'diag_log.dart';
import 'directory.dart';

abstract class Whereabouts {
  Future<MapSpot?> here({bool ask = false});

  Future<bool> directions({
    required String name,
    MapSpot? spot,
    String address = '',
  });
}

class NoWhereabouts implements Whereabouts {
  const NoWhereabouts();

  @override
  Future<MapSpot?> here({bool ask = false}) async => null;

  @override
  Future<bool> directions({
    required String name,
    MapSpot? spot,
    String address = '',
  }) async =>
      false;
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

  static Uri mapsLink({required String name, MapSpot? spot, String address = ''}) {
    final where = spot == null ? address : '${spot.lat},${spot.lng}';
    if (Platform.isIOS) {
      return Uri.https('maps.apple.com', '/', {'daddr': where, 'q': name});
    }
    return spot == null
        ? Uri.parse('geo:0,0?q=${Uri.encodeComponent(address)}')
        : Uri.parse('geo:${spot.lat},${spot.lng}?q='
            '${spot.lat},${spot.lng}(${Uri.encodeComponent(name)})');
  }

  @override
  Future<bool> directions({
    required String name,
    MapSpot? spot,
    String address = '',
  }) async {
    if (spot == null && address.trim().isEmpty) return false;
    try {
      return await launchUrl(
        mapsLink(name: name, spot: spot, address: address.trim()),
        mode: LaunchMode.externalApplication,
      );
    } catch (e) {
      DiagLog.line('FNWHERE maps failed: $e');
      return false;
    }
  }
}
