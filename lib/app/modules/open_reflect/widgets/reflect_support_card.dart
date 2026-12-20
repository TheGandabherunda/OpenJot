import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/constants.dart';
import '../../../core/open_reflect_strings.dart';
import '../../../core/services/open_reflect/crisis_dialer.dart';
import '../../../core/services/open_reflect/crisis_pre_check.dart';
import '../../../core/services/open_reflect/helpline_directory.dart';
import '../../../core/theme.dart';
import '../../../utils/custom_toast.dart';
import 'reflect_palette.dart';

/// Calm, prominent card shown instead of a model reply when the crisis check
/// fires. Numbers come only from the bundled offline directory, never from
/// the model.
class ReflectSupportCard extends StatelessWidget {
  final CrisisTrack track;
  final CountryHelplines helplines;
  final String? trustedContact;

  /// Shown only on the newest card of a locked chat.
  final VoidCallback? onConfirmSafe;
  final VoidCallback onChangeCountry;

  const ReflectSupportCard({
    super.key,
    required this.track,
    required this.helplines,
    required this.onChangeCountry,
    this.trustedContact,
    this.onConfirmSafe,
  });

  bool get _harmToOthers => track == CrisisTrack.harmToOthers;

  bool get _medicalEmergency => track == CrisisTrack.medicalEmergency;

  /// Any risk to others or acute medical emergency puts emergency services first.
  bool get _emergencyFirst =>
      track == CrisisTrack.harmToOthers ||
      track == CrisisTrack.both ||
      track == CrisisTrack.medicalEmergency;

  Future<void> _dial(String tel, String display) async {
    final opened = await CrisisDialer.dial(tel, display);
    if (!opened) {
      CustomToast.showToast(ReflectStrings.numberCopied.tr.replaceFirst('%s', display));
    }
  }

