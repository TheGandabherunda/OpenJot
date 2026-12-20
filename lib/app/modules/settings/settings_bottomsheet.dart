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
    showCupertinoModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      expand: true,
      builder: (_) => SafeArea(
        bottom: false,
        child: Builder(
          builder: (modalContext) => Obx(() {
            final appThemeColors = AppTheme.colorsOf(modalContext);
            final isDark = Theme.of(modalContext).brightness == Brightness.dark;
            final palette = GroupedSettingsPalette.resolve(
              modalContext,
              isPitchBlack: controller.pitchBlack.value,
              usePurpleTint: controller.purpleTint.value,
            );
            return Scaffold(
              backgroundColor: palette.sheetBackground,
              appBar: AppBar(
                backgroundColor: Colors.transparent,
                elevation: 0,
                scrolledUnderElevation: 0,
                surfaceTintColor: Colors.transparent,
                centerTitle: true,
                leading: _buildCircularCloseButton(
                  palette: palette,
                  onPressed: () => Navigator.of(modalContext).pop(),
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
                            Navigator.pop(modalContext);
                            controller.importFromDailyYou();
                          },
                        ),
                        _buildImportGridItem(
                          title: AppConstants.askSupport.tr,
                          icon: Icons.contact_support_rounded,
                          palette: palette,
                          isDark: isDark,
                          onTap: () {
                            Navigator.pop(modalContext);
                            controller.launchURL(
                              'https://github.com/TheGandabherunda/OpenJot/discussions/15',
                            );
                          },
                        ),
                      ],
                    ),
                    const Spacer(),
                    Container(
                      padding:
                          EdgeInsets.symmetric(horizontal: 16.w, vertical: 24.h),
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
            );
          }),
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

              // OpenReflect: opens an activation sheet to enable or disable.
              Obx(
                () => GroupedSettingsSection(
                  palette: palette,
                  children: [
                    GroupedSettingsRow(
                      title: ReflectStrings.openReflect,
                      titleBadge: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: 7.w,
                          vertical: 2.h,
                        ),
                        decoration: BoxDecoration(
                          color: palette.badgeFill,
                          borderRadius: BorderRadius.circular(999.r),
                        ),
                        child: Text(
                          'Beta',
                          style: TextStyle(
                            fontFamily: AppConstants.font,
                            fontSize: 10.5.sp,
                            fontWeight: FontWeight.w600,
                            height: 1.2,
                            color: palette.badgeIcon.withValues(alpha: 0.85),
                          ),
                        ),
                      ),
                      subtitle: controller.openReflectSupported.value
                          ? null
                          : ReflectStrings.openReflectUnsupported.tr,
                      icon: Icons.assistant_outlined,
                      palette: palette,
                      trailing: Text(
                        controller.openReflectEnabled.value ? 'Enabled' : 'Disabled',
                        style: TextStyle(
                          fontFamily: AppConstants.font,
                          fontSize: 13.5.sp,
                          fontWeight: FontWeight.w500,
                          color: controller.openReflectEnabled.value
                              ? palette.primary
                              : palette.secondaryText,
                        ),
                      ),
                      showChevron: controller.openReflectSupported.value,
                      onTap: controller.openReflectSupported.value
                          ? _showOpenReflectActivationSheet
                          : null,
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

  void _showOpenReflectActivationSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28.r)),
      ),
      clipBehavior: Clip.antiAlias,
      sheetAnimationStyle: const AnimationStyle(
        duration: Duration(milliseconds: 340),
        curve: Curves.easeOutCubic,
        reverseDuration: Duration(milliseconds: 240),
        reverseCurve: Curves.easeInCubic,
      ),
      builder: (_) => _OpenReflectActivationSheet(
        currentlyEnabled: controller.openReflectEnabled.value,
        onConfirm: (nextValue) => controller.toggleOpenReflect(nextValue),
      ),
    );
  }
}

class _OpenReflectActivationSheet extends StatelessWidget {
  final bool currentlyEnabled;
  final ValueChanged<bool> onConfirm;

