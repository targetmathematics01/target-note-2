import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'paper_ink.dart';
export 'paper_ink.dart';
import 'note_element_models.dart';
export 'note_element_models.dart';

enum PageTemplateType {
  blank('Blank'),
  ruledLine('Line'),
  squareGrid('Grid'),
  millimeterGraph('Graph (mm)'),
  dotGrid('Dot Grid'),
  isometricGrid('Isometric 3D'),
  cornell('Cornell');

  const PageTemplateType(this.label);
  final String label;
}

enum LinePatternStyle {
  solid('Solid'),
  dotted('Dotted'),
  dashed('Dashed');

  const LinePatternStyle(this.label);
  final String label;
}

/// 4 optional stroke sizes as requested.
enum StrokeWeightPreset {
  extraThin('Extra Thin', 1.6),
  thin('Thin', 2.8),
  normal('Normal', 4.5),
  thick('Thick', 7.5);

  const StrokeWeightPreset(this.label, this.width);
  final String label;
  final double width;
}

enum ActiveTool {
  pen('Pen'),
  highlighter('Highlighter'),
  curve('Trace Curve'),
  line('Line'),
  autoShape('Auto Shape'),
  shapes('Shapes'),
  eraser('Eraser'),
  lasso('Lasso'),
  move('Move'),
  text('Text'),
  table('Table'),
  image('Image'),
  axes('Axes (x-y)'),
  laser('Laser'),
  pan('Pan / Zoom');

  const ActiveTool(this.label);
  final String label;
}

enum EraserMode {
  partialSegment('Partial Eraser'),
  wholeStroke('Stroke Eraser');

  const EraserMode(this.label);
  final String label;
}

enum OcrRecognitionChoice {
  mathOnly('Math OCR (LaTeX)'),
  textOnly('Text OCR (MY / EN)'),
  mixedTextAndMath('Mixed Text + Math');

  const OcrRecognitionChoice(this.label);
  final String label;
}

enum OcrEngineChoice {
  bundledOffline('Bundled Offline Engine'),
  geminiCloud('Gemini Cloud OCR'),
  lanDesktopBridge('LAN Desktop OCR Bridge');

  const OcrEngineChoice(this.label);
  final String label;
}

@immutable
class InkPoint {
  const InkPoint({required this.x, required this.y, this.pressure = 0.5});

  final double x;
  final double y;
  final double pressure;

  Offset get offset => Offset(x, y);

  InkPoint transform(Matrix4 matrix) {
    final double nx =
        matrix.storage[0] * x + matrix.storage[4] * y + matrix.storage[12];
    final double ny =
        matrix.storage[1] * x + matrix.storage[5] * y + matrix.storage[13];
    return InkPoint(x: nx, y: ny, pressure: pressure);
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'x': x,
    'y': y,
    'p': pressure,
  };

  factory InkPoint.fromJson(Map<String, dynamic> json) {
    return InkPoint(
      x: (json['x'] as num).toDouble(),
      y: (json['y'] as num).toDouble(),
      pressure: (json['p'] as num?)?.toDouble() ?? 0.5,
    );
  }
}

@immutable
class CubicSegment {
  const CubicSegment({
    required this.p0,
    required this.c1,
    required this.c2,
    required this.p3,
  });

  final Offset p0;
  final Offset c1;
  final Offset c2;
  final Offset p3;

  CubicSegment transform(Matrix4 matrix) {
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

    return CubicSegment(
      p0: apply(p0),
      c1: apply(c1),
      c2: apply(c2),
      p3: apply(p3),
    );
  }

  List<InkPoint> samplePoints({int steps = 20}) {
    final List<InkPoint> out = <InkPoint>[];
    for (int i = 0; i <= steps; i++) {
      final double t = i / steps;
      final double u = 1.0 - t;
      final double x =
          u * u * u * p0.dx +
          3 * u * u * t * c1.dx +
          3 * u * t * t * c2.dx +
          t * t * t * p3.dx;
      final double y =
          u * u * u * p0.dy +
          3 * u * u * t * c1.dy +
          3 * u * t * t * c2.dy +
          t * t * t * p3.dy;
      out.add(InkPoint(x: x, y: y));
    }
    return out;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'p0': <double>[p0.dx, p0.dy],
    'c1': <double>[c1.dx, c1.dy],
    'c2': <double>[c2.dx, c2.dy],
    'p3': <double>[p3.dx, p3.dy],
  };

