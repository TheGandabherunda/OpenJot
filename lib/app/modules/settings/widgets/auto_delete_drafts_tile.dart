import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';

import '../../../core/constants.dart';
import 'grouped_settings_components.dart';

enum _AutoDeleteMode { sevenDays, never, custom }

typedef AutoDeleteDaysChanged = void Function(
  int days, {
  bool debounceReload,
});

/// Inline `Auto-delete Drafts` tile that lets users switch between `7 Days`,
/// `Never`, and a `Custom` day count directly inside the tile without any popup.
class AutoDeleteDraftsTile extends StatefulWidget {
  final int days;
  final GroupedSettingsPalette palette;
  final AutoDeleteDaysChanged onDaysChanged;

  const AutoDeleteDraftsTile({
    super.key,
    required this.days,
    required this.palette,
    required this.onDaysChanged,
  });

  @override
  State<AutoDeleteDraftsTile> createState() => _AutoDeleteDraftsTileState();
}

class _AutoDeleteDraftsTileState extends State<AutoDeleteDraftsTile> {
  static const int _minCustomDays = 1;
  static const int _maxCustomDays = 3650;

  late int _lastCustomDays;
  late bool _isCustomMode;
  late final TextEditingController _daysController;
  late final FocusNode _daysFocusNode;

  @override
  void initState() {
    super.initState();
    _isCustomMode = widget.days > 0 && widget.days != 7;
    _lastCustomDays = _isCustomMode ? widget.days.clamp(_minCustomDays, _maxCustomDays) : 14;
    _daysController = TextEditingController(text: '$_lastCustomDays');
    _daysFocusNode = FocusNode()..addListener(_handleFocusChange);
  }