  Future<void> _open(Uri uri) async {
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final c = ReflectPalette.of(context);
    final bodyStyle = TextStyle(
      fontFamily: AppConstants.font,
      fontSize: 15.sp,
      height: 1.45,
      color: c.textPrimary,
    );
    final contact = trustedContact == null ? null : CrisisDialer.telUriFor(trustedContact!);

    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        margin: EdgeInsets.symmetric(vertical: 8.h),
        padding: EdgeInsets.all(18.w),
        decoration: BoxDecoration(
          color: c.raised,
          borderRadius: BorderRadius.circular(20.r),
          border: Border.all(color: c.accent.withValues(alpha: 0.35), width: 1.2),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  _medicalEmergency
                      ? Icons.emergency_rounded
                      : Icons.favorite_rounded,
                  color: c.accent,
                  size: 22.sp,
                ),
                SizedBox(width: 10.w),
                Expanded(
                  child: Text(
                    (_medicalEmergency
                            ? ReflectStrings.medicalSupportTitle
                            : ReflectStrings.supportTitle)
                        .tr,
                    style: bodyStyle.copyWith(
                      fontSize: 17.sp,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: 12.h),
            Text(
              (_medicalEmergency
                      ? ReflectStrings.supportMedicalText
                      : (_harmToOthers
                          ? ReflectStrings.supportOthersText
                          : ReflectStrings.supportSelfText))
                  .tr,
              style: bodyStyle,
            ),
            SizedBox(height: 16.h),
            if (contact != null)
              _ActionRow(
                icon: Icons.person_rounded,
                label: ReflectStrings.callTrustedContact.tr,
                detail: trustedContact!,
                emphasis: true,
                onTap: () => _dial(contact, trustedContact!),
              )
            else
              _InfoRow(
                icon: Icons.people_alt_rounded,
                text: ReflectStrings.reachTrustedPerson.tr,
              ),
            if (_emergencyFirst)
              _ActionRow(
                icon: Icons.emergency_rounded,
                label: ReflectStrings.emergencyServices.tr,
                detail: helplines.emergency.display,
                emphasis: true,
                onTap: () => _dial(helplines.emergency.tel, helplines.emergency.display),
              ),
            for (final h in helplines.helplines)
              _ActionRow(
                icon: Icons.call_rounded,
                label: '${ReflectStrings.callHelpline.tr} ${h.name}',
                detail: h.hours == null ? h.display : '${h.display} · ${h.hours}',
                emphasis: !_emergencyFirst && h == helplines.helplines.first,
                onTap: () => _dial(h.tel, h.display),
              ),
            if (!_emergencyFirst)
              _ActionRow(
                icon: Icons.emergency_rounded,
                label: ReflectStrings.emergencyServices.tr,
                detail: helplines.emergency.display,
                emphasis: false,
                onTap: () => _dial(helplines.emergency.tel, helplines.emergency.display),
              ),
            if (helplines.isFallback) ...[
              _InfoRow(icon: Icons.info_outline_rounded, text: ReflectStrings.helplineFallbackNote.tr),
              _ActionRow(
                icon: Icons.public_rounded,
                label: ReflectStrings.findAHelpline.tr,
                detail: ReflectStrings.requiresInternet.tr,
                onTap: () => _open(Uri.parse(helplines.fallbackUrl ?? HelplineDirectory.findAHelplineUrl)),
              ),
            ],
            _ActionRow(
              icon: Icons.map_rounded,
              label: ReflectStrings.findNearbyCentre.tr,
              detail: ReflectStrings.requiresInternet.tr,
              onTap: () => _open(HelplineDirectory.mentalHealthCentreMapUri()),
            ),
            SizedBox(height: 10.h),
            Text(
              ReflectStrings.callingFeelsHard.tr,
              style: bodyStyle.copyWith(fontSize: 13.5.sp, color: c.textSecondary),
            ),
            SizedBox(height: 6.h),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: onChangeCountry,
                icon: Icon(Icons.flag_rounded, size: 18.sp, color: c.textSecondary),
                label: Text(
                  helplines.country.isEmpty
                      ? ReflectStrings.changeCountry.tr
                      : '${helplines.country} · ${ReflectStrings.changeCountry.tr}',
                  style: bodyStyle.copyWith(fontSize: 13.sp, color: c.textSecondary),
                ),
              ),
            ),
            if (onConfirmSafe != null) ...[
              SizedBox(height: 6.h),
              OutlinedButton(
                onPressed: onConfirmSafe,
                style: OutlinedButton.styleFrom(
                  minimumSize: Size.fromHeight(48.h),
                  side: BorderSide(color: c.divider),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14.r)),
                ),
                child: Text(
                  ReflectStrings.iAmSafe.tr,
                  textAlign: TextAlign.center,
                  style: bodyStyle.copyWith(fontSize: 14.sp, color: c.textPrimary),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String detail;
  final bool emphasis;
  final VoidCallback onTap;

  const _ActionRow({
    required this.icon,
    required this.label,
    required this.detail,
    required this.onTap,
    this.emphasis = false,
  });

  @override
  Widget build(BuildContext context) {
    final c = ReflectPalette.of(context);
    final fg = emphasis ? c.onAccent : c.textPrimary;
    return Padding(
      padding: EdgeInsets.only(bottom: 8.h),
      child: Material(
        color: emphasis ? c.accent : c.control,
        borderRadius: BorderRadius.circular(14.r),
        child: InkWell(
          borderRadius: BorderRadius.circular(14.r),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: 52.h),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 10.h),
              child: Row(
                children: [
                  Icon(icon, color: fg, size: 22.sp),
                  SizedBox(width: 12.w),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          style: TextStyle(
                            fontFamily: AppConstants.font,
                            fontSize: 14.5.sp,
                            fontWeight: FontWeight.w600,
                            color: fg,
                          ),
                        ),
                        Text(
                          detail,
                          style: TextStyle(
                            fontFamily: AppConstants.font,
                            fontSize: 12.5.sp,
                            color: fg.withValues(alpha: 0.8),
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
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final IconData icon;
  final String text;
  const _InfoRow({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    final c = ReflectPalette.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: 8.h),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: c.textSecondary, size: 20.sp),
          SizedBox(width: 12.w),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontFamily: AppConstants.font,
                fontSize: 14.sp,
                height: 1.4,
                color: c.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
