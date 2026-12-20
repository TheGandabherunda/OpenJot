import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/constants.dart';
import '../../../core/theme.dart';
import '../../../utils/custom_toast.dart';

/// Semantic palette tokens resolved for Light, Dark, and Pitch Black modes.
class GroupedSettingsPalette {
  final Color sheetBackground;
  final Color cardBackground;
  final Color cardHighlight;
  final BorderSide cardBorder;
  final Color divider;
  final Color primary;
  final Color switchActiveTrack;
  final Color switchActiveThumb;
  final Color focusBorder;
  final Color primaryText;
  final Color secondaryText;
  final Color controlTrack;
  final Color controlThumb;
  final Color controlBorder;
  final Color switchInactiveTrack;
  final Color badgeFill;
  final Color badgeIcon;
  final bool isDark;
  final bool isPitchBlack;

  const GroupedSettingsPalette({
    required this.sheetBackground,
    required this.cardBackground,
    required this.cardHighlight,
    required this.cardBorder,
    required this.divider,
    required this.primary,
    required this.switchActiveTrack,
    required this.switchActiveThumb,
    required this.focusBorder,
    required this.primaryText,
    required this.secondaryText,
    required this.controlTrack,
    required this.controlThumb,
    required this.controlBorder,
    required this.switchInactiveTrack,
    required this.badgeFill,
    required this.badgeIcon,
    required this.isDark,
    required this.isPitchBlack,
  });

  factory GroupedSettingsPalette.resolve(
    BuildContext context, {
    required bool isPitchBlack,
    bool usePurpleTint = true,
  }) {
    final appColors = AppTheme.colorsOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (isDark) {
      if (isPitchBlack) {
        final neutralText = usePurpleTint ? appColors.grey10 : Colors.white;
        final neutralSecondary =
            usePurpleTint ? appColors.grey1 : const Color(0xFF8E8E8E);
        final cardBg =
            usePurpleTint ? const Color(0xFF141418) : const Color(0xFF141414);
        return GroupedSettingsPalette(
          sheetBackground: Colors.black,
          cardBackground: cardBg,
          cardHighlight: Colors.white.withValues(alpha: 0.06),
          cardBorder: BorderSide.none,
          divider: Colors.white.withValues(alpha: 0.09),
          primary: appColors.primary,
          switchActiveTrack: neutralText,
          switchActiveThumb: cardBg,
          focusBorder: const Color(0xFF0A84FF),
          primaryText: neutralText,
          secondaryText: neutralSecondary,
          controlTrack: usePurpleTint
              ? const Color(0xFF1F1F26)
              : const Color(0xFF1F1F1F),
          controlThumb: usePurpleTint
              ? const Color(0xFF34343E)
              : const Color(0xFF343434),
          controlBorder: Colors.white.withValues(alpha: 0.08),
          switchInactiveTrack: Colors.white.withValues(alpha: 0.18),
          badgeFill: usePurpleTint
              ? const Color(0xFF26262C)
              : const Color(0xFF262626),
          badgeIcon: neutralText,
          isDark: true,
          isPitchBlack: true,
        );
      }

      return GroupedSettingsPalette(
        sheetBackground: appColors.grey6,
        cardBackground: appColors.grey5,
        cardHighlight: Colors.white.withValues(alpha: 0.05),
        cardBorder: BorderSide.none,
        divider: Colors.white.withValues(alpha: 0.08),
        primary: appColors.primary,
        switchActiveTrack: appColors.grey10,
        switchActiveThumb: appColors.grey6,
        focusBorder: const Color(0xFF0A84FF),
        primaryText: appColors.grey10,
        secondaryText: appColors.grey1,
        controlTrack: appColors.grey6,
        controlThumb: appColors.grey4,
        controlBorder: Colors.white.withValues(alpha: 0.06),
        switchInactiveTrack: Colors.white.withValues(alpha: 0.16),
        badgeFill: appColors.grey4,
        badgeIcon: appColors.grey10,
        isDark: true,
        isPitchBlack: false,
      );
    }

    final lightActiveInk =
        usePurpleTint ? const Color(0xFF1C1C24) : const Color(0xFF1C1C1C);

    if (isPitchBlack) {
      return GroupedSettingsPalette(
        sheetBackground: Colors.white,
        cardBackground:
            usePurpleTint ? const Color(0xFFF3F1F8) : const Color(0xFFF2F2F2),
        cardHighlight: Colors.black.withValues(alpha: 0.04),
        cardBorder: BorderSide.none,
        divider: Colors.black.withValues(alpha: 0.08),
        primary: appColors.primary,
        switchActiveTrack: lightActiveInk,
        switchActiveThumb: Colors.white,
        focusBorder: const Color(0xFF007AFF),
        primaryText: appColors.grey10,
        secondaryText: appColors.grey1,
        controlTrack:
            usePurpleTint ? const Color(0xFFE7E4F0) : const Color(0xFFE5E5E5),
        controlThumb: Colors.white,
        controlBorder: Colors.black.withValues(alpha: 0.06),
        switchInactiveTrack:
            usePurpleTint ? const Color(0xFFC7C4D1) : const Color(0xFFC7C7C7),
        badgeFill:
            usePurpleTint ? const Color(0xFFE4E0EE) : const Color(0xFFE5E5E5),
        badgeIcon: lightActiveInk,
        isDark: false,
        isPitchBlack: true,
      );
    }

    return GroupedSettingsPalette(
      sheetBackground: appColors.grey6,
      cardBackground: appColors.grey7,
      cardHighlight: Colors.black.withValues(alpha: 0.035),
      cardBorder: BorderSide.none,
      divider: Colors.black.withValues(alpha: 0.08),
      primary: appColors.primary,
      switchActiveTrack: lightActiveInk,
      switchActiveThumb: Colors.white,
      focusBorder: const Color(0xFF007AFF),
      primaryText: appColors.grey10,
      secondaryText: appColors.grey1,
      controlTrack: appColors.grey6,
      controlThumb: appColors.grey7,
      controlBorder: Colors.black.withValues(alpha: 0.05),
      switchInactiveTrack: appColors.grey4,
      badgeFill: appColors.grey6,
      badgeIcon: lightActiveInk,
      isDark: false,
      isPitchBlack: false,
    );
  }
}

