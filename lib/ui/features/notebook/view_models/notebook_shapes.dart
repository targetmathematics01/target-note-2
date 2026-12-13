part of 'notebook_view_model.dart';

class _ShapeSession {
  DrawingShape tool = DrawingShape.rectangle;
  int sides = 6;
  int degrees = 90;
  final knots = <SplineKnot>[];
  Offset? down;
  NoteStroke? base;
  String? selectedId;
  ShapeHandle? handle;
  NoteStroke? preview;
  int? knotIndex;
  SplineKnot? previousKnot;
  // -1 is the incoming arm, +1 the outgoing arm, 0 a direct anchor drag.
  double arm = 0;
  bool bent = false;
  Offset? guide;

  void cancelKnot() {
    final i = knotIndex;
    if (i == null) return;
    if (previousKnot == null) {
      knots.removeAt(i);
    } else {
      knots[i] = previousKnot!;
    }
  }

  void endDrag() {
    down = null;
    base = null;
    handle = null;
    preview = null;
    knotIndex = null;
    previousKnot = null;
    arm = 0;
    bent = false;
    guide = null;
  }

  void reset() {
    endDrag();
    knots.clear();
    selectedId = null;
  }
}

extension NotebookShapes on NotebookViewModel {
  DrawingShape get shapeTool => _shape.tool;
  int get polygonSides => _shape.sides;
  int get sweepDegrees => _shape.degrees;
  int get splineCount => _shape.knots.length;
  List<SplineKnot> get splineKnots => List.unmodifiable(_shape.knots);
  Offset? get splineGuide => _shape.guide;
  ShapeHandle? get editingHandle => _shape.handle;
  bool get usingShapes => _activeTool == ActiveTool.shapes;
  bool get _shapeGesture => usingShapes && shapeTool != DrawingShape.auto;
  double get handleScale => 1 / _zoomScale.clamp(.08, 4.0);
  NoteStroke? get editPreview => _shape.preview;
  NoteStroke? get editedShape {
    if (!usingShapes || _shape.selectedId == null) return null;
    return _shape.preview ??
        currentPage.strokes
            .where(
              (s) => s.id == _shape.selectedId && currentPage.editable(s.layer),
            )
            .firstOrNull;
  }

  bool get canFillShape {
    if (shapeTool == DrawingShape.edit) {
      final s = editedShape;
      return s != null &&
          s.points.length > 2 &&
          (s.points.first.offset - s.points.last.offset).distance < .01;
    }
    return shapeTool.closed ||
        shapeTool == DrawingShape.spline ||
        shapeTool == DrawingShape.auto;
  }

  bool _finishBeforeToolChange() {
    if (splineCount < 2) return true;
    if (isDrawing) return false;
    finishSpline();
    return splineCount == 0;
  }

  void setShapeTool(DrawingShape kind) {
    if (!_finishBeforeToolChange()) return;
    _shape.tool = kind;
    setActiveTool(ActiveTool.shapes);
  }

  void setPolygonSides(int n) {
    _shape.sides = n.clamp(3, 24);
    _notify();
  }

  void setSweepDegrees(int n) {
    _shape.degrees = n.clamp(1, 359);
    _notify();
  }

  void _resetShapeSession() {
    if (usingShapes) {
      _activePointerId = null;
      _activeStroke = null;
      _rawGesturePoints = [];
    }
    _shape.reset();
  }

  NoteStroke _newShape() => NoteStroke(
    id: _uuid.v4(),
    layer: inkLayer,
    points: [],
    colorValue: _inkColorValue,
    strokeWidth: _strokeWeight.width,
    lineStyle: _linePatternStyle,
    fillColorValue: _shapeFillEnabled && canFillShape
        ? Color(_inkColorValue).withValues(alpha: .16).toARGB32()
        : null,
  );

