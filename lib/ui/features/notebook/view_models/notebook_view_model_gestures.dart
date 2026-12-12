part of 'notebook_view_model.dart';

extension NotebookViewModelGestures on NotebookViewModel {
  Offset _applyGeometryEdgeSnap(Offset rawPoint) {
    if (!_straightRuler.visible &&
        !_protractor.visible &&
        !_setSquare45.visible &&
        !_setSquare3060.visible) {
      return rawPoint;
    }
    final ({Offset point, int? edgeId}) snapped = GeometryEdgeSnapper.snapPoint(
      rawPoint,
      protractor: _protractor,
      setSquare45: _setSquare45,
      setSquare3060: _setSquare3060,
      straightRuler: _straightRuler,
      lockedEdgeId: _lockedSnapEdgeId,
    );
    _lockedSnapEdgeId = snapped.edgeId ?? _lockedSnapEdgeId;
    return snapped.point;
  }

  int? _closedShapeFillFor(String shapeName) {
    if (!_shapeFillEnabled) return null;
    const Set<String> closedShapes = <String>{
      'circle',
      'ellipse',
      'triangle',
      'rectangle',
      'quadrilateral',
    };
    if (!closedShapes.contains(shapeName)) return null;
    return Color(_inkColorValue).withValues(alpha: 0.16).toARGB32();
  }

  void onCanvasPointerDown(
    int pointerId,
    Offset localPos,
    double pressure, {
    int? pageIndex,
  }) {
    if (_activePointerId != null) return;
    if (pageIndex != null && pageIndex != currentPageIndex) {
      _currentPageIndex = pageIndex.clamp(0, _document.pages.length - 1);
      unawaited(_syncCurrentPageAnnotation());
      clearSelection(notify: false);
    }
    if (_activeTool == ActiveTool.pan || _isSpacePanPressed) return;
    final layer = switch (_activeTool) {
      ActiveTool.text => 'Text',
      ActiveTool.image => 'Images',
      ActiveTool.table => 'Tables',
      ActiveTool.laser ||
      ActiveTool.lasso ||
      ActiveTool.eraser ||
      ActiveTool.move => null,
      _ => inkLayer,
    };
    if (layer != null &&
        !(usingShapes && shapeTool == DrawingShape.edit) &&
        !allowLayer(layer)) {
      return;
    }

    if (_activeTool == ActiveTool.text) {
      insertTextBoxAt(localPos);
      return;
    }
    if (_activeTool == ActiveTool.table) {
      insertTableAt(localPos);
      return;
    }
    if (_activeTool == ActiveTool.axes) {
      insertAxesAt(localPos);
      return;
    }
    if (_activeTool == ActiveTool.image) {
      unawaited(pickAndInsertImage(at: localPos));
      return;
    }

    _activePointerId = pointerId;
    _lockedSnapEdgeId = null;
    _strokeSnappedByHold = false;
    _holdSnapTimer?.cancel();

    if (_activeTool == ActiveTool.move) {
      _beginMove(localPos);
      return;
    }

    if (_shapeGesture) {
      _beginShape(localPos);
      return;
    }

    if (_activeTool == ActiveTool.laser) {
      laser.start(localPos, _laserColorValue);
      _notify();
      return;
    }

    if (_activeTool == ActiveTool.eraser) {
      _eraserPushedUndo = false;
      _lastEraserPoint = localPos;
      _eraserCursor = localPos;
      _eraseSegment(localPos, localPos);
      _notify();
      return;
    }

    if (_activeTool == ActiveTool.lasso) {
      _selectedStrokeIds = const <String>{};
      _selectedLassoTextIds = const <String>{};
      _selectedLassoImageIds = const <String>{};
      _selectedLassoTableIds = const <String>{};
      _selectionPreviewMatrix = null;
      _lassoPolygon = <Offset>[localPos];
      _notify();
      return;
    }

    final Offset pt =
        (_activeTool == ActiveTool.pen ||
            _activeTool == ActiveTool.highlighter ||
            _activeTool == ActiveTool.line)
        ? _applyGeometryEdgeSnap(localPos)
        : localPos;

    final InkPoint startPt = InkPoint(x: pt.dx, y: pt.dy, pressure: pressure);
    _rawGesturePoints = <InkPoint>[startPt];
    final bool isHi = _activeTool == ActiveTool.highlighter;
    final LineArrowStyle arrow =
        (_activeTool == ActiveTool.line || _activeTool == ActiveTool.curve)
        ? _lineArrowStyle
        : LineArrowStyle.none;
    final bool usePressure =
        _activeTool == ActiveTool.pen &&
        _penTipStyle == PenTipStyle.fountainPressure;
    _activeStroke = NoteStroke(
      layer: inkLayer,
      id: _uuid.v4(),
      points: <InkPoint>[startPt],
      colorValue: isHi ? _highlighterColorValue : _inkColorValue,
      strokeWidth: isHi
          ? HighlighterEngine.markerWidth(_strokeWeight)
          : _strokeWeight.width,
      lineStyle: isHi ? LinePatternStyle.solid : _linePatternStyle,
      arrowStyle: arrow,
      isHighlighter: isHi,
      pressureSensitive: usePressure,
    );
    _notify();
  }

