import 'package:flutter/material.dart';
import '../models/note_models.dart';

/// Builds clean vector coordinate axes strokes + math labels for teaching graphs.
class CoordinateAxesBuilder {
  const CoordinateAxesBuilder._();

  static ({List<NoteStroke> strokes, List<NoteTextBox> labels}) build({
    required CoordinateAxesPreset preset,
    required Offset center,
    required String Function() nextId,
    double span = 320.0,
    double gridStep = 32.0,
    int colorValue = 0xFF0F172A,
    double strokeWidth = 2.6,
  }) {
    final List<NoteStroke> strokes = <NoteStroke>[];
    final List<NoteTextBox> labels = <NoteTextBox>[];
    final double half = span * 0.5;

    switch (preset) {
      case CoordinateAxesPreset.fourQuadrant:
        final Offset xStart = Offset(center.dx - half, center.dy);
        final Offset xEnd = Offset(center.dx + half, center.dy);
        final Offset yStart = Offset(center.dx, center.dy + half);
        final Offset yEnd = Offset(center.dx, center.dy - half);

        strokes.add(
          NoteStroke(
            id: nextId(),
            points: <InkPoint>[
              InkPoint(x: xStart.dx, y: xStart.dy),
              InkPoint(x: xEnd.dx, y: xEnd.dy),
            ],
            colorValue: colorValue,
            strokeWidth: strokeWidth,
            arrowStyle: LineArrowStyle.bothArrows,
            shapeTag: 'axis-x',
          ),
        );
        strokes.add(
          NoteStroke(
            id: nextId(),
            points: <InkPoint>[
              InkPoint(x: yStart.dx, y: yStart.dy),
              InkPoint(x: yEnd.dx, y: yEnd.dy),
            ],
            colorValue: colorValue,
            strokeWidth: strokeWidth,
            arrowStyle: LineArrowStyle.bothArrows,
            shapeTag: 'axis-y',
          ),
        );
        _appendTicks(
          strokes: strokes,
          origin: center,
          minUnits: -((half - 24) ~/ gridStep),
          maxUnits: (half - 24) ~/ gridStep,
          step: gridStep,
          horizontal: true,
          nextId: nextId,
          colorValue: colorValue,
          strokeWidth: strokeWidth * 0.7,
        );
        _appendTicks(
          strokes: strokes,
          origin: center,
          minUnits: -((half - 24) ~/ gridStep),
          maxUnits: (half - 24) ~/ gridStep,
          step: gridStep,
          horizontal: false,
          nextId: nextId,
          colorValue: colorValue,
          strokeWidth: strokeWidth * 0.7,
        );
        labels.addAll(<NoteTextBox>[
          _mathLabel(
            nextId(),
            Offset(xEnd.dx + 6, xEnd.dy - 18),
            'x',
            colorValue,
          ),
          _mathLabel(
            nextId(),
            Offset(yEnd.dx + 8, yEnd.dy - 14),
            'y',
            colorValue,
          ),
          _mathLabel(
            nextId(),
            Offset(center.dx - 28, center.dy + 2),
            'O',
            colorValue,
          ),
        ]);

      case CoordinateAxesPreset.firstQuadrant:
        final Offset origin = Offset(
          center.dx - half * 0.75,
          center.dy + half * 0.75,
        );
        final Offset xEnd = Offset(origin.dx + span * 0.9, origin.dy);
        final Offset yEnd = Offset(origin.dx, origin.dy - span * 0.9);
        strokes.add(
          NoteStroke(
            id: nextId(),
            points: <InkPoint>[
              InkPoint(x: origin.dx, y: origin.dy),
              InkPoint(x: xEnd.dx, y: xEnd.dy),
            ],
            colorValue: colorValue,
            strokeWidth: strokeWidth,
            arrowStyle: LineArrowStyle.endArrow,
            shapeTag: 'axis-x1',
          ),
        );
        strokes.add(
          NoteStroke(
            id: nextId(),
            points: <InkPoint>[
              InkPoint(x: origin.dx, y: origin.dy),
              InkPoint(x: yEnd.dx, y: yEnd.dy),
            ],
            colorValue: colorValue,
            strokeWidth: strokeWidth,
            arrowStyle: LineArrowStyle.endArrow,
            shapeTag: 'axis-y1',
          ),
        );
        final int units = ((span * 0.9 - 24) ~/ gridStep).clamp(1, 20);
        _appendTicks(
          strokes: strokes,
          origin: origin,
          minUnits: 1,
          maxUnits: units,
          step: gridStep,
          horizontal: true,
          nextId: nextId,
          colorValue: colorValue,
          strokeWidth: strokeWidth * 0.7,
        );
        _appendTicks(
          strokes: strokes,
          origin: origin,
          minUnits: 1,
          maxUnits: units,
          step: gridStep,
          horizontal: false,
          nextId: nextId,
          colorValue: colorValue,
          strokeWidth: strokeWidth * 0.7,
        );
        labels.addAll(<NoteTextBox>[
          _mathLabel(
            nextId(),
            Offset(xEnd.dx + 6, xEnd.dy - 18),
            'x',
            colorValue,
          ),
          _mathLabel(
            nextId(),
            Offset(yEnd.dx + 8, yEnd.dy - 14),
            'y',
            colorValue,
          ),
          _mathLabel(
            nextId(),
            Offset(origin.dx - 28, origin.dy + 2),
            'O',
            colorValue,
          ),
        ]);

      case CoordinateAxesPreset.numberLine:
        final Offset xStart = Offset(center.dx - half, center.dy);
        final Offset xEnd = Offset(center.dx + half, center.dy);
        strokes.add(
          NoteStroke(
            id: nextId(),
            points: <InkPoint>[
              InkPoint(x: xStart.dx, y: xStart.dy),
              InkPoint(x: xEnd.dx, y: xEnd.dy),
            ],
            colorValue: colorValue,
            strokeWidth: strokeWidth,
            arrowStyle: LineArrowStyle.bothArrows,
            shapeTag: 'axis-numline',
          ),
        );
        _appendTicks(
          strokes: strokes,
          origin: center,
          minUnits: -((half - 24) ~/ gridStep),
          maxUnits: (half - 24) ~/ gridStep,
          step: gridStep,
          horizontal: true,
          includeZero: true,
          nextId: nextId,
          colorValue: colorValue,
          strokeWidth: strokeWidth * 0.75,
        );
        labels.add(
          _mathLabel(
            nextId(),
            Offset(center.dx - 12, center.dy + 8),
            '0',
            colorValue,
          ),
        );
    }

    return (strokes: strokes, labels: labels);
  }

