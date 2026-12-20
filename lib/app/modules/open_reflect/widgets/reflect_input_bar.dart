import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';
import 'package:smooth_corner/smooth_corner.dart';

import '../../../core/constants.dart';
import '../../../core/open_reflect_strings.dart';
import '../../../core/services/open_reflect/model_catalog.dart';
import 'reflect_palette.dart';

/// Composer box for OpenReflect:
/// - Compact single-row pill when unfocused & empty, expanding to a two-row
///   card with a model selector chip while typing or focused.
/// - Dashed outline in Temporary Chat mode so incognito state is unmistakable.
/// - High-contrast Voice Mode / Send / Stop circular action button on the right.
class ReflectInputBar extends StatefulWidget {
  final bool generating;
  final bool enabled;
  final bool temporary;
  final bool showVoiceMode;
  final String? modelLabel;
  final List<ReflectCatalogEntry> availableModels;
  final String? selectedModelId;
  final ValueChanged<ReflectCatalogEntry>? onSelectModel;
  final ValueChanged<String> onSend;
  final VoidCallback onStop;
  final VoidCallback? onVoiceMode;
  final VoidCallback? onOpenModels;

  const ReflectInputBar({
    super.key,
    required this.generating,
    required this.onSend,
    required this.onStop,
    this.onVoiceMode,
    this.enabled = true,
    this.temporary = false,
    this.showVoiceMode = false,
    this.modelLabel,
    this.availableModels = const <ReflectCatalogEntry>[],
    this.selectedModelId,
    this.onSelectModel,
    this.onOpenModels,
  });

  @override
  State<ReflectInputBar> createState() => _ReflectInputBarState();
}

