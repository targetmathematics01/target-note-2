import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../../../../domain/models/note_models.dart';

class VectorInkPainter extends CustomPainter {
  const VectorInkPainter({
    this.ink = PaperInk.original,
    required this.strokes,
    this.activeStroke,
    this.selectedStrokeIds = const <String>{},
    this.selectionPreviewMatrix,
    this.lassoPolygon = const <Offset>[],
    this.eraserCursor,
    this.eraserRadius = 14.0,
  });

  final PaperInk ink;
  final List<NoteStroke> strokes;
  final NoteStroke? activeStroke;
  final Set<String> selectedStrokeIds;
  final Matrix4? selectionPreviewMatrix;
  final List<Offset> lassoPolygon;
  final Offset? eraserCursor;
  final double eraserRadius;

  @override
  void paint(Canvas canvas, Size size) {
    // GoodNotes-style layering: highlighter marks always sit UNDER pen ink,
    // so highlighting never dims handwriting or math.
    final NoteStroke? live = activeStroke;
    for (final bool highlighterPass in const <bool>[true, false]) {
      for (final NoteStroke stroke in strokes) {
        if (stroke.isHighlighter != highlighterPass) {
          continue;
        }
        final bool isSelected = selectedStrokeIds.contains(stroke.id);
        if (isSelected && selectionPreviewMatrix != null) {
          _paintStroke(
            canvas,
            stroke.transformed(selectionPreviewMatrix!),
            ink: ink,
            highlightSelection: true,
          );
        } else {
          _paintStroke(
            canvas,
            stroke,
            ink: ink,
            highlightSelection: isSelected,
          );
        }
      }
      if (live != null && live.isHighlighter == highlighterPass) {
        _paintStroke(canvas, live, ink: ink, highlightSelection: false);
      }
    }

    if (lassoPolygon.length >= 2) {
      final Path lassoPath = Path()
        ..moveTo(lassoPolygon.first.dx, lassoPolygon.first.dy);
      for (int i = 1; i < lassoPolygon.length; i++) {
        lassoPath.lineTo(lassoPolygon[i].dx, lassoPolygon[i].dy);
      }
      final Paint fillPaint = Paint()
        ..color = const Color(0xFF2563EB).withValues(alpha: 0.08)
        ..style = PaintingStyle.fill;
      canvas.drawPath(lassoPath, fillPaint);

      final Paint dashPaint = Paint()
        ..color = const Color(0xFF2563EB)
        ..strokeWidth = 1.8
        ..style = PaintingStyle.stroke;
      _drawPatternedPath(
        canvas,
        lassoPath,
        dashPaint,
        LinePatternStyle.dashed,
        2.0,
      );
    }

    if (eraserCursor != null) {
      final Paint cursorFill = Paint()
        ..color = const Color(0xFFF43F5E).withValues(alpha: 0.14)
        ..style = PaintingStyle.fill;
      final Paint cursorRing = Paint()
        ..color = const Color(0xFFE11D48)
        ..strokeWidth = 1.6
        ..style = PaintingStyle.stroke;
      canvas.drawCircle(eraserCursor!, eraserRadius, cursorFill);
      canvas.drawCircle(eraserCursor!, eraserRadius, cursorRing);
    }
  }

  static void paintStrokeStatic(Canvas canvas, NoteStroke stroke) {
    _paintStroke(canvas, stroke, highlightSelection: false);
  }

