import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

/// Sampled 3D gaze, blink, and body-deformation state inspired by jeremy-prt/bloub.
class _BloubFrameSample {
  final double theta; // Horizontal spherical gaze angle (radians)
  final double phi; // Vertical spherical gaze angle (radians)
  final double blinkOpen; // 0.08..1.0 eye openness
  final double bodyScaleX;
  final double bodyScaleY;
  final double bodyShiftX;
  final double bodyShiftY;
  final double bodyRollDeg;
  final double heartBeatScale; // Smooth lub-dub pulse for heart eyes
  final double eyeMoodPhase; // Cycle angle (`0..2pi`)

  const _BloubFrameSample({
    required this.theta,
    required this.phi,
    required this.blinkOpen,
    required this.bodyScaleX,
    required this.bodyScaleY,
    required this.bodyShiftX,
    required this.bodyShiftY,
    required this.bodyRollDeg,
    required this.heartBeatScale,
    required this.eyeMoodPhase,
  });
}

/// Expression pose specification for OpenJot's 7 moods (`0..6`).
///
/// Mirrors `jeremy-prt/bloub`:
/// - Every mood eye silhouette is pre-sampled into a uniform 64-point
///   clockwise contour in normalized visor coordinates (`leftEye`, `rightEye`).
/// - Changing moods smoothly interpolates vertex positions, eye centers,
///   and secondary details (`worriedBrow`, `bridge`, `gleam`) via `easeOutQuint`,
///   while preserving the active frozen composite snapshot on rapid interruption
///   so transitions inside the face never jump or awkwardly squash-teleport.
class BloubPose {
  static const int contourSampleCount = 64;

  /// Dominant mood slot (`0..6`) for secondary behavior hints.
  final int expressionIndex;

  /// Pre-sampled normalized 64-point local contours `(x/hw, y/hh)` around each
  /// eye's center, enabling seamless one-to-one morphing across all 7 moods.
  final List<Offset> leftEyeContour;
  final List<Offset> rightEyeContour;

  /// Eye center offset in normalized capsule coordinates (`hw`, `hh`).
  final double eyeCenterX;
  final double eyeCenterY;

  /// Morph transition eye & auxiliary feature parameters (`0..1`).
  final double browOpacity;
  final double bridgeOpacity;
  final double bridgeWidthRatio; // Multiple of `hw` half-span
  final double bridgeOffsetY; // Relative to `hh`
  final double bridgeStrokeH; // Relative to `hh`
  final double gleamOpacity;

  /// Morph micro-dip factor (`0.82..1.0`) for subtle blink damping without
  /// squashing or breaking the contour morph.
  final double morphEyeOpen;

  /// Subtle gaze offsets preserved across frozen transition snapshots.
  final double morphTheta;
  final double morphPhi;

  /// Per-mood personality weights (`0..1`) governing gaze amplitude & secondary motion.
  final double crossDistressWeight;
  final double angrySimmerWeight;
  final double worriedWeight;
  final double glumWeight;
  final double baymaxWeight;
  final double happyArchWeight;
  final double sunglassesWeight;
  final double loveHeartWeight;

  /// Natural periodic blinking weight (`0..1`) for open-eye moods.
  final double blinkWeight;

  const BloubPose({
    required this.expressionIndex,
    required this.leftEyeContour,
    required this.rightEyeContour,
    required this.eyeCenterX,
    required this.eyeCenterY,
    this.browOpacity = 0.0,
    this.bridgeOpacity = 0.0,
    this.bridgeWidthRatio = 0.0,
    this.bridgeOffsetY = 0.0,
    this.bridgeStrokeH = 0.052,
    this.gleamOpacity = 0.0,
    this.morphEyeOpen = 1.0,
    this.morphTheta = 0.0,
    this.morphPhi = 0.0,
    this.crossDistressWeight = 0.0,
    this.angrySimmerWeight = 0.0,
    this.worriedWeight = 0.0,
    this.glumWeight = 0.0,
    this.baymaxWeight = 0.0,
    this.happyArchWeight = 0.0,
    this.sunglassesWeight = 0.0,
    this.loveHeartWeight = 0.0,
    this.blinkWeight = 0.0,
  });

  /// Smoothly interpolates every 64-point eye contour vertex and all secondary
  /// attributes between [a] and [b] using linear parameter [t] (typically
  /// already shaped with `easeOutQuint` during live switches).
  static BloubPose interpolate(BloubPose a, BloubPose b, double t) {
    final clamped = t.clamp(0.0, 1.0);
    if (clamped <= 0.0001) return a;
    if (clamped >= 0.9999) return b;

    final count = math.min(a.leftEyeContour.length, b.leftEyeContour.length);
    final leftMorphed = List<Offset>.generate(
      count,
      (i) => Offset.lerp(a.leftEyeContour[i], b.leftEyeContour[i], clamped)!,
      growable: false,
    );
    final rightMorphed = List<Offset>.generate(
      count,
      (i) => Offset.lerp(a.rightEyeContour[i], b.rightEyeContour[i], clamped)!,
      growable: false,
    );

    double mix(double x, double y) => lerpDouble(x, y, clamped)!;

    // Gentle organic blink-damp mid-morph (~0.92 minimum openness) so the
    // contour shape stays vivid and fluid without squashing flat.
    final dampDip = 1.0 - 0.08 * math.sin(math.pi * clamped);

    return BloubPose(
      expressionIndex: clamped < 0.5 ? a.expressionIndex : b.expressionIndex,
      leftEyeContour: leftMorphed,
      rightEyeContour: rightMorphed,
      eyeCenterX: mix(a.eyeCenterX, b.eyeCenterX),
      eyeCenterY: mix(a.eyeCenterY, b.eyeCenterY),
      browOpacity: mix(a.browOpacity, b.browOpacity),
      bridgeOpacity: mix(a.bridgeOpacity, b.bridgeOpacity),
      bridgeWidthRatio: mix(a.bridgeWidthRatio, b.bridgeWidthRatio),
      bridgeOffsetY: mix(a.bridgeOffsetY, b.bridgeOffsetY),
      bridgeStrokeH: mix(a.bridgeStrokeH, b.bridgeStrokeH),
      gleamOpacity: mix(a.gleamOpacity, b.gleamOpacity),
      morphEyeOpen: dampDip,
      morphTheta: mix(a.morphTheta, b.morphTheta),
      morphPhi: mix(a.morphPhi, b.morphPhi),
      crossDistressWeight: mix(a.crossDistressWeight, b.crossDistressWeight),
      angrySimmerWeight: mix(a.angrySimmerWeight, b.angrySimmerWeight),
      worriedWeight: mix(a.worriedWeight, b.worriedWeight),
      glumWeight: mix(a.glumWeight, b.glumWeight),
      baymaxWeight: mix(a.baymaxWeight, b.baymaxWeight),
      happyArchWeight: mix(a.happyArchWeight, b.happyArchWeight),
      sunglassesWeight: mix(a.sunglassesWeight, b.sunglassesWeight),
      loveHeartWeight: mix(a.loveHeartWeight, b.loveHeartWeight),
      blinkWeight: mix(a.blinkWeight, b.blinkWeight),
    );
  }
}

/// Shared geometry and deterministic time-sampled renderer for both live
/// 60fps Canvas widgets and `512x512` SVG export.
class BloubGeometry {
  static const double tau = math.pi * 2.0;
  static const double svgViewBoxSize = 512.0;

  // Shared relative proportions inside a `Size.square(s)` box
  static const double capsuleWidthRatio = 0.90;
  static const double capsuleHeightRatio = 0.56;
  static const double capsuleBorderHeightRatio = 0.036;
  static const double capsuleAspect = capsuleWidthRatio / capsuleHeightRatio;

  // Signature minimalist palette
  static const String capsuleFillHex = '#FFFFFF';
  static const String inkHex = '#111111';

  // Legacy hex aliases kept in sync for theme/test consumers
  static const String bodyHex = capsuleFillHex;
  static const String angryBodyHex = capsuleFillHex;
  static const String angryMarkHex = inkHex;
  static const String coralHex = inkHex;
  static const String featureHex = capsuleFillHex;
  static const String glintHex = inkHex;

  static const Color capsuleFillColor = Color(0xFFFFFFFF);
  static const Color inkColor = Color(0xFF111111);

  static final Paint _scratchFillPaint = Paint()
    ..style = PaintingStyle.fill
    ..isAntiAlias = true;
  static final Paint _scratchStrokePaint = Paint()
    ..style = PaintingStyle.stroke
    ..isAntiAlias = true;
  static final Paint _scratchOverlayPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..isAntiAlias = true;
  static final Paint _scratchShineWidePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..isAntiAlias = true;
  static final Paint _scratchShineThinPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..isAntiAlias = true;
  static final Path _scratchEyePath = Path();
  static final Path _scratchBrowPath = Path();

