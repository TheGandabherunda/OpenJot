import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';

/// What this phone can run. Read once and cached.
class DeviceCapability {
  /// Android 8 (API 26) or newer, on a 64-bit ARM CPU: the only build the
  /// on-device model library ships native code for.
  final bool supportsOpenReflect;
  final int totalRamMb;
  final int sdkInt;
  final List<String> abis;

  const DeviceCapability({
    required this.supportsOpenReflect,
    required this.totalRamMb,
    required this.sdkInt,
    required this.abis,
  });

  static const DeviceCapability unsupported = DeviceCapability(
    supportsOpenReflect: false,
    totalRamMb: 0,
    sdkInt: 0,
    abis: <String>[],
  );

  /// Pure rule, exposed for tests.
  static bool isSupported({required int sdkInt, required List<String> abis}) =>
      sdkInt >= 26 && abis.contains('arm64-v8a');

  static DeviceCapability? _cached;

  static Future<DeviceCapability> detect({DeviceInfoPlugin? plugin}) async {
    final cached = _cached;
    if (cached != null) return cached;
    if (!Platform.isAndroid) return _cached = unsupported;
    try {
      final info = await (plugin ?? DeviceInfoPlugin()).androidInfo;
      final abis = info.supportedAbis;
      return _cached = DeviceCapability(
        supportsOpenReflect:
            isSupported(sdkInt: info.version.sdkInt, abis: abis),
        totalRamMb: info.physicalRamSize,
        sdkInt: info.version.sdkInt,
        abis: abis,
      );
    } catch (_) {
      return _cached = unsupported;
    }
  }
}
