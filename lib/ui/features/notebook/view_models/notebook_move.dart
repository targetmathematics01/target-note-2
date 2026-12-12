part of 'notebook_view_model.dart';

/// Direct picking follows the visible canvas order. The original page stays
/// unchanged until the drag ends, so cancellation never creates undo entries.
extension NotebookMove on NotebookViewModel {
  void _beginMove(Offset point) {
    final page = currentPage.filtered(editableOnly: true);
    clearSelection(notify: false);
    _moveStart = point;
    final tolerance = 8 * handleScale;

    bool inside(Rect r, double rotation) {
      final d = point - r.center;
      final local =
          r.center + Offset.fromDirection(d.direction - rotation, d.distance);
      return r.contains(local);
    }

    void group(String id) {
      final strokes = currentPage.strokes.where((s) => s.stampId == id);
      final labels = currentPage.textBoxes.where((t) => t.stampId == id);
      // Never split a diagram by dragging only its unlocked part.
      if (strokes.any((s) => !currentPage.editable(s.layer)) ||
          (labels.isNotEmpty && !currentPage.editable('Text'))) {
        return;
      }
      _selectedStrokeIds = {for (final s in strokes) s.id};
      _selectedLassoTextIds = {for (final t in labels) t.id};
    }

    void pick() {
      for (final t in page.textBoxes.reversed) {
        if (!inside(t.rect, t.rotation)) continue;
        if (t.stampId != null) return group(t.stampId!);
        _selectedLassoTextIds = {t.id};
        return;
      }
      for (final t in page.tables.reversed) {
        if (!inside(t.bounds, t.rotation)) continue;
        _selectedLassoTableIds = {t.id};
        return;
      }

      final boxes = <String, Rect>{};
      for (final highlighter in [false, true]) {
        for (final s in page.strokes.reversed) {
          if (s.isHighlighter != highlighter) continue;
          final id = s.stampId;
          if (id != null) {
            boxes[id] = boxes[id]?.expandToInclude(s.bounds) ?? s.bounds;
          }
          if (!ShapeHandle.touches(s, point, tolerance, includeInk: true)) {
            continue;
          }
          if (id != null) return group(id);
          _selectedStrokeIds = {s.id};
          return;
        }
      }
      // Also pick a wireframe by its empty interior.
      for (final entry in boxes.entries) {
        if (entry.value.contains(point)) return group(entry.key);
      }
      for (final image in page.images.reversed) {
        if (!image.locked && inside(image.rect, image.rotation)) {
          _selectedLassoImageIds = {image.id};
          return;
        }
      }
    }

    pick();
    _guides = null;
    _guideTargets = null;
    if (hasLassoSelection && alignObjects) {
      final visible = currentPage.filtered();
      Rect bounds(Rect r, double a) => a == 0
          ? r
          : MatrixUtils.transformRect(
              LassoEngine.rotationMatrix(r.center, a),
              r,
            );
      _guideTargets =
          AlignmentGuides(lassoSelectionBounds.deflate(8), visible.pageSize, [
            for (final t in visible.textBoxes)
              if (!_selectedLassoTextIds.contains(t.id))
                bounds(t.rect, t.rotation),
            for (final i in visible.images)
              if (!_selectedLassoImageIds.contains(i.id))
                bounds(i.rect, i.rotation),
            for (final t in visible.tables)
              if (!_selectedLassoTableIds.contains(t.id))
                bounds(t.bounds, t.rotation),
            for (final s in visible.strokes)
              if (s.shapeTag != null && !_selectedStrokeIds.contains(s.id))
                s.bounds,
          ]);
    }
    _notify();
  }

  void _previewMove(Offset point) {
    if (_moveStart == null || !hasLassoSelection) return;
    final delta = point - _moveStart!;
    _guides = null;
    if (delta.distance <= 2 * handleScale) {
      previewLassoTransform(null);
      return;
    }
    final snap = alignObjects && !HardwareKeyboard.instance.isAltPressed
        ? _guideTargets?.align(delta, 1.5 * handleScale)
        : null;
    if (snap != null) _guides = (x: snap.x, y: snap.y);
    previewLassoTransform(LassoEngine.translationMatrix(snap?.delta ?? delta));
  }

  void _endMove() {
    final matrix = _selectionPreviewMatrix;
    _moveStart = null;
    _guideTargets = null;
    _guides = null;
    if (matrix != null && hasLassoSelection) {
      commitLassoTransform(matrix);
    } else {
      _notify();
    }
  }
}
