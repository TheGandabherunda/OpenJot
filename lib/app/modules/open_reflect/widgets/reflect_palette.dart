import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';

import '../../../core/services/hive_service.dart';
import '../../settings/widgets/grouped_settings_components.dart';

/// Every colour and text style OpenReflect uses, taken from the app theme.
///
/// Surfaces come from [GroupedSettingsPalette] (the same palette the
/// Settings sheet uses, so pitch-black and the purple tint behave the same).
/// Accent, error and text styles come from `Theme.of(context)`: font family
/// and weights from the app's TextTheme, sizes on the app's screen scale.
/// No widget in OpenReflect hardcodes a colour.
class ReflectPalette {
  final GroupedSettingsPalette sheet;
  final ColorScheme scheme;
  final TextTheme text;

  const ReflectPalette._(this.sheet, this.scheme, this.text);

  static ReflectPalette of(BuildContext context) {
    final hive = Get.isRegistered<HiveService>() ? Get.find<HiveService>() : null;
    final theme = Theme.of(context);
    return ReflectPalette._(
      GroupedSettingsPalette.resolve(
        context,
        isPitchBlack: _read(() => hive?.pitchBlack) ?? false,
        usePurpleTint: _read(() => hive?.purpleTint) ?? true,
      ),
      theme.colorScheme,
      theme.textTheme,
    );
  }

  /// Settings can be unreadable for a moment (box reopening after a restore).
  static bool? _read(bool? Function() read) {
    try {
      return read();
    } catch (_) {
      return null;
    }
  }

  // Surfaces
  Color get background => sheet.sheetBackground;
  Color get raised => sheet.cardBackground;
  Color get control => sheet.controlTrack;
  Color get divider => sheet.divider;
  BorderSide get hairline => BorderSide(color: sheet.divider);
  Color get scrim => scheme.scrim.withValues(alpha: 0.32);

  // Content
  Color get textPrimary => sheet.primaryText;
  Color get textSecondary => sheet.secondaryText;
  Color get icon => sheet.primaryText;
  Color get iconMuted => sheet.secondaryText;
  Color get accent => scheme.primary;
  Color get onAccent => scheme.onPrimary;
  Color get error => scheme.error;

  // Text styles
  TextStyle get title => (text.titleMedium ?? const TextStyle()).copyWith(
      color: textPrimary, fontSize: 17.sp, fontWeight: FontWeight.w600, height: 1.25);
  TextStyle get heading => (text.titleLarge ?? const TextStyle()).copyWith(
      color: textPrimary, fontSize: 20.sp, fontWeight: FontWeight.w600, height: 1.25);
  TextStyle get body => (text.bodyLarge ?? const TextStyle())
      .copyWith(color: textPrimary, fontSize: 15.sp, height: 1.45);
  TextStyle get bodySecondary => (text.bodyMedium ?? const TextStyle())
      .copyWith(color: textSecondary, fontSize: 14.sp, height: 1.4);
  TextStyle get caption => (text.bodySmall ?? const TextStyle())
      .copyWith(color: textSecondary, fontSize: 12.5.sp, height: 1.35);
  TextStyle get label => (text.labelLarge ?? const TextStyle()).copyWith(
      color: textPrimary, fontSize: 14.5.sp, fontWeight: FontWeight.w600, height: 1.3);
}