  static final List<BloubPose> moodPoses = _buildMoodPoses();

  static List<BloubPose> _buildMoodPoses() {
    // 0: Cross (X) symmetric contour
    final crossIso = _buildCrossIsotropicPath();
    final crossPts = _sampleIsotropicClockwise(crossIso);

    // 1: Angry brow-block (distinct left & right contours)
    final angryRightIso = _buildAngryRightIsotropicPath();
    final angryRightPts = _sampleIsotropicClockwise(angryRightIso);
    final angryLeftPts = _mirrorClockwisePreservingStart(angryRightPts);

    // 2: Closed droopy downward U-arches (Slightly Unpleasant - 8th emote)
    // Centered around (0, +0.265) so endpoints sit near +0.12*hh and bottom
    // belly reaches +0.42*hh while index 0 starts at the 12-o'clock midpoint.
    final sadDroopIso = _buildCurvedArchIsotropicPath(
      span: 0.265 * capsuleAspect,
      baseY: -0.145,
      ctrlY: 0.435,
      halfThick: 0.084,
    );
    final sadDroopPts = _sampleIsotropicClockwise(sadDroopIso);

    // 3: Baymax plump dot
    final baymaxIso = _buildPillIsotropicPath(
      rx: 0.30,
      ry: 0.27,
      cr: 0.27,
    );
    final baymaxPts = _sampleIsotropicClockwise(baymaxIso);

    // 4: Happy smiling upward arch
    final archIso = _buildCurvedArchIsotropicPath(
      span: 0.275 * capsuleAspect,
      baseY: 0.13,
      ctrlY: -0.37,
      halfThick: 0.084,
    );
    final archPts = _sampleIsotropicClockwise(archIso);

    // 5: Square cooling glass lens (proportionate to other expressions)
    final squareIso = _buildPillIsotropicPath(
      rx: 0.285 * capsuleAspect,
      ry: 0.47,
      cr: 0.14,
    );
    final squarePts = _sampleIsotropicClockwise(squareIso);

    // 6: Heart (proportionate to other expressions)
    final heartIso = _heartPath(Offset.zero, 0.54);
    final heartPts = _sampleIsotropicClockwise(heartIso);

    return [
      BloubPose(
        expressionIndex: 0,
        leftEyeContour: crossPts,
        rightEyeContour: crossPts,
        eyeCenterX: 0.44,
        eyeCenterY: 0.02,
        crossDistressWeight: 1.0,
      ),
      BloubPose(
        expressionIndex: 1,
        leftEyeContour: angryLeftPts,
        rightEyeContour: angryRightPts,
        eyeCenterX: 0.43,
        eyeCenterY: 0.0,
        angrySimmerWeight: 1.0,
        blinkWeight: 0.35,
      ),
      BloubPose(
        expressionIndex: 2,
        leftEyeContour: sadDroopPts,
        rightEyeContour: sadDroopPts,
        eyeCenterX: 0.36,
        eyeCenterY: 0.265,
        glumWeight: 1.0,
      ),
      BloubPose(
        expressionIndex: 3,
        leftEyeContour: baymaxPts,
        rightEyeContour: baymaxPts,
        eyeCenterX: 0.54,
        eyeCenterY: 0.08,
        bridgeOpacity: 1.0,
        bridgeWidthRatio: 0.54,
        bridgeOffsetY: 0.10,
        bridgeStrokeH: 0.068,
        baymaxWeight: 1.0,
        blinkWeight: 1.0,
      ),
      BloubPose(
        expressionIndex: 4,
        leftEyeContour: archPts,
        rightEyeContour: archPts,
        eyeCenterX: 0.42,
        eyeCenterY: -0.09,
        happyArchWeight: 1.0,
      ),
      BloubPose(
        expressionIndex: 5,
        leftEyeContour: squarePts,
        rightEyeContour: squarePts,
        eyeCenterX: 0.38,
        eyeCenterY: 0.02,
        bridgeOpacity: 1.0,
        bridgeWidthRatio: 0.15,
        bridgeOffsetY: -0.30,
        bridgeStrokeH: 0.125,
        gleamOpacity: 1.0,
        sunglassesWeight: 1.0,
      ),
      BloubPose(
        expressionIndex: 6,
        leftEyeContour: heartPts,
        rightEyeContour: heartPts,
        eyeCenterX: 0.44,
        eyeCenterY: -0.05,
        loveHeartWeight: 1.0,
      ),
    ];
  }

  /// Samples [path] built in isotropic `(hh = 1.0)` space into `64` clockwise
  /// points starting at index `0` (`moveTo` 12 o'clock), then converts to
  /// `(x/hw, y/hh)` while preserving index `0` at top-center so bilateral
  /// morphs never twist or break symmetry.
  static List<Offset> _sampleIsotropicClockwise(Path path) {
    final metrics = path.computeMetrics().toList();
    if (metrics.isEmpty) {
      return List<Offset>.filled(BloubPose.contourSampleCount, Offset.zero);
    }
    final metric = metrics.first;
    final totalLen = metric.length;
    const n = BloubPose.contourSampleCount;
    final pts = <Offset>[];
    for (var i = 0; i < n; i++) {
      final t = metric.getTangentForOffset((totalLen * i) / n);
      pts.add(t?.position ?? Offset.zero);
    }

    // Ensure consistent clockwise winding in screen coordinates (Y-down: area < 0)
    // while keeping index 0 pinned at the path's 12-o'clock origin.
    var doubleArea = 0.0;
    for (var i = 0; i < n; i++) {
      final a = pts[i];
      final b = pts[(i + 1) % n];
      doubleArea += (b.dx - a.dx) * (b.dy + a.dy);
    }
    final ordered = doubleArea > 0
        ? <Offset>[pts[0], ...pts.sublist(1).reversed]
        : pts;

    return List<Offset>.generate(
      n,
      (i) => Offset(ordered[i].dx / capsuleAspect, ordered[i].dy),
      growable: false,
    );
  }

  /// Mirrors a clockwise contour starting at 12 o'clock across `x = 0` while
  /// preserving index `0` and clockwise winding (`L[i] = mirrorX(R[n - i])`).
  static List<Offset> _mirrorClockwisePreservingStart(List<Offset> src) {
    final n = src.length;
    return List<Offset>.generate(
      n,
      (i) {
        final r = i == 0 ? src[0] : src[n - i];
        return Offset(-r.dx, r.dy);
      },
      growable: false,
    );
  }

  static Path _buildPillIsotropicPath({
    required double rx,
    required double ry,
    required double cr,
  }) {
    final safeCr = math.min(cr, math.min(rx, ry));
    return Path()
      ..moveTo(0, -ry)
      ..lineTo(rx - safeCr, -ry)
      ..quadraticBezierTo(rx, -ry, rx, -ry + safeCr)
      ..lineTo(rx, ry - safeCr)
      ..quadraticBezierTo(rx, ry, rx - safeCr, ry)
      ..lineTo(-rx + safeCr, ry)
      ..quadraticBezierTo(-rx, ry, -rx, ry - safeCr)
      ..lineTo(-rx, -ry + safeCr)
      ..quadraticBezierTo(-rx, -ry, -rx + safeCr, -ry)
      ..close();
  }

  static Path _buildCrossIsotropicPath() {
    const ax = 0.25 * capsuleAspect;
    const ay = 0.45;
    const ht = 0.086;
    final armLen = math.sqrt(ax * ax + ay * ay);
    final ux = ax / armLen;
    final uy = ay / armLen;
    // Perpendicular vectors relative to diagonal
    final cleftTopY = -ht / ux;
    final cleftSideX = ht / uy;

    void appendRoundCap(Path p, Offset tip, double startAng) {
      const steps = 6;
      for (var i = 1; i <= steps; i++) {
        final a = startAng + (math.pi * i) / steps;
        p.lineTo(tip.dx + ht * math.cos(a), tip.dy + ht * math.sin(a));
      }
    }

    final diagAng = math.atan2(-uy, ux);
    final p = Path()..moveTo(0, cleftTopY);

    // Top-right arm
    p.lineTo(
      ax + ht * math.cos(diagAng - math.pi / 2),
      -ay + ht * math.sin(diagAng - math.pi / 2),
    );
    appendRoundCap(p, const Offset(ax, -ay), diagAng - math.pi / 2);
    p.lineTo(cleftSideX, 0);

    // Bottom-right arm
    final seAng = math.atan2(uy, ux);
    p.lineTo(
      ax + ht * math.cos(seAng - math.pi / 2),
      ay + ht * math.sin(seAng - math.pi / 2),
    );
    appendRoundCap(p, const Offset(ax, ay), seAng - math.pi / 2);
    p.lineTo(0, -cleftTopY);

    // Bottom-left arm
    final swAng = math.atan2(uy, -ux);
    p.lineTo(
      -ax + ht * math.cos(swAng - math.pi / 2),
      ay + ht * math.sin(swAng - math.pi / 2),
    );
    appendRoundCap(p, const Offset(-ax, ay), swAng - math.pi / 2);
    p.lineTo(-cleftSideX, 0);

    // Top-left arm
    final nwAng = math.atan2(-uy, -ux);
    p.lineTo(
      -ax + ht * math.cos(nwAng - math.pi / 2),
      -ay + ht * math.sin(nwAng - math.pi / 2),
    );
    appendRoundCap(p, const Offset(-ax, -ay), nwAng - math.pi / 2);
    p.close();
    return p;
  }