  factory CubicSegment.fromJson(Map<String, dynamic> json) {
    Offset parsePt(dynamic raw) {
      final List<dynamic> list = raw as List<dynamic>;
      return Offset((list[0] as num).toDouble(), (list[1] as num).toDouble());
    }

    return CubicSegment(
      p0: parsePt(json['p0']),
      c1: parsePt(json['c1']),
      c2: parsePt(json['c2']),
      p3: parsePt(json['p3']),
    );
  }
}

@immutable
class NoteStroke {
  final String layer;
  const NoteStroke({
    this.layer = 'Ink',
    required this.id,
    this.stampId,
    required this.points,
    this.bezierSegments = const <CubicSegment>[],
    this.colorValue = 0xFF1A3FA0,
    this.strokeWidth = 3.5,
    this.lineStyle = LinePatternStyle.solid,
    this.arrowStyle = LineArrowStyle.none,
    this.isHighlighter = false,
    this.pressureSensitive = false,
    this.fillColorValue,
    this.shapeTag,
  });

  final String id;
  final String? stampId;
  final List<InkPoint> points;
  final List<CubicSegment> bezierSegments;
  final int colorValue;
  final double strokeWidth;
  final LinePatternStyle lineStyle;
  final LineArrowStyle arrowStyle;
  final bool isHighlighter;
  final bool pressureSensitive;
  final int? fillColorValue;
  final String? shapeTag;

  Color get color => Color(colorValue);

  Rect get bounds {
    if (points.isEmpty && bezierSegments.isEmpty) {
      return Rect.zero;
    }
    double minX = double.infinity;
    double minY = double.infinity;
    double maxX = -double.infinity;
    double maxY = -double.infinity;

    for (final InkPoint p in points) {
      minX = math.min(minX, p.x);
      minY = math.min(minY, p.y);
      maxX = math.max(maxX, p.x);
      maxY = math.max(maxY, p.y);
    }
    for (final CubicSegment seg in bezierSegments) {
      for (final InkPoint p in seg.samplePoints(steps: 10)) {
        minX = math.min(minX, p.x);
        minY = math.min(minY, p.y);
        maxX = math.max(maxX, p.x);
        maxY = math.max(maxY, p.y);
      }
    }
    final double pad = strokeWidth * 0.5;
    return Rect.fromLTRB(minX - pad, minY - pad, maxX + pad, maxY + pad);
  }

  NoteStroke copyWith({
    String? layer,
    String? id,
    String? stampId,
    List<InkPoint>? points,
    List<CubicSegment>? bezierSegments,
    int? colorValue,
    double? strokeWidth,
    LinePatternStyle? lineStyle,
    LineArrowStyle? arrowStyle,
    bool? isHighlighter,
    bool? pressureSensitive,
    int? fillColorValue,
    bool clearFillColor = false,
    String? shapeTag,
  }) {
    return NoteStroke(
      id: id ?? this.id,
      stampId: stampId ?? this.stampId,
      layer: layer ?? this.layer,
      points: points ?? this.points,
      bezierSegments: bezierSegments ?? this.bezierSegments,
      colorValue: colorValue ?? this.colorValue,
      strokeWidth: strokeWidth ?? this.strokeWidth,
      lineStyle: lineStyle ?? this.lineStyle,
      arrowStyle: arrowStyle ?? this.arrowStyle,
      isHighlighter: isHighlighter ?? this.isHighlighter,
      pressureSensitive: pressureSensitive ?? this.pressureSensitive,
      fillColorValue: clearFillColor
          ? null
          : (fillColorValue ?? this.fillColorValue),
      shapeTag: shapeTag ?? this.shapeTag,
    );
  }

