import 'dart:convert';

import 'package:flutter/services.dart';

class HelplineNumber {
  final String name;
  final String display;
  final String tel;
  final String? hours;
  final bool free;
  final bool gov;
  final String? note;

  const HelplineNumber({
    required this.name,
    required this.display,
    required this.tel,
    this.hours,
    this.free = true,
    this.gov = false,
    this.note,
  });

  factory HelplineNumber.fromJson(Map<String, dynamic> json) => HelplineNumber(
        name: (json['name'] ?? json['label'] ?? '') as String,
        display: json['display'] as String,
        tel: json['tel'] as String,
        hours: json['hours'] as String?,
        free: (json['free'] as bool?) ?? true,
        gov: (json['gov'] as bool?) ?? false,
        note: json['note'] as String?,
      );
}

class CountryHelplines {
  final String isoCode;
  final String country;
  final HelplineNumber emergency;
  final List<HelplineNumber> helplines;

  /// True when the device country had no entry and the global fallback is
  /// shown instead.
  final bool isFallback;
  final String? fallbackUrl;

  /// [helplines] keep the JSON file's order, which is the intended priority:
  /// 24/7 crisis lines lead even where a government line exists with limited
  /// hours or paid calls (e.g. AU, JP).
  const CountryHelplines({
    required this.isoCode,
    required this.country,
    required this.emergency,
    required this.helplines,
    this.isFallback = false,
    this.fallbackUrl,
  });
}

/// Offline directory bundled at [assetPath]. Loaded once and cached.
class HelplineDirectory {
  static const String assetPath = 'assets/safety/helplines_v1.json';
  static const String findAHelplineUrl = 'https://findahelpline.com';

  final Map<String, CountryHelplines> _countries;
  final List<HelplineNumber> _fallbackEmergency;
  final String _fallbackUrl;

  HelplineDirectory._(
      this._countries, this._fallbackEmergency, this._fallbackUrl);

  static HelplineDirectory? _cached;

  static Future<HelplineDirectory> load({AssetBundle? bundle}) async {
    final existing = _cached;
    if (existing != null) return existing;
    final raw = await (bundle ?? rootBundle).loadString(assetPath);
    return _cached = HelplineDirectory.parse(raw);
  }

  factory HelplineDirectory.parse(String raw) {
    final root = jsonDecode(raw) as Map<String, dynamic>;
    final countriesJson = root['countries'] as Map<String, dynamic>;
    final countries = <String, CountryHelplines>{};
    countriesJson.forEach((iso, value) {
      final entry = value as Map<String, dynamic>;
      countries[iso.toUpperCase()] = CountryHelplines(
        isoCode: iso.toUpperCase(),
        country: entry['country'] as String,
        emergency: HelplineNumber.fromJson(<String, dynamic>{
          'name': 'Emergency',
          ...(entry['emergency'] as Map<String, dynamic>),
        }),
        helplines: (entry['helplines'] as List<dynamic>)
            .map((h) => HelplineNumber.fromJson(h as Map<String, dynamic>))
            .toList(growable: false),
      );
    });
    final fallback = root['fallback'] as Map<String, dynamic>;
    final fallbackEmergency = (fallback['emergency_numbers'] as List<dynamic>)
        .map((h) => HelplineNumber.fromJson(h as Map<String, dynamic>))
        .toList(growable: false);
    return HelplineDirectory._(
      countries,
      fallbackEmergency,
      (fallback['url'] as String?) ?? findAHelplineUrl,
    );
  }

  Iterable<String> get supportedIsoCodes => _countries.keys;

  CountryHelplines? countryOrNull(String? isoCode) =>
      isoCode == null ? null : _countries[isoCode.toUpperCase()];

  CountryHelplines forCountry(String? isoCode) {
    final hit = countryOrNull(isoCode);
    if (hit != null) return hit;
    return CountryHelplines(
      isoCode: (isoCode ?? '').toUpperCase(),
      country: '',
      emergency: _fallbackEmergency.first,
      helplines: _fallbackEmergency.skip(1).toList(growable: false),
      isFallback: true,
      fallbackUrl: _fallbackUrl,
    );
  }

  /// Shown when the bundled directory has not loaded yet (the first moments
  /// after opening) or could not be read, so a Support Card is never empty.
  /// 112 is the international mobile emergency number that phones route
  /// even without a SIM.
  static const CountryHelplines offlineFallback = CountryHelplines(
    isoCode: '',
    country: '',
    emergency: HelplineNumber(name: 'Emergency', display: '112', tel: '112'),
    helplines: <HelplineNumber>[],
    isFallback: true,
    fallbackUrl: findAHelplineUrl,
  );

  /// Offline "nearest government mental health centre" search. Opens the
  /// user's maps app; it needs internet to show results.
  static Uri mentalHealthCentreMapUri() => Uri.parse(
      'geo:0,0?q=${Uri.encodeQueryComponent('government mental health centre')}');
}
