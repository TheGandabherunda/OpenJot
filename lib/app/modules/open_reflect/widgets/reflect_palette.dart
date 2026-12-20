import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';

import '../../../core/services/hive_service.dart';
import '../../../core/theme.dart';

/// Every colour and text style OpenReflect uses, resolved directly from OpenJot's
/// [AppThemeColors] (`grey1`–`grey10`, `primary`, `onPrimary`, `error`) so light,
/// dark, pitch-black, and purple-tint modes stay faithful to the rest of the app.
class ReflectPalette {
  static const Color modalTransparent = Color(0x00000000);

  final AppThemeColors colors;
  final ColorScheme scheme;
  final TextTheme text;
  final bool isDark;
  final bool isPitchBlack;

  const ReflectPalette._({
    required this.colors,
    required this.scheme,
    required this.text,
    required this.isDark,
    required this.isPitchBlack,
  });

  static ReflectPalette of(BuildContext context) {
    final hive = Get.isRegistered<HiveService>() ? Get.find<HiveService>() : null;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isPitchBlack = _read(() => hive?.pitchBlack) ?? false;
    final usePurpleTint = _read(() => hive?.purpleTint) ?? true;
    final colors = theme.extension<AppThemeColors>() ??
        (isDark
                ? AppTheme.darkTheme(
                    isPitchBlack: isPitchBlack,
                    usePurpleTint: usePurpleTint,
                  )
                : AppTheme.lightTheme(
                    isPitchBlack: isPitchBlack,
                    usePurpleTint: usePurpleTint,
                  ))
            .extension<AppThemeColors>()!;
    return ReflectPalette._(
      colors: colors,
      scheme: theme.colorScheme,
      text: theme.textTheme,
      isDark: isDark,
      isPitchBlack: isPitchBlack,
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
  Color get background => isPitchBlack ? colors.grey7 : colors.grey6;
  Color get canvas => isDark
      ? Color.lerp(background, raised, 0.42)!
      : (isPitchBlack ? colors.grey6 : colors.grey7);
  Color get raised =>
      isDark && isPitchBlack ? colors.grey6 : colors.grey5;
  Color get control => isDark && isPitchBlack ? colors.grey5 : colors.grey6;
  Color get badgeFill => isDark
      ? (isPitchBlack ? colors.grey5 : colors.grey4)
      : colors.grey4;
  Color get inputBackground => isDark ? raised : colors.grey4;
  Color get chipFill => isDark ? badgeFill : colors.grey6;
  Color get highlight => colors.grey10.withValues(alpha: 0.05);
  Color get divider => colors.grey10.withValues(alpha: isDark ? 0.09 : 0.09);
  BorderSide get hairline => BorderSide(color: divider);
  Color get transparent => const Color(0x00000000);
  Color get scrim => scheme.scrim.withValues(alpha: 0.32);
  Color get drawerScrim => scheme.scrim.withValues(alpha: isDark ? 0.56 : 0.34);
  Color get replyBubble => raised;
  Color get userBubble =>
      isDark ? Color.lerp(badgeFill, accent, 0.14)! : accent;
  Color get userBubbleText => isDark ? textPrimary : onAccent;

  // Content
  Color get textPrimary => colors.grey10;
  Color get textSecondary => colors.grey1;
  Color get icon => colors.grey10;
  Color get iconMuted => colors.grey1;
  Color get accent => colors.primary;
  Color get onAccent => colors.onPrimary;
  Color get surfaceActionBg => colors.grey10;
  Color get surfaceActionFg => background;
  Color get error => colors.error;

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

/// Hosts a modal bottom sheet surface inside `showModalBottomSheet`'s builder
/// with `backgroundColor: Colors.transparent` so the sheet background updates
/// dynamically if the phone or app theme changes while the modal is open.
class ReflectModalSurface extends StatelessWidget {
  final Color Function(ReflectPalette palette)? colorBuilder;
  final Color Function(BuildContext context)? contextColorBuilder;
  final ShapeBorder? shape;
  final Widget child;

  const ReflectModalSurface({
    super.key,
    this.colorBuilder,
    this.contextColorBuilder,
    this.shape,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final bg = contextColorBuilder != null
        ? contextColorBuilder!(context)
        : (colorBuilder ?? (p) => p.background)(ReflectPalette.of(context));
    return Material(
      color: bg,
      shape: shape,
      clipBehavior: shape != null ? Clip.antiAlias : Clip.none,
      child: child,
    );
  }
}