  NoteStroke transformed(Matrix4 matrix) {
    final double scaleX = Offset(matrix.storage[0], matrix.storage[1]).distance;
    final double scaleY = Offset(matrix.storage[4], matrix.storage[5]).distance;
    final double avgScale = ((scaleX + scaleY) * 0.5).clamp(0.25, 6.0);
    return NoteStroke(
      id: id,
      stampId: stampId,
      layer: layer,
      points: points.map((InkPoint p) => p.transform(matrix)).toList(),
      bezierSegments: bezierSegments
          .map((CubicSegment s) => s.transform(matrix))
          .toList(),
      colorValue: colorValue,
      strokeWidth: (strokeWidth * avgScale).clamp(0.8, 36.0),
      lineStyle: lineStyle,
      arrowStyle: arrowStyle,
      isHighlighter: isHighlighter,
      pressureSensitive: pressureSensitive,
      fillColorValue: fillColorValue,
      shapeTag: shapeTag,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    if (stampId != null) 'stampId': stampId,
    'layer': layer,
    'points': points.map((InkPoint p) => p.toJson()).toList(),
    'beziers': bezierSegments.map((CubicSegment s) => s.toJson()).toList(),
    'color': colorValue,
    'width': strokeWidth,
    'style': lineStyle.name,
    'arrow': arrowStyle.name,
    'highlighter': isHighlighter,
    'pressure': pressureSensitive,
    if (fillColorValue != null) 'fillColor': fillColorValue,
    'shapeTag': shapeTag,
  };

  factory NoteStroke.fromJson(Map<String, dynamic> json) {
    final String styleName = json['style'] as String? ?? 'solid';
    final LinePatternStyle parsedStyle = LinePatternStyle.values.firstWhere(
      (LinePatternStyle e) => e.name == styleName,
      orElse: () => LinePatternStyle.solid,
    );
    final String arrowName = json['arrow'] as String? ?? 'none';
    final LineArrowStyle parsedArrow = LineArrowStyle.values.firstWhere(
      (LineArrowStyle e) => e.name == arrowName,
      orElse: () => LineArrowStyle.none,
    );
    return NoteStroke(
      id: json['id'] as String,
      stampId: json['stampId'] as String?,
      layer: json['layer'] as String? ?? 'Ink',
      points: ((json['points'] as List<dynamic>?) ?? const <dynamic>[])
          .map((dynamic e) => InkPoint.fromJson(e as Map<String, dynamic>))
          .toList(),
      bezierSegments: ((json['beziers'] as List<dynamic>?) ?? const <dynamic>[])
          .map((dynamic e) => CubicSegment.fromJson(e as Map<String, dynamic>))
          .toList(),
      colorValue: json['color'] as int? ?? 0xFF1A3FA0,
      strokeWidth: (json['width'] as num?)?.toDouble() ?? 3.5,
      lineStyle: parsedStyle,
      arrowStyle: parsedArrow,
      isHighlighter: json['highlighter'] as bool? ?? false,
      pressureSensitive: json['pressure'] as bool? ?? false,
      fillColorValue: json['fillColor'] as int?,
      shapeTag: json['shapeTag'] as String?,
    );
  }
}

const typeAlignments = <TextAlign, String>{
  TextAlign.left: 'Left',
  TextAlign.center: 'Centre',
  TextAlign.right: 'Right',
};
TextAlign _readAlign(dynamic value) => typeAlignments.keys.firstWhere(
  (a) => a.name == value,
  orElse: () => TextAlign.left,
);
Alignment textAlignment(TextAlign value) => switch (value) {
  TextAlign.right => Alignment.centerRight,
  TextAlign.center => Alignment.center,
  _ => Alignment.centerLeft,
};

@immutable
class NoteTextBox {
  const NoteTextBox({
    required this.id,
    this.stampId,
    required this.rect,
    required this.text,
    this.isLatexMath = false,
    this.rotation = 0.0,
    this.textAlign = TextAlign.left,
    this.colorValue = 0xFF1E293B,
    this.backgroundColorValue = 0x00000000,
    this.borderColorValue = 0x00000000,
    this.fontSize = 18.0,
  });

  final String id;
  final String? stampId;
  final Rect rect;
  final String text;
  final bool isLatexMath;
  final double rotation;
  final TextAlign textAlign;
  final int colorValue;
  final int backgroundColorValue;
  final int borderColorValue;
  final double fontSize;

  Color get color => Color(colorValue);
  Color get backgroundColor => Color(backgroundColorValue);
  Color get borderColor => Color(borderColorValue);

