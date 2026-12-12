import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';

import '../../../core/constants.dart';
import '../../../core/open_reflect_strings.dart';
import '../../../core/services/hive_service.dart';
import '../../../core/widgets/app_alert_dialog.dart';
import '../../../utils/custom_toast.dart';
import '../../settings/widgets/grouped_settings_components.dart';
import '../controllers/reflect_settings_controller.dart';

/// OpenReflect's own settings, inside the sheet. Uses the same grouped
/// components as the main Settings screen.
class ReflectSettingsView extends StatelessWidget {
  final ReflectSettingsController settings;
  final VoidCallback onOpenModels;

  const ReflectSettingsView({
    super.key,
    required this.settings,
    required this.onOpenModels,
  });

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
    final input = TextEditingController(text: settings.trustedContact.value ?? '');
    final saved = await showAppAlertDialog<String?>(
      context: context,
      title: ReflectStrings.trustedContact.tr,
      message: ReflectStrings.trustedContactSubtitle.tr,
      content: TextField(
        controller: input,
        autofocus: true,
        keyboardType: TextInputType.phone,
        decoration: InputDecoration(hintText: ReflectStrings.trustedContactHint.tr),
      ),
      actionsBuilder: (dialogContext) => <AppAlertAction>[
        AppAlertAction(
          label: AppConstants.cancel.tr,
          onPressed: () => Navigator.of(dialogContext).pop(),
        ),
        AppAlertAction(
          label: AppConstants.save.tr,
          isDefault: true,
          onPressed: () => Navigator.of(dialogContext).pop(input.text),
        ),
      ],
    );
    input.dispose();
    if (saved != null) await settings.setTrustedContact(saved);
  }

  Future<void> _pickRegion(BuildContext context) async {
    final dir = settings.directory.value;
    if (dir == null) return;
    final codes = dir.supportedIsoCodes.toList()
      ..sort((a, b) => dir.forCountry(a).country.compareTo(dir.forCountry(b).country));
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              title: Text(ReflectStrings.automatic.tr),
              trailing: settings.regionOverride.value == null ? const Icon(Icons.check_rounded) : null,
              onTap: () => Navigator.of(sheetContext).pop(''),
            ),
            for (final code in codes)
              ListTile(
                title: Text(dir.forCountry(code).country),
                trailing: settings.regionOverride.value == code ? const Icon(Icons.check_rounded) : null,
                onTap: () => Navigator.of(sheetContext).pop(code),
              ),
          ],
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
            footer: ReflectStrings.moodOrganizationSubtitle.tr,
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
                icon: Icons.timer_outlined,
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
            ],
          ),
          SizedBox(height: 22.h),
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
          SizedBox(height: 22.h),
          GroupedSettingsSection(
            palette: palette,
            footer: ReflectStrings.trustedContactSubtitle.tr,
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
          SizedBox(height: 22.h),
          GroupedSettingsSection(
            palette: palette,
            footer: ReflectStrings.privacyBody.tr,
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
