import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/constants.dart';
import '../../../core/open_reflect_strings.dart';
import '../../../core/services/hive_service.dart';
import '../../../core/services/open_reflect/model_catalog.dart';
import '../../../core/services/open_reflect/model_download_service.dart';
import '../../../core/widgets/app_alert_dialog.dart';
import '../../../utils/custom_toast.dart';
import '../../settings/widgets/grouped_settings_components.dart';
import '../controllers/model_manager_controller.dart';
import '../controllers/reflect_settings_controller.dart';
import '../widgets/reflect_palette.dart';

String formatReflectBytes(int bytes) {
  const gb = 1024 * 1024 * 1024;
  const mb = 1024 * 1024;
  if (bytes >= gb) return '${(bytes / gb).toStringAsFixed(1)} GB';
  return '${(bytes / mb).round()} MB';
}

String _shortLicenceLabel() {
  final raw = ReflectStrings.licence.tr
      .replaceAll(RegExp(r'\s*[:：]\s*%s|%s\s*[:：]?\s*'), '')
      .trim();
  return raw.isEmpty ? 'License' : raw;
}

/// Download manager for on-device language models and optional voice packs,
/// matching OpenJot's grouped settings and bottom-sheet design system.
class ReflectModelManagerView extends StatelessWidget {
  final ModelManagerController models;
  final ReflectSettingsController? settings;
  final bool closeOnSelect;

  const ReflectModelManagerView({
    super.key,
    required this.models,
    this.settings,
    this.closeOnSelect = false,
  });

