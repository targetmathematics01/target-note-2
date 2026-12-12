import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/note_models.dart';

/// Converts a single continuous freehand trace into an ultra-smooth piecewise
/// cubic Bezier curve using Taubin zero-shrinkage denoising + Schneider's
/// least-squares cubic Bezier fitting algorithm.
class TraceCurveFitter {
  const TraceCurveFitter._();

  static List<CubicSegment> fitTrace(
    List<InkPoint> rawPoints, {
    double resampleSpacing = 6.5,
    double maxSquaredError = 4.5,
  }) {
    if (rawPoints.length < 2) {
      return const <CubicSegment>[];
    }
    final List<Offset> pts = _deduplicate(
      rawPoints.map((InkPoint p) => p.offset).toList(),
    );
    if (pts.length < 2) {
      return const <CubicSegment>[];
    }
    if (pts.length == 2) {
      final Offset a = pts.first;
      final Offset b = pts.last;
      return <CubicSegment>[
        CubicSegment(
          p0: a,
          c1: Offset.lerp(a, b, 1 / 3)!,
          c2: Offset.lerp(a, b, 2 / 3)!,
          p3: b,
        ),
      ];
    }

    // 1. Uniform arc-length resampling while preserving exact start & end.
    final List<Offset> resampled = _resampleByArcLength(pts, resampleSpacing);

    // 2. Taubin lambda/mu zero-shrinkage smoothing: removes hand micro-tremor
    //    without flattening parabola vertices, sine peaks, or inflection curves.
    final List<Offset> denoised = _taubinSmooth(resampled, iterations: 4);

    // 3. Schneider recursive least-squares cubic Bezier fitting with G1 continuity.
    final Offset leftTangent = _estimateStartTangent(denoised);
    final Offset rightTangent = _estimateEndTangent(denoised);

    final List<CubicSegment> segments = <CubicSegment>[];
    _fitCubicRecursive(
      denoised,
      0,
      denoised.length - 1,
      leftTangent,
      rightTangent,
      maxSquaredError,
      segments,
    );
    return segments;
  }

  static List<Offset> _deduplicate(List<Offset> points) {
    final List<Offset> out = <Offset>[points.first];
    for (int i = 1; i < points.length; i++) {
      if ((points[i] - out.last).distance > 0.75) {
        out.add(points[i]);
      }
    }
    return out;
  }

  static List<Offset> _resampleByArcLength(List<Offset> pts, double step) {
    final List<double> cumDist = <double>[0.0];
    for (int i = 1; i < pts.length; i++) {
      cumDist.add(cumDist.last + (pts[i] - pts[i - 1]).distance);
    }
    final double total = cumDist.last;
    if (total <= step) {
      return List<Offset>.from(pts);
    }
    final int count = math.max(3, (total / step).round());
    final List<Offset> result = <Offset>[pts.first];
    int segIdx = 0;
    for (int k = 1; k < count; k++) {
      final double target = (total * k) / count;
      while (segIdx < cumDist.length - 2 && cumDist[segIdx + 1] < target) {
        segIdx++;
      }
      final double segLen = cumDist[segIdx + 1] - cumDist[segIdx];
      final double t = segLen > 1e-6
          ? (target - cumDist[segIdx]) / segLen
          : 0.0;
      result.add(Offset.lerp(pts[segIdx], pts[segIdx + 1], t)!);
    }
    result.add(pts.last);
    return result;
  }

  static List<Offset> _taubinSmooth(
    List<Offset> pts, {
    int iterations = 4,
    double lambda = 0.50,
    double mu = -0.52,
  }) {
    if (pts.length <= 3) {
      return List<Offset>.from(pts);
    }
    List<Offset> current = List<Offset>.from(pts);
    List<Offset> stepPass(List<Offset> src, double factor) {
      final List<Offset> next = List<Offset>.from(src);
      for (int i = 1; i < src.length - 1; i++) {
        final Offset avgNeighbors = (src[i - 1] + src[i + 1]) * 0.5;
        final Offset laplacian = avgNeighbors - src[i];
        // Taper near endpoints so start & end tangents remain natural.
        final double edgeWeight = (i == 1 || i == src.length - 2) ? 0.55 : 1.0;
        next[i] = src[i] + laplacian * (factor * edgeWeight);
      }
      return next;
    }

    for (int it = 0; it < iterations; it++) {
      current = stepPass(current, lambda);
      current = stepPass(current, mu);
    }
    return current;
  }

