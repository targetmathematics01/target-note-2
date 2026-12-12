import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../../domain/models/geometry_tool_models.dart';

const double _pxPerMm = 3.7795;
const Color _instrumentInk = Color(0xFF0F3D6E);
const Color _instrumentFill = Color(0x2E7DD3FC);
const Color _accent = Color(0xFFE11D48);

void _paintLabel(
  Canvas canvas,
  String text,
  Offset at, {
  double fontSize = 11,
  Color color = _instrumentInk,
  double rotation = 0.0,
  FontWeight weight = FontWeight.w600,
}) {
  final TextPainter tp = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        fontSize: fontSize,
        color: color,
        fontWeight: weight,
        fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  canvas.save();
  canvas.translate(at.dx, at.dy);
  canvas.rotate(rotation);
  tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
  canvas.restore();
}

// ---------------------------------------------------------------------------
// Protractor (0°–180°, dual scale, resizable)
// ---------------------------------------------------------------------------
class ProtractorPainter extends CustomPainter {
  const ProtractorPainter(this.state);

  final ProtractorState state;

  @override
  void paint(Canvas canvas, Size size) {
    if (!state.visible) {
      return;
    }
    final double r = state.radius;
    canvas.save();
    canvas.translate(state.origin.dx, state.origin.dy);
    canvas.rotate(state.rotationRad);

    const double baseStrip = 16.0;
    final Path body = Path()
      ..moveTo(-r, baseStrip)
      ..lineTo(-r, 0)
      ..arcTo(
        Rect.fromCircle(center: Offset.zero, radius: r),
        math.pi,
        math.pi,
        false,
      )
      ..lineTo(r, baseStrip)
      ..close();
    final Path innerHole = Path()
      ..addArc(
        Rect.fromCircle(center: Offset.zero, radius: r * 0.42),
        math.pi,
        math.pi,
      )
      ..close();
    final Path shape = Path.combine(PathOperation.difference, body, innerHole);

    canvas.drawPath(shape, Paint()..color = _instrumentFill);
    canvas.drawPath(
      shape,
      Paint()
        ..color = _instrumentInk.withValues(alpha: 0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3,
    );

    final Paint tick = Paint()
      ..color = _instrumentInk
      ..strokeCap = StrokeCap.butt;
    final double fs = (r / 190.0 * 10.5).clamp(7.5, 15.0);
    final int labelEvery = r < 150 ? 20 : 10;

    for (int deg = 0; deg <= 180; deg++) {
      final double th = deg * math.pi / 180.0;
      final Offset dir = Offset(math.cos(th), -math.sin(th));
      final double len = deg % 10 == 0
          ? r * 0.085
          : (deg % 5 == 0 ? r * 0.055 : r * 0.032);
      tick.strokeWidth = deg % 10 == 0 ? 1.2 : 0.7;
      canvas.drawLine(dir * r, dir * (r - len), tick);
      // Inner reference ticks along the hole rim.
      if (deg % 10 == 0) {
        canvas.drawLine(dir * (r * 0.42), dir * (r * 0.42 + r * 0.04), tick);
      }
      if (deg % labelEvery == 0) {
        final double rot = math.pi / 2 - th;
        _paintLabel(
          canvas,
          '$deg',
          dir * (r - len - fs * 1.1),
          fontSize: fs,
          rotation: rot,
        );
        _paintLabel(
          canvas,
          '${180 - deg}',
          dir * (r - len - fs * 2.5),
          fontSize: fs * 0.82,
          color: _accent.withValues(alpha: 0.85),
          rotation: rot,
          weight: FontWeight.w500,
        );
      }
    }

    // Baseline + crosshair
    final Paint base = Paint()
      ..color = _instrumentInk
      ..strokeWidth = 1.4;
    canvas.drawLine(Offset(-r, 0), Offset(r, 0), base);
    canvas.drawLine(const Offset(0, -10), const Offset(0, baseStrip), base);
    canvas.drawCircle(Offset.zero, 3.2, Paint()..color = _accent);

    // Measuring guide ray
    final double ra = state.rayAngleRad;
    final Offset rayDir = Offset(math.cos(ra), -math.sin(ra));
    canvas.drawLine(
      Offset.zero,
      rayDir * (r + 14),
      Paint()
        ..color = _accent
        ..strokeWidth = 1.6,
    );
    canvas.drawArc(
      Rect.fromCircle(center: Offset.zero, radius: r * 0.3),
      0,
      -ra,
      false,
      Paint()
        ..color = _accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );
    canvas.restore();
  }

  @override
  bool hitTest(Offset position) {
    if (!state.visible) {
      return false;
    }
    final Offset rel = position - state.origin;
    final double c = math.cos(-state.rotationRad);
    final double s = math.sin(-state.rotationRad);
    final double lx = rel.dx * c - rel.dy * s;
    final double ly = rel.dx * s + rel.dy * c;
    final double d = Offset(lx, ly).distance;
    const double edgePassInset = 15.0;
    // Pass outer arc & straightedge touches directly to the ink canvas for GeometryEdgeSnapper.
    if (ly >= -10.0 || lx.abs() > state.radius - edgePassInset) {
      return false;
    }
    if (d > state.radius - edgePassInset) {
      return false;
    }
    // Pass touches along the measuring guide ray to the ink canvas as well.
    final Offset rayDir = Offset(
      math.cos(state.rayAngleRad),
      -math.sin(state.rayAngleRad),
    );
    final double proj = (lx * rayDir.dx + ly * rayDir.dy).clamp(
      0.0,
      state.radius,
    );
    final double rayDist = (Offset(lx, ly) - rayDir * proj).distance;
    if (rayDist < 12.0) {
      return false;
    }
    // Leave the central hole transparent for drawing.
    if (d < state.radius * 0.42) {
      return false;
    }
    return true;
  }

  @override
  bool shouldRepaint(covariant ProtractorPainter oldDelegate) =>
      oldDelegate.state != state;
}

// ---------------------------------------------------------------------------
// Set squares (45°-45°-90° and 30°-60°-90°, resizable with mm/cm scale)
// ---------------------------------------------------------------------------
class SetSquarePainter extends CustomPainter {
  const SetSquarePainter(this.state);

