import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../../domain/use_cases/shape_builder.dart';
import '../view_models/notebook_view_model.dart';

Future<void> showShapePalette(
  BuildContext context,
  NotebookViewModel vm,
) async {
  final choice = await showDialog<DrawingShape>(
    context: context,
    builder: (ctx) {
      final size = MediaQuery.sizeOf(ctx);
      final narrow = size.width < 570;
      final columns = narrow
          ? 2
          : size.width < 780
          ? 3
          : 4;
      final width = math.min(size.width - 36, columns * 186.0);
      final rows = ((DrawingShape.values.length - 1) / columns).ceil();
      final height = ((size.height - 100) / rows).clamp(30.0, 58.0);
      return Dialog(
        backgroundColor: const Color(0xff172336),
        insetPadding: const EdgeInsets.all(8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: SizedBox(
            width: width,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    const SizedBox(width: 10),
                    const Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'Shapes',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 21,
                          ),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: narrow ? 132 : 156,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: TextButton.icon(
                          key: const ValueKey('shape-edit'),
                          onPressed: () =>
                              Navigator.pop(ctx, DrawingShape.edit),
                          style: TextButton.styleFrom(
                            foregroundColor: Colors.white,
                            backgroundColor: const Color(0xff2563eb),
                          ),
                          icon: const Icon(Icons.open_with, size: 20),
                          label: const Text(
                            'Edit shape',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close, color: Colors.white),
                    ),
                  ],
                ),
                Flexible(
                  child: SingleChildScrollView(
                    child: Wrap(
                      children: [
                        for (final s in DrawingShape.values)
                          if (s != DrawingShape.edit)
                            SizedBox(
                              width: width / columns,
                              height: height,
                              child: Padding(
                                padding: const EdgeInsets.all(3),
                                child: Material(
                                  color: vm.usingShapes && vm.shapeTool == s
                                      ? const Color(0xff2563eb)
                                      : const Color(0xff29374b),
                                  borderRadius: BorderRadius.circular(8),
                                  clipBehavior: Clip.antiAlias,
                                  child: InkWell(
                                    key: ValueKey('shape-${s.name}'),
                                    onTap: () => Navigator.pop(ctx, s),
                                    child: Padding(
                                      padding: EdgeInsets.symmetric(
                                        horizontal: narrow ? 6 : 10,
                                      ),
                                      child: Row(
                                        children: [
                                          ShapeIcon(s),
                                          SizedBox(width: narrow ? 6 : 10),
                                          Expanded(
                                            child: FittedBox(
                                              fit: BoxFit.scaleDown,
                                              alignment: Alignment.centerLeft,
                                              child: Text(
                                                s.label,
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 17,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
  if (choice != null && context.mounted) vm.setShapeTool(choice);
}

class ShapeIcon extends StatelessWidget {
  const ShapeIcon(this.shape, {super.key});
  final DrawingShape shape;
  @override
  Widget build(BuildContext context) {
    if (shape == DrawingShape.auto || shape == DrawingShape.edit) {
      return Icon(
        shape == DrawingShape.auto
            ? Icons.auto_fix_high
            : Icons.open_with_rounded,
        size: 21,
        color: Colors.white,
      );
    }
    return CustomPaint(size: const Size.square(24), painter: _Glyph(shape));
  }
}

class _Glyph extends CustomPainter {
  const _Glyph(this.shape);
  final DrawingShape shape;
  @override
  void paint(Canvas c, Size size) {
    final pen = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 2;
    final p = Path();
    switch (shape) {
      case DrawingShape.rectangle:
        p.addRect(const Rect.fromLTRB(2, 5, 22, 19));
      case DrawingShape.square:
        p.addRect(const Rect.fromLTRB(3, 3, 21, 21));
      case DrawingShape.ellipse:
        p.addOval(const Rect.fromLTRB(2, 5, 22, 19));
      case DrawingShape.circle:
        p.addOval(const Rect.fromLTRB(2.5, 2.5, 21.5, 21.5));
      case DrawingShape.triangle:
        p
          ..moveTo(12, 3)
          ..lineTo(22, 21)
          ..lineTo(2, 21)
          ..close();
      case DrawingShape.polygon:
        p.addPolygon([
          for (int i = 0; i < 6; i++)
            const Offset(12, 12) + Offset.fromDirection(i * math.pi / 3, 10),
        ], true);
      case DrawingShape.arrow:
      case DrawingShape.doubleArrow:
      case DrawingShape.line:
        p
          ..moveTo(3, 3)
          ..lineTo(21, 21);
        if (shape != DrawingShape.line) {
          p
            ..lineTo(13, 21)
            ..moveTo(21, 21)
            ..lineTo(21, 13);
        }
        if (shape == DrawingShape.doubleArrow) {
          p
            ..moveTo(3, 11)
            ..lineTo(3, 3)
            ..lineTo(11, 3);
        }
      case DrawingShape.axes:
        p
          ..moveTo(3, 3)
          ..lineTo(3, 21)
          ..lineTo(21, 21);
      case DrawingShape.spline:
        p
          ..moveTo(5, 20)
          ..cubicTo(25, 19, -1, 5, 19, 4);
      case DrawingShape.arc:
        p.addArc(const Rect.fromLTRB(2, 6, 22, 26), math.pi, math.pi);
      case DrawingShape.sector:
        p
          ..moveTo(3, 21)
          ..lineTo(3, 3)
          ..arcToPoint(const Offset(21, 21), radius: const Radius.circular(18))
          ..close();
      case DrawingShape.parabola:
        p
          ..moveTo(3, 3)
          ..quadraticBezierTo(12, 39, 21, 3);
      case DrawingShape.cubic:
        p
          ..moveTo(2, 22)
          ..cubicTo(9, 2, 15, 22, 22, 2);
      default:
        break;
    }
    c.drawPath(p, pen);
    if (shape == DrawingShape.spline) {
      for (final a in const [Offset(5, 20), Offset(19, 4)]) {
        c.drawCircle(a, 3, Paint()..color = Colors.white);
        c.drawCircle(a, 2.3, Paint()..color = Colors.redAccent);
      }
    }
  }

  @override
  bool shouldRepaint(_Glyph old) => old.shape != shape;
}
