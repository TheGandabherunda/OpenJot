import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';
import 'package:open_jot/app/core/constants.dart';
import 'package:open_jot/app/modules/settings/settings_controller.dart';
import 'package:open_jot/app/modules/settings/widgets/grouped_settings_components.dart';

/// In-app Privacy Policy screen matching Settings' grouped surface aesthetic so
/// users can inspect OpenJot's privacy guarantees reliably even offline.
class PrivacyPolicyScreen extends StatelessWidget {
  const PrivacyPolicyScreen({super.key});

  static const String _onlineSourceUrl =
      'https://github.com/TheGandabherunda/OpenJot/blob/main/docs/privacy_policy.html';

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

    return SettingsDetailScaffold(
      title: AppConstants.privacyPolicy.tr,
      palette: palette,
      children: [
        SettingsInfoCard(
          palette: palette,
          icon: Icons.verified_user_rounded,
          title: AppConstants.dataPrivacy.tr,
          body: AppConstants.dataPrivacyDesc.tr,
        ),
        SizedBox(height: 14.h),
        SettingsInfoCard(
          palette: palette,
          icon: Icons.enhanced_encryption_rounded,
          title: 'Local Encryption & Backups',
          body:
              'Optional database encryption and password-protected .openjot backups run completely offline on your device using AES-256-GCM and PBKDF2-HMAC-SHA256. Biometric quick-unlock stores keys solely in your device secure keystore. Passwords are never transmitted and cannot be recovered if lost.',
        ),
        SizedBox(height: 14.h),
        SettingsInfoCard(
          palette: palette,
          icon: Icons.location_on_rounded,
          title: 'Location & Maps',
          body:
              'Location tagging is optional and coordinates remain strictly inside your local journal entries. When you open map views or search places, map tiles and search queries are fetched directly from OpenStreetMap without user accounts or tracking.',
        ),
        SizedBox(height: 14.h),
        SettingsInfoCard(
          palette: palette,
          icon: Icons.assistant_outlined,
          title: 'OpenReflect (Beta) — On-Device AI',
          body:
              'OpenReflect is optional and off by default. Chat messages and any relevant journal excerpts stay strictly on your device—no text is sent to cloud AI servers, and temporary chats are never saved. If you choose to download a language model, OpenJot connects directly to Hugging Face over HTTPS and verifies its SHA-256 checksum before use. An optional "Online topic context" toggle (off by default) lets OpenReflect look up unfamiliar terms or festivals across languages via Wikipedia, Wikidata, DuckDuckGo Instant Answer, and Free Dictionary using only a short 1–3 word neutral topic phrase—never your full chat or journal text. Optional text-to-speech uses your phone\'s TTS engine, and tapping a crisis support line only opens your dialer without auto-calling.',
        ),
        SizedBox(height: 14.h),
        SettingsInfoCard(
          palette: palette,
          icon: Icons.analytics_outlined,
          title: 'Analytics & Network Usage',
          body:
              'OpenJot integrates zero analytics SDKs, ad networks, or crash-tracking telemetry. Network access is used solely when you open map views/place search (OpenStreetMap), download an optional OpenReflect model from Hugging Face, enable optional term-only topic context inside OpenReflect (Wikipedia, Wikidata, DuckDuckGo Instant Answer, Free Dictionary), or open an external link yourself.',
        ),
        SizedBox(height: 14.h),
        SettingsInfoCard(
          palette: palette,
          icon: Icons.shield_outlined,
          title: 'Age & Safety Notice',
          body:
              'Core OpenJot collects zero personal data and works completely offline. Optional OpenReflect is designed for personal adult reflection (18+ recommended), is not a human, licensed professional, or emergency service, and includes offline regional crisis support contacts.',
        ),
        SizedBox(height: 14.h),
        GroupedSettingsSection(
          palette: palette,
          children: [
            GroupedSettingsRow(
              title: 'Contact Developer',
              subtitle: 'arunuserx@gmail.com',
              icon: Icons.mail_outline_rounded,
              palette: palette,
              showChevron: false,
              trailing: Icon(
                Icons.open_in_new_rounded,
                size: 16.sp,
                color: palette.secondaryText,
              ),
              onTap: () => launchSettingsUrl(
                'mailto:arunuserx@gmail.com',
                palette: palette,
              ),
            ),
            GroupedSettingsRow(
              title: 'View Privacy Policy on GitHub',
              subtitle: 'Effective Date: December 20, 2026',
              icon: Icons.description_outlined,
              palette: palette,
              showChevron: false,
              trailing: Icon(
                Icons.open_in_new_rounded,
                size: 16.sp,
                color: palette.secondaryText,
              ),
              onTap: () => launchSettingsUrl(
                _onlineSourceUrl,
                palette: palette,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