  void onCanvasPointerMove(int pointerId, Offset localPos, double pressure) {
    if (_activePointerId != pointerId) return;

    if (_activeTool == ActiveTool.move) {
      _previewMove(localPos);
      return;
    }

    if (_shapeGesture) {
      _moveShape(localPos);
      return;
    }

    if (_activeTool == ActiveTool.laser) {
      laser.extend(localPos);
      return;
    }

    if (_activeTool == ActiveTool.eraser) {
      final Offset from = _lastEraserPoint ?? localPos;
      _lastEraserPoint = localPos;
      _eraserCursor = localPos;
      _eraseSegment(from, localPos);
      _notify();
      return;
    }

    if (_activeTool == ActiveTool.lasso) {
      if (_lassoPolygon.isEmpty ||
          (_lassoPolygon.last - localPos).distance >= 3.0) {
        _lassoPolygon = <Offset>[..._lassoPolygon, localPos];
        _notify();
      }
      return;
    }

    final NoteStroke? live = _activeStroke;
    if (live == null || _strokeSnappedByHold) return;

    final Offset pt =
        (_activeTool == ActiveTool.pen ||
            _activeTool == ActiveTool.highlighter ||
            _activeTool == ActiveTool.line)
        ? _applyGeometryEdgeSnap(localPos)
        : localPos;

    final InkPoint nextPt = InkPoint(x: pt.dx, y: pt.dy, pressure: pressure);
    if (_rawGesturePoints.isNotEmpty &&
        (_rawGesturePoints.last.offset - pt).distance < 1.2) {
      return;
    }
    _rawGesturePoints.add(nextPt);

    if (_activeTool == ActiveTool.line) {
      final InkPoint a = _rawGesturePoints.first;
      final Offset snappedEnd = _snapLineEndpoint(a.offset, pt);
      _activeStroke = live.copyWith(
        points: <InkPoint>[
          a,
          InkPoint(x: snappedEnd.dx, y: snappedEnd.dy, pressure: pressure),
        ],
        shapeTag: 'line',
      );
    } else if (_activeTool == ActiveTool.highlighter &&
        _highlighterMode == HighlighterMode.straight) {
      _activeStroke = live.copyWith(
        points: HighlighterEngine.straightPreview(_rawGesturePoints),
      );
    } else {
      _activeStroke = live.copyWith(
        points: List<InkPoint>.from(_rawGesturePoints),
      );
      if (_activeTool == ActiveTool.pen &&
          _drawAndHoldEnabled &&
          _lockedSnapEdgeId == null) {
        _restartHoldSnapTimer();
      }
    }
    _notify();
  }

