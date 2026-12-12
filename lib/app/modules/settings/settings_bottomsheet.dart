import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';
import 'package:modal_bottom_sheet/modal_bottom_sheet.dart';
import 'package:open_jot/app/core/constants.dart';
import 'package:open_jot/app/core/open_reflect_strings.dart';
import 'package:open_jot/app/core/translations/app_translations.dart';
import 'package:open_jot/app/modules/settings/about_screen.dart';
import 'package:open_jot/app/modules/settings/language_bottomsheet.dart';
import 'package:open_jot/app/modules/settings/settings_controller.dart';
import 'package:open_jot/app/modules/settings/terms_and_conditions_screen.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../core/theme.dart';
import '../../utils/mood_helper.dart';
import 'exclude_entries_bottomsheet.dart';
import 'mood_colors_bottomsheet.dart';
import 'privacy_policy_screen.dart';
import 'reminders_bottomsheet.dart';
import 'widgets/grouped_settings_components.dart';
import 'widgets/auto_delete_drafts_tile.dart';

class SettingsBottomSheet extends StatefulWidget {
  const SettingsBottomSheet({super.key});

  @override
  State<SettingsBottomSheet> createState() => _SettingsBottomSheetState();
}

class _SettingsBottomSheetState extends State<SettingsBottomSheet> {
  final SettingsScreenController controller =
      Get.put(SettingsScreenController());
  String _appVersion = AppConstants.loading.tr;
  final ValueNotifier<int> _moodDotsRevision = ValueNotifier<int>(0);

  @override
  void initState() {
    super.initState();
    _getAppVersion();
  }

  @override
  void dispose() {
    _moodDotsRevision.dispose();
    super.dispose();
  }

  Future<void> _getAppVersion() async {
    try {
      final packageInfo = await PackageInfo.fromPlatform();
      if (!mounted) return;
      setState(() {
        _appVersion = packageInfo.version;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _appVersion = '1.0.0';
      });
    }
  }

