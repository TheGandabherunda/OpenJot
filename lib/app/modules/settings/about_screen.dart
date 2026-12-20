import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_svg/svg.dart';
import 'package:get/get.dart';
import 'package:open_jot/app/core/constants.dart';
import 'package:open_jot/app/modules/settings/privacy_policy_screen.dart';
import 'package:open_jot/app/modules/settings/settings_controller.dart';
import 'package:open_jot/app/modules/settings/terms_and_conditions_screen.dart';
import 'package:open_jot/app/modules/settings/widgets/grouped_settings_components.dart';
import 'package:package_info_plus/package_info_plus.dart';

class AboutScreen extends StatefulWidget {
  const AboutScreen({super.key});

  @override
  State<AboutScreen> createState() => _AboutScreenState();
}

class _AboutScreenState extends State<AboutScreen> {
  String _appVersion = AppConstants.loading.tr;

  @override
  void initState() {
    super.initState();
    _loadAppVersion();
  }

  Future<void> _loadAppVersion() async {
    try {
      final packageInfo = await PackageInfo.fromPlatform();
      if (!mounted) return;
      setState(() {
        _appVersion = packageInfo.version;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _appVersion = '2.0.0';
      });
    }
  }

  Widget _buildFeatureRow(GroupedSettingsPalette palette, String text) {
    final cleaned = text.replaceFirst(RegExp(r'^•\s*'), '');
    return Padding(
      padding: EdgeInsets.only(bottom: 8.h),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.only(top: 6.h),
            child: Container(
              width: 5.w,
              height: 5.w,
              decoration: BoxDecoration(
                color: palette.secondaryText,
                shape: BoxShape.circle,
              ),
            ),
          ),
          SizedBox(width: 10.w),
          Expanded(
            child: Text(
              cleaned,
              style: TextStyle(
                fontFamily: AppConstants.font,
                letterSpacing: -0.15,
                fontSize: 14.5.sp,
                height: 1.45,
                color: palette.secondaryText,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settingsCtrl = Get.isRegistered<SettingsScreenController>()
        ? Get.find<SettingsScreenController>()
        : null;
    final palette = GroupedSettingsPalette.resolve(
      context,
      isPitchBlack: settingsCtrl?.pitchBlack.value ?? false,
      usePurpleTint: settingsCtrl?.purpleTint.value ?? true,
    );

    final features = <String>[
      AppConstants.aboutFeature1.tr,
      AppConstants.aboutFeature2.tr,
      AppConstants.aboutFeature3.tr,
      AppConstants.aboutFeature4.tr,
      AppConstants.aboutFeature5.tr,
      'Protect journals locally with AES-256-GCM encryption, biometric lock, and encrypted .openjot backups.',
      'Explore calendar stats, mood trends, On This Day memories, PDF export, and 55 languages with full RTL support.',
      'OpenReflect (Beta): optional offline AI reflective journaling guide with on-demand local models, private journal awareness, and built-in crisis support links.',
    ];

    return SettingsDetailScaffold(
      title: AppConstants.aboutApp.tr,
      palette: palette,
      children: [
        SettingsInfoCard(
          palette: palette,
          child: Column(
            children: [
              SizedBox(height: 8.h),
              SvgPicture.asset(
                'assets/app_icon.svg',
                width: 72.w,
                height: 72.w,
                placeholderBuilder: (_) => Icon(
                  Icons.menu_book_rounded,
                  size: 56.sp,
                  color: palette.badgeIcon,
                ),
              ),
              SizedBox(height: 16.h),
              Text(
                'OpenJot',
                style: TextStyle(
                  fontFamily: AppConstants.font,
                  letterSpacing: -0.35,
                  fontSize: 24.sp,
                  fontWeight: FontWeight.w700,
                  color: palette.primaryText,
                ),
              ),
              SizedBox(height: 8.h),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 5.h),
                decoration: BoxDecoration(
                  color: palette.badgeFill,
                  borderRadius: BorderRadius.circular(50),
                ),
                child: Text(
                  AppConstants.versionPrefix.tr.replaceFirst('%s', _appVersion),
                  style: TextStyle(
                    fontFamily: AppConstants.font,
                    letterSpacing: -0.15,
                    fontSize: 13.sp,
                    fontWeight: FontWeight.w600,
                    color: palette.primaryText,
                  ),
                ),
              ),
              SizedBox(height: 14.h),
              Text(
                AppConstants.aboutSubtitle.tr,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: AppConstants.font,
                  letterSpacing: -0.15,
                  fontSize: 14.5.sp,
                  height: 1.45,
                  color: palette.secondaryText,
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: 14.h),
        SettingsInfoCard(
          palette: palette,
          icon: Icons.auto_awesome_rounded,
          title: AppConstants.keyFeatures.tr,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final f in features) _buildFeatureRow(palette, f),
            ],
          ),
        ),
        SizedBox(height: 14.h),
        SettingsInfoCard(
          palette: palette,
          icon: Icons.code_rounded,
          title: AppConstants.openSource.tr,
          body: AppConstants.openSourceDesc.tr,
        ),
        SizedBox(height: 14.h),
        SettingsInfoCard(
          palette: palette,
          icon: Icons.lock_outline_rounded,
          title: AppConstants.dataPrivacy.tr,
          body: AppConstants.dataPrivacyDesc.tr,
        ),
        SizedBox(height: 14.h),
        SettingsInfoCard(
          palette: palette,
          icon: Icons.assistant_outlined,
          title: 'OpenReflect (Beta) & Local Models',
          body:
              'On-device inference runs via llama.cpp (through llama_flutter_android). No AI model weights are bundled in the APK—if you enable OpenReflect, optional quantized models are downloaded directly from Hugging Face over HTTPS with SHA-256 verification and remain under their respective licenses (Apache-2.0, LFM Open 1.0, or Llama 3.2 Community License — Built with Llama).',
        ),
        SizedBox(height: 14.h),
        GroupedSettingsSection(
          palette: palette,
          children: [
            GroupedSettingsRow(
              title: AppConstants.sourceCodeOnGithub.tr,
              icon: Icons.folder_open_rounded,
              palette: palette,
              showChevron: false,
              trailing: Icon(
                Icons.open_in_new_rounded,
                size: 16.sp,
                color: palette.secondaryText,
              ),
              onTap: () => launchSettingsUrl(
                'https://github.com/TheGandabherunda/OpenJot',
                palette: palette,
              ),
            ),
            GroupedSettingsRow(
              title: AppConstants.sendFeedback.tr,
              icon: Icons.forum_outlined,
              palette: palette,
              showChevron: false,
              trailing: Icon(
                Icons.open_in_new_rounded,
                size: 16.sp,
                color: palette.secondaryText,
              ),
              onTap: () => launchSettingsUrl(
                'https://github.com/TheGandabherunda/OpenJot/discussions/15',
                palette: palette,
              ),
            ),
            GroupedSettingsRow(
              title: AppConstants.privacyPolicy.tr,
              icon: Icons.policy_rounded,
              palette: palette,
              onTap: () => Get.to(() => const PrivacyPolicyScreen()),
            ),
            GroupedSettingsRow(
              title: AppConstants.termsNConditions.tr,
              icon: Icons.article_rounded,
              palette: palette,
              onTap: () => Get.to(() => const TermsAndConditionsScreen()),
            ),
            GroupedSettingsRow(
              title: 'Apache License 2.0',
              icon: Icons.gavel_rounded,
              palette: palette,
              showChevron: false,
              trailing: Icon(
                Icons.open_in_new_rounded,
                size: 16.sp,
                color: palette.secondaryText,
              ),
              onTap: () => launchSettingsUrl(
                'https://github.com/TheGandabherunda/OpenJot/blob/main/LICENSE.txt',
                palette: palette,
              ),
            ),
          ],
        ),
        SizedBox(height: 22.h),
        Center(
          child: Text(
            'Thank you for using OpenJot!',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: AppConstants.font,
              letterSpacing: -0.15,
              fontSize: 13.5.sp,
              color: palette.secondaryText,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }
}
