import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:open_jot/app/core/services/hive_service.dart';
import 'package:path/path.dart' as p;

/// Shared minimal equalizer / recorded spectrum waveform widget.
///
/// Renders evenly spaced vertical rounded capsule bars centered around the
/// midline. When [progress] is `null`, it renders a live equalizer. When
/// [progress] is provided (`0.0`..`1.0`), it renders recorded playback
/// progress and supports tap/drag seeking via [onSeek].
class AudioSpectrumWaveform extends StatelessWidget {
  const AudioSpectrumWaveform({
    super.key,
    required this.levels,
    required this.activeColor,
    required this.inactiveColor,
    this.progress,
    this.height = 84,
    this.barWidth = 3.2,
    this.minBarHeight = 4.0,
    this.playheadColor,
    this.onSeek,
  });

  final List<double> levels;
  final Color activeColor;
  final Color inactiveColor;
  final double? progress;
  final double height;
  final double barWidth;
  final double minBarHeight;
  final Color? playheadColor;
  final ValueChanged<double>? onSeek;

  /// Normalizes a `record` dBFS reading (typically `-60..0`) into `0.0..1.0`.
  static double normalizeDb(double dbfs) {
    final linear = ((dbfs + 52.0) / 48.0).clamp(0.0, 1.0);
    return math.pow(linear, 0.85).toDouble();
  }

  /// Peak-preserving downsample of recorded amplitude samples into [targetCount]
  /// normalized bars suitable for playback spectrum display.
  static List<double> downsampleLevels(
    List<double> samples, {
    int targetCount = 44,
  }) {
    if (samples.isEmpty) {
      return List<double>.filled(targetCount, 0.08);
    }
    if (samples.length == targetCount) {
      return samples.map((e) => e.clamp(0.05, 1.0)).toList();
    }
    if (samples.length < targetCount) {
      final result = <double>[];
      for (int i = 0; i < targetCount; i++) {
        final pos = (i / (targetCount - 1)) * (samples.length - 1);
        final lo = pos.floor();
        final hi = math.min(samples.length - 1, pos.ceil());
        final frac = pos - lo;
        final val = lerpDouble(samples[lo], samples[hi], frac) ?? samples[lo];
        result.add(val.clamp(0.05, 1.0));
      }
      return result;
    }

    final result = <double>[];
    final step = samples.length / targetCount;
    for (int i = 0; i < targetCount; i++) {
      final start = (i * step).floor();
      final end = math.max(start + 1, ((i + 1) * step).floor()).clamp(0, samples.length);
      double maxVal = 0.0;
      double sumVal = 0.0;
      for (int j = start; j < end; j++) {
        final v = samples[j];
        if (v > maxVal) maxVal = v;
        sumVal += v;
      }
      final avg = sumVal / math.max(1, end - start);
      final combined = (maxVal * 0.72 + avg * 0.28).clamp(0.05, 1.0);
      result.add(combined);
    }
    return result;
  }

  static String storageKeyForPath(String filePath) {
    return 'audio_waveform_${p.basename(filePath)}';
  }

  static final Map<String, List<double>> _waveformCache =
      <String, List<double>>{};
  static final Map<String, List<double>> _fallbackCache =
      <String, List<double>>{};
  static const int _maxCachedWaveforms = 128;

  static void saveWaveform(HiveService hiveService, String filePath, List<double> bars) {
    final key = storageKeyForPath(filePath);
    _waveformCache[key] = List<double>.unmodifiable(bars);
    if (_waveformCache.length > _maxCachedWaveforms) {
      _waveformCache.remove(_waveformCache.keys.first);
    }
    hiveService.settingsBox.put(key, bars);
  }

  static List<double>? loadWaveform(HiveService hiveService, String filePath) {
    final key = storageKeyForPath(filePath);
    final cached = _waveformCache[key];
    if (cached != null) return cached;
    final raw = hiveService.settingsBox.get(key);
    if (raw is List) {
      final parsed = List<double>.unmodifiable(
        raw.whereType<num>().map((e) => e.toDouble().clamp(0.05, 1.0)),
      );
      if (_waveformCache.length >= _maxCachedWaveforms) {
        _waveformCache.remove(_waveformCache.keys.first);
      }
      _waveformCache[key] = parsed;
      return parsed;
    }
    return null;
  }

  static void deleteWaveform(HiveService hiveService, String filePath) {
    final key = storageKeyForPath(filePath);
    _waveformCache.remove(key);
    hiveService.settingsBox.delete(key);
  }