  const _OpenReflectActivationSheet({
    required this.currentlyEnabled,
    required this.onConfirm,
  });

  @override
  Widget build(BuildContext context) {
    final controller = Get.find<SettingsScreenController>();
    final closeSize = 36.w.clamp(32.0, 42.0);

    return Obx(() {
      final palette = GroupedSettingsPalette.resolve(
        context,
        isPitchBlack: controller.pitchBlack.value,
        usePurpleTint: controller.purpleTint.value,
      );
      final appColors = AppTheme.colorsOf(context);
      final bottomSafe = MediaQuery.viewPaddingOf(context).bottom;
      final nextEnabled = !currentlyEnabled;
      final buttonBg = currentlyEnabled
          ? Theme.of(context).colorScheme.error
          : palette.primary;
      final buttonFg = currentlyEnabled
          ? Theme.of(context).colorScheme.onError
          : appColors.onPrimary;

      return Material(
        color: palette.sheetBackground,
        child: Padding(
          padding: EdgeInsets.fromLTRB(16.w, 10.h, 16.w, 20.h + bottomSafe),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 36.w,
                  height: 4.h,
                  margin: EdgeInsets.only(bottom: 12.h),
                  decoration: BoxDecoration(
                    color: palette.divider,
                    borderRadius: BorderRadius.circular(2.r),
                  ),
                ),
              ),
              Row(
                children: [
                  Tooltip(
                    message:
                        MaterialLocalizations.of(context).closeButtonTooltip,
                    child: Material(
                      color: palette.badgeFill,
                      shape: const CircleBorder(),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () {
                          HapticFeedback.lightImpact();
                          Navigator.of(context).pop();
                        },
                        customBorder: const CircleBorder(),
                        child: SizedBox(
                          width: closeSize,
                          height: closeSize,
                          child: Icon(
                            Icons.close_rounded,
                            color: palette.primaryText,
                            size: 19.sp,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      ReflectStrings.openReflect,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: AppConstants.font,
                        fontSize: 17.sp,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.2,
                        color: palette.primaryText,
                      ),
                    ),
                  ),
                  SizedBox(width: closeSize),
                ],
              ),
              SizedBox(height: 16.h),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SettingsInfoCard(
                        palette: palette,
                        icon: Icons.psychology_alt_outlined,
                        title: 'On-device AI journaling guide',
                        body:
                            '${ReflectStrings.aiDisclosure.tr} Designed for adult personal reflection (18+ recommended)—not a human, licensed professional, medical advice, or emergency care.',
                      ),
                      SizedBox(height: 10.h),
                      SettingsInfoCard(
                        palette: palette,
                        icon: Icons.lock_outline_rounded,
                        title: ReflectStrings.privacyTitle.tr,
                        body: ReflectStrings.privacyBody.tr,
                      ),
                      SizedBox(height: 10.h),
                      SettingsInfoCard(
                        palette: palette,
                        icon: Icons.touch_app_outlined,
                        title: 'How to open OpenReflect',
                        body:
                            'Once enabled, open OpenReflect from the Home menu or by holding the + button.',
                      ),
                    ],
                  ),
                ),
              ),
              SizedBox(height: 18.h),
              FilledButton(
                onPressed: () {
                  HapticFeedback.lightImpact();
                  onConfirm(nextEnabled);
                  Navigator.of(context).pop();
                },
                style: FilledButton.styleFrom(
                  elevation: 0,
                  backgroundColor: buttonBg,
                  foregroundColor: buttonFg,
                  minimumSize: Size(double.infinity, 50.h),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18.r),
                  ),
                  textStyle: TextStyle(
                    fontFamily: AppConstants.font,
                    fontSize: 15.5.sp,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                child: Text(
                  currentlyEnabled
                      ? 'Disable OpenReflect'
                      : 'Enable OpenReflect',
                ),
              ),
            ],
          ),
        ),
      );
    });
  }
}