/// Inset grouped section card with rounded corners, indented RTL-aware hairline
/// dividers, and optional header/footer captions.
class GroupedSettingsSection extends StatelessWidget {
  final String? header;
  final String? footer;
  final List<Widget> children;
  final GroupedSettingsPalette palette;

  const GroupedSettingsSection({
    super.key,
    this.header,
    this.footer,
    required this.children,
    required this.palette,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(16.r);
    final spacedChildren = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      spacedChildren.add(children[i]);
      if (i < children.length - 1) {
        spacedChildren.add(
          Container(
            width: double.infinity,
            height: 0.7,
            color: palette.divider,
          ),
        );
      }
    }

    return RepaintBoundary(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (header != null && header!.isNotEmpty)
            Padding(
              padding: EdgeInsetsDirectional.fromSTEB(14.w, 0, 14.w, 7.h),
              child: Text(
                header!.toUpperCase(),
                style: TextStyle(
                  fontFamily: AppConstants.font,
                  fontSize: 12.sp,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.5,
                  color: palette.secondaryText,
                ),
              ),
            ),
          Material(
            color: palette.cardBackground,
            shape: RoundedRectangleBorder(
              borderRadius: radius,
              side: palette.cardBorder,
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: spacedChildren,
            ),
          ),
          if (footer != null && footer!.isNotEmpty)
            Padding(
              padding: EdgeInsetsDirectional.fromSTEB(14.w, 7.h, 14.w, 0),
              child: Text(
                footer!,
                style: TextStyle(
                  fontFamily: AppConstants.font,
                  fontSize: 12.5.sp,
                  height: 1.35,
                  fontWeight: FontWeight.w400,
                  letterSpacing: -0.1,
                  color: palette.secondaryText,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Rounded square icon badge (`30w x 30w`) with white centered glyph.
class GroupedSettingsIconBadge extends StatelessWidget {
  final IconData icon;
  final Widget? iconWidget;
  final Color color;
  final Color iconColor;
  final BorderSide borderSide;

  const GroupedSettingsIconBadge({
    super.key,
    required this.icon,
    this.iconWidget,
    required this.color,
    this.iconColor = Colors.white,
    this.borderSide = BorderSide.none,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 30.w,
      height: 30.w,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(8.r),
        border: borderSide == BorderSide.none
            ? null
            : Border.fromBorderSide(borderSide),
      ),
      child: iconWidget ??
          Icon(
            icon,
            color: iconColor,
            size: 17.sp,
          ),
    );
  }
}

/// Uniform RTL-safe trailing disclosure chevron.
class GroupedSettingsChevron extends StatelessWidget {
  final GroupedSettingsPalette palette;

  const GroupedSettingsChevron({super.key, required this.palette});

  @override
  Widget build(BuildContext context) {
    return Icon(
      Icons.arrow_forward_ios_rounded,
      size: 14.sp,
      color: palette.secondaryText.withValues(alpha: 0.72),
    );
  }
}

/// Standard grouped Settings list row with leading icon badge and optional detail/chevron.
class GroupedSettingsRow extends StatelessWidget {
  final String title;
  final Widget? titleBadge;
  final String? subtitle;
  final IconData icon;
  final Widget? iconWidget;
  final Color? iconBadgeColor;
  final Color? iconBadgeIconColor;
  final BorderSide iconBadgeBorder;
  final GroupedSettingsPalette palette;
  final Widget? trailing;
  final bool showChevron;
  final VoidCallback? onTap;

  const GroupedSettingsRow({
    super.key,
    required this.title,
    this.titleBadge,
    this.subtitle,
    required this.icon,
    this.iconWidget,
    this.iconBadgeColor,
    this.iconBadgeIconColor,
    this.iconBadgeBorder = BorderSide.none,
    required this.palette,
    this.trailing,
    this.showChevron = true,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final rowContent = ConstrainedBox(
      constraints: BoxConstraints(minHeight: 50.h),
      child: Padding(
        padding: EdgeInsetsDirectional.fromSTEB(14.w, 10.h, 14.w, 10.h),
        child: Row(
          children: [
            GroupedSettingsIconBadge(
              icon: icon,
              iconWidget: iconWidget,
              color: iconBadgeColor ?? palette.badgeFill,
              iconColor: iconBadgeIconColor ?? palette.badgeIcon,
              borderSide: iconBadgeBorder,
            ),
            SizedBox(width: 14.w),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (titleBadge == null)
                    Text(
                      title,
                      style: TextStyle(
                        fontFamily: AppConstants.font,
                        fontSize: 15.5.sp,
                        fontWeight: FontWeight.w500,
                        letterSpacing: -0.25,
                        color: palette.primaryText,
                      ),
                    )
                  else
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: AppConstants.font,
                              fontSize: 15.5.sp,
                              fontWeight: FontWeight.w500,
                              letterSpacing: -0.25,
                              color: palette.primaryText,
                            ),
                          ),
                        ),
                        SizedBox(width: 7.w),
                        titleBadge!,
                      ],
                    ),
                  if (subtitle != null && subtitle!.isNotEmpty) ...[
                    SizedBox(height: 2.h),
                    Text(
                      subtitle!,
                      style: TextStyle(
                        fontFamily: AppConstants.font,
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w400,
                        letterSpacing: -0.1,
                        color: palette.secondaryText,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (trailing != null) ...[
              SizedBox(width: 10.w),
              trailing!,
            ],
            if (showChevron) ...[
              SizedBox(width: 6.w),
              GroupedSettingsChevron(palette: palette),
            ],
          ],
        ),
      ),
    );

    if (onTap == null) return rowContent;

    return InkWell(
      onTap: onTap,
      splashColor: palette.cardHighlight,
      highlightColor: palette.cardHighlight,
      child: rowContent,
    );
  }
}

/// Settings toggle row featuring a scaled `CupertinoSwitch` trailing control.
class GroupedSettingsToggleRow extends StatelessWidget {
  final String title;
  final String? subtitle;
  final IconData icon;
  final Widget? iconWidget;
  final Color? iconBadgeColor;
  final Color? iconBadgeIconColor;
  final BorderSide iconBadgeBorder;
  final GroupedSettingsPalette palette;
  final bool value;
  final ValueChanged<bool> onChanged;

  const GroupedSettingsToggleRow({
    super.key,
    required this.title,
    this.subtitle,
    required this.icon,
    this.iconWidget,
    this.iconBadgeColor,
    this.iconBadgeIconColor,
    this.iconBadgeBorder = BorderSide.none,
    required this.palette,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return GroupedSettingsRow(
      title: title,
      subtitle: subtitle,
      icon: icon,
      iconWidget: iconWidget,
      iconBadgeColor: iconBadgeColor ?? palette.badgeFill,
      iconBadgeIconColor: iconBadgeIconColor ?? palette.badgeIcon,
      iconBadgeBorder: iconBadgeBorder,
      palette: palette,
      showChevron: false,
      onTap: () {
        HapticFeedback.selectionClick();
        onChanged(!value);
      },
      trailing: Transform.scale(
        scale: 0.86,
        alignment: AlignmentDirectional.centerEnd,
        child: CupertinoSwitch(
          value: value,
          activeTrackColor: palette.switchActiveTrack,
          inactiveTrackColor: palette.switchInactiveTrack,
          thumbColor: value ? palette.switchActiveThumb : Colors.white,
          onChanged: (next) {
            HapticFeedback.selectionClick();
            onChanged(next);
          },
        ),
      ),
    );
  }
}

/// Inset Settings tile embedding a sliding segmented control and optional
/// animated inline expansion section directly inside the tile itself.
class GroupedSettingsSegmentedTile<T extends Object> extends StatelessWidget {
  final String title;
  final String? valueLabel;
  final IconData icon;
  final Color? iconBadgeColor;
  final Color? iconBadgeIconColor;
  final GroupedSettingsPalette palette;
  final T groupValue;
  final Map<T, String> options;
  final ValueChanged<T> onChanged;
  final Widget? expandedBody;

  const GroupedSettingsSegmentedTile({
    super.key,
    required this.title,
    this.valueLabel,
    required this.icon,
    this.iconBadgeColor,
    this.iconBadgeIconColor,
    required this.palette,
    required this.groupValue,
    required this.options,
    required this.onChanged,
    this.expandedBody,
  });

  @override
  Widget build(BuildContext context) {
    final segmentChildren = <T, Widget>{
      for (final entry in options.entries)
        entry.key: Padding(
          padding: EdgeInsets.symmetric(horizontal: 6.w, vertical: 6.h),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              entry.value,
              maxLines: 1,
              style: TextStyle(
                fontFamily: AppConstants.font,
                fontSize: 13.sp,
                fontWeight:
                    entry.key == groupValue ? FontWeight.w600 : FontWeight.w500,
                letterSpacing: -0.2,
                color: entry.key == groupValue
                    ? palette.primaryText
                    : palette.secondaryText,
              ),
            ),
          ),
        ),
    };

    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(14.w, 12.h, 14.w, 13.h),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              GroupedSettingsIconBadge(
                icon: icon,
                color: iconBadgeColor ?? palette.badgeFill,
                iconColor: iconBadgeIconColor ?? palette.badgeIcon,
              ),
              SizedBox(width: 14.w),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontFamily: AppConstants.font,
                    fontSize: 15.5.sp,
                    fontWeight: FontWeight.w500,
                    letterSpacing: -0.25,
                    color: palette.primaryText,
                  ),
                ),
              ),
              if (valueLabel != null && valueLabel!.isNotEmpty) ...[
                SizedBox(width: 8.w),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: 0.30.sw,
                  ),
                  child: Text(
                    valueLabel!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: TextStyle(
                      fontFamily: AppConstants.font,
                      fontSize: 13.5.sp,
                      fontWeight: FontWeight.w500,
                      letterSpacing: -0.2,
                      color: palette.secondaryText,
                    ),
                  ),
                ),
              ],
            ],
          ),
          SizedBox(height: 11.h),
          SizedBox(
            width: double.infinity,
            child: CupertinoSlidingSegmentedControl<T>(
              backgroundColor: palette.controlTrack,
              thumbColor: palette.controlThumb,
              groupValue: groupValue,
              onValueChanged: (value) {
                if (value != null && value != groupValue) {
                  HapticFeedback.selectionClick();
                  onChanged(value);
                }
              },
              children: segmentChildren,
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: expandedBody ?? const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}

/// Shared sub-page scaffold matching Settings' grouped surface, circular back
/// button, and centered title across Info & Legal screens.
class SettingsDetailScaffold extends StatelessWidget {
  final String title;
  final GroupedSettingsPalette palette;
  final List<Widget> children;

  const SettingsDetailScaffold({
    super.key,
    required this.title,
    required this.palette,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: palette.sheetBackground,
      appBar: AppBar(
        backgroundColor: palette.sheetBackground,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        centerTitle: true,
        leading: Padding(
          padding: EdgeInsets.all(8.w),
          child: Container(
            decoration: BoxDecoration(
              color: palette.badgeFill,
              shape: BoxShape.circle,
            ),
            child: IconButton(
              padding: EdgeInsets.zero,
              icon: Icon(
                Icons.arrow_back_rounded,
                size: 20.sp,
                color: palette.primaryText,
              ),
              onPressed: () {
                HapticFeedback.lightImpact();
                Navigator.of(context).pop();
              },
            ),
          ),
        ),
        title: Text(
          title,
          style: TextStyle(
            fontFamily: AppConstants.font,
            letterSpacing: -0.2,
            fontSize: 17.sp,
            color: palette.primaryText,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: EdgeInsets.fromLTRB(16.w, 12.h, 16.w, 28.h),
          children: children,
        ),
      ),
    );
  }
}

/// Clean rounded card for grouped informational and legal sections.
class SettingsInfoCard extends StatelessWidget {
  final GroupedSettingsPalette palette;
  final String? title;
  final IconData? icon;
  final Widget? iconWidget;
  final String? body;
  final Widget? child;

  const SettingsInfoCard({
    super.key,
    required this.palette,
    this.title,
    this.icon,
    this.iconWidget,
    this.body,
    this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(16.w),
      decoration: BoxDecoration(
        color: palette.cardBackground,
        borderRadius: BorderRadius.circular(16.r),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null && title!.isNotEmpty) ...[
            Row(
              children: [
                if (icon != null || iconWidget != null) ...[
                  GroupedSettingsIconBadge(
                    icon: icon ?? Icons.info_outline_rounded,
                    iconWidget: iconWidget,
                    color: palette.badgeFill,
                    iconColor: palette.badgeIcon,
                  ),
                  SizedBox(width: 12.w),
                ],
                Expanded(
                  child: Text(
                    title!,
                    style: TextStyle(
                      fontFamily: AppConstants.font,
                      letterSpacing: -0.25,
                      fontSize: 16.5.sp,
                      fontWeight: FontWeight.w600,
                      color: palette.primaryText,
                    ),
                  ),
                ),
              ],
            ),
            if (body != null || child != null) SizedBox(height: 10.h),
          ],
          if (body != null && body!.isNotEmpty)
            Text(
              body!,
              style: TextStyle(
                fontFamily: AppConstants.font,
                letterSpacing: -0.15,
                fontSize: 14.5.sp,
                height: 1.5,
                color: palette.secondaryText,
              ),
            ),
          if (child != null) child!,
        ],
      ),
    );
  }
}

/// Launches an external [url] safely, showing a themed toast if it fails.
Future<void> launchSettingsUrl(
  String url, {
  required GroupedSettingsPalette palette,
}) async {
  final uri = Uri.parse(url);
  try {
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.platformDefault);
      return;
    }
  } catch (_) {
    // Handled via toast below.
  }
  CustomToast.showToast(
    AppConstants.couldNotLaunchUrl.tr,
    backgroundColor: palette.cardBackground,
    textColor: palette.primaryText,
  );
}
