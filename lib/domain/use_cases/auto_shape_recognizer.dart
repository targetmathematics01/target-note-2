import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/note_models.dart';
import 'trace_curve_fitter.dart';

class RecognizedShapeResult {
  const RecognizedShapeResult({
    required this.shapeName,
    required this.points,
    this.bezierSegments = const <CubicSegment>[],
  });

  final String shapeName;
  final List<InkPoint> points;
  final List<CubicSegment> bezierSegments;
}

/// Recognizes freehand strokes (on Auto-Shape tool or GoodNotes-style Draw & Hold)
/// into clean geometric shapes: Straight Line, Circle, Ellipse, Triangle,
/// Rectangle / Square, or Smooth Arc.
class AutoShapeRecognizer {
  const AutoShapeRecognizer._();

  static RecognizedShapeResult? recognize(List<InkPoint> rawPoints) {
    if (rawPoints.length < 4) {
      return null;
    }
    final List<Offset> pts = rawPoints.map((InkPoint p) => p.offset).toList();
    double pathLen = 0.0;
    double minX = double.infinity;
    double minY = double.infinity;
    double maxX = -double.infinity;
    double maxY = -double.infinity;

    for (int i = 0; i < pts.length; i++) {
      minX = math.min(minX, pts[i].dx);
      minY = math.min(minY, pts[i].dy);
      maxX = math.max(maxX, pts[i].dx);
      maxY = math.max(maxY, pts[i].dy);
      if (i > 0) {
        pathLen += (pts[i] - pts[i - 1]).distance;
      }
    }

    final double diag = Offset(maxX - minX, maxY - minY).distance;
    if (diag < 16.0 || pathLen < 18.0) {
      return null;
    }

    final Offset start = pts.first;
    final Offset end = pts.last;
    final double chord = (end - start).distance;

    // 1. Check Straight Line first
    final double maxLineDev = _maxPerpendicularDeviation(pts, start, end);
    if (chord > pathLen * 0.88 && maxLineDev / math.max(1.0, chord) < 0.065) {
      final Offset snappedEnd = _snapCommonAngle(start, end);
      return RecognizedShapeResult(
        shapeName: 'line',
        points: <InkPoint>[
          InkPoint(x: start.dx, y: start.dy),
          InkPoint(x: snappedEnd.dx, y: snappedEnd.dy),
        ],
      );
    }

    // 2. Closed-shape check (Circle, Ellipse, Triangle, Rectangle/Square)
    final bool isClosed = chord < math.max(36.0, pathLen * 0.24);
    if (isClosed) {
      // Simplify closed contour with Ramer-Douglas-Peucker
      final double epsilon = diag * 0.065;
      final List<Offset> rdp = _rdp(pts, epsilon);
      // Merge closing vertex if near start
      final List<Offset> corners = List<Offset>.from(rdp);
      if (corners.length > 2 &&
          (corners.last - corners.first).distance < diag * 0.22) {
        corners.removeLast();
      }

      // Check circularity / ellipticity
      final _EllipseFit ellipse = _fitEllipse(pts);
      if (ellipse.relativeRadialError < 0.125 && corners.length >= 5) {
        final bool isCircle =
            (ellipse.rx - ellipse.ry).abs() / math.max(ellipse.rx, ellipse.ry) <
            0.16;
        final double rx = isCircle
            ? (ellipse.rx + ellipse.ry) * 0.5
            : ellipse.rx;
        final double ry = isCircle ? rx : ellipse.ry;
        final double rot = isCircle ? 0.0 : ellipse.angle;
        return RecognizedShapeResult(
          shapeName: isCircle ? 'circle' : 'ellipse',
          points: _sampleRotatedEllipse(ellipse.center, rx, ry, rot),
        );
      }

      // Triangle (3 dominant corners)
      if (corners.length == 3) {
        return RecognizedShapeResult(
          shapeName: 'triangle',
          points: _closePolygon(corners),
        );
      }

      // Quadrilateral -> Rectangle / Square / Parallelogram
      if (corners.length == 4) {
        final List<Offset> regularized = _regularizeQuad(corners, diag);
        return RecognizedShapeResult(
          shapeName: regularized.length == 4 ? 'rectangle' : 'quadrilateral',
          points: _closePolygon(regularized),
        );
      }

      // Fallback to circle/ellipse if reasonably round
      if (ellipse.relativeRadialError < 0.19) {
        final bool isCircle =
            (ellipse.rx - ellipse.ry).abs() / math.max(ellipse.rx, ellipse.ry) <
            0.18;
        final double rx = isCircle
            ? (ellipse.rx + ellipse.ry) * 0.5
            : ellipse.rx;
        final double ry = isCircle ? rx : ellipse.ry;
        return RecognizedShapeResult(
          shapeName: isCircle ? 'circle' : 'ellipse',
          points: _sampleRotatedEllipse(
            ellipse.center,
            rx,
            ry,
            isCircle ? 0.0 : ellipse.angle,
          ),
        );
      }
    }

    // 3. Open polygonal polyline (e.g., L-angle / V-shape / Z-line) vs Smooth Arc
    final List<Offset> openRdp = _rdp(pts, diag * 0.055);
    if (openRdp.length >= 3 &&
        openRdp.length <= 4 &&
        _hasSharpCorners(openRdp)) {
      return RecognizedShapeResult(
        shapeName: 'polyline',
        points: openRdp.map((Offset o) => InkPoint(x: o.dx, y: o.dy)).toList(),
      );
    }

    // 4. Open Smooth Curve / Arc
    final List<CubicSegment> fitted = TraceCurveFitter.fitTrace(
      rawPoints,
      maxSquaredError: 6.0,
    );
    if (fitted.isNotEmpty) {
      return RecognizedShapeResult(
        shapeName: 'arc',
        points: <InkPoint>[rawPoints.first, rawPoints.last],
        bezierSegments: fitted,
      );
    }
    return null;
  }