  NoteTextBox copyWith({
    String? id,
    String? stampId,
    Rect? rect,
    String? text,
    bool? isLatexMath,
    double? rotation,
    TextAlign? textAlign,
    int? colorValue,
    int? backgroundColorValue,
    int? borderColorValue,
    double? fontSize,
  }) {
    return NoteTextBox(
      id: id ?? this.id,
      stampId: stampId ?? this.stampId,
      rect: rect ?? this.rect,
      text: text ?? this.text,
      isLatexMath: isLatexMath ?? this.isLatexMath,
      rotation: rotation ?? this.rotation,
      textAlign: textAlign ?? this.textAlign,
      colorValue: colorValue ?? this.colorValue,
      backgroundColorValue: backgroundColorValue ?? this.backgroundColorValue,
      borderColorValue: borderColorValue ?? this.borderColorValue,
      fontSize: fontSize ?? this.fontSize,
    );
  }

  NoteTextBox transformed(Matrix4 matrix) {
    // Translating an existing object must not apply resize limits.
    final offset = MatrixUtils.getAsTranslation(matrix);
    if (offset != null) return copyWith(rect: rect.shift(offset));
    final Offset center = Offset(
      matrix.storage[0] * rect.center.dx +
          matrix.storage[4] * rect.center.dy +
          matrix.storage[12],
      matrix.storage[1] * rect.center.dx +
          matrix.storage[5] * rect.center.dy +
          matrix.storage[13],
    );
    final double scaleX = Offset(matrix.storage[0], matrix.storage[1]).distance;
    final double scaleY = Offset(matrix.storage[4], matrix.storage[5]).distance;
    final double rotDelta = Offset(
      matrix.storage[0],
      matrix.storage[1],
    ).direction;
    final double textScale = (scaleX - scaleY).abs() < 1e-8 ? scaleX : 1;
    return copyWith(
      rect: Rect.fromCenter(
        center: center,
        width: rect.width * scaleX,
        height: rect.height * scaleY,
      ),
      rotation: rotation + rotDelta,
      fontSize: fontSize * textScale,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    if (stampId != null) 'stampId': stampId,
    'rect': <double>[rect.left, rect.top, rect.width, rect.height],
    'text': text,
    'isLatexMath': isLatexMath,
    'rotation': rotation,
    'align': textAlign.name,
    'color': colorValue,
    'bgColor': backgroundColorValue,
    'borderColor': borderColorValue,
    'fontSize': fontSize,
  };

  factory NoteTextBox.fromJson(Map<String, dynamic> json) {
    final List<dynamic> r = json['rect'] as List<dynamic>;
    return NoteTextBox(
      id: json['id'] as String,
      stampId: json['stampId'] as String?,
      rect: Rect.fromLTWH(
        (r[0] as num).toDouble(),
        (r[1] as num).toDouble(),
        (r[2] as num).toDouble(),
        (r[3] as num).toDouble(),
      ),
      text: json['text'] as String? ?? '',
      isLatexMath: json['isLatexMath'] as bool? ?? false,
      textAlign: _readAlign(json['align']),
      rotation: (json['rotation'] as num?)?.toDouble() ?? 0.0,
      colorValue: json['color'] as int? ?? 0xFF1E293B,
      backgroundColorValue: json['bgColor'] as int? ?? 0x00000000,
      borderColorValue: json['borderColor'] as int? ?? 0x00000000,
      fontSize: (json['fontSize'] as num?)?.toDouble() ?? 18.0,
    );
  }
}

@immutable
class NoteTable {
  const NoteTable({
    required this.id,
    required this.origin,
    required this.columnWidths,
    required this.rowHeights,
    required this.cells,
    this.rotation = 0.0,
    this.textAlign = TextAlign.left,
    this.borderColorValue = 0xFF334155,
    this.headerColorValue = 0,
    this.fontSize = 26,
    this.referenceCell,
    this.textColorValue = 0xFF0F172A,
  });

