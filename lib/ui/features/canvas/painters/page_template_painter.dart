import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../../../../domain/models/note_models.dart';

class PageTemplatePainter extends CustomPainter {
  final bool edgeToEdge;
  final int quarterTurns;
  const PageTemplatePainter({
    this.edgeToEdge = false,
    this.quarterTurns = 0,
    required this.template,
    required this.backgroundColor,
    required this.spacing,
    this.annotationImage,
  });

  final PageTemplateType template;
  final Color backgroundColor;
  final double spacing;
  final ui.Image? annotationImage;

  @override
  void paint(Canvas canvas, Size size) {
    final Rect fullRect = Offset.zero & size;
    final Paint bgPaint = Paint()..color = backgroundColor;
    canvas.drawRect(fullRect, bgPaint);

    final bool isDark = backgroundColor.computeLuminance() < 0.35;
    final Color ruleColor = isDark
        ? Colors.white.withValues(alpha: 0.14)
        : const Color(0xFF64748B).withValues(alpha: 0.22);
    final Color majorRuleColor = isDark
        ? Colors.white.withValues(alpha: 0.24)
        : const Color(0xFF475569).withValues(alpha: 0.32);
    final Color marginColor = isDark
        ? const Color(0xFFFB7185).withValues(alpha: 0.45)
        : const Color(0xFFE11D48).withValues(alpha: 0.35);

    final Paint linePaint = Paint()
      ..color = ruleColor
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke;

    final double step = spacing.clamp(16.0, 72.0);

    switch (template) {
      case PageTemplateType.blank:
        break;

      case PageTemplateType.ruledLine:
        final double headerTop = step * 2.5;
        for (double y = headerTop; y <= size.height - step; y += step) {
          canvas.drawLine(Offset(0, y), Offset(size.width, y), linePaint);
        }
        final Paint marginPaint = Paint()
          ..color = marginColor
          ..strokeWidth = 1.4;
        canvas.drawLine(
          Offset(step * 2.6, 0),
          Offset(step * 2.6, size.height),
          marginPaint,
        );

      case PageTemplateType.squareGrid:
        if (edgeToEdge) {
          final major = Paint()
            ..color = majorRuleColor
            ..strokeWidth = 1.25;
          for (int i = 1; i * step < size.width; i++) {
            canvas.drawLine(
              Offset(i * step, 0),
              Offset(i * step, size.height),
              i % 5 == 1 ? major : linePaint,
            );
          }
          for (int i = 1; i * step < size.height; i++) {
            canvas.drawLine(
              Offset(0, i * step),
              Offset(size.width, i * step),
              i % 5 == 1 ? major : linePaint,
            );
          }
          break;
        }
        // Closed clean grid bounded neatly inside page margins
        final double margin = step;
        final int cols = ((size.width - 2 * margin) / step).floor();
        final int rows = ((size.height - 2 * margin) / step).floor();
        final double right = margin + cols * step;
        final double bottom = margin + rows * step;

        final Paint majorPaint = Paint()
          ..color = majorRuleColor
          ..strokeWidth = 1.25
          ..style = PaintingStyle.stroke;

        for (int c = 0; c <= cols; c++) {
          final double x = margin + c * step;
          canvas.drawLine(
            Offset(x, margin),
            Offset(x, bottom),
            c % 5 == 0 ? majorPaint : linePaint,
          );
        }
        for (int r = 0; r <= rows; r++) {
          final double y = margin + r * step;
          canvas.drawLine(
            Offset(margin, y),
            Offset(right, y),
            r % 5 == 0 ? majorPaint : linePaint,
          );
        }

      case PageTemplateType.millimeterGraph:
        // 3-tier closed IGCSE/Edexcel millimeter graph paper (zero protruding stubs!)
        final double sub = (step / 5.0).clamp(5.0, 14.0);
        final double margin = sub * 5.0;
        final int majorCols = ((size.width - 2 * margin) / (sub * 10)).floor();
        final int majorRows = ((size.height - 2 * margin) / (sub * 10)).floor();
        final int totalSubCols = majorCols * 10;
        final int totalSubRows = majorRows * 10;
        final double right = margin + totalSubCols * sub;
        final double bottom = margin + totalSubRows * sub;

        final Color graphTint = isDark
            ? const Color(0xFF2DD4BF)
            : const Color(0xFF0D9488);
        final Paint fineP = Paint()
          ..color = graphTint.withValues(alpha: isDark ? 0.10 : 0.13)
          ..strokeWidth = 0.65;
        final Paint midP = Paint()
          ..color = graphTint.withValues(alpha: isDark ? 0.20 : 0.26)
          ..strokeWidth = 1.0;
        final Paint boldP = Paint()
          ..color = graphTint.withValues(alpha: isDark ? 0.34 : 0.44)
          ..strokeWidth = 1.45;

        if (edgeToEdge) {
          Paint at(int i) => i % 10 == 5
              ? boldP
              : i % 5 == 0
              ? midP
              : fineP;
          for (int i = 1; i * sub < size.width; i++) {
            canvas.drawLine(
              Offset(i * sub, 0),
              Offset(i * sub, size.height),
              at(i),
            );
          }
          for (int i = 1; i * sub < size.height; i++) {
            canvas.drawLine(
              Offset(0, i * sub),
              Offset(size.width, i * sub),
              at(i),
            );
          }
          break;
        }
        for (int c = 0; c <= totalSubCols; c++) {
          final double x = margin + c * sub;
          final Paint p = c % 10 == 0 ? boldP : (c % 5 == 0 ? midP : fineP);
          canvas.drawLine(Offset(x, margin), Offset(x, bottom), p);
        }
        for (int r = 0; r <= totalSubRows; r++) {
          final double y = margin + r * sub;
          final Paint p = r % 10 == 0 ? boldP : (r % 5 == 0 ? midP : fineP);
          canvas.drawLine(Offset(margin, y), Offset(right, y), p);
        }

      case PageTemplateType.dotGrid:
        final Paint dotPaint = Paint()
          ..color = majorRuleColor
          ..style = PaintingStyle.fill;
        for (double y = step; y <= size.height - step; y += step) {
          for (double x = step; x <= size.width - step; x += step) {
            canvas.drawCircle(Offset(x, y), 1.4, dotPaint);
          }
        }

      case PageTemplateType.isometricGrid:
        final Paint isoDot = Paint()
          ..color = majorRuleColor
          ..style = PaintingStyle.fill;
        final Paint isoLine = Paint()
          ..color = ruleColor.withValues(alpha: isDark ? 0.10 : 0.14)
          ..strokeWidth = 0.8;
        final double rowH = step * math.sqrt(3.0) * 0.5;
        final double margin = step;
        int rowIdx = 0;
        for (double y = margin; y <= size.height - margin; y += rowH) {
          canvas.drawLine(
            Offset(margin, y),
            Offset(size.width - margin, y),
            isoLine,
          );
          final double offsetX = rowIdx.isOdd ? step * 0.5 : 0.0;
          for (
            double x = margin + offsetX;
            x <= size.width - margin;
            x += step
          ) {
            canvas.drawCircle(Offset(x, y), 1.45, isoDot);
          }
          rowIdx++;
        }

      case PageTemplateType.cornell:
        final double headerY = step * 2.8;
        final double summaryY = size.height - step * 4.5;
        final double cueX = size.width * 0.28;

        for (double y = headerY + step; y < summaryY; y += step) {
          canvas.drawLine(Offset(cueX, y), Offset(size.width, y), linePaint);
        }
        final Paint dividerPaint = Paint()
          ..color = marginColor
          ..strokeWidth = 1.5;
        canvas.drawLine(
          Offset(0, headerY),
          Offset(size.width, headerY),
          dividerPaint,
        );
        canvas.drawLine(
          Offset(0, summaryY),
          Offset(size.width, summaryY),
          dividerPaint,
        );
        canvas.drawLine(
          Offset(cueX, headerY),
          Offset(cueX, summaryY),
          dividerPaint,
        );
    }

    if (annotationImage != null) {
      final Size imgSize = Size(
        annotationImage!.width.toDouble(),
        annotationImage!.height.toDouble(),
      );
      canvas.save();
      canvas.translate(size.width / 2, size.height / 2);
      canvas.rotate(quarterTurns * 1.5707963267948966);
      final FittedSizes fitted = applyBoxFit(
        BoxFit.contain,
        imgSize,
        quarterTurns.isOdd ? size.flipped : size,
      );
      final Rect src = Offset.zero & imgSize;
      final Rect dst = Rect.fromCenter(
        center: Offset.zero,
        width: fitted.destination.width,
        height: fitted.destination.height,
      );
      canvas.drawImageRect(annotationImage!, src, dst, Paint());
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant PageTemplatePainter oldDelegate) {
    if (edgeToEdge != oldDelegate.edgeToEdge) return true;
    if (quarterTurns != oldDelegate.quarterTurns) return true;
    return oldDelegate.template != template ||
        oldDelegate.backgroundColor != backgroundColor ||
        oldDelegate.spacing != spacing ||
        oldDelegate.annotationImage != annotationImage;
  }
}
