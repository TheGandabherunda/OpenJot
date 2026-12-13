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
///   Holding past [startDelay] starts a ring that fills over [holdDuration];
///   when it completes, [onHoldComplete] runs (with a haptic). Lifting the
///   finger, dragging away or scrolling before that just lets the ring fade.
///   The ring never starts on a quick tap.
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
    this.startDelay = kLongPressTimeout,
    this.holdDuration = const Duration(milliseconds: 350),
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
    // Clear the ring after the sheet has started opening so it never stays
    // drawn under the sheet.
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
            ? _HoldRingPainter(
                progress: _fill,
                color: widget.ringColor,
                width: widget.ringWidth,
              )
            : null,
        child: widget.child,
      ),
    );
  }
}

class _HoldRingPainter extends CustomPainter {
  final Animation<double> progress;
  final Color color;
  final double width;

  _HoldRingPainter({
    required this.progress,
    required this.color,
    required this.width,
  }) : super(repaint: progress);

  @override
  void paint(Canvas canvas, Size size) {
    final t = Curves.easeOut.transform(progress.value);
    if (t <= 0) return;
    final rect =
        Rect.fromLTWH(0, 0, size.width, size.height).inflate(width * 1.5);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, -1.5707963, 6.2831853 * t, false, paint);
  }

  @override
  bool shouldRepaint(covariant _HoldRingPainter old) =>
      old.color != color || old.width != width || old.progress != progress;
}