  @override
  void didUpdateWidget(covariant AutoDeleteDraftsTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.days != oldWidget.days) {
      if (widget.days == -1) {
        _isCustomMode = false;
      } else if (widget.days != 7) {
        _isCustomMode = true;
        _lastCustomDays = widget.days.clamp(_minCustomDays, _maxCustomDays);
      }

      if (!_daysFocusNode.hasFocus && _daysController.text != '$_lastCustomDays') {
        _daysController.text = '$_lastCustomDays';
      }
    }
  }

  void _handleFocusChange() {
    if (!_daysFocusNode.hasFocus) {
      _commitTextValue(debounceReload: false);
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _daysFocusNode.removeListener(_handleFocusChange);
    _daysFocusNode.dispose();
    _daysController.dispose();
    super.dispose();
  }

  _AutoDeleteMode get _currentMode {
    if (_isCustomMode) return _AutoDeleteMode.custom;
    if (widget.days == -1) return _AutoDeleteMode.never;
    return _AutoDeleteMode.sevenDays;
  }

  String _formatCustomSegmentLabel() {
    final raw = AppConstants.custom.tr;
    final cleaned = raw.replaceAll('...', '').replaceAll('…', '').trim();
    return cleaned.isEmpty ? raw : cleaned;
  }

  String _formatTrailingValue() {
    if (widget.days == -1) return AppConstants.never.tr;
    if (widget.days == 7) return AppConstants.days7.tr;
    return '${widget.days} ${AppConstants.days.tr}';
  }

  void _onModeSelected(_AutoDeleteMode mode) {
    if (mode != _AutoDeleteMode.custom) {
      _daysFocusNode.unfocus();
    }

    switch (mode) {
      case _AutoDeleteMode.sevenDays:
        setState(() => _isCustomMode = false);
        widget.onDaysChanged(7);
        break;
      case _AutoDeleteMode.never:
        setState(() => _isCustomMode = false);
        widget.onDaysChanged(-1);
        break;
      case _AutoDeleteMode.custom:
        setState(() {
          _isCustomMode = true;
          _daysController.text = '$_lastCustomDays';
        });
        widget.onDaysChanged(_lastCustomDays);
        break;
    }
  }

  void _stepCustomDays(int delta) {
    final next = (_lastCustomDays + delta).clamp(_minCustomDays, _maxCustomDays);
    if (next == _lastCustomDays && widget.days == next) return;
    HapticFeedback.selectionClick();
    _daysFocusNode.unfocus();
    setState(() {
      _isCustomMode = true;
      _lastCustomDays = next;
      _daysController.text = '$next';
    });
    widget.onDaysChanged(next, debounceReload: true);
  }

  void _onTextChanged(String raw) {
    final parsed = int.tryParse(raw.trim());
    if (parsed == null || parsed < _minCustomDays) return;
    final clamped = parsed.clamp(_minCustomDays, _maxCustomDays);
    if (clamped != parsed) {
      _daysController.value = TextEditingValue(
        text: '$clamped',
        selection: TextSelection.collapsed(offset: '$clamped'.length),
      );
    }
    setState(() {
      _isCustomMode = true;
      _lastCustomDays = clamped;
    });
    widget.onDaysChanged(clamped, debounceReload: true);
  }

  void _commitTextValue({required bool debounceReload}) {
    final parsed = int.tryParse(_daysController.text.trim());
    final resolved = parsed == null || parsed < _minCustomDays
        ? _lastCustomDays
        : parsed.clamp(_minCustomDays, _maxCustomDays);
    if (_daysController.text != '$resolved') {
      _daysController.text = '$resolved';
    }
    if (resolved != _lastCustomDays || widget.days != resolved) {
      setState(() => _lastCustomDays = resolved);
      widget.onDaysChanged(resolved, debounceReload: debounceReload);
    }
  }

  Widget _buildStepperButton({
    required IconData icon,
    required bool enabled,
    required VoidCallback onTap,
    required GroupedSettingsPalette palette,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(8.r),
        splashColor: palette.cardHighlight,
        highlightColor: palette.cardHighlight,
        child: Container(
          width: 34.w,
          height: 30.h,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: palette.controlThumb,
            borderRadius: BorderRadius.circular(8.r),
            border: Border.all(color: palette.controlBorder, width: 0.7),
          ),
          child: Icon(
            icon,
            size: 17.sp,
            color: enabled
                ? palette.primaryText
                : palette.secondaryText.withValues(alpha: 0.35),
          ),
        ),
      ),
    );
  }

  Widget _buildCustomDaysBar(GroupedSettingsPalette palette) {
    final isFocused = _daysFocusNode.hasFocus;

    return Padding(
      padding: EdgeInsets.only(top: 10.h),
      child: Container(
        padding: EdgeInsetsDirectional.fromSTEB(12.w, 8.h, 8.w, 8.h),
        decoration: BoxDecoration(
          color: palette.controlTrack,
          borderRadius: BorderRadius.circular(12.r),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                AppConstants.days.tr,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: AppConstants.font,
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w500,
                  letterSpacing: -0.2,
                  color: palette.primaryText,
                ),
              ),
            ),
            SizedBox(width: 8.w),
            Flexible(
              flex: 2,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerEnd,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildStepperButton(
                      icon: Icons.remove_rounded,
                      enabled: _lastCustomDays > _minCustomDays,
                      onTap: () => _stepCustomDays(-1),
                      palette: palette,
                    ),
                    SizedBox(width: 6.w),
                    Container(
                      width: 54.w,
                      height: 30.h,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: palette.controlThumb,
                        borderRadius: BorderRadius.circular(8.r),
                        border: Border.all(
                          color: isFocused
                              ? palette.focusBorder
                              : palette.controlBorder,
                          width: isFocused ? 1.3 : 0.7,
                        ),
                      ),
                      child: TextField(
                        controller: _daysController,
                        focusNode: _daysFocusNode,
                        keyboardType: TextInputType.number,
                        textInputAction: TextInputAction.done,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(4),
                        ],
                        onChanged: _onTextChanged,
                        onSubmitted: (_) {
                          _commitTextValue(debounceReload: false);
                          _daysFocusNode.unfocus();
                        },
                        cursorColor: palette.focusBorder,
                        style: TextStyle(
                          fontFamily: AppConstants.font,
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.2,
                          color: palette.primaryText,
                        ),
                        decoration: const InputDecoration(
                          isDense: true,
                          filled: false,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                    ),
                    SizedBox(width: 6.w),
                    _buildStepperButton(
                      icon: Icons.add_rounded,
                      enabled: _lastCustomDays < _maxCustomDays,
                      onTap: () => _stepCustomDays(1),
                      palette: palette,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    return GroupedSettingsSegmentedTile<_AutoDeleteMode>(
      title: AppConstants.autoDeleteDrafts.tr,
      valueLabel: _formatTrailingValue(),
      icon: Icons.auto_delete_rounded,
      palette: palette,
      groupValue: _currentMode,
      options: {
        _AutoDeleteMode.sevenDays: AppConstants.days7.tr,
        _AutoDeleteMode.never: AppConstants.never.tr,
        _AutoDeleteMode.custom: _formatCustomSegmentLabel(),
      },
      onChanged: _onModeSelected,
      expandedBody: _isCustomMode ? _buildCustomDaysBar(palette) : null,
    );
  }
}