  static Path _buildAngryRightIsotropicPath() {
    // Centered around right eye (`+0.43 * capsuleAspect, 0.0`), starting at
    // 12 o'clock (`x = 0`) so contour morphs remain bilaterally symmetric.
    return _traceAngryEyeRightContour(centerX: 0.43);
  }

  static Path _traceAngryEyeRightContour({required double centerX}) {
    double ix(double relX) => (relX - centerX) * capsuleAspect;

    const wingHalfThick = 0.082;
    const blockInnerX = 0.21;
    const blockOuterX = 0.65;
    const blockBotY = 0.365;
    const botR = 0.082;
    const topInnerR = 0.044;

    final wP0 = Offset(ix(0.22), 0.055);
    final wP1 = Offset(ix(0.54), 0.045);
    final wP2 = Offset(ix(0.81), -0.335);

    Offset wingAt(double t) {
      final inv = 1.0 - t;
      return Offset(
        inv * inv * wP0.dx + 2 * inv * t * wP1.dx + t * t * wP2.dx,
        inv * inv * wP0.dy + 2 * inv * t * wP1.dy + t * t * wP2.dy,
      );
    }

    Offset wingNormal(double t) {
      final tx = 2 * (1 - t) * (wP1.dx - wP0.dx) + 2 * t * (wP2.dx - wP1.dx);
      final ty = 2 * (1 - t) * (wP1.dy - wP0.dy) + 2 * t * (wP2.dy - wP1.dy);
      final len = math.sqrt(tx * tx + ty * ty);
      return Offset(ty / len, -tx / len);
    }

    const ridgeSteps = 16;
    var t12 = 0.35;
    for (var i = 0; i < 16; i++) {
      final pt = wingAt(t12) + wingNormal(t12) * wingHalfThick;
      t12 = (t12 - pt.dx * 0.45).clamp(0.05, 0.85);
    }
    final topStart = wingAt(t12) + wingNormal(t12) * wingHalfThick;
    final p = Path()..moveTo(0.0, topStart.dy);

    for (var i = 1; i <= ridgeSteps; i++) {
      final t = t12 + (1.0 - t12) * (i / ridgeSteps);
      final pt = wingAt(t) + wingNormal(t) * wingHalfThick;
      p.lineTo(pt.dx, pt.dy);
    }

    final tipN = wingNormal(1.0);
    final tipAng = math.atan2(tipN.dy, tipN.dx);
    const capSteps = 8;
    for (var i = 1; i <= capSteps; i++) {
      final a = tipAng + (math.pi * i) / capSteps;
      p.lineTo(
        wP2.dx + wingHalfThick * math.cos(a),
        wP2.dy + wingHalfThick * math.sin(a),
      );
    }

    final outerWallX = ix(blockOuterX);
    var joinY = 0.02;
    for (var i = ridgeSteps - 1; i >= 0; i--) {
      final t = i / ridgeSteps;
      final pt = wingAt(t) - wingNormal(t) * wingHalfThick;
      if (pt.dx <= outerWallX) {
        joinY = pt.dy;
        break;
      }
      p.lineTo(pt.dx, pt.dy);
    }

    final innerWallX = ix(blockInnerX);
    final innerStart = wingAt(0.0) + wingNormal(0.0) * wingHalfThick;
    p
      ..lineTo(outerWallX, joinY)
      ..lineTo(outerWallX, blockBotY - botR)
      ..quadraticBezierTo(outerWallX, blockBotY, outerWallX - botR, blockBotY)
      ..lineTo(innerWallX + botR, blockBotY)
      ..quadraticBezierTo(innerWallX, blockBotY, innerWallX, blockBotY - botR)
      ..lineTo(innerWallX, innerStart.dy + topInnerR)
      ..quadraticBezierTo(
        innerWallX,
        innerStart.dy,
        innerWallX + topInnerR,
        innerStart.dy,
      );
    // Complete left half of top curve continuously back to 12 o'clock apex
    for (var i = 1; i < 8; i++) {
      final t = t12 * (i / 8);
      final pt = wingAt(t) + wingNormal(t) * wingHalfThick;
      if (pt.dx > innerWallX + topInnerR) {
        p.lineTo(pt.dx, pt.dy);
      }
    }
    p
      ..lineTo(0.0, topStart.dy)
      ..close();
    return p;
  }

  static Path _buildCurvedArchIsotropicPath({
    required double span,
    required double baseY,
    required double ctrlY,
    required double halfThick,
  }) {
    final ht = halfThick;

    Offset centerAt(double u) {
      final t = (u + 1.0) * 0.5;
      final inv = 1.0 - t;
      final x = inv * inv * (-span) + t * t * span;
      final y = inv * inv * baseY + 2 * inv * t * ctrlY + t * t * baseY;
      return Offset(x, y);
    }

    Offset upNormal(double u) {
      final t = (u + 1.0) * 0.5;
      final tx = 2 * span;
      final ty = 2 * (1 - 2 * t) * (ctrlY - baseY);
      final len = math.sqrt(tx * tx + ty * ty);
      return Offset(ty / len, -tx / len);
    }

    const steps = 16;
    const mid = steps ~/ 2;
    final outerPts = <Offset>[];
    final innerPts = <Offset>[];
    for (var i = 0; i <= steps; i++) {
      final u = -1.0 + (2.0 * i) / steps;
      final c = centerAt(u);
      final n = upNormal(u);
      outerPts.add(c + n * ht);
      innerPts.add(c - n * ht);
    }

    final p = Path()..moveTo(outerPts[mid].dx, outerPts[mid].dy);
    for (var i = mid + 1; i < outerPts.length; i++) {
      p.lineTo(outerPts[i].dx, outerPts[i].dy);
    }

    // Right semicircular endcap
    final rightC = centerAt(1.0);
    final rightN = upNormal(1.0);
    final rAng = math.atan2(rightN.dy, rightN.dx);
    for (var i = 1; i <= 5; i++) {
      final a = rAng + (math.pi * i) / 5;
      p.lineTo(rightC.dx + ht * math.cos(a), rightC.dy + ht * math.sin(a));
    }

    // Inner return
    for (var i = innerPts.length - 1; i >= 0; i--) {
      p.lineTo(innerPts[i].dx, innerPts[i].dy);
    }

    // Left semicircular endcap
    final leftC = centerAt(-1.0);
    final leftN = upNormal(-1.0);
    final lAng = math.atan2(-leftN.dy, -leftN.dx);
    for (var i = 1; i <= 5; i++) {
      final a = lAng + (math.pi * i) / 5;
      p.lineTo(leftC.dx + ht * math.cos(a), leftC.dy + ht * math.sin(a));
    }

    // Complete left outer half back to 12 o'clock apex
    for (var i = 1; i < mid; i++) {
      p.lineTo(outerPts[i].dx, outerPts[i].dy);
    }
    p.close();
    return p;
  }

  /// Continuously samples an interpolated [BloubPose] across `0.0..6.0`.
  static BloubPose sampleMoodProgress(double progress) {
    final clamped = progress.clamp(0.0, (moodPoses.length - 1).toDouble());
    final lo = clamped.floor();
    final hi = clamped.ceil();
    final t = clamped - lo;
    if (t <= 0.0001 || lo == hi) return moodPoses[lo];
    return BloubPose.interpolate(moodPoses[lo], moodPoses[hi], t);
  }

  static double _easeOutQuint(double t) {
    final inv = 1.0 - t.clamp(0.0, 1.0);
    return 1.0 - inv * inv * inv * inv * inv;
  }