  final SetSquareState state;

  List<Offset> _innerCutout(List<Offset> v) {
    final double a = (v[1] - v[2]).distance;
    final double b = (v[2] - v[0]).distance;
    final double c = (v[0] - v[1]).distance;
    final double p = a + b + c;
    final Offset incenter = Offset(
      (a * v[0].dx + b * v[1].dx + c * v[2].dx) / p,
      (a * v[0].dy + b * v[1].dy + c * v[2].dy) / p,
    );
    return v.map((Offset q) => incenter + (q - incenter) * 0.42).toList();
  }

  Path _triangle(List<Offset> v) => Path()
    ..moveTo(v[0].dx, v[0].dy)
    ..lineTo(v[1].dx, v[1].dy)
    ..lineTo(v[2].dx, v[2].dy)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    if (!state.visible) {
      return;
    }
    final List<Offset> v = state.worldVertices;
    final List<Offset> hole = _innerCutout(v);
    final Path shape = _triangle(v)
      ..addPath(_triangle(hole), Offset.zero)
      ..fillType = PathFillType.evenOdd;

    canvas.drawPath(shape, Paint()..color = _instrumentFill);
    canvas.drawPath(
      shape,
      Paint()
        ..color = _instrumentInk.withValues(alpha: 0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3,
    );

    final Offset centroid = state.centroid;
    _paintRulerEdge(canvas, v[0], v[1], centroid, labelled: true);
    _paintRulerEdge(canvas, v[0], v[2], centroid, labelled: true);
    _paintRulerEdge(canvas, v[1], v[2], centroid, labelled: false);

    final bool is45 = state.variant == SetSquareVariant.deg45;
    final double fs = (state.baseLength / 260.0 * 11).clamp(8.0, 14.0);
    Offset inward(Offset vertex, double amount) {
      final Offset d = centroid - vertex;
      return vertex + d / d.distance * amount;
    }

    _paintLabel(canvas, '90°', inward(v[0], 34), fontSize: fs, color: _accent);
    _paintLabel(
      canvas,
      is45 ? '45°' : '30°',
      inward(v[1], 44),
      fontSize: fs,
      color: _accent,
    );
    _paintLabel(
      canvas,
      is45 ? '45°' : '60°',
      inward(v[2], 40),
      fontSize: fs,
      color: _accent,
    );

    // Right-angle marker
    final Offset ux = (v[1] - v[0]) / (v[1] - v[0]).distance;
    final Offset uy = (v[2] - v[0]) / (v[2] - v[0]).distance;
    final Path marker = Path()
      ..moveTo((v[0] + ux * 14).dx, (v[0] + ux * 14).dy)
      ..lineTo((v[0] + ux * 14 + uy * 14).dx, (v[0] + ux * 14 + uy * 14).dy)
      ..lineTo((v[0] + uy * 14).dx, (v[0] + uy * 14).dy);
    canvas.drawPath(
      marker,
      Paint()
        ..color = _accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
  }

  void _paintRulerEdge(
    Canvas canvas,
    Offset from,
    Offset to,
    Offset centroid, {
    required bool labelled,
  }) {
    final double length = (to - from).distance;
    if (length < 1) {
      return;
    }
    final Offset u = (to - from) / length;
    Offset n = Offset(-u.dy, u.dx);
    final Offset mid = (from + to) / 2;
    if ((centroid - mid).dx * n.dx + (centroid - mid).dy * n.dy < 0) {
      n = -n;
    }
    final double angle = math.atan2(u.dy, u.dx);
    final Paint tick = Paint()..color = _instrumentInk;
    final int mmCount = ((length - 10) / _pxPerMm).floor();
    for (int mm = 0; mm <= mmCount; mm++) {
      final Offset p = from + u * (6 + mm * _pxPerMm);
      final bool cm = mm % 10 == 0;
      final bool half = mm % 5 == 0;
      final double len = cm ? 12 : (half ? 8 : 4.5);
      tick.strokeWidth = cm ? 1.1 : 0.6;
      canvas.drawLine(p, p + n * len, tick);
      if (labelled && cm && mm > 0) {
        _paintLabel(
          canvas,
          '${mm ~/ 10}',
          p + n * 20,
          fontSize: 9.5,
          rotation: angle.abs() > math.pi / 2 ? angle + math.pi : angle,
        );
      }
    }
  }

  @override
  bool hitTest(Offset position) {
    if (!state.visible) {
      return false;
    }
    final List<Offset> v = state.worldVertices;
    if (!_inside(position, v) || _inside(position, _innerCutout(v))) {
      return false;
    }
    // Inset outer 15 px along all 3 ruler edges so Pen/Line strokes pass through and snap cleanly.
    const double rulerEdgeInset = 15.0;
    if (_distToSeg(position, v[0], v[1]) < rulerEdgeInset ||
        _distToSeg(position, v[1], v[2]) < rulerEdgeInset ||
        _distToSeg(position, v[2], v[0]) < rulerEdgeInset) {
      return false;
    }
    return true;
  }

  static double _distToSeg(Offset p, Offset a, Offset b) {
    final Offset ab = b - a;
    final double l2 = ab.dx * ab.dx + ab.dy * ab.dy;
    if (l2 < 1e-6) return (p - a).distance;
    final double t = (((p - a).dx * ab.dx + (p - a).dy * ab.dy) / l2).clamp(
      0.0,
      1.0,
    );
    return (p - (a + ab * t)).distance;
  }

  static bool _inside(Offset p, List<Offset> t) {
    double cross(Offset a, Offset b, Offset c) =>
        (b.dx - a.dx) * (c.dy - a.dy) - (b.dy - a.dy) * (c.dx - a.dx);
    final double d1 = cross(t[0], t[1], p);
    final double d2 = cross(t[1], t[2], p);
    final double d3 = cross(t[2], t[0], p);
    final bool hasNeg = d1 < 0 || d2 < 0 || d3 < 0;
    final bool hasPos = d1 > 0 || d2 > 0 || d3 > 0;
    return !(hasNeg && hasPos);
  }

  @override
  bool shouldRepaint(covariant SetSquarePainter oldDelegate) =>
      oldDelegate.state != state;
}

// ---------------------------------------------------------------------------
// Compass (needle pivot + pencil leg + live arc preview)
// ---------------------------------------------------------------------------
class CompassPainter extends CustomPainter {
  const CompassPainter({
    required this.state,
    required this.inkColor,
    required this.inkWidth,
  });