  void _restartHoldSnapTimer() {
    _holdSnapTimer?.cancel();
    _holdSnapTimer = Timer(const Duration(milliseconds: 380), () {
      final NoteStroke? live = _activeStroke;
      if (live == null || _rawGesturePoints.length < 6) return;
      final RecognizedShapeResult? rec = AutoShapeRecognizer.recognize(
        _rawGesturePoints,
      );
      if (rec != null) {
        _strokeSnappedByHold = true;
        _activeStroke = live.copyWith(
          points: rec.points,
          bezierSegments: rec.bezierSegments,
          shapeTag: rec.shapeName,
          pressureSensitive: false,
          fillColorValue: _closedShapeFillFor(rec.shapeName),
        );
        _statusMessage = 'Snapped to ${rec.shapeName}';
        _notify();
      }
    });
  }

  Offset _snapLineEndpoint(Offset a, Offset b) {
    final double dx = b.dx - a.dx;
    final double dy = b.dy - a.dy;
    final double len = math.sqrt(dx * dx + dy * dy);
    if (len < 6.0) return b;
    final double angle = math.atan2(dy, dx);
    const double step = math.pi / 12; // 15° snap within 4°
    final double nearest = (angle / step).roundToDouble() * step;
    if ((angle - nearest).abs() < 4.0 * math.pi / 180.0) {
      return Offset(
        a.dx + math.cos(nearest) * len,
        a.dy + math.sin(nearest) * len,
      );
    }
    return b;
  }

  void onCanvasPointerUp(int pointerId) {
    if (_activePointerId != pointerId) return;
    _holdSnapTimer?.cancel();
    _activePointerId = null;
    _lockedSnapEdgeId = null;

    if (_activeTool == ActiveTool.move) {
      _endMove();
      return;
    }

    if (_shapeGesture) {
      _endShape();
      return;
    }

    if (_activeTool == ActiveTool.laser) {
      laser.release();
      _notify();
      return;
    }

    if (_activeTool == ActiveTool.eraser) {
      _eraserCursor = null;
      _lastEraserPoint = null;
      _eraserPushedUndo = false;
      _notify();
      return;
    }

    if (_activeTool == ActiveTool.lasso) {
      if (_lassoPolygon.length >= 3) {
        final NotePage p = currentPage.filtered(editableOnly: true);
        _selectedStrokeIds = LassoEngine.findStrokesInPolygon(
          p.strokes,
          _lassoPolygon,
        );
        _selectedLassoTextIds = LassoEngine.findRectsInPolygon<NoteTextBox>(
          p.textBoxes,
          _lassoPolygon,
          idOf: (NoteTextBox t) => t.id,
          rectOf: (NoteTextBox t) => t.rect,
        );
        // Exclude locked diagrams so writing/lassoing on top of locked figures never moves them!
        _selectedLassoImageIds =
            LassoEngine.findRectsInPolygon<NoteImageElement>(
              p.images.where((NoteImageElement im) => !im.locked).toList(),
              _lassoPolygon,
              idOf: (NoteImageElement im) => im.id,
              rectOf: (NoteImageElement im) => im.rect,
            );
        _selectedLassoTableIds = LassoEngine.findRectsInPolygon<NoteTable>(
          p.tables,
          _lassoPolygon,
          idOf: (NoteTable tb) => tb.id,
          rectOf: (NoteTable tb) => tb.bounds,
        );
      }
      _lassoPolygon = const <Offset>[];
      _notify();
      return;
    }

    NoteStroke? finalized = _activeStroke;
    _activeStroke = null;
    if (finalized == null) {
      _notify();
      return;
    }

    if (!_strokeSnappedByHold) {
      if (_activeTool == ActiveTool.curve && _rawGesturePoints.length >= 2) {
        final List<CubicSegment> fitted = TraceCurveFitter.fitTrace(
          _rawGesturePoints,
        );
        finalized = finalized.copyWith(
          bezierSegments: fitted,
          shapeTag: 'trace-curve',
        );
      } else if ((_activeTool == ActiveTool.autoShape || usingShapes) &&
          _rawGesturePoints.length >= 2) {
        final RecognizedShapeResult? rec = AutoShapeRecognizer.recognize(
          _rawGesturePoints,
        );
        if (rec != null) {
          finalized = finalized.copyWith(
            points: rec.points,
            bezierSegments: rec.bezierSegments,
            shapeTag: rec.shapeName,
            fillColorValue: _closedShapeFillFor(rec.shapeName),
          );
        } else {
          finalized = finalized.copyWith(
            bezierSegments: TraceCurveFitter.fitTrace(_rawGesturePoints),
            shapeTag: 'smooth-curve',
          );
        }
      } else if (_activeTool == ActiveTool.highlighter) {
        finalized = HighlighterEngine.finalize(finalized, _highlighterMode);
      }
    }

    _rawGesturePoints = <InkPoint>[];
    _commitStroke(finalized);
  }