  // Pick the nearest handle or its tangent line. A drag along the line
  // changes the existing handle by the pointer delta without a position jump.
  ({int index, double side})? _tangentAt(Offset point) {
    ({int index, double side})? hit;
    double best = double.infinity;
    for (final (index, knot) in _shape.knots.indexed) {
      final v = knot.tangent;
      if (v == null || v.distanceSquared < .001) continue;
      final d = point - knot.point;
      final t = ((d.dx * v.dx + d.dy * v.dy) / v.distanceSquared).clamp(
        -1.0,
        1.0,
      );
      final distance = (d - v * t).distance;
      final side = t.sign;
      final tip = (d - v * side).distance;
      final score = tip <= 11 * handleScale ? tip - 12 * handleScale : distance;
      if (side != 0 && score <= 6 * handleScale && score < best) {
        hit = (index: index, side: side);
        best = score;
      }
    }
    return hit;
  }

  void _beginShape(Offset point) {
    _shape.down = point;
    if (shapeTool == DrawingShape.edit) {
      _beginEdit(point);
    } else if (shapeTool == DrawingShape.spline) {
      final knots = _shape.knots;
      // Resolve a tap only on release. A press followed by a drag on
      // the first or last point changes its tangent instead of finishing.
      _shape.guide = null;
      final hit = knots.indexWhere(
        (k) => (point - k.point).distance <= 11 * handleScale,
      );
      final arm = hit < 0 ? _tangentAt(point) : null;
      if (arm != null) {
        _shape.knotIndex = arm.index;
        _shape.previousKnot = knots[arm.index];
        _shape.arm = arm.side;
      } else if (hit < 0) {
        _shape.knotIndex = knots.length;
        knots.add((point: point, tangent: null));
      } else {
        _shape.knotIndex = hit;
        _shape.previousKnot = knots[hit];
      }
      _previewSpline();
    } else {
      _shape.base = _newShape();
    }
    _notify();
  }

  void _moveShape(Offset point) {
    final a = _shape.down;
    if (a == null) return;
    final shift = HardwareKeyboard.instance.isShiftPressed;
    if (shapeTool == DrawingShape.edit) {
      final h = _shape.handle;
      if (h == null || _shape.base == null) return;
      _shape.preview = (point - a).distance < .01
          ? null
          : h.apply(
              _shape.base!,
              a,
              point,
              handleScale,
              constrain: shift,
              linkTangents: !HardwareKeyboard.instance.isAltPressed,
            );
    } else if (shapeTool == DrawingShape.spline) {
      final index = _shape.knotIndex;
      if (index == null) return;
      final anchor = _shape.knots[index].point;
      if ((point - a).distance > 2 * handleScale) _shape.bent = true;
      if (!_shape.bent) return;
      var delta = _shape.arm == 0
          ? point - anchor
          : _shape.previousKnot!.tangent! + (point - a) * _shape.arm;
      if (shift) {
        const step = math.pi / 4;
        delta = Offset.fromDirection(
          (delta.direction / step).round() * step,
          delta.distance,
        );
      }
      _shape.knots[index] = (
        point: anchor,
        tangent: delta.distance > 2 * handleScale ? delta : null,
      );
      _previewSpline();
    } else {
      final b = shapeTool.linear && !shift
          ? _snapLineEndpoint(a, point)
          : point;
      _activeStroke = ShapeBuilder.drag(
        _shape.base!,
        shapeTool,
        a,
        b,
        constrain: shift,
        sides: polygonSides,
        degrees: sweepDegrees,
      );
    }
    _notify();
  }

  void _endShape() {
    if (shapeTool == DrawingShape.spline) {
      final tap =
          _shape.previousKnot != null && _shape.arm == 0 && !_shape.bent;
      final index = _shape.knotIndex;
      _shape.endDrag();
      if (tap && index == 0 && splineCount >= 3) {
        finishSpline(closed: true);
        return;
      }
      if (tap && index == splineCount - 1 && splineCount >= 2) {
        finishSpline();
        return;
      }
      _previewSpline();
      _notify();
      return;
    }
    final edit = _shape.preview;
    final stroke = _activeStroke;
    _activeStroke = null;
    _shape.endDrag();
    if (edit != null) {
      _replaceShape(edit);
    } else if (stroke != null && currentPage.editable(stroke.layer)) {
      _commitStroke(stroke);
    } else {
      _notify();
    }
  }