  static double _deg(double d) => (d * math.pi) / 180.0;
  static String _f(double v) => v.toStringAsFixed(2);

  static String _colorToHex(Color c) {
    final r =
        (c.r * 255.0).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
    final g =
        (c.g * 255.0).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
    final b =
        (c.b * 255.0).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
    return '#$r$g$b'.toUpperCase();
  }

  static Path _heartPath(Offset center, double size) {
    Offset pt(double x, double y) => center + Offset(x * size, y * size);

    final topDip = pt(0.0, -0.26);
    final cL1 = pt(-0.44, -0.88);
    final cL2 = pt(-1.14, -0.30);
    final leftSide = pt(-0.96, 0.16);
    final cL3 = pt(-0.78, 0.58);
    final cL4 = pt(-0.22, 0.88);
    final bottomTip = pt(0.0, 1.04);
    final cR4 = pt(0.22, 0.88);
    final cR3 = pt(0.78, 0.58);
    final rightSide = pt(0.96, 0.16);
    final cR2 = pt(1.14, -0.30);
    final cR1 = pt(0.44, -0.88);

    return Path()
      ..moveTo(topDip.dx, topDip.dy)
      ..cubicTo(cR1.dx, cR1.dy, cR2.dx, cR2.dy, rightSide.dx, rightSide.dy)
      ..cubicTo(cR3.dx, cR3.dy, cR4.dx, cR4.dy, bottomTip.dx, bottomTip.dy)
      ..cubicTo(cL4.dx, cL4.dy, cL3.dx, cL3.dy, leftSide.dx, leftSide.dy)
      ..cubicTo(cL2.dx, cL2.dy, cL1.dx, cL1.dy, topDip.dx, topDip.dy)
      ..close();
  }

  static String _heartSvgD(Offset center, double size) {
    Offset pt(double x, double y) => center + Offset(x * size, y * size);

    final topDip = pt(0.0, -0.26);
    final cL1 = pt(-0.44, -0.88);
    final cL2 = pt(-1.14, -0.30);
    final leftSide = pt(-0.96, 0.16);
    final cL3 = pt(-0.78, 0.58);
    final cL4 = pt(-0.22, 0.88);
    final bottomTip = pt(0.0, 1.04);
    final cR4 = pt(0.22, 0.88);
    final cR3 = pt(0.78, 0.58);
    final rightSide = pt(0.96, 0.16);
    final cR2 = pt(1.14, -0.30);
    final cR1 = pt(0.44, -0.88);

    return 'M${_f(topDip.dx)} ${_f(topDip.dy)}'
        'C${_f(cL1.dx)} ${_f(cL1.dy)} ${_f(cL2.dx)} ${_f(cL2.dy)} ${_f(leftSide.dx)} ${_f(leftSide.dy)}'
        'C${_f(cL3.dx)} ${_f(cL3.dy)} ${_f(cL4.dx)} ${_f(cL4.dy)} ${_f(bottomTip.dx)} ${_f(bottomTip.dy)}'
        'C${_f(cR4.dx)} ${_f(cR4.dy)} ${_f(cR3.dx)} ${_f(cR3.dy)} ${_f(rightSide.dx)} ${_f(rightSide.dy)}'
        'C${_f(cR2.dx)} ${_f(cR2.dy)} ${_f(cR1.dx)} ${_f(cR1.dy)} ${_f(topDip.dx)} ${_f(topDip.dy)}Z';
  }

  /// Generates a standalone `512x512` SVG representing [moodIndex] (`0..6`).
  static String buildSvgString(int moodIndex) {
    final idx = moodIndex.clamp(0, moodPoses.length - 1);
    const s = svgViewBoxSize;
    const cx = s * 0.5;
    const cy = s * 0.5;
    const capW = s * capsuleWidthRatio;
    const capH = s * capsuleHeightRatio;
    const hw = capW * 0.5;
    const hh = capH * 0.5;
    const capLeft = cx - hw;
    const capTop = cy - hh;
    const borderW = capH * capsuleBorderHeightRatio;

    final buf = StringBuffer()
      ..write('<svg xmlns="http://www.w3.org/2000/svg" '
          'width="512" height="512" viewBox="0 0 512 512">')
      ..write(
        '<rect x="${_f(capLeft)}" y="${_f(capTop)}" '
        'width="${_f(capW)}" height="${_f(capH)}" '
        'rx="${_f(hh)}" ry="${_f(hh)}" '
        'fill="$capsuleFillHex" stroke="$inkHex" '
        'stroke-width="${_f(borderW)}"/>',
      );

    switch (idx) {
      case 0:
        _appendCrossEyesSvg(buf, cx, cy, hw, hh);
        break;
      case 1:
        _appendAngryEyesSvg(buf, cx, cy, hw, hh);
        break;
      case 2:
        _appendQuadraticArchEyesSvg(
          buf,
          cx,
          cy,
          hw,
          hh,
          eyeOffsetRatio: 0.36,
          halfSpanRatio: 0.265,
          baseYRatio: 0.12,
          ctrlYRatio: 0.72,
        );
        break;
      case 3:
        _appendBaymaxEyesSvg(buf, cx, cy, hw, hh);
        break;
      case 4:
        _appendQuadraticArchEyesSvg(
          buf,
          cx,
          cy,
          hw,
          hh,
          eyeOffsetRatio: 0.42,
          halfSpanRatio: 0.275,
          baseYRatio: 0.04,
          ctrlYRatio: -0.46,
        );
        break;
      case 5:
        _appendSunglassesSvg(buf, cx, cy, hw, hh);
        break;
      case 6:
        _appendHeartEyesSvg(buf, cx, cy, hw, hh);
        break;
    }

    buf.write('</svg>');
    return buf.toString();
  }

  static void _appendCrossEyesSvg(
    StringBuffer buf,
    double cx,
    double cy,
    double hw,
    double hh,
  ) {
    final exOffset = 0.44 * hw;
    final ey = cy + 0.02 * hh;
    final ax = 0.25 * hw;
    final ay = 0.45 * hh;
    final sw = 0.172 * hh;

    for (final sign in const [-1.0, 1.0]) {
      final ex = cx + sign * exOffset;
      buf
        ..write(
          '<line x1="${_f(ex - ax)}" y1="${_f(ey - ay)}" '
          'x2="${_f(ex + ax)}" y2="${_f(ey + ay)}" '
          'stroke="$inkHex" stroke-width="${_f(sw)}" stroke-linecap="round"/>',
        )
        ..write(
          '<line x1="${_f(ex + ax)}" y1="${_f(ey - ay)}" '
          'x2="${_f(ex - ax)}" y2="${_f(ey + ay)}" '
          'stroke="$inkHex" stroke-width="${_f(sw)}" stroke-linecap="round"/>',
        );
    }
  }

  static void _appendAngryEyesSvg(
    StringBuffer buf,
    double cx,
    double cy,
    double hw,
    double hh,
  ) {
    final rightContour = moodPoses[1].rightEyeContour;
    final leftContour = moodPoses[1].leftEyeContour;
    final eyeCenterX = moodPoses[1].eyeCenterX * hw;

    void emitContour(List<Offset> pts, double ex) {
      final d = StringBuffer()
        ..write('M${_f(ex + pts[0].dx * hw)} ${_f(cy + pts[0].dy * hh)}');
      for (var i = 1; i < pts.length; i++) {
        d.write('L${_f(ex + pts[i].dx * hw)} ${_f(cy + pts[i].dy * hh)}');
      }
      d.write('Z');
      buf.write('<path d="$d" fill="$inkHex"/>');
    }

    emitContour(leftContour, cx - eyeCenterX);
    emitContour(rightContour, cx + eyeCenterX);
  }

  static void _appendQuadraticArchEyesSvg(
    StringBuffer buf,
    double cx,
    double cy,
    double hw,
    double hh, {
    required double eyeOffsetRatio,
    required double halfSpanRatio,
    required double baseYRatio,
    required double ctrlYRatio,
  }) {
    final eyeOffset = eyeOffsetRatio * hw;
    final halfSpan = halfSpanRatio * hw;
    final baseY = cy + baseYRatio * hh;
    final ctrlY = cy + ctrlYRatio * hh;
    final sw = 0.168 * hh;

    for (final sign in const [-1.0, 1.0]) {
      final ex = cx + sign * eyeOffset;
      final d = 'M${_f(ex - halfSpan)} ${_f(baseY)}'
          'Q${_f(ex)} ${_f(ctrlY)} ${_f(ex + halfSpan)} ${_f(baseY)}';
      buf.write(
        '<path d="$d" fill="none" stroke="$inkHex" '
        'stroke-width="${_f(sw)}" stroke-linecap="round"/>',
      );
    }
  }

