import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Calm breathing orb for voice mode. Paint-only animation (no rebuilds per
/// frame); pauses automatically when hidden because it uses TickerMode via
/// the State's vsync, and slows down for reduced-motion users.
class ReflectBreathingOrb extends StatefulWidget {
  final Color color;
  final double size;

  /// 0 = idle breathing, 1 = active (listening/speaking), drives amplitude.
  final double intensity;

  const ReflectBreathingOrb({
    super.key,
    required this.color,
    required this.size,
    this.intensity = 0,
  });

  @override
  State<ReflectBreathingOrb> createState() => _ReflectBreathingOrbState();
}

class _ReflectBreathingOrbState extends State<ReflectBreathingOrb>
    with SingleTickerProviderStateMixin {
  late final AnimationController _breath = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 4200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (reduce) {
      _breath
        ..stop()
        ..value = 0.5;
    } else if (!_breath.isAnimating) {
      _breath.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _breath.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.square(widget.size),
        painter: _OrbPainter(
          breath: _breath,
          color: widget.color,
          intensity: widget.intensity,
        ),
      ),
    );
  }
}

class _OrbPainter extends CustomPainter {
  final Animation<double> breath;
  final Color color;
  final double intensity;

  _OrbPainter({
    required this.breath,
    required this.color,
    required this.intensity,
  }) : super(repaint: breath);

  final Paint _paint = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    final t = Curves.easeInOutSine.transform(breath.value);
    final center = size.center(Offset.zero);
    final maxR = size.shortestSide / 2;
    final base = maxR * (0.62 + 0.08 * intensity);
    final r = base + maxR * (0.10 + 0.12 * intensity) * t;

    // Soft halo rings.
    for (var i = 3; i >= 1; i--) {
      final ringR = math.min(maxR, r + i * maxR * 0.07);
      _paint
        ..shader = null
        ..color = color.withValues(alpha: 0.06 * (4 - i));
      canvas.drawCircle(center, ringR, _paint);
    }

    _paint.shader = RadialGradient(
      colors: <Color>[
        color.withValues(alpha: 0.95),
        color.withValues(alpha: 0.55),
      ],
    ).createShader(Rect.fromCircle(center: center, radius: r));
    canvas.drawCircle(center, r, _paint);
  }

  @override
  bool shouldRepaint(covariant _OrbPainter old) =>
      old.color != color || old.intensity != intensity || old.breath != breath;
}