  void _commitStroke(NoteStroke finalized) {
    final size = currentPage.pageSize;
    Size? larger;
    if (expandPaper && currentPage.annotationImageBase64 == null) {
      final b = finalized.bounds;
      larger = Size(
        b.right >= size.width - 50
            ? math.min(20000.0, size.width + 600)
            : size.width,
        b.bottom >= size.height - 50
            ? math.min(20000.0, size.height + 600)
            : size.height,
      );
    }
    _replaceCurrentPage(
      currentPage.copyWith(
        strokes: <NoteStroke>[...currentPage.strokes, finalized],
        pageSize: larger,
      ),
      recordUndo: true,
    );
  }

  void onCanvasPointerCancel(int pointerId) {
    if (_activePointerId != pointerId) return;
    cancelActiveCanvasGesture();
  }

  /// Cancels any active single-finger drawing stroke immediately (e.g. when a 2nd
  /// finger touches down for two-finger pinch-to-zoom / pan).
  void cancelActiveCanvasGesture() {
    if (_activePointerId == null && _activeStroke == null) return;
    if (_activeTool == ActiveTool.move) {
      _activePointerId = null;
      _moveStart = null;
      previewLassoTransform(null);
      return;
    }

    if (_shapeGesture) {
      _shape.cancelKnot();
      _shape.endDrag();
      _activePointerId = null;
      _previewSpline();
      _notify();
      return;
    }
    _holdSnapTimer?.cancel();
    _activePointerId = null;
    _lockedSnapEdgeId = null;
    _activeStroke = null;
    laser.cancel();
    _eraserCursor = null;
    _lassoPolygon = const <Offset>[];
    _rawGesturePoints = <InkPoint>[];
    _notify();
  }

  void _eraseSegment(Offset from, Offset to) {
    final List<NoteStroke> current = currentPage.strokes;
    if (current.isEmpty) return;

    final List<NoteStroke> targetStrokes = <NoteStroke>[];
    final List<NoteStroke> protectedStrokes = <NoteStroke>[];
    for (final NoteStroke s in current) {
      if (currentPage.editable(s.layer) &&
          HighlighterEngine.isEraseTarget(
            s,
            highlighterOnly: _eraserHighlighterOnly,
          )) {
        targetStrokes.add(s);
      } else {
        protectedStrokes.add(s);
      }
    }
    if (targetStrokes.isEmpty) return;

    final List<NoteStroke> remaining = EraserEngine.eraseSweep(
      strokes: targetStrokes,
      from: from,
      to: to,
      radius: _eraserRadius,
      mode: _eraserMode,
      nextId: () => _uuid.v4(),
    );

    if (remaining.length != targetStrokes.length ||
        !_sameStrokeList(remaining, targetStrokes)) {
      if (!_eraserPushedUndo) {
        _pushUndoSnapshot();
        _eraserPushedUndo = true;
      }
      _replaceCurrentPage(
        currentPage.copyWith(
          strokes: <NoteStroke>[...protectedStrokes, ...remaining],
        ),
        recordUndo: false,
      );
    }
  }

  bool _sameStrokeList(List<NoteStroke> a, List<NoteStroke> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (!identical(a[i], b[i])) {
        return false;
      }
    }
    return true;
  }
}
