import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/note_models.dart';

import 'resize.dart';

class LassoEngine {
  const LassoEngine._();

  static Set<String> findStrokesInPolygon(
    List<NoteStroke> strokes,
    List<Offset> polygon,
  ) {
    if (polygon.length < 3) {
      return const <String>{};
    }
    Rect polyBounds = Rect.fromPoints(polygon.first, polygon.first);
    for (final Offset p in polygon) {
      polyBounds = polyBounds.expandToInclude(
        Rect.fromCircle(center: p, radius: 1.0),
      );
    }

    final Set<String> selected = <String>{};
    for (final NoteStroke stroke in strokes) {
      if (!stroke.bounds.overlaps(polyBounds)) {
        continue;
      }
      final List<InkPoint> pts = stroke.bezierSegments.isNotEmpty
          ? stroke.bezierSegments
                .expand((CubicSegment s) => s.samplePoints(steps: 10))
                .toList()
          : stroke.points;

      bool hit = false;
      for (final InkPoint pt in pts) {
        if (pointInPolygon(pt.offset, polygon)) {
          hit = true;
          break;
        }
      }
      if (!hit && pts.length >= 2) {
        for (int i = 0; i < pts.length - 1 && !hit; i++) {
          if (_segmentIntersectsPolygon(
            pts[i].offset,
            pts[i + 1].offset,
            polygon,
          )) {
            hit = true;
          }
        }
      }
      if (hit) {
        selected.add(stroke.id);
      }
    }
    return selected;
  }

  static bool pointInPolygon(Offset pt, List<Offset> polygon) {
    bool inside = false;
    for (int i = 0, j = polygon.length - 1; i < polygon.length; j = i++) {
      final Offset pi = polygon[i];
      final Offset pj = polygon[j];
      final bool intersect =
          ((pi.dy > pt.dy) != (pj.dy > pt.dy)) &&
          (pt.dx <
              (pj.dx - pi.dx) *
                      (pt.dy - pi.dy) /
                      ((pj.dy - pi.dy).abs() < 1e-9 ? 1e-9 : (pj.dy - pi.dy)) +
                  pi.dx);
      if (intersect) {
        inside = !inside;
      }
    }
    return inside;
  }

  static bool _segmentIntersectsPolygon(
    Offset a,
    Offset b,
    List<Offset> polygon,
  ) {
    for (int i = 0; i < polygon.length; i++) {
      final Offset c = polygon[i];
      final Offset d = polygon[(i + 1) % polygon.length];
      if (_segmentsCross(a, b, c, d)) {
        return true;
      }
    }
    return false;
  }

  static bool _segmentsCross(Offset a, Offset b, Offset c, Offset d) {
    double cross(Offset o, Offset p, Offset q) =>
        (p.dx - o.dx) * (q.dy - o.dy) - (p.dy - o.dy) * (q.dx - o.dx);
    final double d1 = cross(a, b, c);
    final double d2 = cross(a, b, d);
    final double d3 = cross(c, d, a);
    final double d4 = cross(c, d, b);
    return ((d1 > 0 && d2 < 0) || (d1 < 0 && d2 > 0)) &&
        ((d3 > 0 && d4 < 0) || (d3 < 0 && d4 > 0));
  }

  static Set<String> findRectsInPolygon<T>(
    List<T> items,
    List<Offset> polygon, {
    required String Function(T) idOf,
    required Rect Function(T) rectOf,
  }) {
    if (polygon.length < 3) return const <String>{};
    final Set<String> out = <String>{};
    for (final T item in items) {
      final Rect r = rectOf(item);
      if (pointInPolygon(r.center, polygon) ||
          pointInPolygon(r.topLeft, polygon) ||
          pointInPolygon(r.topRight, polygon) ||
          pointInPolygon(r.bottomLeft, polygon) ||
          pointInPolygon(r.bottomRight, polygon) ||
          _segmentIntersectsPolygon(r.topLeft, r.topRight, polygon) ||
          _segmentIntersectsPolygon(r.topRight, r.bottomRight, polygon) ||
          _segmentIntersectsPolygon(r.bottomRight, r.bottomLeft, polygon) ||
          _segmentIntersectsPolygon(r.bottomLeft, r.topLeft, polygon)) {
        out.add(idOf(item));
      }
    }
    return out;
  }

  static Rect computeSelectionBounds(
    List<NoteStroke> strokes,
    Set<String> selectedIds,
  ) {
    Rect? acc;
    for (final NoteStroke s in strokes) {
      if (!selectedIds.contains(s.id)) continue;
      final Rect b = s.bounds;
      acc = acc == null ? b : acc.expandToInclude(b);
    }
    return (acc ?? Rect.zero).inflate(8.0);
  }

  static Rect computeCombinedPageSelectionBounds({
    required NotePage page,
    required Set<String> strokeIds,
    Set<String> textIds = const <String>{},
    Set<String> imageIds = const <String>{},
    Set<String> tableIds = const <String>{},
  }) {
    Rect? acc;
    void addRect(Rect b, [double angle = 0]) {
      if (angle != 0) {
        b = MatrixUtils.transformRect(rotationMatrix(b.center, angle), b);
      }
      if (b.isEmpty) return;
      acc = acc == null ? b : acc!.expandToInclude(b);
    }

    for (final NoteStroke s in page.strokes) {
      if (strokeIds.contains(s.id)) addRect(s.bounds);
    }
    for (final NoteTextBox t in page.textBoxes) {
      if (textIds.contains(t.id)) addRect(t.rect, t.rotation);
    }
    for (final NoteImageElement im in page.images) {
      if (imageIds.contains(im.id)) addRect(im.rect, im.rotation);
    }
    for (final NoteTable tb in page.tables) {
      if (tableIds.contains(tb.id)) addRect(tb.bounds, tb.rotation);
    }
    return acc == null ? Rect.zero : acc!.inflate(8.0);
  }

  static Matrix4 translationMatrix(Offset delta) {
    return Matrix4.identity()..translateByDouble(delta.dx, delta.dy, 0.0, 1.0);
  }

  static Matrix4 rotationMatrix(Offset pivot, double angleRadians) {
    final double cosA = math.cos(angleRadians);
    final double sinA = math.sin(angleRadians);
    final Matrix4 m = Matrix4.identity();
    m.storage[0] = cosA;
    m.storage[1] = sinA;
    m.storage[4] = -sinA;
    m.storage[5] = cosA;
    m.storage[12] = pivot.dx - cosA * pivot.dx + sinA * pivot.dy;
    m.storage[13] = pivot.dy - sinA * pivot.dx - cosA * pivot.dy;
    return m;
  }

  static Matrix4 resizeMatrix({
    required Rect initialBounds,
    required ResizeHandle handle,
    required Offset currentPointer,
    ResizeLimits limits = const ResizeLimits(),
  }) {
    final anchor = handle.anchorPoint(initialBounds);
    final scale = handle.factors(
      initialBounds,
      currentPointer - handle.handlePoint(initialBounds),
      limits,
    );
    final sx = scale.dx, sy = scale.dy;
    final Matrix4 m = Matrix4.identity();
    m.storage[0] = sx;
    m.storage[5] = sy;
    m.storage[12] = anchor.dx * (1.0 - sx);
    m.storage[13] = anchor.dy * (1.0 - sy);
    return m;
  }
}
