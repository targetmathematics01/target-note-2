import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/note_models.dart';

/// Precision Partial-Segment Circle Eraser & Whole-Stroke Eraser
/// ported and upgraded from Page OCR v1 HandwritingInput.swift.
class EraserEngine {
  const EraserEngine._();

  static List<NoteStroke> eraseSweep({
    required List<NoteStroke> strokes,
    required Offset from,
    required Offset to,
    required double radius,
    required EraserMode mode,
    required String Function() nextId,
  }) {
    final double dist = (to - from).distance;
    final int steps = math.max(1, (dist / math.max(2.0, radius * 0.45)).ceil());
    List<NoteStroke> current = strokes;
    for (int s = 0; s <= steps; s++) {
      final double t = steps == 0 ? 1.0 : s / steps;
      final Offset center = Offset.lerp(from, to, t)!;
      current = _eraseAtCircle(
        strokes: current,
        center: center,
        radius: radius,
        mode: mode,
        nextId: nextId,
      );
    }
    return current;
  }

  static List<NoteStroke> _eraseAtCircle({
    required List<NoteStroke> strokes,
    required Offset center,
    required double radius,
    required EraserMode mode,
    required String Function() nextId,
  }) {
    final Rect circleRect = Rect.fromCircle(
      center: center,
      radius: radius + 12.0,
    );
    final List<NoteStroke> result = <NoteStroke>[];
    bool anyChanged = false;

    for (final NoteStroke stroke in strokes) {
      if (!stroke.bounds.overlaps(circleRect)) {
        result.add(stroke);
        continue;
      }

      final List<InkPoint> polyline = _flattenStroke(stroke);
      if (mode == EraserMode.wholeStroke) {
        if (_intersectsCircle(
          polyline,
          center,
          radius + stroke.strokeWidth * 0.5,
        )) {
          anyChanged = true;
          continue; // Remove entire stroke
        } else {
          result.add(stroke);
          continue;
        }
      }

      // Partial-Segment Eraser: analytically clip polyline against circle
      final List<List<InkPoint>> pieces = _clipPolylineOutsideCircle(
        polyline,
        center,
        radius + stroke.strokeWidth * 0.35,
      );

      if (pieces.length == 1 &&
          pieces.first.length == polyline.length &&
          !_hasClippedChange(pieces.first, polyline)) {
        result.add(stroke);
      } else {
        anyChanged = true;
        for (int i = 0; i < pieces.length; i++) {
          final List<InkPoint> piece = pieces[i];
          if (piece.isEmpty) continue;
          final bool keepStartArrow =
              i == 0 && stroke.arrowStyle == LineArrowStyle.bothArrows;
          final bool keepEndArrow =
              i == pieces.length - 1 &&
              (stroke.arrowStyle == LineArrowStyle.endArrow ||
                  stroke.arrowStyle == LineArrowStyle.bothArrows);
          final LineArrowStyle pieceArrow = (keepStartArrow && keepEndArrow)
              ? LineArrowStyle.bothArrows
              : (keepEndArrow ? LineArrowStyle.endArrow : LineArrowStyle.none);
          result.add(
            NoteStroke(
              id: i == 0 ? stroke.id : nextId(),
              layer: stroke.layer,
              points: piece,
              bezierSegments: const <CubicSegment>[],
              colorValue: stroke.colorValue,
              strokeWidth: stroke.strokeWidth,
              lineStyle: stroke.lineStyle,
              arrowStyle: pieceArrow,
              isHighlighter: stroke.isHighlighter,
              pressureSensitive: stroke.pressureSensitive,
            ),
          );
        }
      }
    }

    return anyChanged ? result : strokes;
  }

  static List<InkPoint> _flattenStroke(NoteStroke stroke) {
    if (stroke.bezierSegments.isEmpty) {
      return stroke.points;
    }
    final List<InkPoint> out = <InkPoint>[];
    for (int i = 0; i < stroke.bezierSegments.length; i++) {
      final List<InkPoint> sampled = stroke.bezierSegments[i].samplePoints(
        steps: 18,
      );
      if (i > 0 && sampled.isNotEmpty) {
        out.addAll(sampled.skip(1));
      } else {
        out.addAll(sampled);
      }
    }
    return out;
  }

  static bool _hasClippedChange(List<InkPoint> a, List<InkPoint> b) {
    if (a.length != b.length) return true;
    if (a.isEmpty) return false;
    return (a.first.offset - b.first.offset).distance > 1e-3 ||
        (a.last.offset - b.last.offset).distance > 1e-3;
  }

