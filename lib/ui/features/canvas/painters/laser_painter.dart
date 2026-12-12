import 'package:flutter/material.dart';
import '../../notebook/view_models/laser_controller.dart';

class LaserPainter extends CustomPainter {
  LaserPainter(this.controller, this.zoom) : super(repaint: controller);

  final LaserController controller;
  final double zoom;

  @override
  void paint(Canvas canvas, Size size) {
    final unit = 1 / zoom;
    for (final beam in controller.beams) {
      final color = beam.color;
      // Composite the white-hot centre and both halos before fading,
      // so their relative brightness and the beam width stay constant.
      if (beam.opacity < 1) {
        final bounds = beam.isDot
            ? Rect.fromCircle(center: beam.tip, radius: 0)
            : beam.path.getBounds();
        canvas.saveLayer(
          bounds.inflate(34 * unit).intersect(Offset.zero & size),
          Paint()..color = Colors.white.withValues(alpha: beam.opacity),
        );
      }
      final paint = Paint()
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = beam.isDot ? PaintingStyle.fill : PaintingStyle.stroke;
      void layer(Color tint, double width, [double blur = 0]) {
        paint
          ..color = tint
          ..strokeWidth = width * unit
          ..maskFilter = blur == 0
              ? null
              : MaskFilter.blur(BlurStyle.normal, blur * unit);
        if (beam.isDot) {
          canvas.drawCircle(beam.tip, (width / 2 + 1.8) * unit, paint);
        } else {
          canvas.drawPath(beam.path, paint);
        }
      }

      layer(color.withValues(alpha: .52), 15, 8);
      layer(color.withValues(alpha: .92), 8, 2.8);
      layer(color, 5.6);
      layer(Color.lerp(color, Colors.white, .90)!, 3.1);
      if (beam.opacity < 1) canvas.restore();
    }
  }

  @override
  bool shouldRepaint(LaserPainter oldDelegate) =>
      oldDelegate.controller != controller || oldDelegate.zoom != zoom;
}