  final String id;
  final Offset origin;
  final List<double> columnWidths;
  final List<double> rowHeights;
  final List<List<String>> cells;
  final double rotation;
  final TextAlign textAlign;
  final int borderColorValue;
  final int headerColorValue;
  final double fontSize;
  // Remember a fixed baseline rather than multiplying the font on each
  // pointer event. A width-only shrink and restore must be reversible.
  final Size? referenceCell;
  Size get averageCell => Size(totalWidth / columns, totalHeight / rows);
  double get contentSize {
    final ref = referenceCell;
    if (ref == null || ref.isEmpty) return fontSize;
    final cell = averageCell;
    return (fontSize *
            math.min(cell.width / ref.width, cell.height / ref.height))
        .clamp(1.0, 512.0);
  }

  NoteTable resized(List<double> widths, List<double> heights) => copyWith(
    columnWidths: widths,
    rowHeights: heights,
    referenceCell: referenceCell ?? averageCell,
  );

  final int textColorValue;

  int get rows => rowHeights.length;
  int get columns => columnWidths.length;

  double get totalWidth =>
      columnWidths.fold(0.0, (double a, double b) => a + b);
  double get totalHeight => rowHeights.fold(0.0, (double a, double b) => a + b);

  Rect get bounds =>
      Rect.fromLTWH(origin.dx, origin.dy, totalWidth, totalHeight);

  NoteTable copyWith({
    String? id,
    Offset? origin,
    List<double>? columnWidths,
    List<double>? rowHeights,
    List<List<String>>? cells,
    double? rotation,
    TextAlign? textAlign,
    int? borderColorValue,
    int? headerColorValue,
    double? fontSize,
    Size? referenceCell,
    int? textColorValue,
  }) {
    return NoteTable(
      id: id ?? this.id,
      origin: origin ?? this.origin,
      columnWidths: columnWidths ?? this.columnWidths,
      rowHeights: rowHeights ?? this.rowHeights,
      cells: cells ?? this.cells,
      rotation: rotation ?? this.rotation,
      textAlign: textAlign ?? this.textAlign,
      borderColorValue: borderColorValue ?? this.borderColorValue,
      headerColorValue: headerColorValue ?? this.headerColorValue,
      fontSize: fontSize ?? this.fontSize,
      referenceCell: fontSize != null
          ? null
          : referenceCell ?? this.referenceCell,
      textColorValue: textColorValue ?? this.textColorValue,
    );
  }

  NoteTable transformed(Matrix4 matrix) {
    // Translating an existing object must not apply resize limits.
    final offset = MatrixUtils.getAsTranslation(matrix);
    if (offset != null) return copyWith(origin: origin + offset);
    final center = MatrixUtils.transformPoint(matrix, bounds.center);
    final sx = Offset(matrix.storage[0], matrix.storage[1]).distance;
    final sy = Offset(matrix.storage[4], matrix.storage[5]).distance;
    final widths = columnWidths.map((v) => v * sx).toList();
    final heights = rowHeights.map((v) => v * sy).toList();
    return copyWith(
      origin:
          center -
          Offset(
            widths.fold<double>(0, (s, x) => s + x) / 2,
            heights.fold<double>(0, (s, x) => s + x) / 2,
          ),
      columnWidths: widths,
      rowHeights: heights,
      referenceCell: referenceCell ?? averageCell,
      rotation:
          rotation + Offset(matrix.storage[0], matrix.storage[1]).direction,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'origin': <double>[origin.dx, origin.dy],
    'colWidths': columnWidths,
    'rowHeights': rowHeights,
    'cells': cells,
    'rotation': rotation,
    'align': textAlign.name,
    'borderColor': borderColorValue,
    'headerColor': headerColorValue,
    'fontSize': fontSize,
    if (referenceCell != null)
      'referenceCell': [referenceCell!.width, referenceCell!.height],
    'textColor': textColorValue,
  };

  factory NoteTable.fromJson(Map<String, dynamic> json) {
    final ref = json['referenceCell'];
    final List<dynamic> o = json['origin'] as List<dynamic>;
    return NoteTable(
      id: json['id'] as String,
      referenceCell:
          ref is List && ref.length == 2 && ref[0] is num && ref[1] is num
          ? Size((ref[0] as num).toDouble(), (ref[1] as num).toDouble())
          : null,
      origin: Offset((o[0] as num).toDouble(), (o[1] as num).toDouble()),
      columnWidths: (json['colWidths'] as List<dynamic>)
          .map((dynamic e) => (e as num).toDouble())
          .toList(),
      rowHeights: (json['rowHeights'] as List<dynamic>)
          .map((dynamic e) => (e as num).toDouble())
          .toList(),
      cells: (json['cells'] as List<dynamic>)
          .map(
            (dynamic row) => (row as List<dynamic>)
                .map((dynamic cell) => cell.toString())
                .toList(),
          )
          .toList(),
      textAlign: _readAlign(json['align']),
      rotation: (json['rotation'] as num?)?.toDouble() ?? 0.0,
      borderColorValue: json['borderColor'] as int? ?? 0xFF334155,
      headerColorValue: json['headerColor'] == 0xFFE2E8F0
          ? 0
          : json['headerColor'] as int? ?? 0,
      fontSize:
          (json['fontSize'] as num?)?.toDouble().clamp(10.0, 64.0) ?? 24.0,
      textColorValue: json['textColor'] as int? ?? 0xFF0F172A,
    );
  }
}

@immutable
class NotePage {
  static const layerNames = [
    'PDF / background',
    'Images',
    'Ink',
    'Teacher',
    'Answers',
    'Text',
    'Tables',
  ];
  final bool edgeToEdge;
  final bool brightInkOnDark;
  PaperInk get ink =>
      PaperInk.forPaper(backgroundColor, enabled: brightInkOnDark);
  PaperInk textInk(int fill) {
    if (fill == 0) return ink;
    return PaperInk.forPaper(
      Color.alphaBlend(Color(fill), backgroundColor),
      enabled: brightInkOnDark,
    );
  }