  static bool _intersectsCircle(List<InkPoint> pts, Offset center, double r) {
    if (pts.isEmpty) return false;
    if (pts.length == 1) {
      return (pts.first.offset - center).distance <= r;
    }
    for (int i = 0; i < pts.length - 1; i++) {
      if (_segmentIntersectsCircle(
        pts[i].offset,
        pts[i + 1].offset,
        center,
        r,
      )) {
        return true;
      }
    }
    return false;
  }

  static bool _segmentIntersectsCircle(Offset a, Offset b, Offset c, double r) {
    final Offset ab = b - a;
    final double lenSq = ab.dx * ab.dx + ab.dy * ab.dy;
    if (lenSq < 1e-7) {
      return (a - c).distance <= r;
    }
    final double t = (((c.dx - a.dx) * ab.dx + (c.dy - a.dy) * ab.dy) / lenSq)
        .clamp(0.0, 1.0);
    final Offset closest = a + ab * t;
    return (closest - c).distance <= r;
  }

  static List<List<InkPoint>> _clipPolylineOutsideCircle(
    List<InkPoint> pts,
    Offset c,
    double r,
  ) {
    final double rSq = r * r;
    if (pts.isEmpty) return const <List<InkPoint>>[];
    if (pts.length == 1) {
      final Offset d = pts.first.offset - c;
      if (d.dx * d.dx + d.dy * d.dy <= rSq) {
        return const <List<InkPoint>>[];
      }
      return <List<InkPoint>>[pts];
    }

    final List<List<InkPoint>> pieces = <List<InkPoint>>[];
    List<InkPoint> current = <InkPoint>[];

    void flushCurrent() {
      if (current.length >= 2 ||
          (current.length == 1 &&
              (current.first.offset - c).distanceSquared > rSq)) {
        pieces.add(current);
      }
      current = <InkPoint>[];
    }

    for (int i = 0; i < pts.length - 1; i++) {
      final InkPoint p0 = pts[i];
      final InkPoint p1 = pts[i + 1];
      final Offset a = p0.offset;
      final Offset b = p1.offset;
      final Offset d = b - a;
      final Offset f = a - c;

      final double qa = d.dx * d.dx + d.dy * d.dy;
      final bool aInside = (f.dx * f.dx + f.dy * f.dy) < rSq;
      final Offset fb = b - c;
      final bool bInside = (fb.dx * fb.dx + fb.dy * fb.dy) < rSq;

      if (qa < 1e-8) {
        if (!aInside && current.isEmpty) {
          current.add(p0);
        }
        continue;
      }

      final double qb = 2.0 * (f.dx * d.dx + f.dy * d.dy);
      final double qc = (f.dx * f.dx + f.dy * f.dy) - rSq;
      final double disc = qb * qb - 4.0 * qa * qc;

      InkPoint interp(double t) {
        final Offset pos = a + d * t;
        final double pr = p0.pressure + (p1.pressure - p0.pressure) * t;
        return InkPoint(x: pos.dx, y: pos.dy, pressure: pr);
      }

      if (disc <= 0.0) {
        // Entire segment outside
        if (current.isEmpty) current.add(p0);
        current.add(p1);
        continue;
      }

      final double sqrtD = math.sqrt(disc);
      final double t1 = (-qb - sqrtD) / (2.0 * qa);
      final double t2 = (-qb + sqrtD) / (2.0 * qa);

      if (t2 <= 0.0 || t1 >= 1.0) {
        // Circle intersection lies completely outside [0, 1] -> outside!
        if (current.isEmpty) current.add(p0);
        current.add(p1);
      } else if (t1 <= 0.0 && t2 >= 1.0) {
        // Entire segment is inside the eraser circle
        flushCurrent();
      } else if (!aInside && bInside) {
        // Enters circle at t1 in (0, 1)
        if (current.isEmpty) current.add(p0);
        if (t1 > 1e-4) current.add(interp(t1.clamp(0.0, 1.0)));
        flushCurrent();
      } else if (aInside && !bInside) {
        // Exits circle at t2 in (0, 1)
        flushCurrent();
        current.add(interp(t2.clamp(0.0, 1.0)));
        if (t2 < 1.0 - 1e-4) current.add(p1);
      } else {
        // Passes cleanly through circle: outside [0, t1], inside (t1, t2), outside [t2, 1]
        if (current.isEmpty) current.add(p0);
        if (t1 > 1e-4) current.add(interp(t1.clamp(0.0, 1.0)));
        flushCurrent();
        current.add(interp(t2.clamp(0.0, 1.0)));
        if (t2 < 1.0 - 1e-4) current.add(p1);
      }
    }

    flushCurrent();
    return pieces;
  }
}