  static Offset _normalize(Offset v) {
    final double len = v.distance;
    if (len < 1e-7) {
      return const Offset(1.0, 0.0);
    }
    return v / len;
  }

  static Offset _estimateStartTangent(List<Offset> pts) {
    final int lookAhead = math.min(3, pts.length - 1);
    return _normalize(pts[lookAhead] - pts.first);
  }

  static Offset _estimateEndTangent(List<Offset> pts) {
    final int lookBack = math.max(0, pts.length - 1 - 3);
    return _normalize(pts[lookBack] - pts.last);
  }

  static Offset _estimateCenterTangent(List<Offset> pts, int center) {
    final Offset v1 = pts[center - 1] - pts[center];
    final Offset v2 = pts[center] - pts[center + 1];
    final Offset avg = (v1 + v2) * 0.5;
    if (avg.distance < 1e-6) {
      return _normalize(pts[center - 1] - pts[center + 1]);
    }
    return _normalize(avg);
  }

  static void _fitCubicRecursive(
    List<Offset> pts,
    int first,
    int last,
    Offset tHat1,
    Offset tHat2,
    double maxSqErr,
    List<CubicSegment> out, {
    int depth = 0,
  }) {
    final int nPts = last - first + 1;
    if (nPts == 2) {
      final double dist = (pts[last] - pts[first]).distance / 3.0;
      out.add(
        CubicSegment(
          p0: pts[first],
          c1: pts[first] + tHat1 * dist,
          c2: pts[last] + tHat2 * dist,
          p3: pts[last],
        ),
      );
      return;
    }

    List<double> u = _chordLengthParameterize(pts, first, last);
    CubicSegment bez = _generateBezier(pts, first, last, u, tHat1, tHat2);
    _MaxError err = _computeMaxError(pts, first, last, bez, u);

    if (err.maxDistSq < maxSqErr) {
      out.add(bez);
      return;
    }

    if (err.maxDistSq < maxSqErr * 9.0) {
      for (int iter = 0; iter < 4; iter++) {
        final List<double> uPrime = _reparameterize(pts, first, last, u, bez);
        bez = _generateBezier(pts, first, last, uPrime, tHat1, tHat2);
        err = _computeMaxError(pts, first, last, bez, uPrime);
        u = uPrime;
        if (err.maxDistSq < maxSqErr) {
          out.add(bez);
          return;
        }
      }
    }

    if (depth >= 12) {
      out.add(bez);
      return;
    }

    final int split = err.splitPoint.clamp(first + 1, last - 1);
    final Offset tHatCenter = _estimateCenterTangent(pts, split);
    _fitCubicRecursive(
      pts,
      first,
      split,
      tHat1,
      tHatCenter,
      maxSqErr,
      out,
      depth: depth + 1,
    );
    _fitCubicRecursive(
      pts,
      split,
      last,
      -tHatCenter,
      tHat2,
      maxSqErr,
      out,
      depth: depth + 1,
    );
  }

  static List<double> _chordLengthParameterize(
    List<Offset> pts,
    int first,
    int last,
  ) {
    final int count = last - first + 1;
    final List<double> u = List<double>.filled(count, 0.0);
    for (int i = first + 1; i <= last; i++) {
      u[i - first] = u[i - first - 1] + (pts[i] - pts[i - 1]).distance;
    }
    final double total = u.last;
    if (total > 1e-7) {
      for (int i = 1; i < count; i++) {
        u[i] /= total;
      }
    }
    return u;
  }