  final bool bookmarked;
  final Set<String> hidden, locked;
  final int quarterTurns;
  bool editable(String name) =>
      !hidden.contains(name) && !locked.contains(name);
  NotePage filtered({bool editableOnly = false}) {
    if (hidden.isEmpty && (!editableOnly || locked.isEmpty)) return this;
    bool show(String key) =>
        editableOnly ? editable(key) : !hidden.contains(key);
    return copyWith(
      clearAnnotationImage: !show('PDF / background'),
      strokes: strokes.where((s) => show(s.layer)).toList(),
      textBoxes: show('Text') ? textBoxes : [],
      images: show('Images') ? images : [],
      tables: show('Tables') ? tables : [],
    );
  }

  const NotePage({
    this.edgeToEdge = false,
    this.brightInkOnDark = true,
    this.bookmarked = false,
    this.hidden = const {},
    this.locked = const {},
    this.quarterTurns = 0,
    required this.id,
    required this.title,
    this.template = PageTemplateType.squareGrid,
    this.backgroundColorValue = 0xFFFFFDF7,
    this.gridSpacing = 32.0,
    this.pageSize = defaultPaperSize,
    this.strokes = const <NoteStroke>[],
    this.textBoxes = const <NoteTextBox>[],
    this.tables = const <NoteTable>[],
    this.images = const <NoteImageElement>[],
    this.annotationImageBase64,
  });

  final String id;
  final String title;
  final PageTemplateType template;
  final int backgroundColorValue;
  final double gridSpacing;
  final Size pageSize;
  final List<NoteStroke> strokes;
  final List<NoteTextBox> textBoxes;
  final List<NoteTable> tables;
  final List<NoteImageElement> images;
  final String? annotationImageBase64;

  Color get backgroundColor => Color(backgroundColorValue);

  /// Match the available aspect ratio without changing the drawing coordinates.
  /// Start from a stable size so alternating portrait and landscape cannot
  /// accumulate extra whitespace. Include hidden layers and rotated objects.
  Size sizeForFrame(Size available) {
    if (!edgeToEdge ||
        annotationImageBase64 != null ||
        available.isEmpty ||
        !available.isFinite) {
      return pageSize;
    }
    double scale = defaultPaperSize.longestSide / available.longestSide;
    void include(Rect box, [double angle = 0]) {
      if (angle != 0) {
        final c = math.cos(angle).abs();
        final s = math.sin(angle).abs();
        box = Rect.fromCenter(
          center: box.center,
          width: box.width * c + box.height * s,
          height: box.height * c + box.width * s,
        );
      }
      scale = math.max(
        scale,
        math.max(box.right / available.width, box.bottom / available.height),
      );
    }

    for (final stroke in strokes) {
      include(stroke.bounds);
    }
    for (final text in textBoxes) {
      include(text.rect, text.rotation);
    }
    for (final table in tables) {
      include(table.bounds, table.rotation);
    }
    for (final image in images) {
      include(image.rect, image.rotation);
    }
    final next = available * scale;
    // Fit the existing sheet normally if an extreme window aspect ratio
    // would exceed the same limit used for expandable paper.
    return next.longestSide <= 20000 ? next : pageSize;
  }

