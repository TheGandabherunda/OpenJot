import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';
import 'package:open_jot/app/core/constants.dart';
import 'package:open_jot/app/modules/settings/settings_controller.dart';
import 'package:open_jot/app/modules/settings/widgets/grouped_settings_components.dart';

class TermsAndConditionsScreen extends StatelessWidget {
  const TermsAndConditionsScreen({super.key});

  static const List<String> _thirdPartyLibraries = [
    'archive',
    'audioplayers',
    'camera',
    'device_info_plus',
    'file_picker',
    'flutter_local_notifications',
    'flutter_map',
    'flutter_quill',
    'flutter_screenutil',
    'flutter_secure_storage',
    'flutter_staggered_grid_view',
    'flutter_svg',
    'flutter_timezone',
    'get',
    'get_thumbnail_video',
    'hive',
    'hive_flutter',
    'intl',
    'latlong2',
    'local_auth',
    'markdown_quill',
    'modal_bottom_sheet',
    'package_info_plus',
    'palette_generator',
    'path',
    'path_provider',
    'pdf',
    'permission_handler',
    'photo_manager',
    'photo_manager_image_provider',
    'pointycastle',
    'printing',
    'record',
    'shimmer',
    'smooth_corner',
    'sqflite',
    'timezone',
    'url_launcher',
    'uuid',
    'video_player',
  ];

  @override
  Widget build(BuildContext context) {
    final settingsCtrl = Get.isRegistered<SettingsScreenController>()
        ? Get.find<SettingsScreenController>()
        : null;
    final palette = GroupedSettingsPalette.resolve(
      context,
      isPitchBlack: settingsCtrl?.pitchBlack.value ?? false,
      usePurpleTint: settingsCtrl?.purpleTint.value ?? false,
    );

    return SettingsDetailScaffold(
      title: AppConstants.termsNConditions.tr,
      palette: palette,
      children: [
        SettingsInfoCard(
          palette: palette,
          body: AppConstants.termsIntro.tr,
        ),
        SizedBox(height: 14.h),
        SettingsInfoCard(
          palette: palette,
          icon: Icons.verified_user_rounded,
          title: AppConstants.termsSectionDataPrivacy.tr,
          body: AppConstants.termsSectionDataPrivacyBody.tr,
        ),
        SizedBox(height: 14.h),
        SettingsInfoCard(
          palette: palette,
          icon: Icons.enhanced_encryption_rounded,
          title: 'Encryption, Keys & Backups',
          body:
              'If you enable database encryption or create password-protected .openjot backups, keys are derived strictly on your device using AES-256-GCM and PBKDF2-HMAC-SHA256. Because passwords are never stored externally, lost master or backup passwords cannot be recovered.',
        ),
        SizedBox(height: 14.h),
        SettingsInfoCard(
          palette: palette,
          icon: Icons.edit_note_rounded,
          title: AppConstants.termsSectionUserContent.tr,
          body: AppConstants.termsSectionUserContentBody.tr,
        ),
        SizedBox(height: 14.h),
        SettingsInfoCard(
          palette: palette,
          icon: Icons.gavel_rounded,
          title: 'Open-Source License & Maps',
          body:
              'OpenJot is released under the Apache License 2.0. Optional location picking and map tiles are powered by OpenStreetMap (© OpenStreetMap contributors).',
        ),
        SizedBox(height: 14.h),
        SettingsInfoCard(
          palette: palette,
          icon: Icons.info_outline_rounded,
          title: AppConstants.termsSectionDisclaimer.tr,
          body: AppConstants.termsSectionDisclaimerBody.tr,
        ),
        SizedBox(height: 14.h),
        SettingsInfoCard(
          palette: palette,
          icon: Icons.shield_outlined,
          title: AppConstants.termsSectionLiability.tr,
          body: AppConstants.termsSectionLiabilityBody.tr,
        ),
        SizedBox(height: 14.h),
        SettingsInfoCard(
          palette: palette,
          icon: Icons.extension_rounded,
          title: AppConstants.termsSectionThirdParty.tr,
          body: AppConstants.termsSectionThirdPartyBody.tr,
          child: Padding(
            padding: EdgeInsets.only(top: 12.h),
            child: Wrap(
              spacing: 8.w,
              runSpacing: 8.h,
              children: _thirdPartyLibraries
                  .map(
                    (library) => Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 10.w,
                        vertical: 5.h,
                      ),
                      decoration: BoxDecoration(
                        color: palette.badgeFill,
                        borderRadius: BorderRadius.circular(10.r),
                      ),
                      child: Text(
                        library,
                        style: TextStyle(
                          fontFamily: AppConstants.font,
                          letterSpacing: -0.1,
                          fontSize: 12.5.sp,
                          fontWeight: FontWeight.w500,
                          color: palette.primaryText,
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
        ),
        SizedBox(height: 18.h),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 6.w),
          child: Text(
            'By using OpenJot, you agree to these terms and conditions. If you do not agree with any part of these terms, please discontinue using the application.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: AppConstants.font,
              letterSpacing: -0.15,
              fontSize: 13.sp,
              height: 1.45,
              fontWeight: FontWeight.w500,
              color: palette.secondaryText,
            ),
          ),
        ),
      ],
    );
  }
}
