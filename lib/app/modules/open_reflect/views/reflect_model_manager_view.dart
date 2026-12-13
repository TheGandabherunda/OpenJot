import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/constants.dart';
import '../../../core/open_reflect_strings.dart';
import '../../../core/services/hive_service.dart';
import '../../../core/services/open_reflect/model_catalog.dart';
import '../../../core/services/open_reflect/model_download_service.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/app_alert_dialog.dart';
import '../../../utils/custom_toast.dart';
import '../../settings/widgets/grouped_settings_components.dart';
import '../controllers/model_manager_controller.dart';
import '../widgets/reflect_palette.dart';

String formatReflectBytes(int bytes) {
  const gb = 1024 * 1024 * 1024;
  const mb = 1024 * 1024;
  if (bytes >= gb) return '${(bytes / gb).toStringAsFixed(1)} GB';
  return '${(bytes / mb).round()} MB';
}

/// Download manager for models and optional voice packs.
class ReflectModelManagerView extends StatelessWidget {
  final ModelManagerController models;

  const ReflectModelManagerView({super.key, required this.models});

  Future<void> _download(ReflectCatalogEntry entry) async {
    final check = await models.downloads.download(entry);
    if (!check.enough) {
      CustomToast.showToast(
        ReflectStrings.notEnoughStorage.tr.replaceFirst('%s', formatReflectBytes(check.neededBytes)),
      );
    }
  }

  Future<void> _confirmDelete(BuildContext context, ReflectCatalogEntry entry) async {
    final ok = await showAppAlertDialog<bool>(
      context: context,
      title: ReflectStrings.deleteModelTitle.tr,
      message: ReflectStrings.deleteModelMessage.tr,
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
    if (ok == true) await models.deleteModel(entry);
  }

  @override
  Widget build(BuildContext context) {
    final hive = Get.find<HiveService>();
    final palette = GroupedSettingsPalette.resolve(
      context,
      isPitchBlack: hive.pitchBlack,
      usePurpleTint: hive.purpleTint,
    );
    final c = ReflectPalette.of(context);

    return Obx(() {
      final ram = models.totalRamMb.value;
      final recommended = models.recommended;
      models.statuses.value; // rebuild on download progress
      final selectedId = models.selectedId.value;

      Widget tile(ReflectCatalogEntry e) => _ModelTile(
            entry: e,
            status: models.downloads.statusOf(e.id),
            recommended: recommended?.id == e.id,
            tooBig: ram > 0 && ReflectModelCatalog.marketedRamGb(ram) * 1024 < e.minRamMb,
            inUse: selectedId == e.id,
            onDownload: () => unawaited(_download(e)),
            onPause: () => unawaited(models.downloads.pause(e)),
            onResume: () => unawaited(models.downloads.resume(e)),
            onCancel: () => unawaited(models.downloads.cancel(e)),
            onUse: () => unawaited(models.select(e)),
            onDelete: () => unawaited(_confirmDelete(context, e)),
          );

      return ListView(
        padding: EdgeInsets.fromLTRB(16.w, 8.h, 16.w, 32.h),
        children: [
          if (ram > 0)
            SettingsInfoCard(
              palette: palette,
              icon: Icons.memory_rounded,
              title: ReflectStrings.deviceRam.tr
                  .replaceFirst('%s', '${ReflectModelCatalog.marketedRamGb(ram)} GB'),
              body: recommended == null
                  ? ReflectStrings.lowRamWarning.tr
                  : ReflectStrings.downloadNotice.tr,
            ),
          SizedBox(height: 16.h),
          GroupedSettingsSection(
            palette: palette,
            header: ReflectStrings.languageModels.tr,
            children: [for (final e in ReflectModelCatalog.languageModels) tile(e)],
          ),
          if (ReflectModelCatalog.voicePacks.isNotEmpty) ...[
            SizedBox(height: 22.h),
            GroupedSettingsSection(
              palette: palette,
              header: ReflectStrings.offlineVoicePacks.tr,
              footer: ReflectStrings.offlineVoicePackSubtitle.tr,
              children: [for (final e in ReflectModelCatalog.voicePacks) tile(e)],
            ),
          ],
          SizedBox(height: 12.h),
          Text(
            ReflectStrings.privacyBody.tr,
            style: TextStyle(fontFamily: AppConstants.font, fontSize: 12.5.sp, color: c.textSecondary, height: 1.4),
          ),
        ],
      );
    });
  }
}

class _ModelTile extends StatelessWidget {
  final ReflectCatalogEntry entry;
  final ReflectDownloadStatus status;
  final bool recommended;
  final bool tooBig;
  final bool inUse;
  final VoidCallback onDownload;
  final VoidCallback onPause;
  final VoidCallback onResume;
  final VoidCallback onCancel;
  final VoidCallback onUse;
  final VoidCallback onDelete;