  /// Deterministic wave contour fallback for legacy recordings created before
  /// amplitude spectrum persistence was added.
  static List<double> fallbackLevelsForKey(
    String seedKey, {
    int targetCount = 36,
  }) {
    final cacheKey = '$seedKey|$targetCount';
    final cached = _fallbackCache[cacheKey];
    if (cached != null) return cached;

    final seed = seedKey.hashCode;
    final result = List<double>.generate(targetCount, (i) {
      final phase = (seed & 0xFFFF) * 0.01 + i * 0.48;
      final envelope = math.sin((i / math.max(1, targetCount - 1)) * math.pi);
      final raw = 0.25 +
          0.35 * (0.5 + 0.5 * math.sin(phase)) +
          0.25 * (0.5 + 0.5 * math.cos(phase * 1.7 + 0.9));
      return (raw * (0.45 + 0.55 * envelope)).clamp(0.12, 0.95);
    }, growable: false);
    if (_fallbackCache.length >= _maxCachedWaveforms) {
      _fallbackCache.remove(_fallbackCache.keys.first);
    }
    final unmodifiable = List<double>.unmodifiable(result);
    _fallbackCache[cacheKey] = unmodifiable;
    return unmodifiable;
  }

  void _emitSeek(BuildContext context, Offset localPosition) {
    if (onSeek == null) return;
    final box = context.findRenderObject() as RenderBox?;
    final width = box?.size.width ?? 0.0;
    if (width <= 0) return;
    final ratio = (localPosition.dx / width).clamp(0.0, 1.0);
    onSeek!(ratio);
  }

  @override
  Widget build(BuildContext context) {
    final paint = RepaintBoundary(
      child: SizedBox(
        width: double.infinity,
        height: height,
        child: CustomPaint(
          painter: _SpectrumPainter(
            levels: levels,
            progress: progress,
            activeColor: activeColor,
            inactiveColor: inactiveColor,
            barWidth: barWidth,
            minBarHeight: minBarHeight,
            playheadColor: playheadColor ?? activeColor,
          ),
        ),
      ),
    );

    if (onSeek == null) {
      return paint;
    }

    return Builder(
      builder: (gestureContext) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (details) =>
            _emitSeek(gestureContext, details.localPosition),
        onHorizontalDragStart: (details) =>
            _emitSeek(gestureContext, details.localPosition),
        onHorizontalDragUpdate: (details) =>
            _emitSeek(gestureContext, details.localPosition),
        child: paint,
      ),
    );
  }
}

class _SpectrumPainter extends CustomPainter {
  static final Paint _barPaint = Paint()..style = PaintingStyle.fill;
  static final Paint _playheadPaint = Paint()
    ..strokeWidth = 2.0
    ..strokeCap = StrokeCap.round;

  _SpectrumPainter({
    required this.levels,
    required this.progress,
    required this.activeColor,
    required this.inactiveColor,
    required this.barWidth,
    required this.minBarHeight,
    required this.playheadColor,
  });

  final List<double> levels;
  final double? progress;
  final Color activeColor;
  final Color inactiveColor;
  final double barWidth;
  final double minBarHeight;
  final Color playheadColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (levels.isEmpty) return;

    final int count = levels.length;
    final double centerY = size.height / 2;
    final double maxBarH = size.height * 0.9;
    final double usableWidth = math.max(barWidth, size.width - barWidth);
    final double spacing = count > 1 ? usableWidth / (count - 1) : 0.0;
    final double effectiveBarWidth =
        count > 1 ? math.min(barWidth, spacing * 0.62) : barWidth;
    final double halfBarWidth = effectiveBarWidth / 2;
    final Radius barRadius = Radius.circular(halfBarWidth);
    final double startX = count > 1 ? barWidth / 2 : size.width / 2;

    final double clampedProgress = (progress ?? 0.0).clamp(0.0, 1.0);

    for (int i = 0; i < count; i++) {
      final double norm = levels[i].clamp(0.0, 1.0);
      final double barH = math.max(minBarHeight, norm * maxBarH);
      final double x = startX + i * spacing;
      final double top = centerY - barH / 2;

      if (progress != null) {
        final double barPos = count > 1 ? i / (count - 1) : 0.0;
        _barPaint.color =
            barPos <= clampedProgress ? activeColor : inactiveColor;
      } else {
        _barPaint.color = Color.lerp(
              inactiveColor,
              activeColor,
              (norm * 1.15).clamp(0.25, 1.0),
            ) ??
            activeColor;
      }

      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            x - halfBarWidth,
            top,
            effectiveBarWidth,
            barH,
          ),
          barRadius,
        ),
        _barPaint,
      );
    }

    if (progress != null) {
      final double playheadX = startX + clampedProgress * usableWidth;
      _playheadPaint.color = playheadColor;
      canvas.drawLine(
        Offset(playheadX, 2),
        Offset(playheadX, size.height - 2),
        _playheadPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SpectrumPainter oldDelegate) {
    if (oldDelegate.progress != progress ||
        oldDelegate.activeColor != activeColor ||
        oldDelegate.inactiveColor != inactiveColor ||
        oldDelegate.playheadColor != playheadColor) {
      return true;
    }
    if (identical(oldDelegate.levels, levels)) {
      return false;
    }
    if (oldDelegate.levels.length != levels.length) {
      return true;
    }
    for (int i = 0; i < levels.length; i++) {
      if (oldDelegate.levels[i] != levels[i]) return true;
    }
    return false;
  }
}
