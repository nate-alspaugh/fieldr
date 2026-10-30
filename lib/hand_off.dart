import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

import 'diag_log.dart';
import 'directory.dart';
import 'tasks.dart';

typedef OpenUri = Future<bool> Function(Uri uri);

Future<bool> openOutside(Uri uri) async {
  var opened = false;
  try {
    opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
  } on Exception catch (e) {
    DiagLog.line('FNHANDOFF failed: $e');
  }
  DiagLog.line('FNHANDOFF opened=$opened uri=$uri');
  return opened;
}

class HandOff {
  HandOff._();

  static String _q(String s) => Uri.encodeComponent(s);

  static String _digits(String phone) =>
      phone.replaceAll(RegExp(r'[^0-9+]'), '');

  static Uri dial(String phone) => Uri.parse('tel:${_digits(phone)}');

  static Uri text(String phone, String body, {bool apple = false}) =>
      Uri.parse('sms:${_digits(phone)}${apple ? '&' : '?'}body=${_q(body)}');

  static Uri email(String to, String subject, String body) => Uri.parse(
    'mailto:${Uri.encodeFull(to.trim())}'
    '?subject=${_q(subject)}&body=${_q(body)}',
  );

  static Uri textTo(String phone) => Uri.parse('sms:${_digits(phone)}');

  static Uri emailTo(String to) => Uri.parse('mailto:${Uri.encodeFull(to.trim())}');

  static bool get apple =>
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.macOS;

  static Uri? directions({
    required String name,
    MapSpot? spot,
    String address = '',
  }) {
    final where = spot == null ? address.trim() : '${spot.lat},${spot.lng}';
    if (where.isEmpty) return null;
    if (apple) return Uri.https('maps.apple.com', '/', {'daddr': where, 'q': name});
    return Uri.parse(spot == null
        ? 'geo:0,0?q=${_q(where)}'
        : 'geo:$where?q=${_q('$where($name)')}');
  }

  static Uri forDraft(
    TaskDraft draft, {
    required String phone,
    required String email,
  }) => draft.channel == Channel.email
      ? HandOff.email(email, draft.subject, draft.body)
      : HandOff.text(phone, draft.body, apple: apple);
}