  static void _appendTicks({
    required List<NoteStroke> strokes,
    required Offset origin,
    required int minUnits,
    required int maxUnits,
    required double step,
    required bool horizontal,
    required String Function() nextId,
    required int colorValue,
    required double strokeWidth,
    bool includeZero = false,
  }) {
    const double tickHalf = 5.0;
    for (int k = minUnits; k <= maxUnits; k++) {
      if (k == 0 && !includeZero) continue;
      if (horizontal) {
        final double x = origin.dx + k * step;
        strokes.add(
          NoteStroke(
            id: nextId(),
            points: <InkPoint>[
              InkPoint(x: x, y: origin.dy - tickHalf),
              InkPoint(x: x, y: origin.dy + tickHalf),
            ],
            colorValue: colorValue,
            strokeWidth: strokeWidth,
            shapeTag: 'axis-tick',
          ),
        );
      } else {
        final double y = origin.dy - k * step;
        strokes.add(
          NoteStroke(
            id: nextId(),
            points: <InkPoint>[
              InkPoint(x: origin.dx - tickHalf, y: y),
              InkPoint(x: origin.dx + tickHalf, y: y),
            ],
            colorValue: colorValue,
            strokeWidth: strokeWidth,
            shapeTag: 'axis-tick',
          ),
        );
      }
    }
  }

  static NoteTextBox _mathLabel(
    String id,
    Offset topLeft,
    String tex,
    int colorValue,
  ) {
    return NoteTextBox(
      id: id,
      rect: Rect.fromLTWH(topLeft.dx, topLeft.dy, 48, 42),
      text: '\\displaystyle $tex',
      isLatexMath: true,
      colorValue: colorValue,
      fontSize: 18,
    );
  }
}
