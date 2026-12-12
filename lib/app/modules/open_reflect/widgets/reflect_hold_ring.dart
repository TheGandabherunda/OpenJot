import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Wraps the Home "+" button. A plain tap passes straight through to the
/// child (Quick Entry). Holding for [holdDuration] fills a ring around the
/// button and then calls [onHoldComplete]; lifting or dragging away early
/// cancels with no side effects. Only mounted when OpenReflect is enabled.
class ReflectHoldRing extends StatefulWidget {
  final Widget child;
  final VoidCallback onHoldComplete;
  final Color ringColor;
  final double ringWidth;
  final Duration holdDuration;

  const ReflectHoldRing({
    super.key,
    required this.child,
    required this.onHoldComplete,
    required this.ringColor,
    this.ringWidth = 3,
    this.holdDuration = const Duration(milliseconds: 450),
  });

  @override
  State<ReflectHoldRing> createState() => _ReflectHoldRingState();
}

class _ReflectHoldRingState extends State<ReflectHoldRing>
    with SingleTickerProviderStateMixin {
  late final AnimationController _fill = AnimationController(
    vsync: this,
    duration: widget.holdDuration,
    reverseDuration: const Duration(milliseconds: 180),
  );

  // The ring is visual only and starts on finger-down. The hold itself is a
  // long-press with the same duration: when it wins the gesture, the child's
  // tap is cancelled, so a hold never also opens Quick Entry.
  void _onPointerDown(PointerDownEvent _) => _fill.forward(from: 0);

  void _onPointerEnd(PointerEvent _) {
    if (_fill.value > 0) _fill.reverse();
  }

  void _onHold() {
    HapticFeedback.mediumImpact();
    _fill.value = 0;
    widget.onHoldComplete();
  }

  @override
  void dispose() {
    _fill.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: _onPointerDown,
      onPointerUp: _onPointerEnd,
      onPointerCancel: _onPointerEnd,
      child: RawGestureDetector(
        behavior: HitTestBehavior.deferToChild,
        gestures: <Type, GestureRecognizerFactory>{
          LongPressGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
            () => LongPressGestureRecognizer(duration: widget.holdDuration),
            (r) => r
              ..onLongPressDown = (_) {
                HapticFeedback.selectionClick();
              }
              ..onLongPressCancel = () {
                _onPointerEnd(const PointerCancelEvent());
              }
              ..onLongPress = _onHold,
          ),
        },
        child: CustomPaint(
          foregroundPainter: _HoldRingPainter(
            progress: _fill,
            color: widget.ringColor,
            width: widget.ringWidth,
          ),
          child: widget.child,
        ),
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