  const _ModelTile({
    required this.entry,
    required this.status,
    required this.recommended,
    required this.tooBig,
    required this.inUse,
    required this.onDownload,
    required this.onPause,
    required this.onResume,
    required this.onCancel,
    required this.onUse,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final c = ReflectPalette.of(context);
    final base = TextStyle(fontFamily: AppConstants.font, color: c.textPrimary);
    final s = status.state;
    final busy = s == ReflectDownloadState.downloading ||
        s == ReflectDownloadState.paused ||
        s == ReflectDownloadState.verifying;

    final chips = <Widget>[
      if (recommended) _Chip(ReflectStrings.recommended.tr, c.accent, c.onAccent),
      if (inUse) _Chip(ReflectStrings.inUse.tr, c.divider, c.textPrimary),
    ];

    final actions = <Widget>[
      switch (s) {
        ReflectDownloadState.notDownloaded || ReflectDownloadState.failed => TextButton(
            onPressed: onDownload,
            child: Text(ReflectStrings.download.tr),
          ),
        ReflectDownloadState.downloading => TextButton(
            onPressed: onPause,
            child: Text(ReflectStrings.pause.tr),
          ),
        ReflectDownloadState.paused => TextButton(
            onPressed: onResume,
            child: Text(ReflectStrings.resume.tr),
          ),
        ReflectDownloadState.verifying => const SizedBox.shrink(),
        ReflectDownloadState.downloaded => inUse
            ? const SizedBox.shrink()
            : TextButton(onPressed: onUse, child: Text(ReflectStrings.useThisModel.tr)),
      },
      if (s == ReflectDownloadState.downloading || s == ReflectDownloadState.paused)
        TextButton(onPressed: onCancel, child: Text(AppConstants.cancel.tr)),
      if (s == ReflectDownloadState.downloaded)
        IconButton(
          tooltip: AppConstants.delete.tr,
          onPressed: onDelete,
          icon: Icon(Icons.delete_outline_rounded, color: c.textSecondary),
        ),
    ];

    final detail = <String>[
      formatReflectBytes(entry.sizeBytes),
      entry.quant,
      if (s == ReflectDownloadState.downloaded) ReflectStrings.downloaded.tr,
      if (s == ReflectDownloadState.verifying) ReflectStrings.verifying.tr,
    ].join(' · ');

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 12.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(entry.displayName, style: base.copyWith(fontSize: 15.5.sp, fontWeight: FontWeight.w600)),
              ),
              ...chips,
            ],
          ),
          SizedBox(height: 2.h),
          Text(detail, style: base.copyWith(fontSize: 12.5.sp, color: c.textSecondary)),
          if (tooBig)
            Text(ReflectStrings.notRecommendedLowRam.tr,
                style: base.copyWith(fontSize: 12.5.sp, color: c.textSecondary)),
          if (status.errorKey != null)
            Text(status.errorKey!.tr, style: base.copyWith(fontSize: 12.5.sp, color: c.error)),
          if (busy) ...[
            SizedBox(height: 8.h),
            LinearProgressIndicator(
              value: s == ReflectDownloadState.verifying ? null : status.progress,
              minHeight: 4,
              borderRadius: BorderRadius.circular(4),
              color: c.accent,
              backgroundColor: c.control,
            ),
          ],
          Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: () => unawaited(
                    launchUrl(Uri.parse(entry.licenceUrl), mode: LaunchMode.externalApplication),
                  ),
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 8.h),
                    child: Text(
                      ReflectStrings.licence.tr.replaceFirst('%s', entry.licence),
                      style: base.copyWith(fontSize: 12.sp, color: c.textSecondary, decoration: TextDecoration.underline),
                    ),
                  ),
                ),
              ),
              ...actions,
            ],
          ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  final String label;
  final Color bg;
  final Color fg;
  const _Chip(this.label, this.bg, this.fg);

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: EdgeInsetsDirectional.only(start: 6.w),
      padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 3.h),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8.r)),
      child: Text(label, style: TextStyle(fontFamily: AppConstants.font, fontSize: 11.5.sp, color: fg)),
    );
  }
}
