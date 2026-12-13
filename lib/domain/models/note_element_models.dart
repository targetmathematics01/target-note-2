import 'package:flutter/material.dart';

enum LineArrowStyle {
  none('No Arrow'),
  endArrow('Arrow →'),
  bothArrows('Arrow ↔');

  const LineArrowStyle(this.label);
  final String label;
}

enum PenTipStyle {
  ballpoint('Ballpoint'),
  fountainPressure('Fountain (Pressure)');

  const PenTipStyle(this.label);
  final String label;
}

enum PageViewMode {
  singlePage('Single Page'),
  continuousVertical('Continuous Scroll');

  const PageViewMode(this.label);
  final String label;
}

enum CoordinateAxesPreset {
  fourQuadrant('4-Quadrant (x-y)'),
  firstQuadrant('1st Quadrant (x ≥ 0, y ≥ 0)'),
  numberLine('Number Line (x)');

  const CoordinateAxesPreset(this.label);
  final String label;
}

const Size defaultPaperSize = Size(1440, 810);

enum PageSizePreset {
  teaching16x9('16:9 Teaching Board (1440×810)', defaultPaperSize),
  a4Portrait('A4 Portrait (900×1272)', Size(900, 1272)),
  a4Landscape('A4 Landscape (1272×900)', Size(1272, 900));

  const PageSizePreset(this.label, this.size);
  final String label;
  final Size size;
}

/// Movable, resizable, rotatable, and croppable image/diagram element on a page.
@immutable
class NoteImageElement {
  const NoteImageElement({
    required this.id,
    required this.rect,
    required this.imageBase64,
    this.graph,
    this.rotation = 0.0,
    this.opacity = 1.0,
    this.locked = false,
    this.normalizedCrop = const Rect.fromLTWH(0.0, 0.0, 1.0, 1.0),
  });

  final String id;
  final Rect rect;
  final String imageBase64;
  final Map<String, dynamic>? graph;
  final double rotation;
  final double opacity;
  final bool locked;

  /// Normalized crop rect in `[0..1] x [0..1]` of the source image.
  final Rect normalizedCrop;

  NoteImageElement copyWith({
    String? id,
    Rect? rect,
    String? imageBase64,
    Map<String, dynamic>? graph,
    double? rotation,
    double? opacity,
    bool? locked,
    Rect? normalizedCrop,
  }) {
    return NoteImageElement(
      id: id ?? this.id,
      rect: rect ?? this.rect,
      imageBase64: imageBase64 ?? this.imageBase64,
      graph: graph ?? this.graph,
      rotation: rotation ?? this.rotation,
      opacity: opacity ?? this.opacity,
      locked: locked ?? this.locked,
      normalizedCrop: normalizedCrop ?? this.normalizedCrop,
    );
  }

  NoteImageElement transformed(Matrix4 matrix) {
    // Translating an existing object must not apply resize limits.
    final offset = MatrixUtils.getAsTranslation(matrix);
    if (offset != null) return copyWith(rect: rect.shift(offset));
    Offset apply(Offset pt) {
      final double nx =
          matrix.storage[0] * pt.dx +
          matrix.storage[4] * pt.dy +
          matrix.storage[12];
      final double ny =
          matrix.storage[1] * pt.dx +
          matrix.storage[5] * pt.dy +
          matrix.storage[13];
      return Offset(nx, ny);
    }

    final Offset center = apply(rect.center);
    final double scaleX = Offset(matrix.storage[0], matrix.storage[1]).distance;
    final double scaleY = Offset(matrix.storage[4], matrix.storage[5]).distance;
    final double rotDelta = Offset(
      matrix.storage[0],
      matrix.storage[1],
    ).direction;
    final double nw = rect.width * scaleX;
    final double nh = rect.height * scaleY;
    return copyWith(
      rect: Rect.fromCenter(center: center, width: nw, height: nh),
      rotation: rotation + rotDelta,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'rect': <double>[rect.left, rect.top, rect.width, rect.height],
    'imageBase64': imageBase64,
    if (graph != null) 'graph': graph,
    'rotation': rotation,
    'opacity': opacity,
    'locked': locked,
    'crop': <double>[
      normalizedCrop.left,
      normalizedCrop.top,
      normalizedCrop.width,
      normalizedCrop.height,
    ],
  };

  factory NoteImageElement.fromJson(Map<String, dynamic> json) {
    final List<dynamic> r = json['rect'] as List<dynamic>;
    final List<dynamic>? c = json['crop'] as List<dynamic>?;
    return NoteImageElement(
      id: json['id'] as String,
      rect: Rect.fromLTWH(
        (r[0] as num).toDouble(),
        (r[1] as num).toDouble(),
        (r[2] as num).toDouble(),
        (r[3] as num).toDouble(),
      ),
      imageBase64: json['imageBase64'] as String? ?? '',
      graph: json['graph'] as Map<String, dynamic>?,
      rotation: (json['rotation'] as num?)?.toDouble() ?? 0.0,
      opacity: (json['opacity'] as num?)?.toDouble() ?? 1.0,
      locked: json['locked'] as bool? ?? false,
      normalizedCrop: c != null && c.length == 4
          ? Rect.fromLTWH(
              (c[0] as num).toDouble().clamp(0.0, 0.95),
              (c[1] as num).toDouble().clamp(0.0, 0.95),
              (c[2] as num).toDouble().clamp(0.05, 1.0),
              (c[3] as num).toDouble().clamp(0.05, 1.0),
            )
          : const Rect.fromLTWH(0.0, 0.0, 1.0, 1.0),
    );
  }
}

/// 1-tap saved pen preset slot (ink color + stroke width + ballpoint/fountain tip).
@immutable
class PenFavoritePreset {
  const PenFavoritePreset({
    required this.label,
    required this.colorValue,
    required this.weightName,
    this.tipStyle = PenTipStyle.ballpoint,
  });

  final String label;
  final int colorValue;
  final String weightName;
  final PenTipStyle tipStyle;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'label': label,
    'color': colorValue,
    'weight': weightName,
    'tip': tipStyle.name,
  };

  factory PenFavoritePreset.fromJson(Map<String, dynamic> json) {
    final String tipName = json['tip'] as String? ?? 'ballpoint';
    return PenFavoritePreset(
      label: json['label'] as String? ?? 'Pen',
      colorValue: json['color'] as int? ?? 0xFF1A3FA0,
      weightName: json['weight'] as String? ?? 'normal',
      tipStyle: PenTipStyle.values.firstWhere(
        (PenTipStyle e) => e.name == tipName,
        orElse: () => PenTipStyle.ballpoint,
      ),
    );
  }
}