  static void _appendBaymaxEyesSvg(
    StringBuffer buf,
    double cx,
    double cy,
    double hw,
    double hh,
  ) {
    final eyeX = 0.54 * hw;
    final eyeY = cy + 0.08 * hh;
    final rx = 0.30 * hh;
    final ry = 0.27 * hh;
    final barY = cy + 0.10 * hh;
    final barSw = 0.068 * hh;

    buf
      ..write(
        '<ellipse cx="${_f(cx - eyeX)}" cy="${_f(eyeY)}" '
        'rx="${_f(rx)}" ry="${_f(ry)}" fill="$inkHex"/>',
      )
      ..write(
        '<ellipse cx="${_f(cx + eyeX)}" cy="${_f(eyeY)}" '
        'rx="${_f(rx)}" ry="${_f(ry)}" fill="$inkHex"/>',
      )
      ..write(
        '<line x1="${_f(cx - eyeX)}" y1="${_f(barY)}" '
        'x2="${_f(cx + eyeX)}" y2="${_f(barY)}" '
        'stroke="$inkHex" stroke-width="${_f(barSw)}" stroke-linecap="round"/>',
      );
  }

  static void _appendSunglassesSvg(
    StringBuffer buf,
    double cx,
    double cy,
    double hw,
    double hh,
  ) {
    final lensOffset = 0.38 * hw;
    final rw = 0.57 * hw;
    final rh = 0.94 * hh;
    final rCorner = 0.14 * hh;
    final lensCy = cy + 0.02 * hh;
    final ry = lensCy - rh * 0.5;
    final bridgeY = cy - 0.30 * hh;
    final bridgeSw = 0.125 * hh;

    // Nose bridge connecting only between the two square lenses (no side arms)
    buf.write(
      '<line x1="${_f(cx - 0.15 * hw)}" y1="${_f(bridgeY)}" '
      'x2="${_f(cx + 0.15 * hw)}" y2="${_f(bridgeY)}" '
      'stroke="$inkHex" stroke-width="${_f(bridgeSw)}" stroke-linecap="round"/>',
    );

    for (final sign in const [-1.0, 1.0]) {
      final lx = cx + sign * lensOffset;
      final rx = lx - rw * 0.5;
      buf
        ..write(
          '<rect x="${_f(rx)}" y="${_f(ry)}" '
          'width="${_f(rw)}" height="${_f(rh)}" '
          'rx="${_f(rCorner)}" ry="${_f(rCorner)}" fill="$inkHex"/>',
        )
        ..write(
          '<line x1="${_f(lx - 0.135 * hw)}" y1="${_f(lensCy + 0.21 * hh)}" '
          'x2="${_f(lx + 0.035 * hw)}" y2="${_f(lensCy - 0.20 * hh)}" '
          'stroke="$capsuleFillHex" stroke-width="${_f(0.078 * hh)}" stroke-linecap="round"/>',
        )
        ..write(
          '<line x1="${_f(lx - 0.005 * hw)}" y1="${_f(lensCy + 0.21 * hh)}" '
          'x2="${_f(lx + 0.135 * hw)}" y2="${_f(lensCy - 0.14 * hh)}" '
          'stroke="$capsuleFillHex" stroke-width="${_f(0.038 * hh)}" stroke-linecap="round"/>',
        );
    }
  }

  static void _appendHeartEyesSvg(
    StringBuffer buf,
    double cx,
    double cy,
    double hw,
    double hh,
  ) {
    final eyeOffset = 0.44 * hw;
    final heartSize = 0.54 * hh;
    final ey = cy - 0.05 * hh;

    for (final sign in const [-1.0, 1.0]) {
      final ex = cx + sign * eyeOffset;
      buf.write('<path d="${_heartSvgD(Offset(ex, ey), heartSize)}" fill="$inkHex"/>');
    }
  }

  static double _sampleTimeline(
    double sec,
    List<(double, double)> stops,
  ) {
    for (var i = 0; i < stops.length - 1; i++) {
      final (t0, v0) = stops[i];
      final (t1, v1) = stops[i + 1];
      if (sec >= t0 && sec <= t1) {
        final span = t1 - t0;
        final u = span > 0 ? ((sec - t0) / span) : 1.0;
        return v0 + (v1 - v0) * _easeOutQuint(u);
      }
    }
    return 0.0;
  }

  /// Bloub's deterministic rest & emotion choreography over 12.0s.
  static _BloubFrameSample _sampleBloubCycle(
    double effectPhase,
    BloubPose pose,
    double blinkFactor,
  ) {
    final sec = (effectPhase.clamp(0.0, 1.0)) * 12.0;

    const lookThetaStops = [
      (0.0, 0.0),
      (1.4, 0.0),
      (1.9, -0.22),
      (3.7, -0.22),
      (4.25, 0.24),
      (6.4, 0.24),
      (6.95, 0.0),
      (8.5, 0.0),
      (9.05, -0.15),
      (10.7, -0.15),
      (11.35, 0.0),
      (12.0, 0.0),
    ];
    const lookPhiStops = [
      (0.0, 0.0),
      (1.4, 0.0),
      (1.9, -0.04),
      (3.7, -0.04),
      (4.25, -0.07),
      (6.4, -0.07),
      (6.95, 0.03),
      (8.5, 0.03),
      (9.05, 0.06),
      (10.7, 0.06),
      (11.35, 0.0),
      (12.0, 0.0),
    ];

    final stdTheta = _sampleTimeline(sec, lookThetaStops);
    final stdPhi = _sampleTimeline(sec, lookPhiStops);

    // Mood 0: Smooth Bloub weary head-shake + heavy exhausted sigh slump
    const wearyThetaStops = [
      (0.0, 0.0),
      (1.2, 0.0),
      (1.85, -0.13),
      (2.45, 0.13),
      (3.15, -0.09),
      (3.85, 0.0),
      (12.0, 0.0),
    ];
    const wearyPhiStops = [
      (0.0, 0.0),
      (1.2, 0.0),
      (2.5, 0.02),
      (3.85, 0.04),
      (5.8, 0.04),
      (6.7, 0.075),
      (7.6, 0.075),
      (8.5, 0.0),
      (12.0, 0.0),
    ];
    const wearySqueezeStops = [
      (0.0, 1.0),
      (6.4, 1.0),
      (6.85, 0.80),
      (7.55, 0.82),
      (8.25, 1.0),
      (12.0, 1.0),
    ];

    final wearyTheta = _sampleTimeline(sec, wearyThetaStops);
    final wearyPhi = _sampleTimeline(sec, wearyPhiStops);
    final wearySqueeze = _sampleTimeline(sec, wearySqueezeStops);

    final gazeScaleX = pose.angrySimmerWeight * 0.90 +
        pose.worriedWeight * 1.0 +
        pose.glumWeight * 0.72 +
        pose.baymaxWeight * 0.82 +
        pose.happyArchWeight * 0.88 +
        pose.sunglassesWeight * 0.92 +
        pose.loveHeartWeight * 0.85;
    final gazeScaleY = pose.angrySimmerWeight * 0.50 +
        pose.worriedWeight * 1.1 +
        pose.glumWeight * 0.75 +
        pose.baymaxWeight * 0.55 +
        pose.happyArchWeight * 0.8 +
        pose.sunglassesWeight * 0.78 +
        pose.loveHeartWeight * 0.85;

    final theta = stdTheta * gazeScaleX +
        wearyTheta * pose.crossDistressWeight +
        pose.morphTheta;
    final phi = stdPhi * gazeScaleY +
        pose.glumWeight * 0.03 +
        wearyPhi * pose.crossDistressWeight +
        pose.morphPhi;

    final angle = effectPhase * tau;
    final breathWave = math.sin(angle * 4.0);
    final angerStareHold =
        pose.angrySimmerWeight * 0.005 * math.sin(angle * 12.0) * stdTheta.abs();

    final beatT = (effectPhase * 8.0) % 1.0;
    double beatOffset = 0.0;
    if (beatT < 0.16) {
      beatOffset = 0.11 * math.sin((beatT / 0.16) * math.pi);
    } else if (beatT >= 0.22 && beatT < 0.36) {
      beatOffset = 0.075 * math.sin(((beatT - 0.22) / 0.14) * math.pi);
    }
    final heartBeatScale = 1.0 + beatOffset * pose.loveHeartWeight;

    // Area-conserving organic capsule breathing (note: body does NOT squash-jump on switch)
    final blinkSquash = (1.0 - blinkFactor) * 0.025 * pose.blinkWeight;
    final wearySquash = (1.0 - wearySqueeze) * 0.032 * pose.crossDistressWeight;
    final joyWave = _easeOutQuint(math.sin(angle * 4.0).abs());
    final joyBounce = (pose.happyArchWeight * 0.022 +
            pose.loveHeartWeight * 0.030) *
        joyWave -
        pose.glumWeight * 0.012 * (1.0 - math.cos(angle * 2.0)) * 0.5;
    final breathAmp = 0.011 +
        0.006 * pose.happyArchWeight +
        0.005 * pose.glumWeight +
        0.008 * pose.crossDistressWeight;

    final bodyScaleX = 1.0 -
        breathAmp * breathWave * 0.65 +
        blinkSquash +
        wearySquash;
    final bodyScaleY = 1.0 +
        breathAmp * breathWave -
        blinkSquash * 1.15 -
        wearySquash * 1.15;

    final bodyShiftX = math.sin(theta) * 0.022 + angerStareHold;
    final bodyShiftY = math.sin(phi) * 0.020 - joyBounce;
    final bodyRollDeg = theta * 8.5 +
        (pose.happyArchWeight * 1.8 + pose.loveHeartWeight * 2.4) *
            math.sin(angle * 2.0) +
        wearyTheta * 18.0 * pose.crossDistressWeight;

    final crossOpen = 1.0 - (1.0 - wearySqueeze) * pose.crossDistressWeight;

    return _BloubFrameSample(
      theta: theta,
      phi: phi,
      blinkOpen:
          (blinkFactor * crossOpen * pose.morphEyeOpen).clamp(0.08, 1.12),
      bodyScaleX: bodyScaleX,
      bodyScaleY: bodyScaleY,
      bodyShiftX: bodyShiftX,
      bodyShiftY: bodyShiftY,
      bodyRollDeg: bodyRollDeg,
      heartBeatScale: heartBeatScale,
      eyeMoodPhase: angle,
    );
  }

