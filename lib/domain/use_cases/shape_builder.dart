import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/note_models.dart';

enum DrawingShape {
  auto('Auto Shape'),
  rectangle('Rectangle', closed: true),
  ellipse('Ellipse', closed: true),
  arrow('Arrow'),
  doubleArrow('Double arrow'),
  axes('Coordinate system'),
  line('Straight line'),
  spline('Spline'),
  square('Square', closed: true),
  circle('Circle', closed: true),
  triangle('Triangle', closed: true),
  polygon('Polygon', closed: true),
  arc('Arc'),
  sector('Sector', closed: true),
  parabola('Parabola'),
  cubic('Cubic'),
  edit('Edit shape');

  const DrawingShape(this.label, {this.closed = false});
  final String label;
  final bool closed;
  bool get radial => this == arc || this == sector || this == polygon;
  bool get linear => this == line || this == arrow || this == doubleArrow;
}

typedef SplineKnot = ({Offset point, Offset? tangent});

/// All geometry is stored as ordinary vector ink. The same segments are used
/// for live preview, editing, export, erasing and notebook round trips.
class ShapeBuilder {
  const ShapeBuilder._();

  static InkPoint _point(Offset p) => InkPoint(x: p.dx, y: p.dy);

  static CubicSegment _line(Offset a, Offset b) => CubicSegment(
    p0: a,
    c1: Offset.lerp(a, b, 1 / 3)!,
    c2: Offset.lerp(a, b, 2 / 3)!,
    p3: b,
  );

  static List<CubicSegment> ellipseArc(
    Offset center,
    double rx,
    double ry,
    double start,
    double sweep,
  ) {
    final n = math.max(1, (sweep.abs() / (math.pi / 4)).ceil());
    final step = sweep / n;
    final k = 4 / 3 * math.tan(step / 4);
    Offset point(double a) =>
        center + Offset(rx * math.cos(a), ry * math.sin(a));
    Offset tangent(double a) => Offset(-rx * math.sin(a), ry * math.cos(a));
    return List.generate(n, (i) {
      final a = start + i * step, b = start + (i + 1) * step;
      return CubicSegment(
        p0: point(a),
        c1: point(a) + tangent(a) * k,
        c2: point(b) - tangent(b) * k,
        p3: point(b),
      );
    });
  }

  static NoteStroke withSegments(
    NoteStroke base,
    List<CubicSegment> segments,
  ) => base.copyWith(
    points: [_point(segments.first.p0), for (final s in segments) _point(s.p3)],
    bezierSegments: segments,
  );

  static NoteStroke? drag(
    NoteStroke base,
    DrawingShape kind,
    Offset start,
    Offset end, {
    bool constrain = false,
    int sides = 6,
    int degrees = 90,
  }) {
    final d = end - start;
    if (d.distance < 1) return null;
    if (kind.linear) {
      final step = math.pi / 4;
      final b = constrain
          ? start +
                Offset.fromDirection(
                  (d.direction / step).round() * step,
                  d.distance,
                )
          : end;
      return base.copyWith(
        points: [_point(start), _point(b)],
        shapeTag: kind.name,
        arrowStyle: switch (kind) {
          DrawingShape.arrow => LineArrowStyle.endArrow,
          DrawingShape.doubleArrow => LineArrowStyle.bothArrows,
          _ => LineArrowStyle.none,
        },
      );
    }
    if (kind == DrawingShape.square ||
        kind == DrawingShape.circle ||
        (constrain &&
            (kind == DrawingShape.rectangle ||
                kind == DrawingShape.ellipse ||
                kind == DrawingShape.axes))) {
      final side = math.max(d.dx.abs(), d.dy.abs());
      end = start + Offset(d.dx < 0 ? -side : side, d.dy < 0 ? -side : side);
    }
    final box = Rect.fromPoints(start, end);
    if (!kind.radial && (box.width < 1 || box.height < 1)) return null;
    final stroke = base.copyWith(shapeTag: kind.name);
    NoteStroke poly(List<Offset> points) {
      if (kind.closed) points.add(points.first);
      return withSegments(stroke, [
        for (int i = 1; i < points.length; i++) _line(points[i - 1], points[i]),
      ]);
    }

    switch (kind) {
      case DrawingShape.rectangle:
      case DrawingShape.square:
        return poly([
          box.topLeft,
          box.topRight,
          box.bottomRight,
          box.bottomLeft,
        ]);
      case DrawingShape.axes:
        return poly([box.topLeft, box.bottomLeft, box.bottomRight]);
      case DrawingShape.triangle:
        return poly(
          d.dy >= 0
              ? [box.topCenter, box.bottomRight, box.bottomLeft]
              : [box.bottomCenter, box.topRight, box.topLeft],
        );
      case DrawingShape.polygon:
        final n = sides.clamp(3, 24);
        return poly([
          for (int i = 0; i < n; i++)
            start +
                Offset.fromDirection(
                  d.direction + 2 * math.pi * i / n,
                  d.distance,
                ),
        ]);
      case DrawingShape.circle:
      case DrawingShape.ellipse:
        return withSegments(
          stroke,
          ellipseArc(box.center, box.width / 2, box.height / 2, 0, math.pi * 2),
        );
      case DrawingShape.arc:
      case DrawingShape.sector:
        final arc = ellipseArc(
          start,
          d.distance,
          d.distance,
          d.direction,
          -degrees.clamp(1, 359) * math.pi / 180,
        );
        return withSegments(
          stroke,
          kind == DrawingShape.arc
              ? arc
              : [_line(start, arc.first.p0), ...arc, _line(arc.last.p3, start)],
        );
      case DrawingShape.parabola:
        // y = 4t(1-t) on [0,1], raised to a cubic with linear x.
        return withSegments(stroke, [
          CubicSegment(
            p0: start,
            c1: start + Offset(d.dx / 3, 4 * d.dy / 3),
            c2: start + Offset(2 * d.dx / 3, 4 * d.dy / 3),
            p3: Offset(end.dx, start.dy),
          ),
        ]);
      case DrawingShape.cubic:
        // Linear x, y = (1 + (2t-1)^3)/2. The tangent is horizontal
        // at the central inflection, including when drawn in reverse.
        return withSegments(stroke, [
          CubicSegment(
            p0: start,
            c1: start + Offset(d.dx / 3, d.dy),
            c2: start + Offset(2 * d.dx / 3, 0),
            p3: end,
          ),
        ]);
      default:
        return null;
    }
  }

  static NoteStroke spline(
    NoteStroke base,
    List<SplineKnot> knots, {
    bool closed = false,
  }) {
    final n = knots.length;
    if (n < 2) {
      return base.copyWith(
        points: knots.map((k) => _point(k.point)).toList(),
        bezierSegments: [],
      );
    }
    Offset at(int i) => knots[closed ? i % n : i.clamp(0, n - 1)].point;
    // Pen-tool corners have collapsed controls. Adding the next point must
    // never change a segment the user has already drawn.
    Offset tangent(int i) => knots[i % n].tangent ?? Offset.zero;
    return withSegments(
      base.copyWith(shapeTag: 'spline', clearFillColor: !closed),
      [
        for (int i = 0; i < (closed ? n : n - 1); i++)
          CubicSegment(
            p0: at(i),
            c1: at(i) + tangent(i),
            c2: at(i + 1) - tangent(i + 1),
            p3: at(i + 1),
          ),
      ],
    );
  }
}