  final CompassState state;
  final Color inkColor;
  final double inkWidth;

  static Offset hingeOf(CompassState s) {
    final Offset tip = s.pencilTip;
    final Offset mid = (s.pivot + tip) / 2;
    final double legLength = math.max(150.0, s.radius * 0.5 + 90.0);
    final double h = math.sqrt(
      math.max(0.0, legLength * legLength - (s.radius / 2) * (s.radius / 2)),
    );
    final Offset u = (tip - s.pivot) / math.max(1e-6, s.radius);
    // Keep the same side of the arm through both vertical crossings.
    return mid + Offset(u.dy, -u.dx) * h;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (!state.visible) {
      return;
    }
    final Offset pivot = state.pivot;
    final Offset tip = state.pencilTip;
    final Offset hinge = hingeOf(state);

    // Guide circle (faint dashed)
    final Paint guide = Paint()
      ..color = const Color(0x887A95B5)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
    const int dashCount = 72;
    for (int i = 0; i < dashCount; i += 2) {
      canvas.drawArc(
        Rect.fromCircle(center: pivot, radius: state.radius),
        i * 2 * math.pi / dashCount,
        2 * math.pi / dashCount,
        false,
        guide,
      );
    }

    // Live arc preview in current ink
    if (state.activeArcStartRad != null &&
        state.activeArcSweepRad.abs() > 0.001) {
      canvas.drawArc(
        Rect.fromCircle(center: pivot, radius: state.radius),
        state.activeArcStartRad!,
        state.activeArcSweepRad,
        false,
        Paint()
          ..color = inkColor
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = inkWidth,
      );
    }

    // Radius line
    canvas.drawLine(
      pivot,
      tip,
      Paint()
        ..color = _accent.withValues(alpha: 0.55)
        ..strokeWidth = 1.0,
    );

    final Paint legPaint = Paint()
      ..color = const Color(0xFF64748B)
      ..strokeWidth = 7.0
      ..strokeCap = StrokeCap.round;
    final Paint legEdge = Paint()
      ..color = const Color(0xFF334155)
      ..strokeWidth = 9.0
      ..strokeCap = StrokeCap.round;

    // Needle leg
    canvas.drawLine(hinge, pivot, legEdge);
    canvas.drawLine(hinge, pivot, legPaint);
    canvas.drawCircle(pivot, 3.0, Paint()..color = const Color(0xFF0F172A));

    // Pencil leg with pencil lead
    final Offset legDir =
        (tip - hinge) / math.max(1e-6, (tip - hinge).distance);
    final Offset pencilStart = tip - legDir * 34;
    canvas.drawLine(hinge, pencilStart, legEdge);
    canvas.drawLine(hinge, pencilStart, legPaint);
    canvas.drawLine(
      pencilStart,
      tip - legDir * 8,
      Paint()
        ..color = const Color(0xFFF59E0B)
        ..strokeWidth = 8
        ..strokeCap = StrokeCap.butt,
    );
    canvas.drawLine(
      tip - legDir * 8,
      tip,
      Paint()
        ..color = inkColor
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round,
    );

    // Hinge knob
    canvas.drawCircle(hinge, 11, Paint()..color = const Color(0xFF334155));
    canvas.drawCircle(hinge, 6, Paint()..color = const Color(0xFFCBD5E1));
    canvas.drawLine(
      hinge,
      hinge +
          (hinge - (pivot + tip) / 2) /
              math.max(1e-6, (hinge - (pivot + tip) / 2).distance) *
              22,
      Paint()
        ..color = const Color(0xFF334155)
        ..strokeWidth = 5
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool hitTest(Offset position) {
    if (!state.visible) {
      return false;
    }
    final Offset hinge = hingeOf(state);
    double distToSeg(Offset p, Offset a, Offset b) {
      final Offset ab = b - a;
      final double l2 = ab.dx * ab.dx + ab.dy * ab.dy;
      if (l2 < 1e-6) {
        return (p - a).distance;
      }
      final double t = (((p - a).dx * ab.dx + (p - a).dy * ab.dy) / l2).clamp(
        0.0,
        1.0,
      );
      return (p - (a + ab * t)).distance;
    }

    return distToSeg(position, hinge, state.pivot) < 10 ||
        distToSeg(position, hinge, state.pencilTip) < 10 ||
        (position - hinge).distance < 16;
  }

  @override
  bool shouldRepaint(covariant CompassPainter oldDelegate) =>
      oldDelegate.state != state ||
      oldDelegate.inkColor != inkColor ||
      oldDelegate.inkWidth != inkWidth;
}

// ---------------------------------------------------------------------------
// 30 cm Resizable Straight Ruler (dual cm/mm scale, edge pass-through)
// ---------------------------------------------------------------------------
class StraightRulerPainter extends CustomPainter {
  const StraightRulerPainter(this.state);

  final StraightRulerState state;

  @override
  void paint(Canvas canvas, Size size) {
    if (!state.visible) return;

    final double halfL = state.length * 0.5;
    final double halfT = state.thickness * 0.5;
    final Rect rect = Rect.fromLTRB(-halfL, -halfT, halfL, halfT);

    canvas.save();
    canvas.translate(state.center.dx, state.center.dy);
    canvas.rotate(state.rotationRad);

    final RRect rr = RRect.fromRectAndRadius(rect, const Radius.circular(4));
    canvas.drawRRect(rr, Paint()..color = _instrumentFill);
    canvas.drawRRect(
      rr,
      Paint()
        ..color = _instrumentInk.withValues(alpha: 0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3,
    );

    final Paint tick = Paint()..color = _instrumentInk;
    final int totalMm = ((state.length - 16.0) / _pxPerMm).floor();
    for (int mm = 0; mm <= totalMm; mm++) {
      final double x = -halfL + 8.0 + mm * _pxPerMm;
      final bool isCm = mm % 10 == 0;
      final bool isHalf = mm % 5 == 0;
      final double len = isCm ? 11.5 : (isHalf ? 7.5 : 4.2);
      tick.strokeWidth = isCm ? 1.15 : 0.6;
      // Top ruler edge ticks
      canvas.drawLine(Offset(x, -halfT), Offset(x, -halfT + len), tick);
      // Bottom ruler edge ticks
      canvas.drawLine(Offset(x, halfT), Offset(x, halfT - len), tick);
      if (isCm) {
        _paintLabel(
          canvas,
          '${mm ~/ 10}',
          Offset(x, -halfT + 18.0),
          fontSize: 9.5,
        );
      }
    }

    // Center angle badge text inside ruler middle band
    double deg = (state.rotationRad * 180.0 / math.pi) % 360.0;
    if (deg < 0) deg += 360.0;
    _paintLabel(
      canvas,
      '${deg.toStringAsFixed(deg.truncateToDouble() == deg ? 0 : 1)}°',
      const Offset(0, 7),
      fontSize: 10.5,
      color: _accent,
      weight: FontWeight.w700,
    );
    canvas.restore();
  }

  @override
  bool hitTest(Offset position) {
    if (!state.visible) return false;
    final Offset rel = position - state.center;
    final double c = math.cos(-state.rotationRad);
    final double s = math.sin(-state.rotationRad);
    final double lx = rel.dx * c - rel.dy * s;
    final double ly = rel.dx * s + rel.dy * c;
    final double halfL = state.length * 0.5;
    final double halfT = state.thickness * 0.5;
    if (lx.abs() > halfL || ly.abs() > halfT) return false;
    // Pass outer 13 px along top & bottom edges straight to ink canvas for snapping!
    if (ly.abs() > halfT - 13.0) return false;
    return true;
  }

  @override
  bool shouldRepaint(covariant StraightRulerPainter oldDelegate) =>
      oldDelegate.state != state;
}
