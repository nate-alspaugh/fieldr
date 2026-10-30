import 'dart:io';

import 'package:url_launcher/url_launcher.dart';

import 'diag_log.dart';
import 'directory.dart';

class Reach {
  Reach._();

  static Future<bool> _open(Uri uri) async {
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (e) {
      DiagLog.line('FNREACH failed ${uri.scheme}: $e');
      return false;
    }
  }

  static String _digits(String phone) => phone.replaceAll(RegExp(r'[^0-9+]'), '');

  static Future<bool> call(String phone) =>
      _open(Uri(scheme: 'tel', path: _digits(phone)));

  static Future<bool> text(String phone) =>
      _open(Uri(scheme: 'sms', path: _digits(phone)));

  static Future<bool> email(String address) =>
      _open(Uri(scheme: 'mailto', path: address.trim()));

  static Future<bool> directions(Business b) {
    final spot = b.spot;
    final where = spot == null ? b.address : '${spot.lat},${spot.lng}';
    if (Platform.isIOS || Platform.isMacOS) {
      return _open(Uri.https('maps.apple.com', '/', {'daddr': where}));
    }
    return _open(Uri(
      scheme: 'geo',
      path: spot == null ? '0,0' : '${spot.lat},${spot.lng}',
      queryParameters: {'q': spot == null ? b.address : '$where(${b.name})'},
    ));
  }
}
