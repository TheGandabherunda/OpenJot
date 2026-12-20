import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';
import 'package:smooth_corner/smooth_corner.dart';

import '../../../core/constants.dart';
import '../../../core/open_reflect_strings.dart';
import '../../../core/services/hive_service.dart';
import '../../../core/widgets/app_alert_dialog.dart';
import '../../../utils/custom_toast.dart';
import '../../settings/widgets/grouped_settings_components.dart';
import '../controllers/reflect_settings_controller.dart';
import '../widgets/chat_dashed_icon.dart';
import '../widgets/reflect_palette.dart';

/// OpenReflect's own settings, inside the sheet. Uses the same grouped
/// components as the main Settings screen, without inline footer clutter;
/// details live in [showInfoSheet] opened from the header info button.
class ReflectSettingsView extends StatelessWidget {
  final ReflectSettingsController settings;
  final VoidCallback onOpenModels;

  const ReflectSettingsView({
    super.key,
    required this.settings,
    required this.onOpenModels,
  });

  static Future<void> showInfoSheet(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: ReflectPalette.modalTransparent,
      shape: SmoothRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28.r)),
        smoothness: 0.8,
      ),
      clipBehavior: Clip.antiAlias,
      builder: (_) => Builder(
        builder: (sheetContext) {
          final c = ReflectPalette.of(sheetContext);
          final hive =
              Get.isRegistered<HiveService>() ? Get.find<HiveService>() : null;
          final palette = GroupedSettingsPalette.resolve(
            sheetContext,
            isPitchBlack: hive?.pitchBlack ?? false,
            usePurpleTint: hive?.purpleTint ?? true,
          );
          return Material(
            color: c.background,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                16.w,
                10.h,
                16.w,
                24.h + MediaQuery.viewPaddingOf(sheetContext).bottom,
              ),
              child: SingleChildScrollView(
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
                          color: c.divider,
                          borderRadius: BorderRadius.circular(2.r),
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        Material(
                          color: c.badgeFill,
                          shape: const CircleBorder(),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () => Navigator.of(sheetContext).pop(),
                            customBorder: const CircleBorder(),
                            child: SizedBox(
                              width: 36.w,
                              height: 36.w,
                              child: Icon(
                                Icons.close_rounded,
                                size: 19.sp,
                                color: c.textPrimary,
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            ReflectStrings.reflectSettings.tr,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: AppConstants.font,
                              fontSize: 17.sp,
                              fontWeight: FontWeight.w600,
                              color: c.textPrimary,
                            ),
                          ),
                        ),
                        SizedBox(width: 36.w),
                      ],
                    ),
                    SizedBox(height: 16.h),
                    SettingsInfoCard(
                      palette: palette,
                      icon: Icons.auto_awesome_rounded,
                      title: ReflectStrings.moodOrganization.tr,
                      body: ReflectStrings.moodOrganizationSubtitle.tr,
                    ),
                    SizedBox(height: 10.h),
                    SettingsInfoCard(
                      palette: palette,
                      icon: Icons.menu_book_outlined,
                      title: ReflectStrings.contextLookupTitle.tr,
                      body: ReflectStrings.contextLookupSubtitle.tr,
                    ),
                    SizedBox(height: 10.h),
                    SettingsInfoCard(
                      palette: palette,
                      icon: Icons.chat_bubble_outline_rounded,
                      iconWidget:
                          ChatDashedIcon(size: 17.sp, color: palette.badgeIcon),
                      title: ReflectStrings.defaultTemporary.tr,
                      body: ReflectStrings.temporaryChatHint.tr,
                    ),
                    SizedBox(height: 10.h),
                    SettingsInfoCard(
                      palette: palette,
                      icon: Icons.person_rounded,
                      title: ReflectStrings.trustedContact.tr,
                      body: ReflectStrings.trustedContactSubtitle.tr,
                    ),
                    SizedBox(height: 10.h),
                    SettingsInfoCard(
                      palette: palette,
                      icon: Icons.lock_outline_rounded,
                      title: ReflectStrings.privacyTitle.tr,
                      body:
                          '${ReflectStrings.privacyBody.tr}\n\n${ReflectStrings.aiDisclosure.tr}',
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _confirmDeleteAll(BuildContext context) async {
    final ok = await showAppAlertDialog<bool>(
      context: context,
      title: ReflectStrings.deleteAllHistory.tr,
      message: ReflectStrings.deleteAllHistoryMessage.tr,
      actionsBuilder: (dialogContext) => <AppAlertAction>[
        AppAlertAction(
          label: AppConstants.cancel.tr,
          onPressed: () => Navigator.of(dialogContext).pop(false),
        ),
        AppAlertAction(
          label: AppConstants.delete.tr,
          isDestructive: true,
          onPressed: () => Navigator.of(dialogContext).pop(true),
        ),
      ],
    );
    if (ok == true) {
      await settings.deleteAllHistory();
      CustomToast.showToast(ReflectStrings.historyDeleted.tr);
    }
  }

  Future<void> _editTrustedContact(BuildContext context) async {
    var current = settings.trustedContact.value ?? '';
    final saved = await showAppAlertDialog<String?>(
      context: context,
      title: ReflectStrings.trustedContact.tr,
      message: ReflectStrings.trustedContactSubtitle.tr,
      content: _TrustedContactField(
        initialValue: current,
        onChanged: (value) => current = value,
      ),
      actionsBuilder: (dialogContext) => <AppAlertAction>[
        AppAlertAction(
          label: AppConstants.cancel.tr,
          onPressed: () => Navigator.of(dialogContext).pop(),
        ),
        AppAlertAction(
          label: AppConstants.save.tr,
          isDefault: true,
          onPressed: () => Navigator.of(dialogContext).pop(current),
        ),
      ],
    );
    if (saved != null) await settings.setTrustedContact(saved);
  }

  Future<void> _pickRegion(BuildContext context) async {
    final dir = settings.directory.value;
    if (dir == null) return;
    final codes = dir.supportedIsoCodes.toList()
      ..sort((a, b) =>
          dir.forCountry(a).country.compareTo(dir.forCountry(b).country));
    final selected = settings.regionOverride.value;

    final choice = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: ReflectPalette.modalTransparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28.r)),
      ),
      clipBehavior: Clip.antiAlias,
      builder: (_) => FractionallySizedBox(
        heightFactor: 0.72,
        child: Builder(
          builder: (sheetContext) {
            final c = ReflectPalette.of(sheetContext);
            final hive = Get.isRegistered<HiveService>()
                ? Get.find<HiveService>()
                : null;
            final palette = GroupedSettingsPalette.resolve(
              sheetContext,
              isPitchBlack: hive?.pitchBlack ?? false,
              usePurpleTint: hive?.purpleTint ?? true,
            );
            return Material(
              color: palette.sheetBackground,
              child: Column(
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(16.w, 10.h, 16.w, 8.h),
                    child: Column(
                      children: [
                        Container(
                          width: 36.w,
                          height: 4.h,
                          margin: EdgeInsets.only(bottom: 12.h),
                          decoration: BoxDecoration(
                            color: c.divider,
                            borderRadius: BorderRadius.circular(2.r),
                          ),
                        ),
                        Row(
                          children: [
                            Material(
                              color: c.badgeFill,
                              shape: const CircleBorder(),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: () => Navigator.of(sheetContext).pop(),
                                customBorder: const CircleBorder(),
                                child: SizedBox(
                                  width: 36.w,
                                  height: 36.w,
                                  child: Icon(
                                    Icons.close_rounded,
                                    size: 19.sp,
                                    color: c.textPrimary,
                                  ),
                                ),
                              ),
                            ),
                            Expanded(
                              child: Text(
                                ReflectStrings.helplineRegion.tr,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontFamily: AppConstants.font,
                                  fontSize: 17.sp,
                                  fontWeight: FontWeight.w600,
                                  color: c.textPrimary,
                                ),
                              ),
                            ),
                            SizedBox(width: 36.w),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      padding: EdgeInsets.fromLTRB(
                        16.w,
                        8.h,
                        16.w,
                        24.h + MediaQuery.viewPaddingOf(sheetContext).bottom,
                      ),
                      children: [
                        GroupedSettingsSection(
                          palette: palette,
                          children: [
                            GroupedSettingsRow(
                              title: ReflectStrings.automatic.tr,
                              icon: Icons.public_rounded,
                              palette: palette,
                              showChevron: false,
                              trailing: selected == null
                                  ? Icon(Icons.check_rounded,
                                      color: c.accent, size: 20.sp)
                                  : null,
                              onTap: () => Navigator.of(sheetContext).pop(''),
                            ),
                          ],
                        ),
                        SizedBox(height: 14.h),
                        GroupedSettingsSection(
                          palette: palette,
                          children: [
                            for (final code in codes)
                              InkWell(
                                onTap: () =>
                                    Navigator.of(sheetContext).pop(code),
                                splashColor: palette.cardHighlight,
                                highlightColor: palette.cardHighlight,
                                child: Padding(
                                  padding: EdgeInsetsDirectional.fromSTEB(
                                    16.w,
                                    13.h,
                                    16.w,
                                    13.h,
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          dir.forCountry(code).country,
                                          style: TextStyle(
                                            fontFamily: AppConstants.font,
                                            fontSize: 15.sp,
                                            fontWeight: selected == code
                                                ? FontWeight.w600
                                                : FontWeight.w400,
                                            color: palette.primaryText,
                                          ),
                                        ),
                                      ),
                                      if (selected == code)
                                        Icon(
                                          Icons.check_rounded,
                                          color: c.accent,
                                          size: 20.sp,
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
    if (choice == null) return;
    await settings.setRegionOverride(choice.isEmpty ? null : choice);
  }

  @override
  Widget build(BuildContext context) {
    final hive = Get.find<HiveService>();
    final palette = GroupedSettingsPalette.resolve(
      context,
      isPitchBlack: hive.pitchBlack,
      usePurpleTint: hive.purpleTint,
    );
    return Obx(() {
      final dir = settings.directory.value;
      final detected = settings.detectedRegion.value;
      final detectedName = detected == null ? null : dir?.countryOrNull(detected)?.country ?? detected;
      final override = settings.regionOverride.value;
      final regionLabel = override == null
          ? (detectedName == null
              ? ReflectStrings.automatic.tr
              : ReflectStrings.detectedRegion.tr.replaceFirst('%s', detectedName))
          : (dir?.countryOrNull(override)?.country ?? override);

      return ListView(
        padding: EdgeInsets.fromLTRB(16.w, 8.h, 16.w, 32.h),
        children: [
          GroupedSettingsSection(
            palette: palette,
            children: [
              GroupedSettingsToggleRow(
                title: ReflectStrings.moodOrganization.tr,
                icon: Icons.auto_awesome_rounded,
                palette: palette,
                value: settings.moodOrganization.value,
                onChanged: settings.setMoodOrganization,
              ),
              GroupedSettingsToggleRow(
                title: ReflectStrings.defaultTemporary.tr,
                icon: Icons.chat_bubble_outline_rounded,
                iconWidget: ChatDashedIcon(size: 17.sp, color: palette.badgeIcon),
                palette: palette,
                value: settings.defaultTemporary.value,
                onChanged: settings.setDefaultTemporary,
              ),
              GroupedSettingsToggleRow(
                title: ReflectStrings.autoSpeak.tr,
                icon: Icons.volume_up_rounded,
                palette: palette,
                value: settings.autoSpeak.value,
                onChanged: settings.setAutoSpeak,
              ),
              GroupedSettingsToggleRow(
                title: ReflectStrings.contextLookupTitle.tr,
                subtitle: 'Off by default · term-only lookup across languages',
                icon: Icons.menu_book_outlined,
                palette: palette,
                value: settings.contextLookup.value,
                onChanged: settings.setContextLookup,
              ),
              if (settings.contextLookup.value) ...[
                GroupedSettingsToggleRow(
                  title: 'Wikipedia',
                  subtitle: 'App language & English summaries',
                  icon: Icons.language_rounded,
                  palette: palette,
                  value: settings.lookupWikipedia.value,
                  onChanged: settings.setLookupWikipedia,
                ),
                GroupedSettingsToggleRow(
                  title: 'Wikidata',
                  subtitle: 'Cross-lingual facts & regional terms',
                  icon: Icons.hub_outlined,
                  palette: palette,
                  value: settings.lookupWikidata.value,
                  onChanged: settings.setLookupWikidata,
                ),
                GroupedSettingsToggleRow(
                  title: 'DuckDuckGo Instant Answer',
                  subtitle: 'No-tracking topic abstracts',
                  icon: Icons.search_rounded,
                  palette: palette,
                  value: settings.lookupDuckDuckGo.value,
                  onChanged: settings.setLookupDuckDuckGo,
                ),
                GroupedSettingsToggleRow(
                  title: 'Free Dictionary',
                  subtitle: 'Single-word English definitions',
                  icon: Icons.spellcheck_rounded,
                  palette: palette,
                  value: settings.lookupDictionary.value,
                  onChanged: settings.setLookupDictionary,
                ),
              ],
            ],
          ),
          SizedBox(height: 18.h),
          GroupedSettingsSection(
            palette: palette,
            children: [
              GroupedSettingsSegmentedTile<int>(
                title: ReflectStrings.autoDeleteChats.tr,
                icon: Icons.auto_delete_outlined,
                palette: palette,
                groupValue: settings.autoDeleteDays.value,
                options: <int, String>{
                  0: AppConstants.never.tr,
                  30: ReflectStrings.after30Days.tr,
                  90: ReflectStrings.after90Days.tr,
                },
                onChanged: settings.setAutoDeleteDays,
              ),
              GroupedSettingsRow(
                title: ReflectStrings.deleteAllHistory.tr,
                icon: Icons.delete_forever_rounded,
                palette: palette,
                onTap: () => _confirmDeleteAll(context),
              ),
            ],
          ),
          SizedBox(height: 18.h),
          GroupedSettingsSection(
            palette: palette,
            children: [
              GroupedSettingsRow(
                title: ReflectStrings.helplineRegion.tr,
                subtitle: regionLabel,
                icon: Icons.public_rounded,
                palette: palette,
                onTap: () => _pickRegion(context),
              ),
              GroupedSettingsRow(
                title: ReflectStrings.trustedContact.tr,
                subtitle: settings.trustedContact.value ?? ReflectStrings.notSet.tr,
                icon: Icons.person_rounded,
                palette: palette,
                onTap: () => _editTrustedContact(context),
              ),
            ],
          ),
          SizedBox(height: 18.h),
          GroupedSettingsSection(
            palette: palette,
            children: [
              GroupedSettingsRow(
                title: ReflectStrings.modelsAndVoices.tr,
                icon: Icons.download_rounded,
                palette: palette,
                onTap: onOpenModels,
              ),
            ],
          ),
        ],
      );
    });
  }
}

class _TrustedContactField extends StatefulWidget {
  final String initialValue;
  final ValueChanged<String> onChanged;

  const _TrustedContactField({
    required this.initialValue,
    required this.onChanged,
  });

  @override
  State<_TrustedContactField> createState() => _TrustedContactFieldState();
}

class _TrustedContactFieldState extends State<_TrustedContactField> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initialValue);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _controller,
      autofocus: true,
      keyboardType: TextInputType.phone,
      onChanged: widget.onChanged,
      decoration: InputDecoration(hintText: ReflectStrings.trustedContactHint.tr),
    );
  }
}
