import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Stepped or continuous capsule pill slider with animated focus height,
/// embedded stop indicators, optional default ring, and a contrast handle bar.
class CustomSliderWithTooltip extends StatefulWidget {
  final double min;
  final double max;
  final double initialValue;
  final double? defaultValue;
  final ValueChanged<double>? onChanged;
  final Color activeColor;
  final Color unfocusedActiveColor;
  final Color inactiveColor;
  final double unfocusedTrackHeight;
  final double focusedTrackHeight;
  final Duration animationDuration;
  final double animationCurvePeriod;
  final TextStyle? tooltipTextStyle;
  final Color? tooltipBackgroundColor;
  final bool showValueTooltip;
  final String? minLabel;
  final String? maxLabel;
  final TextStyle? labelTextStyle;
  final EdgeInsets unfocusedTrackPadding;
  final EdgeInsets focusedTrackPadding;
  final double gapWidth;
  final Color? dividerColor;
  final Color? inactiveDotColor;
  final int? divisions;
  final bool hapticOnCheckpoints;

  const CustomSliderWithTooltip({
    super.key,
    this.min = 0.0,
    this.max = 100.0,
    this.initialValue = 0.0,
    this.defaultValue,
    this.onChanged,
    this.activeColor = const Color(0xFF141416),
    this.unfocusedActiveColor = const Color(0xFF141416),
    this.inactiveColor = const Color(0xFFEEEEF2),
    this.unfocusedTrackHeight = 48.0,
    this.focusedTrackHeight = 52.0,
    this.animationDuration = const Duration(milliseconds: 240),
    this.animationCurvePeriod = 0.8,
    this.tooltipTextStyle,
    this.tooltipBackgroundColor,
    this.showValueTooltip = true,
    this.minLabel,
    this.maxLabel,
    this.labelTextStyle,
    this.unfocusedTrackPadding = EdgeInsets.zero,
    this.focusedTrackPadding = EdgeInsets.zero,
    this.gapWidth = 12.0,
    this.dividerColor,
    this.inactiveDotColor,
    this.divisions,
    this.hapticOnCheckpoints = true,
  }) : assert(initialValue >= min && initialValue <= max);

  @override
  State<CustomSliderWithTooltip> createState() =>
      _CustomSliderWithTooltipState();
}