  void _showImportOptionsBottomSheet() {
    final appThemeColors = AppTheme.colorsOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isPitchBlack = controller.pitchBlack.value;
    final palette = GroupedSettingsPalette.resolve(
      context,
      isPitchBlack: isPitchBlack,
      usePurpleTint: controller.purpleTint.value,
    );

    showCupertinoModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      expand: true,
      builder: (context) => SafeArea(
        bottom: false,
        child: Scaffold(
          backgroundColor: palette.sheetBackground,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            elevation: 0,
            scrolledUnderElevation: 0,
            surfaceTintColor: Colors.transparent,
            centerTitle: true,
            leading: _buildCircularCloseButton(
              palette: palette,
              onPressed: () => Navigator.of(context).pop(),
            ),
            title: Text(
              AppConstants.importFromAnotherApp.tr,
              style: TextStyle(
                color: palette.primaryText,
                fontSize: 17.sp,
                fontWeight: FontWeight.w600,
                fontFamily: AppConstants.font,
                letterSpacing: -0.2,
              ),
            ),
          ),
          body: Padding(
            padding: EdgeInsets.symmetric(vertical: 20.h, horizontal: 20.w),
            child: Column(
              children: <Widget>[
                GridView.count(
                  shrinkWrap: true,
                  crossAxisCount: 3,
                  mainAxisSpacing: 16.h,
                  crossAxisSpacing: 16.w,
                  physics: const NeverScrollableScrollPhysics(),
                  children: [
                    _buildImportGridItem(
                      title: 'Daily You',
                      icon: Icons.folder_zip_rounded,
                      palette: palette,
                      isDark: isDark,
                      onTap: () {
                        Navigator.pop(context);
                        controller.importFromDailyYou();
                      },
                    ),
                    _buildImportGridItem(
                      title: AppConstants.askSupport.tr,
                      icon: Icons.contact_support_rounded,
                      palette: palette,
                      isDark: isDark,
                      onTap: () {
                        Navigator.pop(context);
                        controller.launchURL(
                          'https://github.com/TheGandabherunda/OpenJot/discussions/15',
                        );
                      },
                    ),
                  ],
                ),
                const Spacer(),
                Container(
                  padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 24.h),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.info_outline,
                        color: appThemeColors.primary.withValues(alpha: 0.7),
                        size: 20.w,
                      ),
                      SizedBox(width: 12.w),
                      Expanded(
                        child: Text(
                          AppConstants.importSupportNote.tr,
                          style: TextStyle(
                            fontSize: 13.sp,
                            color: palette.secondaryText,
                            height: 1.4,
                            fontFamily: AppConstants.font,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildImportGridItem({
    required String title,
    IconData? icon,
    required GroupedSettingsPalette palette,
    required bool isDark,
    VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18.r),
      child: Container(
        decoration: BoxDecoration(
          color: palette.cardBackground,
          borderRadius: BorderRadius.circular(18.r),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: EdgeInsets.all(12.w),
              decoration: BoxDecoration(
                color: palette.controlTrack,
                shape: BoxShape.circle,
              ),
              child: Icon(
                icon ?? Icons.help_outline,
                color: palette.primaryText,
                size: 30.w,
              ),
            ),
            SizedBox(height: 8.h),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.sp,
                color: palette.primaryText,
                fontWeight: FontWeight.w500,
                fontFamily: AppConstants.font,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCircularCloseButton({
    required GroupedSettingsPalette palette,
    required VoidCallback onPressed,
  }) {
    return Padding(
      padding: EdgeInsets.all(8.w),
      child: Container(
        decoration: BoxDecoration(
          color: palette.badgeFill,
          shape: BoxShape.circle,
        ),
        child: IconButton(
          padding: EdgeInsets.zero,
          icon: Icon(
            Icons.close_rounded,
            color: palette.primaryText,
            size: 20.sp,
          ),
          onPressed: onPressed,
        ),
      ),
    );
  }

  String _themeLabel(String code) {
    switch (code) {
      case AppConstants.themeLight:
        return AppConstants.themeLight.tr;
      case AppConstants.themeDark:
        return AppConstants.themeDark.tr;
      default:
        return AppConstants.themeSystem.tr;
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomSafe = MediaQuery.viewPaddingOf(context).bottom;

    return Obx(() {
      final isPitchBlack = controller.pitchBlack.value;
      final usePurpleTint = controller.purpleTint.value;
      final palette = GroupedSettingsPalette.resolve(
        context,
        isPitchBlack: isPitchBlack,
        usePurpleTint: usePurpleTint,
      );

      return Material(
        color: palette.sheetBackground,
        child: Scaffold(
          backgroundColor: palette.sheetBackground,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            elevation: 0,
            scrolledUnderElevation: 0,
            surfaceTintColor: Colors.transparent,
            centerTitle: true,
            leading: _buildCircularCloseButton(
              palette: palette,
              onPressed: () {
                HapticFeedback.lightImpact();
                Navigator.of(context).pop();
              },
            ),
            title: Text(
              AppConstants.settings.tr,
              style: TextStyle(
                color: palette.primaryText,
                fontSize: 17.sp,
                fontWeight: FontWeight.w600,
                fontFamily: AppConstants.font,
                letterSpacing: -0.2,
              ),
            ),
          ),
          body: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.fromLTRB(16.w, 12.h, 16.w, bottomSafe + 28.h),
            children: [
              // 1. Reminders & Memories
              Obx(
                () => GroupedSettingsSection(
                  palette: palette,
                  children: [
                    GroupedSettingsRow(
                      title: AppConstants.dailyReminder.tr,
                      icon: Icons.notifications_rounded,
                      palette: palette,
                      trailing: controller.reminderTimes.isNotEmpty
                          ? Container(
                              padding: EdgeInsets.symmetric(
                                horizontal: 9.w,
                                vertical: 3.h,
                              ),
                              decoration: BoxDecoration(
                                color: palette.badgeFill,
                                borderRadius: BorderRadius.circular(20.r),
                              ),
                              child: Text(
                                '${controller.reminderTimes.length}',
                                style: TextStyle(
                                  color: palette.primaryText,
                                  fontSize: 13.5.sp,
                                  fontWeight: FontWeight.w600,
                                  fontFamily: AppConstants.font,
                                ),
                              ),
                            )
                          : null,
                      onTap: () async {
                        final hasPermission = await controller
                            .checkAndRequestNotificationPermissions();
                        if (hasPermission && context.mounted) {
                          showCupertinoModalBottomSheet(
                            context: context,
                            expand: true,
                            backgroundColor: Colors.transparent,
                            builder: (context) => const SafeArea(
                              bottom: false,
                              child: RemindersBottomSheet(),
                            ),
                          );
                        }
                      },
                    ),
                    GroupedSettingsToggleRow(
                      title: AppConstants.onThisDay.tr,
                      icon: Icons.history_rounded,
                      palette: palette,
                      value: controller.onThisDay.value,
                      onChanged: controller.toggleOnThisDay,
                    ),
                    if (controller.onThisDay.value)
                      GroupedSettingsRow(
                        title: AppConstants.excludeEntries.tr,
                        icon: Icons.notifications_off_rounded,
                        palette: palette,
                        onTap: () {
                          showCupertinoModalBottomSheet(
                            context: context,
                            expand: true,
                            backgroundColor: Colors.transparent,
                            builder: (context) => SafeArea(
                              bottom: false,
                              child: ExcludeEntriesBottomSheet(
                                initialExcludedIds:
                                    controller.excludedOnThisDayEntries,
                                onSave: controller.updateExcludedEntries,
                              ),
                            ),
                          );
                        },
                      ),
                  ],
                ),
              ),
              SizedBox(height: 22.h),

              // 2. Drafts (Inline Auto-delete Management)
              Obx(
                () => GroupedSettingsSection(
                  palette: palette,
                  children: [
                    AutoDeleteDraftsTile(
                      days: controller.autoDeleteDraftsDays.value,
                      palette: palette,
                      onDaysChanged: (days, {debounceReload = false}) {
                        controller.setAutoDeleteDrafts(
                          days,
                          showToast: false,
                          debounceReload: debounceReload,
                        );
                      },
                    ),
                  ],
                ),
              ),
              SizedBox(height: 22.h),

              // 3. Encryption & Lock
              Obx(
                () => GroupedSettingsSection(
                  palette: palette,
                  children: [
                    GroupedSettingsToggleRow(
                      title: AppConstants.databaseEncryption.tr,
                      subtitle: AppConstants.databaseEncryptionDesc.tr,
                      icon: Icons.enhanced_encryption_rounded,
                      palette: palette,
                      value: controller.dbEncryption.value,
                      onChanged: controller.toggleDatabaseEncryption,
                    ),
                    if (controller.dbEncryption.value) ...[
                      GroupedSettingsRow(
                        title: AppConstants.changeMasterPassword.tr,
                        icon: Icons.password_rounded,
                        palette: palette,
                        onTap: controller.changeMasterPassword,
                      ),
                      if (controller.canUseBiometrics.value)
                        GroupedSettingsToggleRow(
                          title: AppConstants.biometricUnlock.tr,
                          icon: Icons.fingerprint_rounded,
                          palette: palette,
                          value: controller.biometricUnlock.value,
                          onChanged: controller.toggleBiometricUnlock,
                        ),
                    ] else ...[
                      GroupedSettingsToggleRow(
                        title: AppConstants.appLock.tr,
                        icon: Icons.lock_rounded,
                        palette: palette,
                        value: controller.appLock.value,
                        onChanged: controller.toggleAppLock,
                      ),
                      if (controller.appLock.value)
                        GroupedSettingsRow(
                          title: AppConstants.changePin.tr,
                          icon: Icons.password_rounded,
                          palette: palette,
                          onTap: controller.changePin,
                        ),
                    ],
                  ],
                ),
              ),
              SizedBox(height: 22.h),

              // 4. Stats
              Obx(
                () => GroupedSettingsSection(
                  palette: palette,
                  children: [
                    GroupedSettingsToggleRow(
                      title: AppConstants.hideHomeStats.tr,
                      icon: Icons.visibility_off_rounded,
                      palette: palette,
                      value: controller.hideHomeStats.value,
                      onChanged: controller.toggleHideHomeStats,
                    ),
                    GroupedSettingsToggleRow(
                      title: AppConstants.hideInsightsStats.tr,
                      icon: Icons.insights_rounded,
                      palette: palette,
                      value: controller.hideInsightsStats.value,
                      onChanged: controller.toggleHideInsightsStats,
                    ),
                  ],
                ),
              ),
              SizedBox(height: 22.h),

              // OpenReflect: the only OpenReflect control in main Settings.
              Obx(
                () => GroupedSettingsSection(
                  palette: palette,
                  children: [
                    GroupedSettingsToggleRow(
                      title: ReflectStrings.enableOpenReflect.tr,
                      subtitle: controller.openReflectSupported.value
                          ? ReflectStrings.enableOpenReflectSubtitle.tr
                          : ReflectStrings.openReflectUnsupported.tr,
                      icon: Icons.self_improvement_rounded,
                      palette: palette,
                      value: controller.openReflectEnabled.value,
                      onChanged: controller.openReflectSupported.value
                          ? controller.toggleOpenReflect
                          : (_) {},
                    ),
                  ],
                ),
              ),
              SizedBox(height: 22.h),

              // 5. Appearance & Language
              Obx(
                () => GroupedSettingsSection(
                  palette: palette,
                  children: [
                    GroupedSettingsSegmentedTile<String>(
                      title: AppConstants.theme.tr,
                      valueLabel: _themeLabel(controller.theme.value),
                      icon: Icons.brightness_6_rounded,
                      palette: palette,
                      groupValue: controller.theme.value,
                      options: {
                        AppConstants.themeSystem: AppConstants.themeSystem.tr,
                        AppConstants.themeLight: AppConstants.themeLight.tr,
                        AppConstants.themeDark: AppConstants.themeDark.tr,
                      },
                      onChanged: (value) {
                        controller.changeTheme(value, showToast: false);
                      },
                    ),
                    GroupedSettingsRow(
                      title: AppConstants.moodColors.tr,
                      icon: Icons.palette_rounded,
                      palette: palette,
                      trailing: ValueListenableBuilder<int>(
                        valueListenable: _moodDotsRevision,
                        builder: (context, _, __) => Row(
                          mainAxisSize: MainAxisSize.min,
                          children: List.generate(
                            MoodHelper.palettes.length,
                            (i) => Container(
                              margin: EdgeInsetsDirectional.only(end: 3.w),
                              width: 8.w,
                              height: 8.w,
                              decoration: BoxDecoration(
                                color: MoodHelper.getAccentColor(i),
                                shape: BoxShape.circle,
                              ),
                            ),
                          ),
                        ),
                      ),
                      onTap: () {
                        showCupertinoModalBottomSheet(
                          context: context,
                          expand: true,
                          backgroundColor: Colors.transparent,
                          builder: (context) => const SafeArea(
                            bottom: false,
                            child: MoodColorsBottomSheet(),
                          ),
                        ).then((_) {
                          if (mounted) _moodDotsRevision.value++;
                        });
                      },
                    ),
                    GroupedSettingsRow(
                      title: AppConstants.language.tr,
                      icon: Icons.language_rounded,
                      palette: palette,
                      trailing: ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: 130.w),
                        child: Text(
                          AppTranslations.displayNameForCode(
                            controller.localeCode.value,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.secondaryText,
                            fontSize: 14.sp,
                            fontFamily: AppConstants.font,
                          ),
                        ),
                      ),
                      onTap: () {
                        showCupertinoModalBottomSheet(
                          context: context,
                          expand: true,
                          backgroundColor: Colors.transparent,
                          builder: (context) => const SafeArea(
                            bottom: false,
                            child: LanguageBottomSheet(),
                          ),
                        );
                      },
                    ),
                    GroupedSettingsToggleRow(
                      title: AppConstants.pitchBlack.tr,
                      icon: Icons.nightlight_rounded,
                      palette: palette,
                      value: isPitchBlack,
                      onChanged: controller.togglePitchBlack,
                    ),
                    GroupedSettingsToggleRow(
                      title: AppConstants.purpleTint.tr,
                      icon: Icons.tonality_rounded,
                      palette: palette,
                      value: usePurpleTint,
                      onChanged: controller.togglePurpleTint,
                    ),
                  ],
                ),
              ),
              SizedBox(height: 22.h),

              // 6. Backup & Import
              GroupedSettingsSection(
                palette: palette,
                children: [
                  GroupedSettingsRow(
                    title: AppConstants.backup.tr,
                    icon: Icons.cloud_upload_rounded,
                    palette: palette,
                    onTap: () => controller.backup(),
                  ),
                  GroupedSettingsRow(
                    title: AppConstants.restore.tr,
                    icon: Icons.cloud_download_rounded,
                    palette: palette,
                    onTap: () => controller.restore(),
                  ),
                  GroupedSettingsRow(
                    title: AppConstants.importFromAnotherApp.tr,
                    icon: Icons.download_rounded,
                    palette: palette,
                    onTap: _showImportOptionsBottomSheet,
                  ),
                ],
              ),
              SizedBox(height: 22.h),

              // 7. Legal & About
              GroupedSettingsSection(
                palette: palette,
                children: [
                  GroupedSettingsRow(
                    title: AppConstants.termsNConditions.tr,
                    icon: Icons.article_rounded,
                    palette: palette,
                    onTap: () => Get.to(() => const TermsAndConditionsScreen()),
                  ),
                  GroupedSettingsRow(
                    title: AppConstants.privacyPolicy.tr,
                    icon: Icons.policy_rounded,
                    palette: palette,
                    onTap: () => Get.to(() => const PrivacyPolicyScreen()),
                  ),
                  GroupedSettingsRow(
                    title: AppConstants.about.tr,
                    icon: Icons.info_rounded,
                    palette: palette,
                    onTap: () => Get.to(() => const AboutScreen()),
                  ),
                ],
              ),
              SizedBox(height: 28.h),

              // Version Footer
              Center(
                child: Text(
                  'v • $_appVersion',
                  style: TextStyle(
                    letterSpacing: -0.2,
                    color: palette.secondaryText.withValues(alpha: 0.7),
                    fontSize: 13.5.sp,
                    fontWeight: FontWeight.w500,
                    fontFamily: AppConstants.font,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    });
  }
}