class _ReflectInputBarState extends State<ReflectInputBar>
    with SingleTickerProviderStateMixin {
  final TextEditingController _text = TextEditingController();
  final FocusNode _focus = FocusNode();
  final GlobalKey _fieldKey = GlobalKey();
  final LayerLink _menuLink = LayerLink();
  final OverlayPortalController _menuController = OverlayPortalController();
  final Object _tapGroup = Object();
  late final AnimationController _expandAnim;
  bool _hasText = false;
  bool _isFocused = false;
  bool _menuOpen = false;

  void _syncExpand() {
    _expandAnim.animateTo(
      _expanded ? 1.0 : 0.0,
      curve: Curves.easeOutCubic,
    );
  }

  void _hideMenu() {
    if (!_menuOpen) return;
    _menuOpen = false;
    if (_menuController.isShowing) _menuController.hide();
    if (mounted) setState(() {});
  }

  void _toggleMenu() {
    if (_menuOpen) {
      _hideMenu();
      return;
    }
    _menuOpen = true;
    if (!_menuController.isShowing) _menuController.show();
    setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _expandAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
      reverseDuration: const Duration(milliseconds: 200),
    );
    _text.addListener(() {
      final has = _text.text.trim().isNotEmpty;
      if (has != _hasText) setState(() => _hasText = has);
    });
    _focus.addListener(() {
      if (_focus.hasFocus != _isFocused) {
        setState(() => _isFocused = _focus.hasFocus);
        if (!_expanded) _hideMenu();
        _syncExpand();
      }
    });
  }

  @override
  void didUpdateWidget(covariant ReflectInputBar old) {
    super.didUpdateWidget(old);
    if (widget.availableModels.length <= 1 && _menuOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _hideMenu();
      });
    }
  }

  @override
  void dispose() {
    _expandAnim.dispose();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _send() {
    final t = _text.text.trim();
    if (t.isEmpty) return;
    widget.onSend(t);
    _text.clear();
  }

  bool get _expanded => _isFocused;

  @override
  Widget build(BuildContext context) {
    final c = ReflectPalette.of(context);
    final double buttonSize = 38.w.clamp(38.0, 44.0);

    final Widget primaryCircle;
    if (widget.generating) {
      primaryCircle = _CircleActionButton(
        tooltip: ReflectStrings.stop.tr,
        background: c.accent,
        foreground: c.onAccent,
        icon: Icons.stop_rounded,
        onTap: widget.onStop,
      );
    } else if (!_hasText && widget.showVoiceMode) {
      primaryCircle = _CircleActionButton(
        tooltip: ReflectStrings.voiceMode.tr,
        background: c.surfaceActionBg,
        foreground: c.surfaceActionFg,
        icon: Icons.graphic_eq_rounded,
        onTap: widget.enabled ? widget.onVoiceMode : null,
      );
    } else {
      primaryCircle = _CircleActionButton(
        tooltip: ReflectStrings.send.tr,
        background: c.accent,
        foreground: c.onAccent,
        icon: Icons.arrow_upward_rounded,
        onTap: (widget.enabled && _hasText) ? _send : null,
      );
    }

    return TapRegion(
      groupId: _tapGroup,
      onTapOutside: (_) {
        _hideMenu();
        if (_focus.hasFocus) _focus.unfocus();
      },
      child: AnimatedBuilder(
        animation: _expandAnim,
        builder: (context, _) {
          final t = Curves.easeOutCubic.transform(_expandAnim.value);
          final radius = lerpDouble(48.r, 28.r, t)!;
          final actionsWidth = buttonSize;

          final field = TextField(
            key: _fieldKey,
            controller: _text,
            focusNode: _focus,
            enabled: widget.enabled,
            minLines: 1,
            maxLines: 5,
            textCapitalization: TextCapitalization.sentences,
            keyboardType: TextInputType.multiline,
            style: TextStyle(
              fontFamily: AppConstants.font,
              fontSize: 15.sp,
              height: 1.35,
              color: c.textPrimary,
            ),
            cursorColor: c.accent,
            decoration: InputDecoration(
              isDense: true,
              filled: false,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              disabledBorder: InputBorder.none,
              hintText: ReflectStrings.messageHint.tr,
              hintStyle: TextStyle(
                fontFamily: AppConstants.font,
                fontSize: 15.sp,
                color: c.textSecondary,
              ),
              contentPadding: EdgeInsets.symmetric(
                horizontal: lerpDouble(4.w, 6.w, t)!,
                vertical: lerpDouble(9.h, 5.h, t)!,
              ),
            ),
          );

          final chipOpacity = const Interval(0.25, 1.0).transform(t);
          final available = widget.availableModels;
          final bool multipleAvailable = available.length > 1;
          ReflectCatalogEntry? activeEntry;
          if (available.isNotEmpty) {
            activeEntry = available.firstWhere(
              (m) => m.id == widget.selectedModelId,
              orElse: () => available.first,
            );
          }
          final String? chipLabel = activeEntry?.displayName ?? widget.modelLabel;
          final VoidCallback? chipTap = available.isEmpty
              ? widget.onOpenModels
              : (multipleAvailable ? _toggleMenu : null);
          final bool showChevron =
              multipleAvailable || (available.isEmpty && widget.onOpenModels != null);

          Widget buildChip() {
            if (chipLabel == null) return const SizedBox.shrink();
            final chip = _ModelChip(
              label: chipLabel,
              palette: c,
              showDropdown: showChevron,
              menuOpen: _menuOpen && multipleAvailable,
              onTap: chipTap,
            );
            if (!multipleAvailable) return chip;
            final dir = Directionality.of(context);
            return CompositedTransformTarget(
              link: _menuLink,
              child: OverlayPortal(
                controller: _menuController,
                overlayChildBuilder: (overlayContext) {
                  final mc = ReflectPalette.of(overlayContext);
                  final overlayDir = Directionality.of(overlayContext);
                  return Align(
                    alignment: Alignment.topLeft,
                    child: CompositedTransformFollower(
                      link: _menuLink,
                      showWhenUnlinked: false,
                      targetAnchor: AlignmentDirectional.topStart.resolve(dir),
                      followerAnchor:
                          AlignmentDirectional.bottomStart.resolve(overlayDir),
                      offset: Offset(0, -8.h),
                      child: TapRegion(
                        groupId: _tapGroup,
                        child: TweenAnimationBuilder<double>(
                          tween: Tween<double>(begin: 0.0, end: 1.0),
                          duration: const Duration(milliseconds: 170),
                          curve: Curves.easeOutCubic,
                          builder: (context, v, child) => Opacity(
                            opacity: v,
                            child: Transform.scale(
                              scale: 0.94 + 0.06 * v,
                              alignment: AlignmentDirectional.bottomStart
                                  .resolve(overlayDir),
                              child: child,
                            ),
                          ),
                          child: _ModelDropdownMenu(
                            models: available,
                            selectedId: activeEntry?.id,
                            palette: mc,
                            onSelect: (entry) {
                              _hideMenu();
                              widget.onSelectModel?.call(entry);
                            },
                          ),
                        ),
                      ),
                    ),
                  );
                },
                child: chip,
              ),
            );
          }

          return CustomPaint(
            foregroundPainter: widget.temporary
                ? _DashedRRectPainter(
                    color: c.textSecondary.withValues(alpha: 0.45),
                    radius: radius,
                    strokeWidth: 1.25,
                  )
                : null,
            child: DecoratedBox(
              decoration: ShapeDecoration(
                color: c.inputBackground.withValues(alpha: 0.92),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(radius),
                ),
              ),
              child: Padding(
                padding: EdgeInsetsDirectional.fromSTEB(
                  lerpDouble(16.w, 14.w, t)!,
                  lerpDouble(6.h, 10.h, t)!,
                  lerpDouble(6.w, 8.w, t)!,
                  lerpDouble(6.h, 8.h, t)!,
                ),
                child: Stack(
                  children: [
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: EdgeInsetsDirectional.only(
                            end: actionsWidth * (1.0 - t),
                          ),
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              minHeight: buttonSize * (1.0 - t),
                            ),
                            child: Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: field,
                            ),
                          ),
                        ),
                        if (t > 0.001)
                          ClipRect(
                            child: Align(
                              alignment: AlignmentDirectional.bottomStart,
                              heightFactor: t,
                              child: Padding(
                                padding: EdgeInsetsDirectional.only(
                                  top: 6.h,
                                  end: actionsWidth + 6.w,
                                ),
                                child: ConstrainedBox(
                                  constraints:
                                      BoxConstraints(minHeight: buttonSize),
                                  child: Align(
                                    alignment: AlignmentDirectional.centerStart,
                                    child: Opacity(
                                      opacity: chipOpacity,
                                      child: buildChip(),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          )
                        else
                          const SizedBox.shrink(),
                      ],
                    ),
                    PositionedDirectional(
                      end: 0,
                      bottom: 0,
                      height: buttonSize,
                      child: primaryCircle,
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
}

class _CircleActionButton extends StatelessWidget {
  final String tooltip;
  final Color background;
  final Color foreground;
  final IconData icon;
  final VoidCallback? onTap;

  const _CircleActionButton({
    required this.tooltip,
    required this.background,
    required this.foreground,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final size = 38.w.clamp(38.0, 44.0);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: onTap == null ? background.withValues(alpha: 0.45) : background,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: size,
            height: size,
            child: Center(
              child: Icon(icon, size: 20.sp, color: foreground),
            ),
          ),
        ),
      ),
    );
  }
}

class _ModelChip extends StatelessWidget {
  final String label;
  final ReflectPalette palette;
  final bool showDropdown;
  final bool menuOpen;
  final VoidCallback? onTap;

  const _ModelChip({
    required this.label,
    required this.palette,
    required this.showDropdown,
    required this.menuOpen,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final content = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: showDropdown ? 10.w : 12.w,
        vertical: 7.h,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: AppConstants.font,
                fontSize: 12.5.sp,
                fontWeight: FontWeight.w500,
                color: palette.textPrimary,
              ),
            ),
          ),
          if (showDropdown) ...[
            SizedBox(width: 2.w),
            AnimatedRotation(
              turns: menuOpen ? 0.5 : 0.0,
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              child: Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 16.sp,
                color: palette.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );

    return Material(
      color: palette.chipFill,
      shape: SmoothRectangleBorder(
        borderRadius: BorderRadius.circular(14.r),
        smoothness: 0.8,
      ),
      clipBehavior: Clip.antiAlias,
      child: onTap != null
          ? InkWell(onTap: onTap, child: content)
          : content,
    );
  }
}

String _formatCompactBytes(int bytes) {
  const gb = 1024 * 1024 * 1024;
  const mb = 1024 * 1024;
  if (bytes >= gb) return '${(bytes / gb).toStringAsFixed(1)} GB';
  return '${(bytes / mb).round()} MB';
}

class _ModelDropdownMenu extends StatelessWidget {
  final List<ReflectCatalogEntry> models;
  final String? selectedId;
  final ReflectPalette palette;
  final ValueChanged<ReflectCatalogEntry> onSelect;

  const _ModelDropdownMenu({
    required this.models,
    required this.selectedId,
    required this.palette,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 224.w.clamp(192.0, 252.0),
      child: Material(
        color: palette.raised,
        elevation: 8,
        shadowColor: palette.scrim,
        shape: SmoothRectangleBorder(
          borderRadius: BorderRadius.circular(18.r),
          smoothness: 0.8,
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 6.h),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < models.length; i++) ...[
                if (i > 0)
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 14.w),
                    child: Container(height: 0.6, color: palette.divider),
                  ),
                _ModelDropdownItem(
                  entry: models[i],
                  selected: models[i].id == selectedId,
                  palette: palette,
                  onTap: () => onSelect(models[i]),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ModelDropdownItem extends StatelessWidget {
  final ReflectCatalogEntry entry;
  final bool selected;
  final ReflectPalette palette;
  final VoidCallback onTap;

  const _ModelDropdownItem({
    required this.entry,
    required this.selected,
    required this.palette,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 10.h),
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: AppConstants.font,
                      fontSize: 13.5.sp,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: palette.textPrimary,
                    ),
                  ),
                  SizedBox(height: 2.h),
                  Text(
                    _formatCompactBytes(entry.sizeBytes),
                    style: TextStyle(
                      fontFamily: AppConstants.font,
                      fontSize: 11.5.sp,
                      color: palette.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(width: 10.w),
            if (selected)
              Icon(
                Icons.check_rounded,
                size: 18.sp,
                color: palette.accent,
              )
            else
              SizedBox(width: 18.sp),
          ],
        ),
      ),
    );
  }
}

class _DashedRRectPainter extends CustomPainter {
  final Color color;
  final double radius;
  final double strokeWidth;

  const _DashedRRectPainter({
    required this.color,
    required this.radius,
    required this.strokeWidth,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final effectiveRadius = radius.clamp(0.0, size.shortestSide / 2);
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(effectiveRadius),
    ).deflate(strokeWidth / 2);
    final path = Path()..addRRect(rrect);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = strokeWidth;

    const dash = 5.0;
    const gap = 4.5;
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final next = (distance + dash).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), paint);
        distance += dash + gap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRRectPainter old) =>
      old.color != color ||
      old.radius != radius ||
      old.strokeWidth != strokeWidth;
}