class _CustomSliderWithTooltipState extends State<CustomSliderWithTooltip>
    with TickerProviderStateMixin {
  final GlobalKey _trackKey = GlobalKey();
  late final AnimationController _focusController;
  late final AnimationController _snapController;

  double _visualProgress = 0.0;
  double _snapStartProgress = 0.0;
  double _snapEndProgress = 0.0;
  double _currentSliderValue = 0.0;
  double? _lastEmittedValue;
  bool _isInteracting = false;
  bool _hasDragStarted = false;
  int? _lastHapticCheckpoint;

  double get _valueSpan => widget.max - widget.min;

  double _valueToProgress(double value) {
    if (_valueSpan <= 0) return 0.0;
    return ((value - widget.min) / _valueSpan).clamp(0.0, 1.0);
  }

  double _progressToValue(double progress) {
    return lerpDouble(widget.min, widget.max, progress.clamp(0.0, 1.0)) ??
        widget.initialValue;
  }

  int _checkpointForProgress(double progress) {
    final divs = widget.divisions;
    if (divs != null && divs > 0) {
      return (progress.clamp(0.0, 1.0) * divs).round().clamp(0, divs);
    }
    return _progressToValue(progress).round();
  }

  double _snapProgress(double progress) {
    final divs = widget.divisions;
    if (divs == null || divs <= 0) return progress.clamp(0.0, 1.0);
    return (progress.clamp(0.0, 1.0) * divs).round().clamp(0, divs) / divs;
  }

  @override
  void initState() {
    super.initState();
    _currentSliderValue = widget.initialValue;
    _visualProgress = _valueToProgress(widget.initialValue);
    _snapStartProgress = _visualProgress;
    _snapEndProgress = _visualProgress;
    _lastHapticCheckpoint = _checkpointForProgress(_visualProgress);

    _focusController = AnimationController(
      vsync: this,
      duration: widget.animationDuration,
    );

    _snapController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 210),
    )..addListener(_onSnapTick);
  }

  @override
  void didUpdateWidget(covariant CustomSliderWithTooltip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.animationDuration != oldWidget.animationDuration) {
      _focusController.duration = widget.animationDuration;
    }

    // Ignore rebuilds echoed back by our own onChanged callback.
    final isExternalValueChange =
        widget.initialValue != oldWidget.initialValue &&
            widget.initialValue != _lastEmittedValue;

    if (isExternalValueChange && !_hasDragStarted) {
      final nextProgress = _valueToProgress(widget.initialValue);
      _currentSliderValue = widget.initialValue;
      _lastHapticCheckpoint = _checkpointForProgress(nextProgress);
      _animateProgressTo(nextProgress, emitChanges: false);
    }
  }

  @override
  void dispose() {
    _focusController.dispose();
    _snapController.removeListener(_onSnapTick);
    _snapController.dispose();
    super.dispose();
  }

  void _onSnapTick() {
    final curved = Curves.easeOutCubic.transform(_snapController.value);
    final nextProgress =
        lerpDouble(_snapStartProgress, _snapEndProgress, curved)!
            .clamp(0.0, 1.0);
    setState(() {
      _visualProgress = nextProgress;
    });
  }

  void _animateProgressTo(double targetProgress, {required bool emitChanges}) {
    final clampedTarget = targetProgress.clamp(0.0, 1.0);
    _snapStartProgress = _visualProgress;
    _snapEndProgress = clampedTarget;

    if ((clampedTarget - _visualProgress).abs() < 0.0005) {
      _snapController.stop();
      setState(() {
        _visualProgress = clampedTarget;
      });
    } else {
      _snapController.forward(from: 0.0);
    }

    if (emitChanges) {
      _emitValueForProgress(clampedTarget);
    }
  }

  void _emitValueForProgress(double progress, {bool triggerHaptics = false}) {
    final newValue = _progressToValue(progress);
    final newCheckpoint = _checkpointForProgress(progress);
    final prevCheckpoint = _lastHapticCheckpoint;

    if (triggerHaptics &&
        widget.hapticOnCheckpoints &&
        _isInteracting &&
        newCheckpoint != prevCheckpoint) {
      HapticFeedback.selectionClick();
    }
    _lastHapticCheckpoint = newCheckpoint;

    if (newValue != _currentSliderValue) {
      _currentSliderValue = newValue;
      _lastEmittedValue = newValue;
      widget.onChanged?.call(newValue);
    }
  }

  void _startInteraction() {
    if (_isInteracting || !mounted) return;
    setState(() {
      _isInteracting = true;
    });
    _focusController.animateTo(
      1.0,
      duration: widget.animationDuration,
      curve: Curves.easeOutCubic,
    );
  }

  void _endInteraction() {
    if (!_isInteracting || !mounted) return;
    final bool wasDragging = _hasDragStarted;
    _hasDragStarted = false;
    setState(() {
      _isInteracting = false;
    });
    _focusController.animateBack(
      0.0,
      duration: widget.animationDuration,
      curve: Curves.easeOutCubic,
    );
    if (wasDragging && widget.divisions != null && widget.divisions! > 0) {
      _animateProgressTo(_snapProgress(_visualProgress), emitChanges: true);
    }
  }

  double _globalToProgress(
    Offset globalPosition,
    TextDirection textDirection,
  ) {
    final renderBox =
        (_trackKey.currentContext?.findRenderObject() ??
            context.findRenderObject()) as RenderBox?;
    if (renderBox == null || !renderBox.hasSize) return _visualProgress;

    final double maxWidth = renderBox.size.width;
    final pad = EdgeInsets.lerp(
      widget.unfocusedTrackPadding,
      widget.focusedTrackPadding,
      _focusController.value,
    )!;
    final trackHeight = lerpDouble(
      widget.unfocusedTrackHeight,
      widget.focusedTrackHeight,
      _focusController.value,
    )!;
    final trackWidth = math.max(trackHeight, maxWidth - pad.horizontal);
    final radius = trackHeight / 2.0;
    final usableSpan = math.max(1.0, trackWidth - trackHeight);

    final localDx = renderBox.globalToLocal(globalPosition).dx - pad.left;
    final raw = ((localDx - radius) / usableSpan).clamp(0.0, 1.0);
    return textDirection == TextDirection.rtl ? 1.0 - raw : raw;
  }

  void _handleTapDown(
    Offset globalPosition,
    TextDirection textDirection,
  ) {
    _startInteraction();
    final raw = _globalToProgress(globalPosition, textDirection);
    final target = (widget.divisions != null && widget.divisions! > 0)
        ? _snapProgress(raw)
        : raw;

    if ((target - _snapEndProgress).abs() < 0.0005 && _isInteracting) {
      return;
    }

    final newCheckpoint = _checkpointForProgress(target);
    if (widget.hapticOnCheckpoints && newCheckpoint != _lastHapticCheckpoint) {
      HapticFeedback.selectionClick();
    }
    _lastHapticCheckpoint = newCheckpoint;

    _animateProgressTo(target, emitChanges: true);
  }

  void _handleDragUpdate(
    Offset globalPosition,
    TextDirection textDirection,
  ) {
    _hasDragStarted = true;
    _snapController.stop();
    final raw = _globalToProgress(globalPosition, textDirection);
    setState(() {
      _visualProgress = raw;
    });
    _emitValueForProgress(raw, triggerHaptics: true);
  }

  int? get _defaultStopIndex {
    final def = widget.defaultValue;
    final divs = widget.divisions;
    if (def == null || divs == null || divs <= 0) return null;
    final p = _valueToProgress(def);
    return (p * divs).round().clamp(0, divs);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textDirection = Directionality.of(context);
    final bool isDark = theme.brightness == Brightness.dark;

    final defaultTooltipTextStyle = widget.tooltipTextStyle ??
        theme.textTheme.bodyMedium?.copyWith(
          color: Colors.white,
          fontWeight: FontWeight.bold,
        ) ??
        const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.bold,
        );

    final defaultLabelTextStyle = widget.labelTextStyle ??
        theme.textTheme.bodySmall?.copyWith(
          color: isDark ? Colors.grey.shade400 : Colors.grey.shade700,
          fontWeight: FontWeight.w600,
        ) ??
        const TextStyle(
          color: Colors.grey,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        );

    final defaultTooltipBackgroundColor =
        widget.tooltipBackgroundColor ?? theme.colorScheme.primary;

    final double maxTrackHeight = math.max(
      widget.unfocusedTrackHeight,
      widget.focusedTrackHeight,
    );
    final bool hasLabels = widget.minLabel != null || widget.maxLabel != null;

    return Semantics(
      slider: true,
      value: _currentSliderValue.round().toString(),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragDown: (details) => _handleTapDown(
          details.globalPosition,
          textDirection,
        ),
        onHorizontalDragStart: (details) {
          _hasDragStarted = true;
          _startInteraction();
          _handleDragUpdate(
            details.globalPosition,
            textDirection,
          );
        },
        onHorizontalDragUpdate: (details) => _handleDragUpdate(
          details.globalPosition,
          textDirection,
        ),
        onHorizontalDragEnd: (_) => _endInteraction(),
        onHorizontalDragCancel: () {
          if (_hasDragStarted) {
            _endInteraction();
          }
        },
        onTapDown: (details) => _handleTapDown(
          details.globalPosition,
          textDirection,
        ),
        onTapUp: (_) => _endInteraction(),
        onTapCancel: () {
          // Defer until gesture arena settles so horizontal drag winning does not end focus mid-drag.
          scheduleMicrotask(() {
            if (mounted && !_hasDragStarted) {
              _endInteraction();
            }
          });
        },
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.showValueTooltip) const SizedBox(height: 28.0),
            AnimatedBuilder(
              animation: _focusController,
              builder: (context, _) {
                final t = _focusController.value;
                final currentHeight = lerpDouble(
                  widget.unfocusedTrackHeight,
                  widget.focusedTrackHeight,
                  t,
                )!;
                final currentPadding = EdgeInsets.lerp(
                  widget.unfocusedTrackPadding,
                  widget.focusedTrackPadding,
                  t,
                )!;
                final currentActiveColor = Color.lerp(
                  widget.unfocusedActiveColor,
                  widget.activeColor,
                  t,
                )!;

                return SizedBox(
                  key: _trackKey,
                  height: maxTrackHeight,
                  width: double.infinity,
                  child: Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.center,
                    children: [
                      Positioned.fill(
                        child: CustomPaint(
                          painter: _CapsuleSliderPainter(
                            progress: _visualProgress,
                            trackHeight: currentHeight,
                            trackPadding: currentPadding,
                            activeColor: currentActiveColor,
                            inactiveColor: widget.inactiveColor,
                            dividerColor: widget.dividerColor,
                            inactiveDotColor: widget.inactiveDotColor ??
                                (isDark
                                    ? Colors.white.withValues(alpha: 0.32)
                                    : Colors.black.withValues(alpha: 0.28)),
                            divisions: widget.divisions,
                            defaultStopIndex: _defaultStopIndex,
                            focusFactor: t,
                            textDirection: textDirection,
                          ),
                        ),
                      ),
                      if (widget.showValueTooltip)
                        Positioned.fill(
                          child: CustomSingleChildLayout(
                            delegate: _ThumbTooltipLayoutDelegate(
                              progress: _visualProgress,
                              trackHeight: currentHeight,
                              trackPadding: currentPadding,
                              textDirection: textDirection,
                            ),
                            child: AnimatedOpacity(
                              duration: const Duration(milliseconds: 160),
                              curve: Curves.easeOutCubic,
                              opacity: _isInteracting ? 1.0 : 0.0,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: defaultTooltipBackgroundColor,
                                  borderRadius: BorderRadius.circular(8),
                                  boxShadow: [
                                    BoxShadow(
                                      color:
                                          Colors.black.withValues(alpha: 0.18),
                                      blurRadius: 4,
                                      offset: const Offset(0, 2),
                                    ),
                                  ],
                                ),
                                child: Text(
                                  _currentSliderValue.round().toString(),
                                  style: defaultTooltipTextStyle,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
            if (hasLabels) ...[
              const SizedBox(height: 10.0),
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: widget.unfocusedTrackPadding.horizontal / 2,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    if (widget.minLabel != null)
                      Flexible(
                        child: Text(
                          widget.minLabel!,
                          style: defaultLabelTextStyle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      )
                    else
                      const SizedBox.shrink(),
                    const SizedBox(width: 12.0),
                    if (widget.maxLabel != null)
                      Flexible(
                        child: Text(
                          widget.maxLabel!,
                          style: defaultLabelTextStyle,
                          textAlign: TextAlign.end,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      )
                    else
                      const SizedBox.shrink(),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ThumbTooltipLayoutDelegate extends SingleChildLayoutDelegate {
  final double progress;
  final double trackHeight;
  final EdgeInsets trackPadding;
  final TextDirection textDirection;

  const _ThumbTooltipLayoutDelegate({
    required this.progress,
    required this.trackHeight,
    required this.trackPadding,
    required this.textDirection,
  });

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final trackWidth = math.max(
      trackHeight,
      size.width - trackPadding.horizontal,
    );
    final radius = trackHeight / 2.0;
    final usableSpan = math.max(0.0, trackWidth - trackHeight);
    final thumbCenterX = trackPadding.left +
        (textDirection == TextDirection.rtl
            ? trackWidth - radius - progress * usableSpan
            : radius + progress * usableSpan);
    return Offset(
      thumbCenterX - childSize.width / 2.0,
      -(childSize.height + 6.0),
    );
  }

  @override
  bool shouldRelayout(covariant _ThumbTooltipLayoutDelegate oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.trackHeight != trackHeight ||
        oldDelegate.trackPadding != trackPadding ||
        oldDelegate.textDirection != textDirection;
  }
}

class _CapsuleSliderPainter extends CustomPainter {
  final double progress;
  final double trackHeight;
  final EdgeInsets trackPadding;
  final Color activeColor;
  final Color inactiveColor;
  final Color? dividerColor;
  final Color inactiveDotColor;
  final int? divisions;
  final int? defaultStopIndex;
  final double focusFactor;
  final TextDirection textDirection;

  const _CapsuleSliderPainter({
    required this.progress,
    required this.trackHeight,
    required this.trackPadding,
    required this.activeColor,
    required this.inactiveColor,
    required this.dividerColor,
    required this.inactiveDotColor,
    required this.divisions,
    required this.defaultStopIndex,
    required this.focusFactor,
    required this.textDirection,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final double left = trackPadding.left;
    final double right = size.width - trackPadding.right;
    if (right <= left || size.height <= 0) return;

    final double h = math.min(trackHeight, right - left).clamp(8.0, size.height);
    final double r = h / 2.0;

    final double top = (size.height - h) / 2.0;
    final Rect outerRect = Rect.fromLTRB(left, top, right, top + h);
    final RRect outerRRect = RRect.fromRectAndRadius(
      outerRect,
      Radius.circular(r),
    );

    // 1. Outer capsule track (unfilled background)
    canvas.drawRRect(outerRRect, Paint()..color = inactiveColor);

    canvas.save();
    canvas.clipRRect(outerRRect);

    final bool isRtl = textDirection == TextDirection.rtl;
    final double usableSpan = math.max(0.0, outerRect.width - h);
    final double thumbX = isRtl
        ? outerRect.right - r - progress * usableSpan
        : outerRect.left + r + progress * usableSpan;

    // 2. Active filled capsule ending with a semicircular cap centered around thumbX
    final Rect activeRect = isRtl
        ? Rect.fromLTRB(
            (thumbX - r).clamp(outerRect.left, outerRect.right - h),
            outerRect.top,
            outerRect.right,
            outerRect.bottom,
          )
        : Rect.fromLTRB(
            outerRect.left,
            outerRect.top,
            (thumbX + r).clamp(outerRect.left + h, outerRect.right),
            outerRect.bottom,
          );
    final RRect activeRRect = RRect.fromRectAndRadius(
      activeRect,
      Radius.circular(r),
    );
    canvas.drawRRect(activeRRect, Paint()..color = activeColor);

    // High-contrast foreground inside the active filled pill.
    final Color autoOnActive = activeColor.computeLuminance() > 0.46
        ? const Color(0xFF18181B)
        : Colors.white;
    final Color barColor = dividerColor ?? autoOnActive;

    final double knobRadius = h * 0.275;

    // 3. Discrete step dots + optional default hollow ring
    final int divs = divisions ?? 0;
    if (divs > 0 && usableSpan > 0) {
      for (int i = 0; i <= divs; i++) {
        final double stopFrac = i / divs;
        final double stopX = isRtl
            ? outerRect.right - r - stopFrac * usableSpan
            : outerRect.left + r + stopFrac * usableSpan;

        // Smoothly fade markers directly covered by the translucent thumb circle.
        final double dist = (stopX - thumbX).abs();
        final double hideThreshold = knobRadius * 0.95;
        final double fadeStart = knobRadius * 0.45;
        final double visibility =
            ((dist - fadeStart) / (hideThreshold - fadeStart)).clamp(0.0, 1.0);
        if (visibility <= 0.02) continue;

        final bool insideActive = isRtl
            ? stopX > activeRect.left + 4.0
            : stopX < activeRect.right - 4.0;
        final Color baseColor = insideActive
            ? autoOnActive.withValues(alpha: 0.52)
            : inactiveDotColor;
        final Color dotColor =
            baseColor.withValues(alpha: baseColor.a * visibility);

        final Offset center = Offset(stopX, outerRect.center.dy);
        if (defaultStopIndex == i) {
          final Paint ringPaint = Paint()
            ..color = dotColor
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.7;
          canvas.drawCircle(center, 3.8, ringPaint);
        } else {
          canvas.drawCircle(center, 2.2, Paint()..color = dotColor);
        }
      }
    }

    // 4. Translucent circular thumb halo + crisp vertical indicator bar '|'
    final Offset thumbCenter = Offset(thumbX, outerRect.center.dy);
    final Paint knobFill = Paint()
      ..color = autoOnActive.withValues(alpha: 0.11 + (0.06 * focusFactor));
    final Paint knobStroke = Paint()
      ..color = autoOnActive.withValues(alpha: 0.15 + (0.10 * focusFactor))
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    canvas.drawCircle(thumbCenter, knobRadius, knobFill);
    canvas.drawCircle(thumbCenter, knobRadius, knobStroke);

    const double barWidth = 3.0;
    final double barHeight = knobRadius * 1.75;
    final double barCenterX =
        isRtl ? thumbX - knobRadius * 0.85 : thumbX + knobRadius * 0.85;
    final RRect barRRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(barCenterX, outerRect.center.dy),
        width: barWidth,
        height: barHeight,
      ),
      const Radius.circular(barWidth / 2.0),
    );
    canvas.drawRRect(barRRect, Paint()..color = barColor);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _CapsuleSliderPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.trackHeight != trackHeight ||
        oldDelegate.trackPadding != trackPadding ||
        oldDelegate.activeColor != activeColor ||
        oldDelegate.inactiveColor != inactiveColor ||
        oldDelegate.dividerColor != dividerColor ||
        oldDelegate.inactiveDotColor != inactiveDotColor ||
        oldDelegate.divisions != divisions ||
        oldDelegate.defaultStopIndex != defaultStopIndex ||
        oldDelegate.focusFactor != focusFactor ||
        oldDelegate.textDirection != textDirection;
  }
}
