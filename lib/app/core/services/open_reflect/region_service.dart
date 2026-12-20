import 'dart:ui';

import 'package:flutter/services.dart';

/// Resolves the helpline country fully offline, with no location permission.
///
/// Order: manual override → cellular network country → SIM country → system
/// locale. `null` means "unknown": callers show the global fallback.
class RegionService {
  static const MethodChannel _channel =
      MethodChannel('org.thegandabherunda.openjot/openreflect_device');

  static final RegExp _isoRe = RegExp(r'^[A-Za-z]{2}$');

  /// Pure resolution logic, exposed for tests.
  static String? resolve({
    String? manualOverride,
    String? networkIso,
    String? simIso,
    String? localeIso,
  }) {
    for (final candidate in <String?>[
      manualOverride,
      networkIso,
      simIso,
      localeIso,
    ]) {
      final c = candidate?.trim();
      if (c != null && _isoRe.hasMatch(c)) return c.toUpperCase();
    }
    return null;
  }

  static Future<String?> detect({String? manualOverride}) async {
    String? network;
    String? sim;
    try {
      final result =
          await _channel.invokeMapMethod<String, String?>('getCountryIso');
      network = result?['network'];
      sim = result?['sim'];
    } on PlatformException {
      // Fall through to the locale.
    } on MissingPluginException {
      // Tests and non-Android platforms.
    }
    return resolve(
      manualOverride: manualOverride,
      networkIso: network,
      simIso: sim,
      localeIso: PlatformDispatcher.instance.locale.countryCode,
    );
  }
}