  /// Presents the Models & Downloads manager as an OpenJot modal bottom sheet
  /// over the chat, with a circular close button, centered title, and info sheet.
  static Future<void> showModal(
    BuildContext context, {
    required ModelManagerController models,
    ReflectSettingsController? settings,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: ReflectPalette.modalTransparent,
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
      builder: (_) => FractionallySizedBox(
        heightFactor: 0.88,
        child: ReflectModalSurface(
          colorBuilder: (c) => c.background,
          child: Builder(
            builder: (sheetContext) {
              final sc = ReflectPalette.of(sheetContext);
              return Column(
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
                            color: sc.divider,
                            borderRadius: BorderRadius.circular(2.r),
                          ),
                        ),
                        Row(
                          children: [
                            _ModalCircleIconButton(
                              tooltip: MaterialLocalizations.of(sheetContext)
                                  .closeButtonTooltip,
                              icon: Icons.close_rounded,
                              palette: sc,
                              onTap: () => Navigator.of(sheetContext).pop(),
                            ),
                            Expanded(
                              child: Text(
                                ReflectStrings.modelsAndVoices.tr,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontFamily: AppConstants.font,
                                  fontSize: 17.sp,
                                  fontWeight: FontWeight.w600,
                                  color: sc.textPrimary,
                                ),
                              ),
                            ),
                            _ModalCircleIconButton(
                              tooltip: ReflectStrings.privacyTitle.tr,
                              icon: Icons.info_outline_rounded,
                              palette: sc,
                              onTap: () => showInfoSheet(sheetContext, models),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ReflectModelManagerView(
                      models: models,
                      settings: settings,
                      closeOnSelect: true,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  static Future<void> showInfoSheet(
    BuildContext context,
    ModelManagerController models,
  ) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: ReflectPalette.modalTransparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28.r)),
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
          final ram = models.totalRamMb.value;
          final recommended = models.recommended;
          return Material(
            color: palette.sheetBackground,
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
                        _ModalCircleIconButton(
                          tooltip: MaterialLocalizations.of(sheetContext)
                              .closeButtonTooltip,
                          icon: Icons.close_rounded,
                          palette: c,
                          onTap: () => Navigator.of(sheetContext).pop(),
                        ),
                        Expanded(
                          child: Text(
                            ReflectStrings.modelsAndVoices.tr,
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
                      icon: Icons.memory_rounded,
                      title: ReflectStrings.languageModels.tr,
                      body: ram > 0 && recommended == null
                          ? ReflectStrings.lowRamWarning.tr
                          : ReflectStrings.downloadNotice.tr,
                    ),
                    if (ReflectModelCatalog.voicePacks.isNotEmpty) ...[
                      SizedBox(height: 10.h),
                      SettingsInfoCard(
                        palette: palette,
                        icon: Icons.record_voice_over_outlined,
                        title: ReflectStrings.speechNoticeTitle.tr,
                        body:
                            '${ReflectStrings.speechNoticeBody.tr}\n\n${ReflectStrings.offlineVoicePackSubtitle.tr}',
                      ),
                    ],
                    SizedBox(height: 10.h),
                    SettingsInfoCard(
                      palette: palette,
                      icon: Icons.lock_outline_rounded,
                      title: ReflectStrings.privacyTitle.tr,
                      body: ReflectStrings.privacyBody.tr,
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

  Future<void> _download(ReflectCatalogEntry entry) async {
    HapticFeedback.selectionClick();
    final check = await models.downloads.download(entry);
    if (!check.enough) {
      CustomToast.showToast(
        ReflectStrings.notEnoughStorage.tr
            .replaceFirst('%s', formatReflectBytes(check.neededBytes)),
      );
    }
  }

  Future<void> _select(BuildContext context, ReflectCatalogEntry entry) async {
    HapticFeedback.selectionClick();
    await models.select(entry);
    if (closeOnSelect && context.mounted) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _confirmDelete(
    BuildContext context,
    ReflectCatalogEntry entry,
  ) async {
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
    final hive = Get.isRegistered<HiveService>() ? Get.find<HiveService>() : null;
    final palette = GroupedSettingsPalette.resolve(
      context,
      isPitchBlack: hive?.pitchBlack ?? false,
      usePurpleTint: hive?.purpleTint ?? true,
    );
    final bottomSafe = MediaQuery.viewPaddingOf(context).bottom;

    return Obx(() {
      final ram = models.totalRamMb.value;
      final recommended = models.recommended;
      models.statuses.value; // rebuild on download progress
      final selectedId = models.selectedId.value;

      // Group catalog entries by family while preserving catalog order.
      final groupedFamilies = <String, List<ReflectCatalogEntry>>{};
      for (final entry in ReflectModelCatalog.languageModels) {
        groupedFamilies
            .putIfAbsent(entry.family, () => <ReflectCatalogEntry>[])
            .add(entry);
      }
      final familyEntries = groupedFamilies.entries.toList();

      Widget tile(ReflectCatalogEntry e) => _ModelTile(
            entry: e,
            status: models.downloads.statusOf(e.id),
            recommended: recommended?.id == e.id,
            tooBig: ram > 0 &&
                ReflectModelCatalog.marketedRamGb(ram) * 1024 < e.minRamMb,
            inUse: selectedId == e.id,
            palette: palette,
            onDownload: () => unawaited(_download(e)),
            onPause: () => unawaited(models.downloads.pause(e)),
            onResume: () => unawaited(models.downloads.resume(e)),
            onCancel: () => unawaited(models.downloads.cancel(e)),
            onUse: () => unawaited(_select(context, e)),
            onDelete: () => unawaited(_confirmDelete(context, e)),
          );

      return ListView(
        padding: EdgeInsets.fromLTRB(16.w, 8.h, 16.w, 28.h + bottomSafe),
        children: [
          for (var i = 0; i < familyEntries.length; i++) ...[
            GroupedSettingsSection(
              palette: palette,
              header: familyEntries[i].key,
              footer: i == familyEntries.length - 1
                  ? ReflectStrings.downloadNotice.tr
                  : null,
              children: [
                for (final e in familyEntries[i].value) tile(e),
              ],
            ),
            if (i < familyEntries.length - 1) SizedBox(height: 18.h),
          ],
          if (ReflectModelCatalog.voicePacks.isNotEmpty) ...[
            SizedBox(height: 20.h),
            GroupedSettingsSection(
              palette: palette,
              header: ReflectStrings.offlineVoicePacks.tr,
              footer: ReflectStrings.offlineVoicePackSubtitle.tr,
              children: [
                for (final e in ReflectModelCatalog.voicePacks) tile(e),
              ],
            ),
          ],
        ],
      );
    });
  }
}

class _ModalCircleIconButton extends StatelessWidget {
  final String tooltip;
  final IconData icon;
  final ReflectPalette palette;
  final VoidCallback onTap;

  const _ModalCircleIconButton({
    required this.tooltip,
    required this.icon,
    required this.palette,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: palette.badgeFill,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: 36.w.clamp(32.0, 42.0),
            height: 36.w.clamp(32.0, 42.0),
            child: Icon(
              icon,
              size: 19.sp,
              color: palette.textPrimary,
            ),
          ),
        ),
      ),
    );
  }
}

class _ModelTile extends StatelessWidget {
  final ReflectCatalogEntry entry;
  final ReflectDownloadStatus status;
  final bool recommended;
  final bool tooBig;
  final bool inUse;
  final GroupedSettingsPalette palette;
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
    required this.palette,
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
    final base = TextStyle(
      fontFamily: AppConstants.font,
      color: palette.primaryText,
    );
    final s = status.state;
    final busy = s == ReflectDownloadState.downloading ||
        s == ReflectDownloadState.paused ||
        s == ReflectDownloadState.verifying;
    final canTapRow = s == ReflectDownloadState.downloaded && !inUse;

    final detailParts = <String>[
      formatReflectBytes(entry.sizeBytes),
      if (s == ReflectDownloadState.downloading)
        '${(status.progress * 100).round()}%',
      if (s == ReflectDownloadState.paused)
        '${ReflectStrings.pause.tr} · ${(status.progress * 100).round()}%',
      if (s == ReflectDownloadState.verifying) ReflectStrings.verifying.tr,
    ];

    final Widget trailing = switch (s) {
      ReflectDownloadState.notDownloaded || ReflectDownloadState.failed =>
        _CircleActionButton(
          tooltip: ReflectStrings.download.tr,
          icon: Icons.download_rounded,
          bg: recommended ? c.accent : palette.badgeFill,
          fg: recommended ? c.onAccent : palette.primaryText,
          onTap: onDownload,
        ),
      ReflectDownloadState.downloading => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _ProgressCircleButton(
              tooltip: ReflectStrings.pause.tr,
              progress: status.progress,
              icon: Icons.pause_rounded,
              trackColor: palette.controlTrack,
              accentColor: c.accent,
              iconColor: palette.primaryText,
              onTap: onPause,
            ),
            SizedBox(width: 6.w),
            _CircleActionButton(
              tooltip: AppConstants.cancel.tr,
              icon: Icons.close_rounded,
              bg: palette.badgeFill,
              fg: palette.secondaryText,
              size: 32.w,
              iconSize: 16.sp,
              onTap: onCancel,
            ),
          ],
        ),
      ReflectDownloadState.paused => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _ProgressCircleButton(
              tooltip: ReflectStrings.resume.tr,
              progress: status.progress,
              icon: Icons.play_arrow_rounded,
              trackColor: palette.controlTrack,
              accentColor: c.accent,
              iconColor: c.accent,
              onTap: onResume,
            ),
            SizedBox(width: 6.w),
            _CircleActionButton(
              tooltip: AppConstants.cancel.tr,
              icon: Icons.close_rounded,
              bg: palette.badgeFill,
              fg: palette.secondaryText,
              size: 32.w,
              iconSize: 16.sp,
              onTap: onCancel,
            ),
          ],
        ),
      ReflectDownloadState.verifying => SizedBox(
          width: 34.w,
          height: 34.w,
          child: Padding(
            padding: EdgeInsets.all(6.w),
            child: CircularProgressIndicator(
              strokeWidth: 2.4,
              color: c.accent,
              backgroundColor: palette.controlTrack,
            ),
          ),
        ),
      ReflectDownloadState.downloaded => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (inUse) ...[
              Icon(
                Icons.check_rounded,
                size: 21.sp,
                color: c.accent,
              ),
              SizedBox(width: 8.w),
            ],
            _CircleActionButton(
              tooltip: AppConstants.delete.tr,
              icon: Icons.delete_outline_rounded,
              bg: palette.badgeFill,
              fg: palette.secondaryText,
              size: 34.w,
              iconSize: 17.sp,
              onTap: onDelete,
            ),
          ],
        ),
    };

    final row = Padding(
      padding: EdgeInsetsDirectional.fromSTEB(16.w, 12.h, 14.w, 12.h),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Wrap(
                      spacing: 6.w,
                      runSpacing: 4.h,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          entry.displayName,
                          style: base.copyWith(
                            fontSize: 15.5.sp,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (recommended)
                          _StatusTag(
                            label: ReflectStrings.recommended.tr,
                            bg: c.accent.withValues(alpha: 0.14),
                            fg: c.accent,
                          ),
                      ],
                    ),
                    SizedBox(height: 3.h),
                    Wrap(
                      spacing: 6.w,
                      runSpacing: 2.h,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          detailParts.join(' · '),
                          style: base.copyWith(
                            fontSize: 12.5.sp,
                            color: palette.secondaryText,
                          ),
                        ),
                        Text(
                          '·',
                          style: base.copyWith(
                            fontSize: 12.5.sp,
                            color: palette.secondaryText,
                          ),
                        ),
                        InkWell(
                          borderRadius: BorderRadius.circular(6.r),
                          onTap: () => unawaited(
                            launchUrl(
                              Uri.parse(entry.licenceUrl),
                              mode: LaunchMode.externalApplication,
                            ),
                          ),
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 2.w,
                              vertical: 1.h,
                            ),
                            child: Text(
                              _shortLicenceLabel(),
                              style: base.copyWith(
                                fontSize: 12.5.sp,
                                fontWeight: FontWeight.w500,
                                color: palette.secondaryText,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (tooBig) ...[
                      SizedBox(height: 4.h),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: EdgeInsets.only(top: 1.h),
                            child: Icon(
                              Icons.warning_amber_rounded,
                              size: 13.5.sp,
                              color: palette.secondaryText,
                            ),
                          ),
                          SizedBox(width: 4.w),
                          Expanded(
                            child: Text(
                              ReflectStrings.notRecommendedLowRam.tr,
                              style: base.copyWith(
                                fontSize: 11.5.sp,
                                color: palette.secondaryText,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (status.errorKey != null) ...[
                      SizedBox(height: 4.h),
                      Text(
                        status.errorKey!.tr,
                        style: base.copyWith(
                          fontSize: 12.sp,
                          color: c.error,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              SizedBox(width: 10.w),
              trailing,
            ],
          ),
          if (busy) ...[
            SizedBox(height: 10.h),
            ClipRRect(
              borderRadius: BorderRadius.circular(99.r),
              child: LinearProgressIndicator(
                value:
                    s == ReflectDownloadState.verifying ? null : status.progress,
                minHeight: 3.5.h,
                color: c.accent,
                backgroundColor: palette.controlTrack,
              ),
            ),
          ],
        ],
      ),
    );

    if (!canTapRow) return row;

    return InkWell(
      onTap: onUse,
      splashColor: palette.cardHighlight,
      highlightColor: palette.cardHighlight,
      child: row,
    );
  }
}

class _StatusTag extends StatelessWidget {
  final String label;
  final Color bg;
  final Color fg;

  const _StatusTag({
    required this.label,
    required this.bg,
    required this.fg,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 7.w, vertical: 2.5.h),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20.r),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontFamily: AppConstants.font,
          fontSize: 10.5.sp,
          fontWeight: FontWeight.w600,
          color: fg,
        ),
      ),
    );
  }
}

