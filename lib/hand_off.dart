import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

import 'diag_log.dart';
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

  static Uri forDraft(
    TaskDraft draft, {
    required String phone,
    required String email,
  }) => draft.channel == Channel.email
      ? HandOff.email(email, draft.subject, draft.body)
      : HandOff.text(
          phone,
          draft.body,
          apple:
              defaultTargetPlatform == TargetPlatform.iOS ||
              defaultTargetPlatform == TargetPlatform.macOS,
        );
}