  /// Projects a spherical gaze & base eye longitude `(baseLon)` onto Bloub's
  /// tangent frame on a unit sphere (`radius = 1`), yielding bounded visor
  /// displacement `(dx, dy)`, foreshortened width, and perspective depth scale.
  static ({double dx, double dy, double widthScale, double depthScale})
      _projectSphereEye({
    required double baseLon,
    required double baseLat,
    required double theta,
    required double phi,
    required double hw,
    required double hh,
  }) {
    final lon = baseLon + theta;
    final lat = baseLat + phi;
    final sx = math.sin(lon) * math.cos(lat);
    final sy = math.sin(lat);
    final sz = math.cos(lon) * math.cos(lat);

    final widthScale = math.cos(lon).clamp(0.64, 1.0);
    final depthScale = (0.88 + 0.12 * sz).clamp(0.84, 1.04);

    final baseSin = math.sin(baseLon) * math.cos(baseLat);
    final dx = ((sx - baseSin) * 0.62 * hw).clamp(-0.14 * hw, 0.14 * hw);
    final dy = (sy * 0.85 * hh).clamp(-0.10 * hh, 0.10 * hh);

    return (
      dx: dx,
      dy: dy,
      widthScale: widthScale,
      depthScale: depthScale,
    );
  }

  /// Paints the minimalist pill-capsule emote onto [canvas] inside [size].
  static void paint(
    Canvas canvas,
    Size size, {
    required BloubPose pose,
    Color? fillColor,
    double blinkFactor = 1.0,
    double dOffsetX = 0.0,
    double dOffsetY = 0.0,
    double dRollDeg = 0.0,
    double breathScale = 1.0,
    double effectPhase = 0.0,
  }) {
    final side = math.min(size.width, size.height);
    if (side <= 0) return;

    final cx = size.width * 0.5;
    final cy = size.height * 0.5;
    final capW = side * capsuleWidthRatio;
    final capH = side * capsuleHeightRatio;
    final hw = capW * 0.5;
    final hh = capH * 0.5;
    final borderW = capH * capsuleBorderHeightRatio;

    final bodyPaintColor = fillColor ?? capsuleFillColor;
    const strokePaintColor = inkColor;

    final sample = _sampleBloubCycle(effectPhase, pose, blinkFactor);

    canvas.save();
    canvas.translate(
      cx + (dOffsetX + sample.bodyShiftX) * side,
      cy + (dOffsetY + sample.bodyShiftY) * side,
    );
    final totalRoll = dRollDeg + sample.bodyRollDeg;
    if (totalRoll.abs() > 0.01) {
      canvas.rotate(_deg(totalRoll));
    }
    canvas.scale(
      breathScale * sample.bodyScaleX,
      breathScale * sample.bodyScaleY,
    );

    final capsuleRect = Rect.fromCenter(
      center: Offset.zero,
      width: capW,
      height: capH,
    );
    final capsuleRRect =
        RRect.fromRectAndRadius(capsuleRect, Radius.circular(hh));

    canvas.drawRRect(
      capsuleRRect,
      _scratchFillPaint..color = bodyPaintColor,
    );
    canvas.drawRRect(
      capsuleRRect,
      _scratchStrokePaint
        ..color = strokePaintColor
        ..strokeWidth = borderW,
    );

    _paintContourMorphedFace(
      canvas,
      hw,
      hh,
      pose: pose,
      sample: sample,
      ink: strokePaintColor,
      gleamColor: bodyPaintColor,
      blinkFactor: blinkFactor,
    );

    canvas.restore();
  }

