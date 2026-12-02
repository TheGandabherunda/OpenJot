import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../constants.dart';
import '../theme.dart';
import '../translations/app_translations.dart';

/// Two-segment header pill displaying [leadingLabel] and [trailingLabel] with
/// curved outer caps and subtle inner rounding matching the journal sheet header.
class SegmentedPillPair extends StatelessWidget {
  final String leadingLabel;
  final String trailingLabel;
  final VoidCallback? onLeadingTap;
  final VoidCallback? onTrailingTap;
  final Color? trailingTextColor;

  const SegmentedPillPair({
    super.key,
    required this.leadingLabel,
    required this.trailingLabel,
    this.onLeadingTap,
    this.onTrailingTap,
    this.trailingTextColor,
  });

  Widget _buildSegment({
    required AppThemeColors appThemeColors,
    required BorderRadius borderRadius,
    required VoidCallback? onTap,
    required String label,
    required TextStyle textStyle,
  }) {
    final pill = AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      height: 34.h,
      padding: EdgeInsets.symmetric(horizontal: 12.w),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: appThemeColors.grey5,
        borderRadius: borderRadius,
      ),
      child: Text(
        label,
        maxLines: 1,
        softWrap: false,
        style: textStyle,
      ),
    );

    if (onTap == null) return pill;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: pill,
    );
  }

  @override
  Widget build(BuildContext context) {
    final appThemeColors = AppTheme.colorsOf(context);
    final directionality = Directionality.of(context);
    final baseStyle = TextStyle(
      fontSize: 13.5.sp,
      fontWeight: FontWeight.w600,
      fontFamily: AppConstants.font,
      color: appThemeColors.grey10,
      decoration: TextDecoration.none,
      letterSpacing: -0.2,
    );

    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildSegment(
            appThemeColors: appThemeColors,
            borderRadius: const BorderRadiusDirectional.horizontal(
              start: Radius.circular(50),
              end: Radius.circular(6),
            ).resolve(directionality),
            onTap: onLeadingTap,
            label: leadingLabel,
            textStyle: baseStyle,
          ),
          SizedBox(width: 2.w),
          _buildSegment(
            appThemeColors: appThemeColors,
            borderRadius: const BorderRadiusDirectional.horizontal(
              start: Radius.circular(6),
              end: Radius.circular(50),
            ).resolve(directionality),
            onTap: onTrailingTap,
            label: trailingLabel,
            textStyle: trailingTextColor == null
                ? baseStyle
                : baseStyle.copyWith(color: trailingTextColor),
          ),
        ],
      ),
    );
  }
}

/// Two-segment header pill displaying the localized weekday+date (`EEEE, MMM d`)
/// and time (`jm`) in the journal sheet design.
class SegmentedDateTimePill extends StatelessWidget {
  final DateTime dateTime;
  final VoidCallback? onDateTap;
  final VoidCallback? onTimeTap;

  const SegmentedDateTimePill({
    super.key,
    required this.dateTime,
    this.onDateTap,
    this.onTimeTap,
  });

  @override
  Widget build(BuildContext context) {
    return SegmentedPillPair(
      leadingLabel: AppTranslations.formatDate(dateTime, 'EEEE, MMM d'),
      trailingLabel: AppTranslations.formatJm(dateTime),
      onLeadingTap: onDateTap,
      onTrailingTap: onTimeTap,
    );
  }
}
