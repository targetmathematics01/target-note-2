import 'package:flutter/material.dart';
import '../../../../domain/models/note_models.dart';
import '../../../../domain/use_cases/shape_edit.dart';
import '../../../../domain/use_cases/shape_builder.dart';

class ShapeHandlesPainter extends CustomPainter {
  const ShapeHandlesPainter(
    this.stroke,
    this.unit, {
    this.knots = const [],
    this.guide,
    this.activeHandle,
    this.dark = false,
  });
  final NoteStroke stroke;
  final double unit;
  final List<SplineKnot> knots;
  final Offset? guide;
  final ShapeHandle? activeHandle;
  final bool dark;

  // Handle widths and radii are in screen pixels. The tangent vector itself
  // is in page coordinates and coincides with the two Bézier controls.
  void _tangent(Canvas canvas, Offset point, Offset vector) {
    if (vector.distance < .01) return;
    final pen = Paint()
      ..strokeWidth = 2 * unit
      ..color = dark ? const Color(0xff7cfc00) : const Color(0xff008000);
    canvas.drawLine(point - vector, point + vector, pen);
    for (final tip in [point - vector, point + vector]) {
      canvas.drawCircle(tip, 3.5 * unit, pen);
    }
  }

  void _ring(Canvas canvas, Offset point, bool first) {
    canvas.drawCircle(
      point,
      10 * unit,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2 * unit
        ..color = first ? const Color(0xffff0000) : const Color(0xff808080),
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    const blue = Color(0xff2563eb),
        red = Color(0xffef4444),
        green = Color(0xff0d9488);
    final pen = Paint()
      ..strokeWidth = 1.4 * unit
      ..style = PaintingStyle.stroke
      ..color = blue;
    void dot(Offset p, Color color, double r) {
      canvas.drawCircle(p, (r + 1.5) * unit, Paint()..color = Colors.white);
      canvas.drawCircle(p, r * unit, Paint()..color = color);
    }

    if (knots.isNotEmpty) {
      if (guide != null) {
        final last = knots.last;
        final p = last.point;
        final c = p + (last.tangent ?? Offset.zero);
        canvas.drawPath(
          Path()
            ..moveTo(p.dx, p.dy)
            ..cubicTo(c.dx, c.dy, guide!.dx, guide!.dy, guide!.dx, guide!.dy),
          pen
            ..strokeWidth = 2 * unit
            ..color = const Color(0xff808080),
        );
      }
      for (final (i, k) in knots.indexed) {
        _ring(canvas, k.point, i == 0);
        if (k.tangent != null) _tangent(canvas, k.point, k.tangent!);
      }
      return;
    }
    final handle = activeHandle;
    if (stroke.shapeTag == 'spline' &&
        handle != null &&
        (handle.kind == HandleKind.incoming ||
            handle.kind == HandleKind.outgoing)) {
      final seg = stroke.bezierSegments[handle.index];
      final incoming = handle.kind == HandleKind.incoming;
      final p = incoming ? seg.p3 : seg.p0;
      final control = incoming ? seg.c2 : seg.c1;
      for (final (i, point) in stroke.points.indexed) {
        if (i > 0 && point.offset == stroke.points.first.offset) continue;
        _ring(canvas, point.offset, i == 0);
      }
      _tangent(canvas, p, control - p);
      return;
    }
    final box = ShapeHandle.frame(stroke, unit);
    canvas.drawRect(box, pen);
    if (stroke.shapeTag == 'spline') {
      for (final seg in stroke.bezierSegments) {
        canvas.drawLine(seg.p0, seg.c1, pen..color = green);
        canvas.drawLine(seg.p3, seg.c2, pen);
      }
    }
    for (final h in ShapeHandle.forStroke(stroke, unit, size)) {
      final p = h.position;
      switch (h.kind) {
        case HandleKind.resize:
          canvas.drawRect(
            Rect.fromCenter(center: p, width: 11 * unit, height: 11 * unit),
            Paint()..color = Colors.white,
          );
          canvas.drawRect(
            Rect.fromCenter(center: p, width: 10 * unit, height: 10 * unit),
            pen..color = blue,
          );
        case HandleKind.rotate:
          canvas.drawLine(
            p,
            p.dy < box.center.dy ? box.topCenter : box.bottomCenter,
            pen..color = blue,
          );
          dot(p, blue, 9);
          canvas.drawArc(
            Rect.fromCircle(center: p, radius: 5 * unit),
            -1.5,
            5.1,
            false,
            pen..color = Colors.white,
          );
          canvas.drawLine(
            p - Offset(0, 5 * unit),
            p + Offset(3, -3) * unit,
            pen,
          );
        case HandleKind.anchor:
          dot(p, red, 5);
        case HandleKind.incoming:
        case HandleKind.outgoing:
          dot(p, green, 4);
        case HandleKind.move:
          break;
      }
    }
  }

  @override
  bool shouldRepaint(ShapeHandlesPainter old) =>
      old.stroke != stroke ||
      old.unit != unit ||
      old.knots != knots ||
      old.guide != guide ||
      old.activeHandle != activeHandle ||
      old.dark != dark;
}