  static void _paintStroke(
    Canvas canvas,
    NoteStroke stroke, {
    PaperInk ink = PaperInk.original,
    required bool highlightSelection,
  }) {
    if (stroke.points.isEmpty && stroke.bezierSegments.isEmpty) {
      return;
    }

    final base = ink.color(stroke.colorValue);
    final Color effectiveColor = stroke.isHighlighter
        ? base.withValues(alpha: ink == PaperInk.bright ? 0.45 : 0.34)
        : base;

    final Paint paint = Paint()
      ..color = effectiveColor
      ..strokeWidth = stroke.isHighlighter
          ? stroke.strokeWidth * 3.2
          : stroke.strokeWidth
      ..strokeCap = stroke.isHighlighter ? StrokeCap.square : StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    if (stroke.isHighlighter) {
      // Screen adds light to dark paper. Multiply is for light paper.
      paint.blendMode = ink == PaperInk.bright
          ? BlendMode.screen
          : BlendMode.multiply;
    }

    if (stroke.bezierSegments.isNotEmpty) {
      final Path bezierPath = Path()
        ..moveTo(
          stroke.bezierSegments.first.p0.dx,
          stroke.bezierSegments.first.p0.dy,
        );
      for (final CubicSegment seg in stroke.bezierSegments) {
        bezierPath.cubicTo(
          seg.c1.dx,
          seg.c1.dy,
          seg.c2.dx,
          seg.c2.dy,
          seg.p3.dx,
          seg.p3.dy,
        );
      }
      if (highlightSelection) {
        _drawSelectionGlow(canvas, bezierPath, stroke.strokeWidth);
      }
      if (stroke.fillColorValue != null) {
        canvas.drawPath(
          bezierPath,
          Paint()
            ..color = ink.color(stroke.fillColorValue!)
            ..style = PaintingStyle.fill,
        );
      }
      _drawPatternedPath(
        canvas,
        bezierPath,
        paint,
        stroke.lineStyle,
        stroke.strokeWidth,
      );
      if (!stroke.isHighlighter && stroke.arrowStyle != LineArrowStyle.none) {
        _drawArrowheadsOnPath(
          canvas,
          bezierPath,
          effectiveColor,
          stroke.strokeWidth,
          stroke.arrowStyle,
        );
      }
      return;
    }

    if (stroke.points.length == 1) {
      final Offset p = stroke.points.first.offset;
      if (highlightSelection) {
        canvas.drawCircle(
          p,
          stroke.strokeWidth * 1.4,
          Paint()..color = const Color(0xFF3B82F6).withValues(alpha: 0.25),
        );
      }
      canvas.drawCircle(
        p,
        stroke.strokeWidth * 0.55,
        Paint()
          ..color = effectiveColor
          ..style = PaintingStyle.fill,
      );
      return;
    }

    final angular = const {
      'rectangle',
      'triangle',
      'polyline',
      'quadrilateral',
    }.contains(stroke.shapeTag);
    final Path path = angular
        ? (Path()
            ..addPolygon(stroke.points.map((p) => p.offset).toList(), false))
        : _buildSmoothPointPath(stroke.points);
    if (highlightSelection) {
      _drawSelectionGlow(canvas, path, stroke.strokeWidth);
    }
    if (stroke.fillColorValue != null) {
      canvas.drawPath(
        path,
        Paint()
          ..color = ink.color(stroke.fillColorValue!)
          ..style = PaintingStyle.fill,
      );
    }
    if (stroke.pressureSensitive &&
        !stroke.isHighlighter &&
        stroke.lineStyle == LinePatternStyle.solid &&
        stroke.points.length >= 2) {
      _drawPressureFountainStroke(
        canvas,
        stroke.points,
        effectiveColor,
        stroke.strokeWidth,
      );
    } else {
      _drawPatternedPath(
        canvas,
        path,
        paint,
        stroke.lineStyle,
        stroke.strokeWidth,
      );
    }
    if (!stroke.isHighlighter && stroke.arrowStyle != LineArrowStyle.none) {
      _drawArrowheadsOnPath(
        canvas,
        path,
        effectiveColor,
        stroke.strokeWidth,
        stroke.arrowStyle,
      );
    }
  }

  static void _drawPressureFountainStroke(
    Canvas canvas,
    List<InkPoint> pts,
    Color color,
    double baseWidth,
  ) {
    final Paint segPaint = Paint()
      ..color = color
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    for (int i = 0; i < pts.length - 1; i++) {
      final InkPoint a = pts[i];
      final InkPoint b = pts[i + 1];
      final double avgP = ((a.pressure + b.pressure) * 0.5).clamp(0.15, 1.0);
      final double w = baseWidth * (0.38 + 1.24 * avgP);
      segPaint.strokeWidth = w;
      canvas.drawLine(a.offset, b.offset, segPaint);
    }
  }