  void _previewSpline() {
    _activeStroke = _shape.knots.isEmpty
        ? null
        : ShapeBuilder.spline(_newShape(), _shape.knots);
  }

  void hoverSpline(Offset? point) {
    if (!usingShapes || splineCount == 0 || _activePointerId != null) return;
    // A hover is a guide only. It must not change existing Bézier segments.
    final end =
        point == null ||
            _shape.knots.any(
              (k) => (point - k.point).distance <= 11 * handleScale,
            ) ||
            _tangentAt(point) != null
        ? null
        : point;
    if (_shape.guide == end) return;
    _shape.guide = end;
    _notify();
  }

  void finishSpline({bool closed = false}) {
    if (splineCount < (closed ? 3 : 2) || !allowLayer(inkLayer)) return;
    final stroke = ShapeBuilder.spline(
      _newShape(),
      _shape.knots,
      closed: closed,
    );
    _resetShapeSession();
    _commitStroke(stroke);
  }

  void removeSplinePoint() {
    if (splineCount == 0) return;
    _activePointerId = null;
    _shape.endDrag();
    _shape.knots.removeLast();
    _previewSpline();
    _notify();
  }

  void _beginEdit(Offset p) {
    NoteStroke? selected = editedShape;
    ShapeHandle? handle;
    var distance = 11 * handleScale;
    if (selected != null) {
      for (final h in ShapeHandle.forStroke(
        selected,
        handleScale,
        currentPage.pageSize,
      )) {
        final d = (p - h.position).distance;
        if (d <= distance) {
          handle = h;
          distance = d;
        }
      }
    }
    if (handle == null) {
      selected = currentPage.strokes.reversed
          .where(
            (s) =>
                currentPage.editable(s.layer) &&
                ShapeHandle.touches(s, p, 8 * handleScale),
          )
          .firstOrNull;
      if (selected != null) handle = ShapeHandle(HandleKind.move, p);
    }
    _shape.selectedId = selected?.id;
    _shape.base = selected;
    _shape.handle = handle;
    if (selected != null) {
      _inkColorValue = selected.colorValue;
      _linePatternStyle = selected.lineStyle;
      _shapeFillEnabled = selected.fillColorValue != null;
      _strokeWeight = StrokeWeightPreset.values.reduce(
        (a, b) =>
            (a.width - selected!.strokeWidth).abs() <
                (b.width - selected.strokeWidth).abs()
            ? a
            : b,
      );
    }
  }

  void _replaceShape(NoteStroke s) {
    if (!currentPage.editable(s.layer) ||
        !currentPage.strokes.any((x) => x.id == s.id)) {
      return;
    }
    _replaceCurrentPage(
      currentPage.copyWith(
        strokes: [
          for (final old in currentPage.strokes) old.id == s.id ? s : old,
        ],
      ),
      recordUndo: true,
    );
  }

  void _updateShapeStyle({bool weight = false}) {
    if (splineCount > 0) _previewSpline();
    final selected = editedShape;
    if (selected == null) {
      _notify();
      return;
    }
    final fill = _shapeFillEnabled && canFillShape;
    _replaceShape(
      selected.copyWith(
        colorValue: _inkColorValue,
        lineStyle: _linePatternStyle,
        strokeWidth: weight ? _strokeWeight.width : null,
        clearFillColor: !fill,
        fillColorValue: fill
            ? Color(_inkColorValue).withValues(alpha: .16).toARGB32()
            : null,
      ),
    );
  }

  void deleteShape() {
    final s = editedShape;
    if (s == null) return;
    _resetShapeSession();
    _replaceCurrentPage(
      currentPage.copyWith(
        strokes: currentPage.strokes.where((x) => x.id != s.id).toList(),
      ),
      recordUndo: true,
    );
  }
}