  /// Renders both eyes using uniform 64-point contour interpolation paired
  /// with 3D spherical projection and smoothly fading/sizing overlays.
  static void _paintContourMorphedFace(
    Canvas canvas,
    double hw,
    double hh, {
    required BloubPose pose,
    required _BloubFrameSample sample,
    required Color ink,
    required Color gleamColor,
    required double blinkFactor,
  }) {
    final projL = _projectSphereEye(
      baseLon: -pose.eyeCenterX.clamp(0.32, 0.46),
      baseLat: 0.0,
      theta: sample.theta,
      phi: sample.phi,
      hw: hw,
      hh: hh,
    );
    final projR = _projectSphereEye(
      baseLon: pose.eyeCenterX.clamp(0.32, 0.46),
      baseLat: 0.0,
      theta: sample.theta,
      phi: sample.phi,
      hw: hw,
      hh: hh,
    );

    // Effective vertical blink compression blends naturally by blinkWeight + morphEyeOpen
    final activeBlink = (1.0 - (1.0 - blinkFactor) * pose.blinkWeight) *
        pose.morphEyeOpen;
    final effBlink = (activeBlink *
            (1.0 - (1.0 - sample.blinkOpen) * pose.crossDistressWeight * 0.4))
        .clamp(0.10, 1.12);
    final openWidthComp = 1.0 + 0.06 * (1.0 - effBlink.clamp(0.10, 1.0));

    final lx = -pose.eyeCenterX * hw + projL.dx;
    final ly = pose.eyeCenterY * hh + projL.dy;
    final rx = pose.eyeCenterX * hw + projR.dx;
    final ry = pose.eyeCenterY * hh + projR.dy;

    final beatScale = pose.loveHeartWeight > 0.001
        ? lerpDouble(1.0, sample.heartBeatScale, pose.loveHeartWeight)!
        : 1.0;

    final fillPaint = _scratchFillPaint..color = ink;

    // 1. Connecting bridge behind/between eyes (Baymax & Glasses)
    if (pose.bridgeOpacity > 0.01 && pose.bridgeWidthRatio > 0.01) {
      final midY = ((ly + ry) * 0.5) - pose.eyeCenterY * hh + pose.bridgeOffsetY * hh;
      final halfBridgeSpan =
          pose.bridgeWidthRatio * hw * ((projL.widthScale + projR.widthScale) * 0.5);
      final bridgeCenterX = (lx + rx) * 0.5;
      final bridgePaint = _scratchOverlayPaint
        ..color = ink.withValues(alpha: (ink.a * pose.bridgeOpacity).clamp(0.0, 1.0))
        ..strokeWidth = pose.bridgeStrokeH * hh;
      canvas.drawLine(
        Offset(bridgeCenterX - halfBridgeSpan, midY),
        Offset(bridgeCenterX + halfBridgeSpan, midY),
        bridgePaint,
      );
    }

    // 2. Left & right morphed 64-point contours
    void drawEye(
      List<Offset> pts,
      double cxEye,
      double cyEye,
      ({double dx, double dy, double widthScale, double depthScale}) proj,
    ) {
      final sx = proj.widthScale * proj.depthScale * openWidthComp * beatScale * hw;
      final sy = proj.depthScale * effBlink * beatScale * hh;
      _scratchEyePath
        ..reset()
        ..moveTo(cxEye + pts[0].dx * sx, cyEye + pts[0].dy * sy);
      for (var i = 1; i < pts.length; i++) {
        _scratchEyePath.lineTo(cxEye + pts[i].dx * sx, cyEye + pts[i].dy * sy);
      }
      _scratchEyePath.close();
      canvas.drawPath(_scratchEyePath, fillPaint);
    }

    drawEye(pose.leftEyeContour, lx, ly, projL);
    drawEye(pose.rightEyeContour, rx, ry, projR);

    // 3. Worried curved brows (fade/glide smoothly on transition)
    if (pose.browOpacity > 0.01) {
      final browShift = 0.04 * hh * math.sin(sample.eyeMoodPhase * 4.0);
      final browPaint = _scratchOverlayPaint
        ..color = ink.withValues(alpha: (ink.a * pose.browOpacity).clamp(0.0, 1.0))
        ..strokeWidth = 0.118 * hh;

      for (final sign in const [-1.0, 1.0]) {
        final proj = sign < 0 ? projL : projR;
        final bxShift = proj.dx;
        final byShift =
            (proj.dy * 0.45 + browShift).clamp(-0.08 * hh, 0.10 * hh);
        _scratchBrowPath
          ..reset()
          ..moveTo(sign * 0.19 * hw + bxShift * 0.8, -0.72 * hh + byShift)
          ..quadraticBezierTo(
            sign * 0.36 * hw + bxShift * 0.9,
            -0.76 * hh + byShift * 0.8,
            sign * 0.49 * hw + bxShift,
            -0.56 * hh + byShift * 0.7,
          );
        canvas.drawPath(_scratchBrowPath, browPaint);
      }
    }

    // 4. Glossy diagonal cooling-glass gleams (fade smoothly on switch)
    final gleamFade =
        (pose.gleamOpacity * ((pose.gleamOpacity - 0.12) / 0.88)).clamp(0.0, 1.0);
    if (gleamFade > 0.01) {
      final gAlpha = (gleamColor.a * gleamFade).clamp(0.0, 1.0);
      final gleamScaleY =
          (0.45 + 0.55 * pose.gleamOpacity) * effBlink.clamp(0.45, 1.0);
      final shineWide = _scratchShineWidePaint
        ..color = gleamColor.withValues(alpha: gAlpha)
        ..strokeWidth = 0.078 * hh;
      final shineThin = _scratchShineThinPaint
        ..color = gleamColor.withValues(alpha: gAlpha)
        ..strokeWidth = 0.038 * hh;
      final glintShift = (-sample.theta * 0.24 * hw).clamp(-0.07 * hw, 0.07 * hw);

      for (var side = 0; side < 2; side++) {
        final ex = side == 0 ? lx : rx;
        final ey = side == 0 ? ly : ry;
        final proj = side == 0 ? projL : projR;
        final wScale = proj.widthScale * proj.depthScale;
        final rw = 0.57 * hw * wScale;
        final maxDx = rw * 0.36;
        final minX = ex - maxDx;
        final maxX = ex + maxDx;
        final gx = ex + glintShift * wScale;
        canvas.drawLine(
          Offset(
            (gx - 0.135 * hw * wScale).clamp(minX, maxX),
            ey + 0.21 * hh * gleamScaleY,
          ),
          Offset(
            (gx + 0.035 * hw * wScale).clamp(minX, maxX),
            ey - 0.20 * hh * gleamScaleY,
          ),
          shineWide,
        );
        canvas.drawLine(
          Offset(
            (gx - 0.005 * hw * wScale).clamp(minX, maxX),
            ey + 0.21 * hh * gleamScaleY,
          ),
          Offset(
            (gx + 0.135 * hw * wScale).clamp(minX, maxX),
            ey - 0.14 * hh * gleamScaleY,
          ),
          shineThin,
        );
      }
    }
  }

  /// Helper matching legacy hex utility signature when needed.
  static String colorHex(Color c) => _colorToHex(c);
}

/// Animated minimalist pill-capsule emote widget following `jeremy-prt/bloub`'s
/// animation principles:
/// - Deterministic stateless rest timeline (`easeOutQuint` gaze holds + natural
///   blinks + 3D spherical eye projection).
/// - Smooth 64-point contour eye morphing (`easeOutQuint`) with historical pose
///   continuity when interrupted mid-switch (`_frozenFromSnapshot`), triggered
///   on discrete mood changes (`moodProgress.round()`).
/// - Automatically pauses animations cleanly while parent lists scroll or when
///   offscreen / covered (`TickerMode`) / backgrounded.
class AnimatedBloubMood extends StatelessWidget {
  final double moodProgress;
  final double size;
  final Color? fillColor;
  final bool animate;

  const AnimatedBloubMood({
    super.key,
    required this.moodProgress,
    required this.size,
    this.fillColor,
    this.animate = true,
  });

  @override
  Widget build(BuildContext context) {
    if (!animate) {
      final index =
          moodProgress.round().clamp(0, BloubGeometry.moodPoses.length - 1);
      return RepaintBoundary(
        child: CustomPaint(
          size: Size.square(size),
          painter: _BloubPainter(
            pose: BloubGeometry.moodPoses[index],
            fillColor: fillColor,
            blinkFactor: 1.0,
            dOffsetX: 0.0,
            dOffsetY: 0.0,
            dRollDeg: 0.0,
            breathScale: 1.0,
            effectPhase: 0.0,
          ),
        ),
      );
    }
    return _LiveAnimatedBloubMood(
      moodProgress: moodProgress,
      size: size,
      fillColor: fillColor,
    );
  }
}

class _LiveAnimatedBloubMood extends StatefulWidget {
  final double moodProgress;
  final double size;
  final Color? fillColor;

  const _LiveAnimatedBloubMood({
    required this.moodProgress,
    required this.size,
    this.fillColor,
  });

  @override
  State<_LiveAnimatedBloubMood> createState() => _LiveAnimatedBloubMoodState();
}