  NotePage copyWith({
    bool? edgeToEdge,
    bool? brightInkOnDark,
    bool? bookmarked,
    Set<String>? hidden,
    Set<String>? locked,
    int? quarterTurns,
    String? id,
    String? title,
    PageTemplateType? template,
    int? backgroundColorValue,
    double? gridSpacing,
    Size? pageSize,
    List<NoteStroke>? strokes,
    List<NoteTextBox>? textBoxes,
    List<NoteTable>? tables,
    List<NoteImageElement>? images,
    String? annotationImageBase64,
    bool clearAnnotationImage = false,
  }) {
    return NotePage(
      edgeToEdge: edgeToEdge ?? this.edgeToEdge,
      brightInkOnDark: brightInkOnDark ?? this.brightInkOnDark,
      bookmarked: bookmarked ?? this.bookmarked,
      hidden: hidden ?? this.hidden,
      locked: locked ?? this.locked,
      quarterTurns: quarterTurns ?? this.quarterTurns,
      id: id ?? this.id,
      title: title ?? this.title,
      template: template ?? this.template,
      backgroundColorValue: backgroundColorValue ?? this.backgroundColorValue,
      gridSpacing: gridSpacing ?? this.gridSpacing,
      pageSize: pageSize ?? this.pageSize,
      strokes: strokes ?? this.strokes,
      textBoxes: textBoxes ?? this.textBoxes,
      tables: tables ?? this.tables,
      images: images ?? this.images,
      annotationImageBase64: clearAnnotationImage
          ? null
          : (annotationImageBase64 ?? this.annotationImageBase64),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'title': title,
    'edgeToEdge': edgeToEdge,
    'brightInkOnDark': brightInkOnDark,
    'bookmarked': bookmarked,
    'hidden': hidden.toList(),
    'locked': locked.toList(),
    'quarterTurns': quarterTurns,
    'template': template.name,
    'bgColor': backgroundColorValue,
    'gridSpacing': gridSpacing,
    'pageSize': <double>[pageSize.width, pageSize.height],
    'strokes': strokes.map((NoteStroke s) => s.toJson()).toList(),
    'textBoxes': textBoxes.map((NoteTextBox t) => t.toJson()).toList(),
    'tables': tables.map((NoteTable tb) => tb.toJson()).toList(),
    'images': images.map((NoteImageElement im) => im.toJson()).toList(),
    'annotationImageBase64': annotationImageBase64,
  };

  factory NotePage.fromJson(Map<String, dynamic> json) {
    final String tplName = json['template'] as String? ?? 'squareGrid';
    final PageTemplateType tpl = PageTemplateType.values.firstWhere(
      (PageTemplateType e) => e.name == tplName,
      orElse: () => PageTemplateType.squareGrid,
    );
    final List<dynamic>? ps = json['pageSize'] as List<dynamic>?;
    // Before the frame preference existed, blank boards used one of these
    // two landscape defaults. Respect stored presets and imported backgrounds.
    final size = ps != null && ps.length == 2
        ? Size((ps[0] as num).toDouble(), (ps[1] as num).toDouble())
        : PageSizePreset.a4Landscape.size;
    final legacyBoard =
        size == defaultPaperSize || size == PageSizePreset.a4Landscape.size;
    return NotePage(
      id: json['id'] as String,
      title: json['title'] as String? ?? 'Page',
      edgeToEdge:
          json['annotationImageBase64'] == null &&
          (json['edgeToEdge'] as bool? ?? legacyBoard),
      brightInkOnDark: json['brightInkOnDark'] != false,
      bookmarked: json['bookmarked'] == true,
      hidden: (json['hidden'] as List? ?? []).whereType<String>().toSet(),
      locked: (json['locked'] as List? ?? []).whereType<String>().toSet(),
      quarterTurns: (json['quarterTurns'] as int? ?? 0) % 4,
      template: tpl,
      backgroundColorValue: json['bgColor'] as int? ?? 0xFFFFFDF7,
      gridSpacing: (json['gridSpacing'] as num?)?.toDouble() ?? 32.0,
      pageSize: size,
      strokes: ((json['strokes'] as List<dynamic>?) ?? const <dynamic>[])
          .map((dynamic e) => NoteStroke.fromJson(e as Map<String, dynamic>))
          .toList(),
      textBoxes: ((json['textBoxes'] as List<dynamic>?) ?? const <dynamic>[])
          .map((dynamic e) => NoteTextBox.fromJson(e as Map<String, dynamic>))
          .toList(),
      tables: ((json['tables'] as List<dynamic>?) ?? const <dynamic>[])
          .map((dynamic e) => NoteTable.fromJson(e as Map<String, dynamic>))
          .toList(),
      images: ((json['images'] as List<dynamic>?) ?? const <dynamic>[])
          .map(
            (dynamic e) => NoteImageElement.fromJson(e as Map<String, dynamic>),
          )
          .toList(),
      annotationImageBase64: json['annotationImageBase64'] as String?,
    );
  }
}

@immutable
class NotebookDocument {
  const NotebookDocument({
    required this.id,
    required this.title,
    required this.updatedAtIso,
    required this.pages,
    this.folderTag = 'General',
  });