  static Offset _snapCommonAngle(Offset start, Offset end) {
    final Offset d = end - start;
    final double len = d.distance;
    if (len < 12.0) {
      return end;
    }
    final double deg = math.atan2(d.dy, d.dx) * 180.0 / math.pi;
    const List<double> targets = <double>[
      -180,
      -150,
      -135,
      -120,
      -90,
      -60,
      -45,
      -30,
      0,
      30,
      45,
      60,
      90,
      120,
      135,
      150,
      180,
    ];
    for (final double t in targets) {
      if ((deg - t).abs() <= 3.5) {
        final double rad = t * math.pi / 180.0;
        return start + Offset(math.cos(rad) * len, math.sin(rad) * len);
      }
    }
    return end;
  }

  static double _maxPerpendicularDeviation(
    List<Offset> pts,
    Offset a,
    Offset b,
  ) {
    double maxDev = 0.0;
    for (final Offset p in pts) {
      maxDev = math.max(maxDev, _pointToSegmentDist(p, a, b));
    }
    return maxDev;
  }

  static double _pointToSegmentDist(Offset p, Offset a, Offset b) {
    final Offset ab = b - a;
    final double lenSq = ab.dx * ab.dx + ab.dy * ab.dy;
    if (lenSq < 1e-6) {
      return (p - a).distance;
    }
    final double t = (((p.dx - a.dx) * ab.dx + (p.dy - a.dy) * ab.dy) / lenSq)
        .clamp(0.0, 1.0);
    final Offset proj = a + ab * t;
    return (p - proj).distance;
  }

  static List<Offset> _rdp(List<Offset> pts, double epsilon) {
    if (pts.length < 3) {
      return List<Offset>.from(pts);
    }
    double dMax = 0.0;
    int idx = 0;
    for (int i = 1; i < pts.length - 1; i++) {
      final double d = _pointToSegmentDist(pts[i], pts.first, pts.last);
      if (d > dMax) {
        idx = i;
        dMax = d;
      }
    }
    if (dMax > epsilon) {
      final List<Offset> left = _rdp(pts.sublist(0, idx + 1), epsilon);
      final List<Offset> right = _rdp(pts.sublist(idx), epsilon);
      return <Offset>[...left.sublist(0, left.length - 1), ...right];
    }
    return <Offset>[pts.first, pts.last];
  }

  static bool _hasSharpCorners(List<Offset> corners) {
    for (int i = 1; i < corners.length - 1; i++) {
      final Offset u = corners[i - 1] - corners[i];
      final Offset v = corners[i + 1] - corners[i];
      final double denom = u.distance * v.distance;
      if (denom < 1e-5) continue;
      final double cosA = ((u.dx * v.dx + u.dy * v.dy) / denom).clamp(
        -1.0,
        1.0,
      );
      final double angleDeg = math.acos(cosA) * 180.0 / math.pi;
      if (angleDeg > 25.0 && angleDeg < 145.0) {
        return true;
      }
    }
    return false;
  }

