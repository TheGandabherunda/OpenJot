import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Wraps the Home "+" button.
///
/// - [enabled] false: adds nothing. No gesture recognizer, no painter, so the
///   button behaves exactly like standard OpenJot. The widget tree keeps the
///   same shape either way, so switching OpenReflect on or off never recreates
///   the button.
/// - [enabled] true: a quick tap still goes to the child (Quick Entry).
///   Holding past [startDelay] grows an expanding radial halftone dot-matrix
///   halo over [holdDuration]; when it completes, [onHoldComplete] runs
///   (with a haptic) and the halo clears once the chat sheet starts opening.
///   Lifting the finger, dragging away or scrolling before that lets the dots
///   fade. The effect never starts on a quick tap.
class ReflectHoldRing extends StatefulWidget {
  final Widget child;
  final VoidCallback onHoldComplete;
  final Color ringColor;
  final bool enabled;
  final double ringWidth;
  final Duration startDelay;
  final Duration holdDuration;

  const ReflectHoldRing({
    super.key,
    required this.child,
    required this.onHoldComplete,
    required this.ringColor,
    this.enabled = true,
    this.ringWidth = 3,
    this.startDelay = const Duration(milliseconds: 320),
    this.holdDuration = const Duration(milliseconds: 420),
  });

  @override
  State<ReflectHoldRing> createState() => _ReflectHoldRingState();
}

class _ReflectHoldRingState extends State<ReflectHoldRing>
    with SingleTickerProviderStateMixin {
  late final AnimationController _fill = AnimationController(
    vsync: this,
    duration: widget.holdDuration,
    reverseDuration: const Duration(milliseconds: 160),
  )..addStatusListener(_onFillStatus);

  bool _holding = false;

  /// The long-press won the gesture (the child's tap is already cancelled):
  /// the ring starts filling.
  void _onHoldStart(LongPressStartDetails _) {
    _holding = true;
    HapticFeedback.selectionClick();
    _fill.forward(from: 0);
  }

  void _onHoldRelease(LongPressEndDetails _) => _onHoldEnd();

  void _onHoldEnd() {
    _holding = false;
    if (_fill.status != AnimationStatus.completed && _fill.value > 0) {
      _fill.reverse();
    }
  }

  void _onFillStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed || !_holding) return;
    _holding = false;
    HapticFeedback.mediumImpact();
    // Clear the dots after the sheet starts opening so no post-completion
    // animation continues behind the sheet.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _fill.value = 0;
    });
    widget.onHoldComplete();
  }

  @override
  void didUpdateWidget(covariant ReflectHoldRing old) {
    super.didUpdateWidget(old);
    if (old.holdDuration != widget.holdDuration) {
      _fill.duration = widget.holdDuration;
    }
    if (!widget.enabled && (_holding || _fill.value > 0)) {
      _holding = false;
      _fill.value = 0;
    }
  }

  @override
  void dispose() {
    _fill
      ..removeStatusListener(_onFillStatus)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.enabled;
    return RawGestureDetector(
      behavior: HitTestBehavior.deferToChild,
      gestures: enabled
          ? <Type, GestureRecognizerFactory>{
              LongPressGestureRecognizer:
                  GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
                () => LongPressGestureRecognizer(duration: widget.startDelay),
                (r) => r
                  ..onLongPressStart = _onHoldStart
                  ..onLongPressEnd = _onHoldRelease
                  ..onLongPressCancel = _onHoldEnd,
              ),
            }
          : const <Type, GestureRecognizerFactory>{},
      child: CustomPaint(
        foregroundPainter: enabled
            ? _HoldDotsPainter(
                progress: _fill,
                color: widget.ringColor,
              )
            : null,
        child: widget.child,
      ),
    );
  }
}

class _HoldDotsPainter extends CustomPainter {
  final Animation<double> progress;
  final Color color;

  _HoldDotsPainter({
    required this.progress,
    required this.color,
  }) : super(repaint: progress);

  @override
  void paint(Canvas canvas, Size size) {
    final raw = progress.value;
    if (raw <= 0) return;

    final t = Curves.easeOutQuad.transform(raw);
    final center = Offset(size.width / 2, size.height / 2);
    final buttonRadius = size.shortestSide / 2;
    final double ringStep = (buttonRadius * 0.175).clamp(4.8, 6.6);
    const int ringCount = 11;
    final double baseR0 = buttonRadius + ringStep * 0.7;
    final double outwardDrift = ringStep * 2.4 * t;
    final double r0 = baseR0 + outwardDrift * 0.25;
    final double rEnd = baseR0 + (ringCount - 1) * ringStep + outwardDrift;
    final double activeReach =
        lerpDouble(r0 + ringStep * 2.5, rEnd + ringStep * 2.5, t)!;
    final double peakRadius =
        lerpDouble(r0 + ringStep * 0.8, r0 + ringStep * 4.2, t)!;
    final double maxDotRadius = ringStep * 0.44;
    final double masterScale = 0.42 + 0.58 * t;
    final double masterAlpha = 0.45 + 0.55 * t;
    final paint = Paint()..style = PaintingStyle.fill;

    for (var k = 0; k < ringCount; k++) {
      final r = baseR0 + k * ringStep + outwardDrift * ((k + 1) / ringCount);
      final wave = ((activeReach - r) / (ringStep * 3.0)).clamp(0.0, 1.0);
      if (wave <= 0) continue;

      final localGrow = Curves.easeOutCubic.transform(wave);
      final dist = r - peakRadius;
      final halfSpan = dist >= 0 ? ringStep * 6.5 : ringStep * 3.2;
      final norm = (dist / halfSpan).clamp(-1.0, 1.0);
      final bell = 0.5 * (1.0 + math.cos(math.pi * norm));
      final envelope = 0.12 + 0.88 * math.pow(bell, 1.35).toDouble();
      final dotRadius = maxDotRadius * envelope * localGrow * masterScale;
      if (dotRadius < 0.35) continue;

      final alpha = (color.a * (0.30 + 0.65 * envelope) * localGrow * masterAlpha)
          .clamp(0.0, 1.0);
      paint.color = color.withValues(alpha: alpha);

      final count = math.max(18, (2 * math.pi * r / ringStep).round());
      final angleStep = (2 * math.pi) / count;
      final angleOffset = k.isOdd ? angleStep * 0.5 : 0.0;
      for (var i = 0; i < count; i++) {
        final theta = i * angleStep + angleOffset;
        canvas.drawCircle(
          Offset(
            center.dx + r * math.cos(theta),
            center.dy + r * math.sin(theta),
          ),
          dotRadius,
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _HoldDotsPainter old) =>
      old.color != color || old.progress != progress;
}
