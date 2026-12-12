import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

typedef UrlLauncherFn = Future<bool> Function(Uri uri);

/// Opens the phone dialer with a number filled in (ACTION_DIAL; no CALL_PHONE
/// permission). When there is no dialer (Wi-Fi tablets) the number is copied
/// to the clipboard instead and `false` is returned so the UI can say so.
class CrisisDialer {
  CrisisDialer._();

  static final RegExp _telRe = RegExp(r'^tel:\+?[0-9]+$');

  static Future<bool> _defaultLauncher(Uri uri) =>
      launchUrl(uri, mode: LaunchMode.externalApplication);

  /// Normalises a free-typed phone number (e.g. a trusted contact) to a
  /// dialable `tel:` URI, or `null` if it has no digits.
  static String? telUriFor(String number) {
    final trimmed = number.trim();
    final plus = trimmed.startsWith('+') ? '+' : '';
    final digits = trimmed.replaceAll(RegExp('[^0-9]'), '');
    if (digits.isEmpty) return null;
    return 'tel:$plus$digits';
  }

  static Future<bool> dial(
    String telUri,
    String displayNumber, {
    UrlLauncherFn? launcher,
  }) async {
    if (_telRe.hasMatch(telUri)) {
      try {
        final launched = await (launcher ?? _defaultLauncher)(Uri.parse(telUri));
        if (launched) return true;
      } on PlatformException {
        // No dialer app: fall back to the clipboard.
      }
    }
    await Clipboard.setData(ClipboardData(text: displayNumber));
    return false;
  }
}
