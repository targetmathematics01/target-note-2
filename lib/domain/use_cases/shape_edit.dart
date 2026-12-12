import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/note_models.dart';
import 'lasso_engine.dart';
import 'shape_builder.dart';
import 'resize.dart';

enum HandleKind { move, resize, rotate, anchor, incoming, outgoing }

/// Handle coordinates and hit targets share the same page-to-screen scale.
class ShapeHandle {
  const ShapeHandle(this.kind, this.position, [this.index = 0]);
  final HandleKind kind;
  final Offset position;
  final int index;

  static Rect frame(NoteStroke stroke, double unit) =>
      stroke.bounds.inflate(13 * unit);

  static List<ShapeHandle> forStroke(
    NoteStroke stroke,
    double unit,
    Size page,
  ) {
    final box = frame(stroke, unit);
    final segments = stroke.bezierSegments;
    final spline = stroke.shapeTag == 'spline' && segments.isNotEmpty;
    final top = box.top > 34 * unit;
    Offset visible(Offset p) =>
        Offset(p.dx.clamp(0, page.width), p.dy.clamp(0, page.height));
    return [
      for (final c in ResizeHandle.values)
        ShapeHandle(HandleKind.resize, visible(c.handlePoint(box)), c.index),
      ShapeHandle(
        HandleKind.rotate,
        visible(
          top
              ? box.topCenter - Offset(0, 26 * unit)
              : box.bottomCenter + Offset(0, 26 * unit),
        ),
      ),
      if (spline) ...[
        for (final (i, seg) in segments.indexed) ...[
          if (seg.c1 != seg.p0) ShapeHandle(HandleKind.outgoing, seg.c1, i),
          if (seg.c2 != seg.p3) ShapeHandle(HandleKind.incoming, seg.c2, i),
        ],
        for (final (i, p) in stroke.points.indexed)
          ShapeHandle(HandleKind.anchor, p.offset, i),
      ],
    ];
  }

  static bool touches(
    NoteStroke s,
    Offset p,
    double tolerance, {
    bool includeInk = false,
  }) {
    if ((!includeInk && s.shapeTag == null) ||
        !s.bounds.inflate(tolerance).contains(p)) {
      return false;
    }
    final pts = s.bezierSegments.isEmpty
        ? s.points
        : s.bezierSegments
              .expand((seg) => seg.samplePoints(steps: 20))
              .toList();
    if (pts.length < 2) return includeInk && pts.isNotEmpty;
    for (int i = 1; i < pts.length; i++) {
      final a = pts[i - 1].offset, v = pts[i].offset - a, d = p - a;
      final t =
          ((v.dx * d.dx + v.dy * d.dy) / math.max(1e-10, v.distanceSquared))
              .clamp(0.0, 1.0);
      if ((d - v * t).distance <= tolerance + s.strokeWidth / 2) return true;
    }
    return (pts.first.offset - pts.last.offset).distance < .01 &&
        LassoEngine.pointInPolygon(p, pts.map((p) => p.offset).toList());
  }

  NoteStroke apply(
    NoteStroke s,
    Offset down,
    Offset pointer,
    double unit, {
    bool constrain = false,
    bool linkTangents = true,
  }) {
    final delta = pointer - down;
    final rect = frame(s, unit);
    switch (kind) {
      case HandleKind.move:
        return s.transformed(LassoEngine.translationMatrix(delta));
      case HandleKind.rotate:
        final angle =
            (pointer - rect.center).direction - (down - rect.center).direction;
        const step = math.pi / 12;
        return s.transformed(
          LassoEngine.rotationMatrix(
            rect.center,
            constrain ? (angle / step).round() * step : angle,
          ),
        );
      case HandleKind.resize:
        final c = ResizeHandle.values[index];
        final geometry = s.bounds.deflate(s.strokeWidth / 2);
        final m = LassoEngine.resizeMatrix(
          initialBounds: geometry,
          handle: c,
          currentPointer: c.handlePoint(geometry) + delta,
        );
        return s.transformed(m).copyWith(strokeWidth: s.strokeWidth);
      case HandleKind.anchor:
      case HandleKind.incoming:
      case HandleKind.outgoing:
        final segments = s.bezierSegments;
        final closed = segments.first.p0 == segments.last.p3;
        // Only mirror controls that started as a smooth, symmetric pair.
        // Preserve independent handles from older documents or Alt-drag.
        final join = kind == HandleKind.incoming ? index + 1 : index;
        final right = join % segments.length;
        final left = (join - 1) % segments.length;
        final linked =
            linkTangents &&
            kind != HandleKind.anchor &&
            (closed || (join > 0 && join < segments.length)) &&
            (segments[left].c2 -
                        segments[left].p3 +
                        (segments[right].c1 - segments[right].p0))
                    .distance <
                .001;
        bool knot(int i) =>
            kind == HandleKind.anchor &&
            (i == index ||
                (closed && i % segments.length == index % segments.length));
        return ShapeBuilder.withSegments(s, [
          for (final (i, b) in segments.indexed)
            CubicSegment(
              p0: knot(i) ? b.p0 + delta : b.p0,
              c1: knot(i) || (kind == HandleKind.outgoing && i == index)
                  ? b.c1 + delta
                  : linked && kind == HandleKind.incoming && i == right
                  ? b.c1 - delta
                  : b.c1,
              c2: knot(i + 1) || (kind == HandleKind.incoming && i == index)
                  ? b.c2 + delta
                  : linked && kind == HandleKind.outgoing && i == left
                  ? b.c2 - delta
                  : b.c2,
              p3: knot(i + 1) ? b.p3 + delta : b.p3,
            ),
        ]);
    }
  }
}