  static List<Offset> _regularizeQuad(List<Offset> corners, double diag) {
    // Check if near axis-aligned rectangle
    double minX = double.infinity;
    double minY = double.infinity;
    double maxX = -double.infinity;
    double maxY = -double.infinity;
    for (final Offset c in corners) {
      minX = math.min(minX, c.dx);
      minY = math.min(minY, c.dy);
      maxX = math.max(maxX, c.dx);
      maxY = math.max(maxY, c.dy);
    }

    bool nearAxisRect = true;
    for (int i = 0; i < 4; i++) {
      final Offset edge = corners[(i + 1) % 4] - corners[i];
      final double deg = (math.atan2(edge.dy, edge.dx) * 180.0 / math.pi).abs();
      final bool isHoriz = deg <= 12.0 || (180.0 - deg).abs() <= 12.0;
      final bool isVert = (90.0 - deg).abs() <= 12.0;
      if (!isHoriz && !isVert) {
        nearAxisRect = false;
        break;
      }
    }

    if (nearAxisRect) {
      double w = maxX - minX;
      double h = maxY - minY;
      // Snap to exact square if width & height within 10%
      if ((w - h).abs() / math.max(w, h) < 0.10) {
        final double side = (w + h) * 0.5;
        final double cx = (minX + maxX) * 0.5;
        final double cy = (minY + maxY) * 0.5;
        w = side;
        h = side;
        minX = cx - side * 0.5;
        maxX = cx + side * 0.5;
        minY = cy - side * 0.5;
        maxY = cy + side * 0.5;
      }
      return <Offset>[
        Offset(minX, minY),
        Offset(maxX, minY),
        Offset(maxX, maxY),
        Offset(minX, maxY),
      ];
    }
    return corners;
  }

  static List<InkPoint> _closePolygon(List<Offset> corners) {
    final List<InkPoint> out = corners
        .map((Offset c) => InkPoint(x: c.dx, y: c.dy))
        .toList();
    if (corners.isNotEmpty) {
      out.add(InkPoint(x: corners.first.dx, y: corners.first.dy));
    }
    return out;
  }

  static _EllipseFit _fitEllipse(List<Offset> pts) {
    double cx = 0.0;
    double cy = 0.0;
    for (final Offset p in pts) {
      cx += p.dx;
      cy += p.dy;
    }
    cx /= pts.length;
    cy /= pts.length;

    double sxx = 0.0;
    double syy = 0.0;
    double sxy = 0.0;
    for (final Offset p in pts) {
      final double dx = p.dx - cx;
      final double dy = p.dy - cy;
      sxx += dx * dx;
      syy += dy * dy;
      sxy += dx * dy;
    }
    sxx /= pts.length;
    syy /= pts.length;
    sxy /= pts.length;

    final double angle = 0.5 * math.atan2(2 * sxy, sxx - syy);
    final double cosA = math.cos(angle);
    final double sinA = math.sin(angle);

    final List<double> projU = <double>[];
    final List<double> projV = <double>[];
    for (final Offset p in pts) {
      final double dx = p.dx - cx;
      final double dy = p.dy - cy;
      projU.add((dx * cosA + dy * sinA).abs());
      projV.add((-dx * sinA + dy * cosA).abs());
    }
    // For a uniform perimeter ellipse, RMS of cos is 1/sqrt(2), so axis ~ sqrt(2 * variance)
    final double varU =
        sxx * cosA * cosA + syy * sinA * sinA + 2 * sxy * cosA * sinA;
    final double varV =
        sxx * sinA * sinA + syy * cosA * cosA - 2 * sxy * cosA * sinA;
    final double rx = math.max(8.0, math.sqrt(math.max(1.0, 2.0 * varU)));
    final double ry = math.max(8.0, math.sqrt(math.max(1.0, 2.0 * varV)));

    double radialErrSum = 0.0;
    for (final Offset p in pts) {
      final double dx = p.dx - cx;
      final double dy = p.dy - cy;
      final double u = dx * cosA + dy * sinA;
      final double v = -dx * sinA + dy * cosA;
      final double normR = math.sqrt((u * u) / (rx * rx) + (v * v) / (ry * ry));
      radialErrSum += (normR - 1.0).abs();
    }
    final double relErr = radialErrSum / pts.length;
    return _EllipseFit(
      center: Offset(cx, cy),
      rx: rx,
      ry: ry,
      angle: angle,
      relativeRadialError: relErr,
    );
  }

  static List<InkPoint> _sampleRotatedEllipse(
    Offset center,
    double rx,
    double ry,
    double angle, {
    int segments = 72,
  }) {
    final double cosA = math.cos(angle);
    final double sinA = math.sin(angle);
    final List<InkPoint> out = <InkPoint>[];
    for (int i = 0; i <= segments; i++) {
      final double theta = (2 * math.pi * i) / segments;
      final double u = rx * math.cos(theta);
      final double v = ry * math.sin(theta);
      final double x = center.dx + u * cosA - v * sinA;
      final double y = center.dy + u * sinA + v * cosA;
      out.add(InkPoint(x: x, y: y));
    }
    return out;
  }
}

class _EllipseFit {
  const _EllipseFit({
    required this.center,
    required this.rx,
    required this.ry,
    required this.angle,
    required this.relativeRadialError,
  });

  final Offset center;
  final double rx;
  final double ry;
  final double angle;
  final double relativeRadialError;
}