class _LiveAnimatedBloubMoodState extends State<_LiveAnimatedBloubMood>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _lifeController;
  late final AnimationController _switchController;
  late final Listenable _mergedAnimation;
  final List<({ScrollableState scrollable, ScrollPosition position})>
      _attachedScrollables = [];
  Animation<double>? _routeAnimation;
  bool _appResumed = true;
  bool _tickerModeEnabled = true;
  bool _isCurrentRoute = true;
  bool _inViewport = true;
  bool _isParentScrolling = false;
  bool _visibilityCheckScheduled = false;

  late int _toIndex;
  BloubPose? _frozenFromSnapshot;
  BloubPose? _lastRenderedPose;

  int _discreteMoodIndex(double progress) =>
      progress.round().clamp(0, BloubGeometry.moodPoses.length - 1);

  bool get _shouldAnimate =>
      _appResumed &&
      _tickerModeEnabled &&
      _isCurrentRoute &&
      _inViewport &&
      !_isParentScrolling;

  @override
  void initState() {
    super.initState();
    _toIndex = _discreteMoodIndex(widget.moodProgress);
    _lifeController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    );
    _switchController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 460),
      value: 1.0,
    );
    _mergedAnimation = Listenable.merge([_lifeController, _switchController]);
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _appResumed = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    if (_appResumed) {
      _lifeController.repeat();
    }
    _scheduleVisibilityCheck();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickerModeEnabled = TickerMode.valuesOf(context).enabled;
    _isCurrentRoute = ModalRoute.isCurrentOf(context) ?? true;
    final routeAnim = ModalRoute.of(context)?.animation;
    if (routeAnim != _routeAnimation) {
      _routeAnimation?.removeStatusListener(_onRouteAnimationStatus);
      _routeAnimation = routeAnim;
      _routeAnimation?.addStatusListener(_onRouteAnimationStatus);
    }
    _attachScrollListeners();
    _syncTickerState();
    _scheduleVisibilityCheck();
  }

  void _onRouteAnimationStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed ||
        status == AnimationStatus.dismissed) {
      _scheduleVisibilityCheck();
    }
  }

  @override
  void didUpdateWidget(covariant _LiveAnimatedBloubMood oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextIndex = _discreteMoodIndex(widget.moodProgress);
    if (nextIndex != _toIndex) {
      // Freeze the exact live 64-point pose at interruption time (bloub rule)
      // so fast back-and-forth changes morph seamlessly with zero jumps.
      _frozenFromSnapshot =
          _lastRenderedPose ?? BloubGeometry.moodPoses[_toIndex];
      _toIndex = nextIndex;
      if (_shouldAnimate) {
        _switchController.forward(from: 0.0);
      } else {
        _switchController.value = 1.0;
        _frozenFromSnapshot = null;
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (_appResumed != resumed) {
      _appResumed = resumed;
      _syncTickerState();
      if (resumed) _scheduleVisibilityCheck();
    }
  }

  @override
  void didChangeMetrics() {
    _scheduleVisibilityCheck();
  }

  void _detachScrollListeners() {
    for (final entry in _attachedScrollables) {
      entry.position.isScrollingNotifier.removeListener(_onScrollStateChanged);
    }
    _attachedScrollables.clear();
    _isParentScrolling = false;
  }

  void _attachScrollListeners() {
    _detachScrollListeners();
    context.visitAncestorElements((element) {
      if (element is StatefulElement && element.state is ScrollableState) {
        final scrollable = element.state as ScrollableState;
        final pos = scrollable.position;
        _attachedScrollables.add((scrollable: scrollable, position: pos));
        pos.isScrollingNotifier.addListener(_onScrollStateChanged);
      }
      return true;
    });
    _isParentScrolling = _attachedScrollables
        .any((entry) => entry.position.isScrollingNotifier.value);
  }

  void _onScrollStateChanged() {
    if (!mounted) return;
    final scrolling = _attachedScrollables
        .any((entry) => entry.position.isScrollingNotifier.value);
    if (scrolling != _isParentScrolling) {
      _isParentScrolling = scrolling;
      if (scrolling) {
        _syncTickerState();
      } else {
        _scheduleVisibilityCheck();
      }
    }
  }

  void _scheduleVisibilityCheck() {
    if (!mounted || _visibilityCheckScheduled) return;
    _visibilityCheckScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _visibilityCheckScheduled = false;
      if (!mounted) return;
      final nowVisible = _evaluateViewportVisibility();
      if (nowVisible != _inViewport) {
        _inViewport = nowVisible;
      }
      _syncTickerState();
    });
  }

  bool _evaluateViewportVisibility() {
    if (!mounted) return false;
    final ro = context.findRenderObject();
    if (ro is! RenderBox || !ro.attached || !ro.hasSize || ro.size.isEmpty) {
      return false;
    }

    for (final entry in _attachedScrollables) {
      final scrollRo = entry.scrollable.context.findRenderObject();
      if (scrollRo is RenderBox &&
          scrollRo.attached &&
          scrollRo.hasSize &&
          !scrollRo.paintBounds.isEmpty) {
        final transform = ro.getTransformTo(scrollRo);
        final rectInScroll =
            MatrixUtils.transformRect(transform, ro.paintBounds);
        if (!rectInScroll.overlaps(scrollRo.paintBounds)) {
          return false;
        }
      }
    }
    return true;
  }

  void _syncTickerState() {
    if (!mounted) return;
    if (_shouldAnimate) {
      if (!_lifeController.isAnimating) {
        _lifeController.repeat();
      }
    } else {
      if (_lifeController.isAnimating) {
        _lifeController.stop(canceled: false);
      }
      if (_switchController.isAnimating) {
        _switchController.value = 1.0;
        _frozenFromSnapshot = null;
      }
    }
  }

  @override
  void dispose() {
    _routeAnimation?.removeStatusListener(_onRouteAnimationStatus);
    _detachScrollListeners();
    WidgetsBinding.instance.removeObserver(this);
    _switchController.dispose();
    _lifeController.dispose();
    super.dispose();
  }

  double _computeBlinkFactor(double sec, double blinkWeight) {
    if (blinkWeight <= 0.01) return 1.0;
    const blinkStarts = [1.35, 5.15, 5.62, 9.55];
    const blinkDur = 0.22;
    for (final start in blinkStarts) {
      if (sec >= start && sec <= start + blinkDur) {
        final u = (sec - start) / blinkDur;
        double closeProgress;
        if (u < 0.40) {
          final p = u / 0.40;
          closeProgress = 0.5 - 0.5 * math.cos(math.pi * p);
        } else if (u < 0.50) {
          closeProgress = 1.0;
        } else {
          final p = (u - 0.50) / 0.50;
          closeProgress = 0.5 + 0.5 * math.cos(math.pi * p);
        }
        return 1.0 - closeProgress * blinkWeight;
      }
    }
    return 1.0;
  }

  double _easeOutQuint(double t) {
    final inv = 1.0 - t.clamp(0.0, 1.0);
    return 1.0 - inv * inv * inv * inv * inv;
  }

  BloubPose _buildTransitionPose() {
    final u = _switchController.value;
    final fromPose = _frozenFromSnapshot;
    if (fromPose == null || u >= 0.999) {
      _frozenFromSnapshot = null;
      return BloubGeometry.moodPoses[_toIndex];
    }

    final eased = _easeOutQuint(u);
    return BloubPose.interpolate(
      fromPose,
      BloubGeometry.moodPoses[_toIndex],
      eased,
    );
  }

  void _paintFrame(Canvas canvas, Size size) {
    final pose = _buildTransitionPose();
    _lastRenderedPose = pose;
    final phase = _lifeController.value;
    final sec = phase * 12.0;
    final blink = _computeBlinkFactor(sec, pose.blinkWeight);

    BloubGeometry.paint(
      canvas,
      size,
      pose: pose,
      fillColor: widget.fillColor,
      blinkFactor: blink,
      dOffsetX: 0.0,
      dOffsetY: 0.0,
      dRollDeg: 0.0,
      breathScale: 1.0,
      effectPhase: phase,
    );
  }

  // Animation ticks only repaint the painter below: no widget rebuild, layout
  // pass or painter allocation happens per frame.
  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.square(widget.size),
        painter: _LiveBloubPainter(
          this,
          toIndex: _toIndex,
          fromSnapshot: _frozenFromSnapshot,
          fillColor: widget.fillColor,
        ),
      ),
    );
  }
}

class _LiveBloubPainter extends CustomPainter {
  final _LiveAnimatedBloubMoodState state;
  final int toIndex;
  final BloubPose? fromSnapshot;
  final Color? fillColor;

  _LiveBloubPainter(
    this.state, {
    required this.toIndex,
    required this.fromSnapshot,
    required this.fillColor,
  }) : super(repaint: state._mergedAnimation);

  @override
  void paint(Canvas canvas, Size size) => state._paintFrame(canvas, size);

  @override
  bool shouldRepaint(covariant _LiveBloubPainter oldDelegate) {
    return !identical(oldDelegate.state, state) ||
        oldDelegate.toIndex != toIndex ||
        !identical(oldDelegate.fromSnapshot, fromSnapshot) ||
        oldDelegate.fillColor != fillColor;
  }
}

class _BloubPainter extends CustomPainter {
  final BloubPose pose;
  final Color? fillColor;
  final double blinkFactor;
  final double dOffsetX;
  final double dOffsetY;
  final double dRollDeg;
  final double breathScale;
  final double effectPhase;

  _BloubPainter({
    required this.pose,
    required this.fillColor,
    required this.blinkFactor,
    required this.dOffsetX,
    required this.dOffsetY,
    required this.dRollDeg,
    required this.breathScale,
    required this.effectPhase,
  });

  @override
  void paint(Canvas canvas, Size size) {
    BloubGeometry.paint(
      canvas,
      size,
      pose: pose,
      fillColor: fillColor,
      blinkFactor: blinkFactor,
      dOffsetX: dOffsetX,
      dOffsetY: dOffsetY,
      dRollDeg: dRollDeg,
      breathScale: breathScale,
      effectPhase: effectPhase,
    );
  }

  @override
  bool shouldRepaint(covariant _BloubPainter oldDelegate) {
    return oldDelegate.effectPhase != effectPhase ||
        oldDelegate.blinkFactor != blinkFactor ||
        oldDelegate.fillColor != fillColor ||
        oldDelegate.pose.expressionIndex != pose.expressionIndex ||
        oldDelegate.pose.eyeCenterX != pose.eyeCenterX ||
        oldDelegate.pose.eyeCenterY != pose.eyeCenterY ||
        oldDelegate.pose.morphEyeOpen != pose.morphEyeOpen ||
        oldDelegate.pose.browOpacity != pose.browOpacity ||
        oldDelegate.pose.bridgeOpacity != pose.bridgeOpacity ||
        oldDelegate.pose.gleamOpacity != pose.gleamOpacity ||
        !identical(oldDelegate.pose.leftEyeContour, pose.leftEyeContour);
  }
}
