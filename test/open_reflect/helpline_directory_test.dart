import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_jot/app/core/services/open_reflect/crisis_dialer.dart';
import 'package:open_jot/app/core/services/open_reflect/helpline_directory.dart';
import 'package:open_jot/app/core/services/open_reflect/region_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late HelplineDirectory dir;
  setUpAll(() {
    dir = HelplineDirectory.parse(
        File(HelplineDirectory.assetPath).readAsStringSync());
  });

  test('India leads with Tele-MANAS 14416 and the toll-free alternate', () {
    final india = dir.forCountry('in');
    expect(india.isFallback, isFalse);
    expect(india.helplines.first.display, '14416');
    expect(india.helplines.first.tel, 'tel:14416');
    expect(india.helplines.first.gov, isTrue);
    expect(india.helplines[1].tel, 'tel:18008914416');
    expect(india.emergency.tel, 'tel:112');
  });

  test('every number is a clean dialable tel: URI', () {
    final telRe = RegExp(r'^tel:[0-9]+$');
    expect(dir.supportedIsoCodes.length, 26);
    for (final iso in dir.supportedIsoCodes) {
      final c = dir.forCountry(iso);
      expect(c.emergency.tel, matches(telRe), reason: iso);
      expect(c.helplines, isNotEmpty, reason: iso);
      for (final h in c.helplines) {
        expect(h.tel, matches(telRe), reason: '$iso ${h.name}');
        expect(h.display, isNotEmpty);
      }
    }
  });

  test('unknown or missing country falls back to the global directory', () {
    for (final iso in <String?>['XX', null, '']) {
      final f = dir.forCountry(iso);
      expect(f.isFallback, isTrue);
      expect(f.emergency.tel, 'tel:112');
      expect(f.fallbackUrl, 'https://findahelpline.com');
    }
  });

  test('asset is declared in pubspec and small', () {
    expect(File('pubspec.yaml').readAsStringSync(),
        contains('assets/safety/helplines_v1.json'));
    expect(File(HelplineDirectory.assetPath).lengthSync(), lessThan(20 * 1024));
  });

  group('region resolution', () {
    test('manual override wins', () {
      expect(
          RegionService.resolve(
              manualOverride: 'gb', networkIso: 'in', simIso: 'us', localeIso: 'US'),
          'GB');
    });
    test('network, then SIM, then locale', () {
      expect(RegionService.resolve(networkIso: 'in', simIso: 'us'), 'IN');
      expect(RegionService.resolve(networkIso: '', simIso: 'us'), 'US');
      expect(RegionService.resolve(localeIso: 'IN'), 'IN');
    });
    test('garbage is ignored, unknown is null', () {
      expect(RegionService.resolve(networkIso: '310', simIso: ' '), isNull);
    });
    test('detect works without the Android channel', () async {
      expect(await RegionService.detect(manualOverride: 'IN'), 'IN');
    });
  });

  group('dialer', () {
    test('tel URI normalisation', () {
      expect(CrisisDialer.telUriFor('+91 98450-12345'), 'tel:+919845012345');
      expect(CrisisDialer.telUriFor('1-800-891-4416'), 'tel:18008914416');
      expect(CrisisDialer.telUriFor('abc'), isNull);
    });

    test('launches the dialer', () async {
      Uri? launched;
      final ok = await CrisisDialer.dial('tel:14416', '14416',
          launcher: (u) async {
        launched = u;
        return true;
      });
      expect(ok, isTrue);
      expect(launched.toString(), 'tel:14416');
    });

    test('copies the number when no dialer exists', () async {
      String? copied;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      });
      final ok = await CrisisDialer.dial('tel:14416', '14416',
          launcher: (_) async => throw PlatformException(code: 'no_dialer'));
      expect(ok, isFalse);
      expect(copied, '14416');
    });

    test('refuses malformed tel URIs and copies instead', () async {
      var called = false;
      final ok = await CrisisDialer.dial('javascript:alert(1)', '14416',
          launcher: (_) async {
        called = true;
        return true;
      });
      expect(ok, isFalse);
      expect(called, isFalse);
    });
  });
}