  static void _drawArrowheadsOnPath(
    Canvas canvas,
    Path path,
    Color color,
    double strokeWidth,
    LineArrowStyle arrowStyle,
  ) {
    final List<ui.PathMetric> metrics = path.computeMetrics().toList();
    if (metrics.isEmpty) return;
    final ui.PathMetric lastMetric = metrics.last;
    if (lastMetric.length < 4.0) return;

    final double headLen = (strokeWidth * 3.4 + 6.0).clamp(10.0, 34.0);
    const double wingAngle = 0.48; // ~27.5 deg

    void paintHead(Offset tip, double angleRad) {
      final Offset p1 =
          tip -
          Offset(
                math.cos(angleRad - wingAngle),
                math.sin(angleRad - wingAngle),
              ) *
              headLen;
      final Offset p2 =
          tip -
          Offset(
                math.cos(angleRad + wingAngle),
                math.sin(angleRad + wingAngle),
              ) *
              headLen;
      final Path head = Path()
        ..moveTo(p1.dx, p1.dy)
        ..lineTo(tip.dx, tip.dy)
        ..lineTo(p2.dx, p2.dy);
      canvas.drawPath(
        head,
        Paint()
          ..color = color
          ..strokeWidth = strokeWidth
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..style = PaintingStyle.stroke,
      );
    }

    final ui.Tangent? endTan = lastMetric.getTangentForOffset(
      lastMetric.length,
    );
    if (endTan != null) {
      paintHead(
        endTan.position,
        math.atan2(endTan.vector.dy, endTan.vector.dx),
      );
    }
    if (arrowStyle == LineArrowStyle.bothArrows) {
      final ui.Tangent? startTan = metrics.first.getTangentForOffset(0.0);
      if (startTan != null) {
        paintHead(
          startTan.position,
          math.atan2(-startTan.vector.dy, -startTan.vector.dx),
        );
      }
    }
  }

  static void _drawSelectionGlow(Canvas canvas, Path path, double width) {
    final Paint glow = Paint()
      ..color = const Color(0xFF3B82F6).withValues(alpha: 0.28)
      ..strokeWidth = width + 6.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    canvas.drawPath(path, glow);
  }

  static Path _buildSmoothPointPath(List<InkPoint> pts) {
    final Path path = Path()..moveTo(pts.first.x, pts.first.y);
    if (pts.length == 2) {
      path.lineTo(pts[1].x, pts[1].y);
      return path;
    }
    for (int i = 1; i < pts.length - 1; i++) {
      final double midX = (pts[i].x + pts[i + 1].x) * 0.5;
      final double midY = (pts[i].y + pts[i + 1].y) * 0.5;
      path.quadraticBezierTo(pts[i].x, pts[i].y, midX, midY);
    }
    path.lineTo(pts.last.x, pts.last.y);
    return path;
  }

  static void _drawPatternedPath(
    Canvas canvas,
    Path path,
    Paint paint,
    LinePatternStyle style,
    double strokeWidth,
  ) {
    if (style == LinePatternStyle.solid) {
      canvas.drawPath(path, paint);
      return;
    }

    if (style == LinePatternStyle.dotted) {
      final Paint dotPaint = Paint()
        ..color = paint.color
        ..style = PaintingStyle.fill;
      final double step = (strokeWidth * 2.4).clamp(5.0, 28.0);
      final double radius = (strokeWidth * 0.55).clamp(1.0, 12.0);
      for (final ui.PathMetric metric in path.computeMetrics()) {
        for (double d = 0.0; d <= metric.length; d += step) {
          final ui.Tangent? tangent = metric.getTangentForOffset(d);
          if (tangent != null) {
            canvas.drawCircle(tangent.position, radius, dotPaint);
          }
        }
      }
      return;
    }

    // LinePatternStyle.dashed
    final double dashLen = (strokeWidth * 3.4).clamp(8.0, 36.0);
    final double gapLen = (strokeWidth * 2.2).clamp(5.5, 24.0);
    final Path dashedPath = Path();
    for (final ui.PathMetric metric in path.computeMetrics()) {
      double distance = 0.0;
      while (distance < metric.length) {
        final double next = (distance + dashLen).clamp(0.0, metric.length);
        dashedPath.addPath(metric.extractPath(distance, next), Offset.zero);
        distance += dashLen + gapLen;
      }
    }
    canvas.drawPath(dashedPath, paint);
  }

  @override
  bool shouldRepaint(covariant VectorInkPainter oldDelegate) {
    return oldDelegate.ink != ink ||
        oldDelegate.strokes != strokes ||
        oldDelegate.activeStroke != activeStroke ||
        oldDelegate.selectedStrokeIds != selectedStrokeIds ||
        oldDelegate.selectionPreviewMatrix != selectionPreviewMatrix ||
        oldDelegate.lassoPolygon != lassoPolygon ||
        oldDelegate.eraserCursor != eraserCursor ||
        oldDelegate.eraserRadius != eraserRadius;
  }
}
