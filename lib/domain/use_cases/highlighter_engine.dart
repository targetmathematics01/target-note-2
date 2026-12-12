import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/note_models.dart';

/// Highlighter tool settings & helpers.
///
/// - 6 marker-style preset colours (+ any custom colour from the picker)
/// - Highlighter is rendered translucent with multiply blending and is
///   always layered UNDER pen ink (see `VectorInkPainter`).
/// - `straight` mode: GoodNotes-style "Straight line" highlighter that turns
///   the drag into a clean horizontal-snapped bar (ideal over printed text).
/// - Erase option: "highlighter only" so pen ink is never touched.
enum HighlighterMode {
  freehand('Freehand'),
  straight('Straight');

  const HighlighterMode(this.label);
  final String label;
}

class HighlighterPreset {
  const HighlighterPreset(this.label, this.colorValue);
  final String label;
  final int colorValue;

  Color get color => Color(colorValue);

  static const List<HighlighterPreset> presets = <HighlighterPreset>[
    HighlighterPreset('Yellow', 0xFFFDE047),
    HighlighterPreset('Green', 0xFF86EFAC),
    HighlighterPreset('Pink', 0xFFF9A8D4),
    HighlighterPreset('Blue', 0xFF93C5FD),
    HighlighterPreset('Orange', 0xFFFDBA74),
    HighlighterPreset('Purple', 0xFFC4B5FD),
  ];
}

class HighlighterEngine {
  const HighlighterEngine._();

  /// Highlighter widths follow the same 4 stroke presets, scaled to marker size
  /// by the painter (×3.2): Extra Thin ≈ 5 px … Thick ≈ 24 px.
  static double markerWidth(StrokeWeightPreset preset) => preset.width;

  /// Converts a finished highlighter drag into its final stroke.
  /// In [HighlighterMode.straight] the stroke becomes a straight bar from first
  /// to last point, snapped to horizontal/vertical/45° when within 6°.
  static NoteStroke finalize(NoteStroke raw, HighlighterMode mode) {
    if (!raw.isHighlighter || raw.points.length < 2) {
      return raw;
    }
    if (mode == HighlighterMode.freehand) {
      return raw;
    }
    final InkPoint a = raw.points.first;
    final InkPoint b = raw.points.last;
    final double dx = b.x - a.x;
    final double dy = b.y - a.y;
    final double length = math.sqrt(dx * dx + dy * dy);
    if (length < 2) {
      return raw;
    }
    double angle = math.atan2(dy, dx);
    const double snapStep = math.pi / 4;
    final double nearest = (angle / snapStep).roundToDouble() * snapStep;
    if ((angle - nearest).abs() < 6 * math.pi / 180) {
      angle = nearest;
    }
    final InkPoint end = InkPoint(
      x: a.x + math.cos(angle) * length,
      y: a.y + math.sin(angle) * length,
      pressure: b.pressure,
    );
    return raw.copyWith(
      points: <InkPoint>[a, end],
      shapeTag: 'highlight-straight',
    );
  }

  /// Live preview while dragging in straight mode.
  static List<InkPoint> straightPreview(List<InkPoint> livePoints) {
    if (livePoints.length < 2) {
      return livePoints;
    }
    return <InkPoint>[livePoints.first, livePoints.last];
  }

  /// Keeps only highlighter strokes as eraser targets (pen ink protected).
  static bool isEraseTarget(NoteStroke s, {required bool highlighterOnly}) =>
      !highlighterOnly || s.isHighlighter;
}