class _CircleActionButton extends StatelessWidget {
  final String tooltip;
  final IconData icon;
  final Color bg;
  final Color fg;
  final double? size;
  final double? iconSize;
  final VoidCallback onTap;

  const _CircleActionButton({
    required this.tooltip,
    required this.icon,
    required this.bg,
    required this.fg,
    required this.onTap,
    this.size,
    this.iconSize,
  });

  @override
  Widget build(BuildContext context) {
    final dim = (size ?? 36.w).clamp(28.0, 42.0);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: bg,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: dim,
            height: dim,
            child: Icon(icon, size: iconSize ?? 18.sp, color: fg),
          ),
        ),
      ),
    );
  }
}

class _ProgressCircleButton extends StatelessWidget {
  final String tooltip;
  final double progress;
  final IconData icon;
  final Color trackColor;
  final Color accentColor;
  final Color iconColor;
  final VoidCallback onTap;

  const _ProgressCircleButton({
    required this.tooltip,
    required this.progress,
    required this.icon,
    required this.trackColor,
    required this.accentColor,
    required this.iconColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final dim = 36.w.clamp(32.0, 42.0);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: trackColor,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: dim,
            height: dim,
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox(
                  width: dim,
                  height: dim,
                  child: CircularProgressIndicator(
                    value: progress.clamp(0.0, 1.0),
                    strokeWidth: 2.5,
                    color: accentColor,
                    backgroundColor: trackColor,
                  ),
                ),
                Icon(icon, size: 18.sp, color: iconColor),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
