import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/note_models.dart';

/// Converts a compass sweep into an exact circular-arc [NoteStroke]
/// using cubic Bézier arc approximation (k = 4/3 · tan(θ/4)), split into
/// segments of at most 45° for sub-pixel accuracy.
class CompassArcBuilder {
  const CompassArcBuilder._();

  static NoteStroke buildArcStroke({
    required String id,
    required Offset center,
    required double radius,
    required double startRad,
    required double sweepRad,
    required int colorValue,
    required double strokeWidth,
    required LinePatternStyle lineStyle,
  }) {
    final double sweep = sweepRad.clamp(-2 * math.pi, 2 * math.pi);
    final bool fullCircle = sweep.abs() >= 2 * math.pi - 0.035;
    final double effectiveSweep = fullCircle ? 2 * math.pi * sweep.sign : sweep;

    final int segmentCount = math.max(
      1,
      (effectiveSweep.abs() / (math.pi / 4)).ceil(),
    );
    final double step = effectiveSweep / segmentCount;
    final double k = 4.0 / 3.0 * math.tan(step / 4.0);

    Offset at(double a) => center + Offset(math.cos(a), math.sin(a)) * radius;
    Offset tangent(double a) => Offset(-math.sin(a), math.cos(a)) * radius;

    final List<CubicSegment> segments = <CubicSegment>[];
    final List<InkPoint> samples = <InkPoint>[];
    for (int i = 0; i < segmentCount; i++) {
      final double a0 = startRad + step * i;
      final double a1 = a0 + step;
      final Offset p0 = at(a0);
      final Offset p3 = at(a1);
      segments.add(
        CubicSegment(
          p0: p0,
          c1: p0 + tangent(a0) * k,
          c2: p3 - tangent(a1) * k,
          p3: p3,
        ),
      );
    }

    final int sampleCount = math.max(
      8,
      (effectiveSweep.abs() * radius / 6.0).ceil(),
    );
    for (int i = 0; i <= sampleCount; i++) {
      final Offset p = at(startRad + effectiveSweep * i / sampleCount);
      samples.add(InkPoint(x: p.dx, y: p.dy));
    }

    return NoteStroke(
      id: id,
      points: samples,
      bezierSegments: segments,
      colorValue: colorValue,
      strokeWidth: strokeWidth,
      lineStyle: lineStyle,
      shapeTag: fullCircle ? 'compass-circle' : 'compass-arc',
    );
  }
}