  static CubicSegment _generateBezier(
    List<Offset> pts,
    int first,
    int last,
    List<double> uPrime,
    Offset tHat1,
    Offset tHat2,
  ) {
    final int nPts = last - first + 1;
    double c00 = 0.0;
    double c01 = 0.0;
    double c11 = 0.0;
    double x0 = 0.0;
    double x1 = 0.0;

    final Offset pFirst = pts[first];
    final Offset pLast = pts[last];

    for (int i = 0; i < nPts; i++) {
      final double u = uPrime[i];
      final double b0 = (1 - u) * (1 - u) * (1 - u);
      final double b1 = 3 * u * (1 - u) * (1 - u);
      final double b2 = 3 * u * u * (1 - u);
      final double b3 = u * u * u;

      final Offset a1 = tHat1 * b1;
      final Offset a2 = tHat2 * b2;

      c00 += _dot(a1, a1);
      c01 += _dot(a1, a2);
      c11 += _dot(a2, a2);

      final Offset baseline = pFirst * (b0 + b1) + pLast * (b2 + b3);
      final Offset tmp = pts[first + i] - baseline;

      x0 += _dot(a1, tmp);
      x1 += _dot(a2, tmp);
    }

    double detC0C1 = c00 * c11 - c01 * c01;
    final double detC0X = c00 * x1 - c01 * x0;
    final double detXC1 = x0 * c11 - x1 * c01;

    if (detC0C1.abs() < 1e-7) {
      detC0C1 = (c00 * c11) * 1e-5;
    }

    final double alphaL = detC0C1.abs() < 1e-9 ? 0.0 : detXC1 / detC0C1;
    final double alphaR = detC0C1.abs() < 1e-9 ? 0.0 : detC0X / detC0C1;

    final double segLen = (pLast - pFirst).distance;
    final double epsilon = 1e-5 * segLen;

    if (alphaL < epsilon || alphaR < epsilon) {
      final double dist = segLen / 3.0;
      return CubicSegment(
        p0: pFirst,
        c1: pFirst + tHat1 * dist,
        c2: pLast + tHat2 * dist,
        p3: pLast,
      );
    }

    return CubicSegment(
      p0: pFirst,
      c1: pFirst + tHat1 * alphaL,
      c2: pLast + tHat2 * alphaR,
      p3: pLast,
    );
  }

  static List<double> _reparameterize(
    List<Offset> pts,
    int first,
    int last,
    List<double> u,
    CubicSegment bez,
  ) {
    final List<double> uPrime = List<double>.filled(u.length, 0.0);
    for (int i = first; i <= last; i++) {
      uPrime[i - first] = _newtonRaphsonRootFind(bez, pts[i], u[i - first]);
    }
    return uPrime;
  }

  static double _newtonRaphsonRootFind(CubicSegment q, Offset p, double u) {
    final Offset qu = _evalCubic(q, u);
    final Offset q1u = _evalQuadratic(
      (q.c1 - q.p0) * 3.0,
      (q.c2 - q.c1) * 3.0,
      (q.p3 - q.c2) * 3.0,
      u,
    );
    final Offset q2u = Offset.lerp(
      (q.c2 - q.c1 * 2.0 + q.p0) * 6.0,
      (q.p3 - q.c2 * 2.0 + q.c1) * 6.0,
      u,
    )!;

    final double numerator = (qu.dx - p.dx) * q1u.dx + (qu.dy - p.dy) * q1u.dy;
    final double denominator =
        q1u.dx * q1u.dx +
        q1u.dy * q1u.dy +
        (qu.dx - p.dx) * q2u.dx +
        (qu.dy - p.dy) * q2u.dy;

    if (denominator.abs() < 1e-7) {
      return u;
    }
    return (u - numerator / denominator).clamp(0.0, 1.0);
  }

  static Offset _evalCubic(CubicSegment s, double t) {
    final double u = 1.0 - t;
    return s.p0 * (u * u * u) +
        s.c1 * (3 * u * u * t) +
        s.c2 * (3 * u * t * t) +
        s.p3 * (t * t * t);
  }

  static Offset _evalQuadratic(Offset a, Offset b, Offset c, double t) {
    final double u = 1.0 - t;
    return a * (u * u) + b * (2 * u * t) + c * (t * t);
  }

  static _MaxError _computeMaxError(
    List<Offset> pts,
    int first,
    int last,
    CubicSegment bez,
    List<double> u,
  ) {
    double maxDistSq = 0.0;
    int splitPoint = (first + last) ~/ 2;
    for (int i = first + 1; i < last; i++) {
      final Offset q = _evalCubic(bez, u[i - first]);
      final Offset diff = q - pts[i];
      final double distSq = diff.dx * diff.dx + diff.dy * diff.dy;
      if (distSq >= maxDistSq) {
        maxDistSq = distSq;
        splitPoint = i;
      }
    }
    return _MaxError(maxDistSq, splitPoint);
  }

  static double _dot(Offset a, Offset b) => a.dx * b.dx + a.dy * b.dy;
}

class _MaxError {
  const _MaxError(this.maxDistSq, this.splitPoint);
  final double maxDistSq;
  final int splitPoint;
}