  final String id;
  final String title;
  final String updatedAtIso;
  final List<NotePage> pages;
  final String folderTag;

  NotebookDocument copyWith({
    String? id,
    String? title,
    String? updatedAtIso,
    List<NotePage>? pages,
    String? folderTag,
  }) {
    return NotebookDocument(
      id: id ?? this.id,
      title: title ?? this.title,
      updatedAtIso: updatedAtIso ?? this.updatedAtIso,
      pages: pages ?? this.pages,
      folderTag: folderTag ?? this.folderTag,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'title': title,
    'updatedAt': updatedAtIso,
    'folderTag': folderTag,
    'pages': pages.map((NotePage p) => p.toJson()).toList(),
  };

  factory NotebookDocument.fromJson(Map<String, dynamic> json) {
    return NotebookDocument(
      id: json['id'] as String,
      title: json['title'] as String? ?? 'Target Note',
      updatedAtIso:
          json['updatedAt'] as String? ?? DateTime.now().toIso8601String(),
      folderTag: json['folderTag'] as String? ?? 'General',
      pages: ((json['pages'] as List<dynamic>?) ?? const <dynamic>[])
          .map((dynamic e) => NotePage.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

/// Reusable saved math diagram / symbol stamp.
@immutable
class NoteStampItem {
  const NoteStampItem({
    required this.id,
    required this.name,
    this.strokes = const <NoteStroke>[],
    this.textBoxes = const <NoteTextBox>[],
  });

  final String id;
  final String name;
  final List<NoteStroke> strokes;
  final List<NoteTextBox> textBoxes;

  Rect get bounds {
    final boxes = [
      for (final stroke in strokes) stroke.bounds,
      for (final t in textBoxes) t.rect,
    ];
    return boxes.isEmpty
        ? Rect.zero
        : boxes.reduce((a, b) => a.expandToInclude(b));
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    'strokes': strokes.map((NoteStroke s) => s.toJson()).toList(),
    'textBoxes': textBoxes.map((NoteTextBox t) => t.toJson()).toList(),
  };

  factory NoteStampItem.fromJson(Map<String, dynamic> json) {
    return NoteStampItem(
      id: json['id'] as String,
      name: json['name'] as String? ?? 'Stamp',
      strokes: ((json['strokes'] as List<dynamic>?) ?? const <dynamic>[])
          .map((dynamic e) => NoteStroke.fromJson(e as Map<String, dynamic>))
          .toList(),
      textBoxes: ((json['textBoxes'] as List<dynamic>?) ?? const <dynamic>[])
          .map((dynamic e) => NoteTextBox.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}
