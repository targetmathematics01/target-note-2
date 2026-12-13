part of 'notebook_view_model.dart';

enum ZoomActionType { setScale, fitWidth, fitPage }

@immutable
class ZoomRequest {
  const ZoomRequest({
    required this.revision,
    required this.type,
    this.targetScale = 1.0,
  });

  final int revision;
  final ZoomActionType type;
  final double targetScale;
}

@immutable
class NoteClipboardData {
  const NoteClipboardData({
    this.strokes = const <NoteStroke>[],
    this.textBoxes = const <NoteTextBox>[],
    this.images = const <NoteImageElement>[],
    this.tables = const <NoteTable>[],
  });

  final List<NoteStroke> strokes;
  final List<NoteTextBox> textBoxes;
  final List<NoteImageElement> images;
  final List<NoteTable> tables;

  bool get isEmpty =>
      strokes.isEmpty && textBoxes.isEmpty && images.isEmpty && tables.isEmpty;
}

extension NotebookViewModelElements on NotebookViewModel {
  // ------------------------ Zoom, View & Input Modes ------------------------
  void toggleZoomLock() {
    _zoomLocked = !_zoomLocked;
    _persistPreferences();
    _statusMessage = _zoomLocked
        ? 'Zoom locked at ${(_zoomScale * 100).round()}%'
        : 'Zoom unlocked';
    _notify();
  }

  void reportViewportZoom(double scale) {
    if (_zoomLocked) return;
    final double clamped = scale.clamp(0.01, 4.0);
    if ((_zoomScale - clamped).abs() < 0.004) return;
    _zoomScale = clamped;
    _notify();
  }

  void setZoomScale(double target) {
    if (_zoomLocked) return;
    final double clamped = target.clamp(0.01, 4.0);
    _zoomScale = clamped;
    _zoomRevision++;
    _pendingZoomRequest = ZoomRequest(
      revision: _zoomRevision,
      type: ZoomActionType.setScale,
      targetScale: clamped,
    );
    _notify();
  }

  void zoomIn() => setZoomScale((_zoomScale * 1.2).clamp(0.01, 4.0));
  void zoomOut() => setZoomScale((_zoomScale / 1.2).clamp(0.01, 4.0));
  void resetZoom100() => setZoomScale(1.0);

  void requestFitWidth() {
    if (_zoomLocked) return;
    _zoomRevision++;
    _pendingZoomRequest = ZoomRequest(
      revision: _zoomRevision,
      type: ZoomActionType.fitWidth,
    );
    _notify();
  }

  void requestFitPage() {
    _zoomRevision++;
    _pendingZoomRequest = ZoomRequest(
      revision: _zoomRevision,
      type: ZoomActionType.fitPage,
    );
    _notify();
  }

  void setPageViewMode(PageViewMode mode) {
    if (_pageViewMode == mode) return;
    _pageViewMode = mode;
    requestFitPage();
  }

  void togglePageViewMode() {
    setPageViewMode(
      _pageViewMode == PageViewMode.singlePage
          ? PageViewMode.continuousVertical
          : PageViewMode.singlePage,
    );
  }

  void togglePalmRejection() {
    _stylusOnlyPalmRejection = !_stylusOnlyPalmRejection;
    _persistPreferences();
    _statusMessage = _stylusOnlyPalmRejection
        ? 'Palm Rejection ON: Stylus draws, Finger pans/scrolls'
        : 'Touch Draw ON: Finger & Stylus both draw';
    _notify();
  }

  void setSpacePanPressed(bool pressed) {
    if (_isSpacePanPressed == pressed) return;
    _isSpacePanPressed = pressed;
    _notify();
  }

  void recordUndoSnapshot() {
    _pushUndoSnapshot();
  }

  // ------------------------ Arrowheads, Axes & Laser ------------------------
  void setLineArrowStyle(LineArrowStyle style) {
    _lineArrowStyle = style;
    _notify();
  }

  void setAxesPreset(CoordinateAxesPreset preset) {
    _axesPreset = preset;
    _notify();
  }

  void setLaserColor(int colorValue) {
    _laserColorValue = colorValue;
    _notify();
  }

  void insertAxesAt(Offset center) {
    if (!allowLayer(inkLayer) || !allowLayer('Text')) return;
    final ({List<NoteStroke> strokes, List<NoteTextBox> labels}) built =
        CoordinateAxesBuilder.build(
          preset: _axesPreset,
          center: Offset(
            center.dx.clamp(160.0, currentPage.pageSize.width - 160.0),
            center.dy.clamp(160.0, currentPage.pageSize.height - 160.0),
          ),
          nextId: () => _uuid.v4(),
          span: 320.0,
          gridStep: currentPage.gridSpacing,
          colorValue: _inkColorValue,
          strokeWidth: _strokeWeight.width.clamp(1.8, 4.5),
        );
    _replaceCurrentPage(
      currentPage.copyWith(
        strokes: <NoteStroke>[
          ...currentPage.strokes,
          ...built.strokes.map((s) => s.copyWith(layer: inkLayer)),
        ],
        textBoxes: <NoteTextBox>[...currentPage.textBoxes, ...built.labels],
      ),
      recordUndo: true,
    );
    _statusMessage = 'Inserted ${_axesPreset.label}';
  }

  void plotFunctionOnCurrentPage({
    required String expression,
    double xMin = -5.0,
    double xMax = 5.0,
    double yMin = -5.0,
    double yMax = 5.0,
    bool includeAxes = true,
  }) {
    if (!allowLayer(inkLayer) || !allowLayer("Text")) return;
    final Offset center = Offset(
      currentPage.pageSize.width * 0.5,
      currentPage.pageSize.height * 0.45,
    );
    final ({List<NoteStroke> strokes, List<NoteTextBox> labels}) res =
        FunctionPlotter.plot(
          expression: expression,
          origin: center,
          nextId: () => _uuid.v4(),
          xMin: xMin,
          xMax: xMax,
          yMin: yMin,
          yMax: yMax,
          unitPixels: currentPage.gridSpacing,
          curveColorValue: _inkColorValue,
          curveWidth: _strokeWeight.width.clamp(2.2, 5.0),
          includeAxes: includeAxes,
        );
    _replaceCurrentPage(
      currentPage.copyWith(
        strokes: <NoteStroke>[
          ...currentPage.strokes,
          ...res.strokes.map((s) => s.copyWith(layer: inkLayer)),
        ],
        textBoxes: <NoteTextBox>[...currentPage.textBoxes, ...res.labels],
      ),
      recordUndo: true,
    );
    _statusMessage = 'Plotted y = ${expression.trim()}';
  }

  // ------------------------ Image / Diagram Elements ------------------------
  Future<void> pickAndInsertImage({Offset? at}) async {
    final PickedFile? picked = await _files.pickFile(
      extensions: const <String>['png', 'jpg', 'jpeg', 'webp'],
    );
    if (picked == null) return;
    await insertImageBytes(picked.bytes, at: at);
  }

  Future<void> insertImageBytes(
    Uint8List bytes, {
    Offset? at,
    Map<String, dynamic>? graph,
  }) async {
    if (!allowLayer('Images')) return;
    final ui.Image? decoded = await PageRasterizer.decodeAnnotation(
      base64Encode(bytes),
    );
    double w = 320.0;
    double h = 240.0;
    if (decoded != null && decoded.width > 0 && decoded.height > 0) {
      final double aspect = decoded.width / decoded.height;
      w = math.min(420.0, currentPage.pageSize.width * 0.52);
      h = math.min(w / aspect, currentPage.pageSize.height * 0.6);
      w = h * aspect;
      decoded.dispose();
    }
    final Offset center =
        at ??
        Offset(
          currentPage.pageSize.width * 0.5,
          currentPage.pageSize.height * 0.36,
        );
    final NoteImageElement el = NoteImageElement(
      id: _uuid.v4(),
      rect: Rect.fromCenter(
        center: Offset(
          center.dx.clamp(
            w * 0.5 + 12,
            currentPage.pageSize.width - w * 0.5 - 12,
          ),
          center.dy.clamp(
            h * 0.5 + 12,
            currentPage.pageSize.height - h * 0.5 - 12,
          ),
        ),
        width: w,
        height: h,
      ),
      imageBase64: base64Encode(bytes),
      graph: graph,
    );
    _selectedImageId = el.id;
    if (!_finishBeforeToolChange()) return;
    if (usingShapes) _resetShapeSession();
    _activeTool = ActiveTool.image;
    _replaceCurrentPage(
      currentPage.copyWith(
        images: <NoteImageElement>[...currentPage.images, el],
      ),
      recordUndo: true,
    );
    _statusMessage = 'Inserted diagram / image (double-tap to crop).';
  }

  void selectImage(String? id) {
    _selectedImageId = id;
    _notify();
  }

  void updateImage(NoteImageElement updated, {bool recordUndo = false}) {
    final List<NoteImageElement> list = currentPage.images
        .map((NoteImageElement e) => e.id == updated.id ? updated : e)
        .toList();
    _replaceCurrentPage(
      currentPage.copyWith(images: list),
      recordUndo: recordUndo,
    );
  }

  void duplicateImage(NoteImageElement src) {
    final NoteImageElement copy = src.copyWith(
      id: _uuid.v4(),
      rect: src.rect.shift(const Offset(24, 24)),
    );
    _selectedImageId = copy.id;
    _replaceCurrentPage(
      currentPage.copyWith(
        images: <NoteImageElement>[...currentPage.images, copy],
      ),
      recordUndo: true,
    );
  }

  void deleteImage(String id) {
    if (_selectedImageId == id) _selectedImageId = null;
    final List<NoteImageElement> list = currentPage.images
        .where((NoteImageElement e) => e.id != id)
        .toList();
    _replaceCurrentPage(currentPage.copyWith(images: list), recordUndo: true);
  }

  // ------------------------ Clipboard & Multi-Page PDF ------------------------
  void copySelection() {
    final NotePage page = currentPage;
    if (hasLassoSelection) {
      _clipboard = NoteClipboardData(
        strokes: page.strokes
            .where((NoteStroke s) => _selectedStrokeIds.contains(s.id))
            .toList(),
        textBoxes: page.textBoxes
            .where((NoteTextBox t) => _selectedLassoTextIds.contains(t.id))
            .toList(),
        images: page.images
            .where(
              (NoteImageElement im) => _selectedLassoImageIds.contains(im.id),
            )
            .toList(),
        tables: page.tables
            .where((NoteTable tb) => _selectedLassoTableIds.contains(tb.id))
            .toList(),
      );
      unawaited(_snapshotSystemClipboardHash());
      _statusMessage = 'Copied selection to clipboard.';
      _notify();
      return;
    }
    if (_selectedTextBoxId != null) {
      _clipboard = NoteClipboardData(
        textBoxes: page.textBoxes
            .where((NoteTextBox t) => t.id == _selectedTextBoxId)
            .toList(),
      );
      _statusMessage = 'Copied text box.';
      _notify();
    } else if (_selectedImageId != null) {
      _clipboard = NoteClipboardData(
        images: page.images
            .where((NoteImageElement im) => im.id == _selectedImageId)
            .toList(),
      );
      _statusMessage = 'Copied image.';
      _notify();
    } else if (_selectedTableId != null) {
      _clipboard = NoteClipboardData(
        tables: page.tables
            .where((NoteTable tb) => tb.id == _selectedTableId)
            .toList(),
      );
      _statusMessage = 'Copied table.';
      _notify();
    }
    unawaited(_snapshotSystemClipboardHash());
  }

  Future<void> _snapshotSystemClipboardHash() async {
    final Uint8List? sysImg = await _files.getClipboardImageBytes();
    if (sysImg != null && sysImg.isNotEmpty) {
      _ignoredSystemClipboardHash = Object.hash(
        sysImg.length,
        sysImg.first,
        sysImg[sysImg.length ~/ 2],
        sysImg.last,
      );
    }
  }

  /// Pastes either a fresh OS screenshot/image from the system clipboard OR
  /// the internal Lasso / object clipboard onto the current page.
  Future<void> pasteFromClipboardOrSystem() async {
    final Uint8List? sysImg = await _files.getClipboardImageBytes();
    if (sysImg != null && sysImg.isNotEmpty) {
      final int hash = Object.hash(
        sysImg.length,
        sysImg.first,
        sysImg[sysImg.length ~/ 2],
        sysImg.last,
      );
      if (!canPaste || hash != _ignoredSystemClipboardHash) {
        _ignoredSystemClipboardHash = hash;
        await insertImageBytes(sysImg);
        _statusMessage = 'Pasted image from system clipboard.';
        return;
      }
    }
    if (canPaste) {
      pasteClipboard();
    } else {
      _statusMessage = 'Clipboard has no selection or screenshot image.';
      _notify();
    }
  }

  void cutSelection() {
    copySelection();
    deleteActiveSelection();
    _statusMessage = 'Cut selection to clipboard.';
    _notify();
  }

  void pasteClipboard({Offset offset = const Offset(24, 24)}) {
    final NoteClipboardData? data = _clipboard;
    if (data == null || data.isEmpty) return;
    for (final layer in {
      if (data.images.isNotEmpty) 'Images',
      if (data.textBoxes.isNotEmpty) 'Text',
      if (data.tables.isNotEmpty) 'Tables',
      ...data.strokes.map((s) => s.layer),
    }) {
      if (!allowLayer(layer)) return;
    }

    final Matrix4 shift = LassoEngine.translationMatrix(offset);
    final Set<String> newStrokeIds = <String>{};
    final Set<String> newTextIds = <String>{};
    final Set<String> newImgIds = <String>{};
    final Set<String> newTblIds = <String>{};

    final groups = <String, String>{};
    String? copiedGroup(String? id) =>
        id == null ? null : groups.putIfAbsent(id, () => _uuid.v4());
    final List<NoteStroke> addStrokes = data.strokes.map((NoteStroke s) {
      final String id = _uuid.v4();
      newStrokeIds.add(id);
      return s
          .transformed(shift)
          .copyWith(id: id, stampId: copiedGroup(s.stampId));
    }).toList();

    final List<NoteTextBox> addTexts = data.textBoxes.map((NoteTextBox t) {
      final String id = _uuid.v4();
      newTextIds.add(id);
      return t.copyWith(
        id: id,
        stampId: copiedGroup(t.stampId),
        rect: t.rect.shift(offset),
      );
    }).toList();

    final List<NoteImageElement> addImages = data.images.map((
      NoteImageElement im,
    ) {
      final String id = _uuid.v4();
      newImgIds.add(id);
      return im.copyWith(id: id, rect: im.rect.shift(offset));
    }).toList();

    final List<NoteTable> addTables = data.tables.map((NoteTable tb) {
      final String id = _uuid.v4();
      newTblIds.add(id);
      return tb.copyWith(id: id, origin: tb.origin + offset);
    }).toList();

    if (!_finishBeforeToolChange()) return;
    if (usingShapes) _resetShapeSession();
    if (_activeTool != ActiveTool.move) _activeTool = ActiveTool.lasso;
    _selectedStrokeIds = newStrokeIds;
    _selectedLassoTextIds = newTextIds;
    _selectedLassoImageIds = newImgIds;
    _selectedLassoTableIds = newTblIds;

    _replaceCurrentPage(
      currentPage.copyWith(
        strokes: <NoteStroke>[...currentPage.strokes, ...addStrokes],
        textBoxes: <NoteTextBox>[...currentPage.textBoxes, ...addTexts],
        images: <NoteImageElement>[...currentPage.images, ...addImages],
        tables: <NoteTable>[...currentPage.tables, ...addTables],
      ),
      recordUndo: true,
    );
    _statusMessage = 'Pasted onto ${currentPage.title}.';
  }

  void deleteActiveSelection() {
    if (splineCount > 0) return removeSplinePoint();
    if (editedShape != null) return deleteShape();
    if (hasLassoSelection) {
      deleteLassoSelection();
      return;
    }
    if (_selectedTextBoxId != null) {
      deleteTextBox(_selectedTextBoxId!);
    } else if (_selectedImageId != null) {
      deleteImage(_selectedImageId!);
    } else if (_selectedTableId != null) {
      deleteTable(_selectedTableId!);
    }
  }

  Future<void> exportFullNotebookPdf() => _publish(false);
  Future<void> printCurrentNotebook() => _publish(true);
  Future<void> _publish(bool print) async {
    if (_isBusy) return;
    final doc = _document;
    final range = chooseRange == null || doc.pages.length == 1
        ? (0, doc.pages.length)
        : await chooseRange!(
            print ? 'Print pages' : 'Export PDF pages',
            doc.pages.length,
          );
    if (range == null) return;
    _isBusy = true;
    try {
      final pages = doc.pages
          .sublist(range.$1, range.$2)
          .map((p) => p.filtered())
          .toList();
      final rendered = <({Uint8List pngBytes, Size pageSize})>[];
      final vectors = <List<NoteStroke>>[];
      for (final page in pages) {
        setStatus('Rendering ${rendered.length + 1} / ${pages.length}…');
        // Keep the original z-order for ink below opaque text, tables or later raster strokes.
        final ink = <NoteStroke>[];
        final raster = <NoteStroke>[];
        final covered = <Rect>[
          ...page.tables.map((e) => e.bounds),
          ...page.textBoxes.map((e) => e.rect),
        ];
        for (final s in page.strokes.reversed) {
          if (PdfExportService.vectorEligible(s) &&
              !covered.any((r) => r.overlaps(s.bounds))) {
            ink.add(s.copyWith(colorValue: page.ink.resolve(s.colorValue)));
          } else {
            raster.add(s);
            if (!s.isHighlighter) covered.add(s.bounds);
          }
        }
        vectors.add(ink.reversed.toList());
        final png = await PageRasterizer.renderPagePng(
          page.copyWith(strokes: raster.reversed.toList()),
        );
        rendered.add((pngBytes: png, pageSize: page.pageSize));
      }
      final bytes = await buildPdfInBackground(rendered, vectors);
      if (print) {
        await _files.printPdfBytes(pdfBytes: bytes, jobName: doc.title);
        setStatus('Print ready');
      } else {
        final saved = await _files.saveFile(
          suggestedName: '${doc.title}.pdf',
          bytes: bytes,
        );
        setStatus(
          saved == null
              ? 'PDF export cancelled'
              : 'Exported ${pages.length} pages to $saved',
        );
      }
    } catch (e) {
      setStatus('PDF failed: $e');
    } finally {
      _isBusy = false;
      _notify();
    }
  }

  // ------------------------ Favorite Pens, Stamps & Drag-Drop ------------------------
  void applyFavoritePenPreset(int index) {
    if (index < 0 || index >= _favoritePenPresets.length) return;
    final PenFavoritePreset p = _favoritePenPresets[index];
    if (!_finishBeforeToolChange()) return;
    if (usingShapes) _resetShapeSession();
    _activeTool = ActiveTool.pen;
    _inkColorValue = p.colorValue;
    _penTipStyle = p.tipStyle;
    _strokeWeight = StrokeWeightPreset.values.firstWhere(
      (StrokeWeightPreset w) => w.name == p.weightName,
      orElse: () => StrokeWeightPreset.normal,
    );
    _notify();
  }

  void saveCurrentToFavoritePenPreset(int index) {
    if (index < 0 || index >= _favoritePenPresets.length) return;
    final List<PenFavoritePreset> next = List<PenFavoritePreset>.from(
      _favoritePenPresets,
    );
    next[index] = PenFavoritePreset(
      label: '${_strokeWeight.label} (${_penTipStyle.label})',
      colorValue: _inkColorValue,
      weightName: _strokeWeight.name,
      tipStyle: _penTipStyle,
    );
    _favoritePenPresets = next;
    _persistPreferences();
    _statusMessage = 'Saved current pen to Favorite Slot P${index + 1}.';
    _notify();
  }

  void saveCurrentLassoAsStamp(String rawName) {
    if (!hasLassoSelection) return;
    final Rect bounds = lassoSelectionBounds;
    final Offset origin = bounds.topLeft;
    final Matrix4 norm = LassoEngine.translationMatrix(
      Offset(-origin.dx, -origin.dy),
    );
    final List<NoteStroke> stStrokes = currentPage.strokes
        .where((NoteStroke s) => _selectedStrokeIds.contains(s.id))
        .map((NoteStroke s) => s.transformed(norm))
        .toList();
    final List<NoteTextBox> stTexts = currentPage.textBoxes
        .where((NoteTextBox t) => _selectedLassoTextIds.contains(t.id))
        .map(
          (NoteTextBox t) =>
              t.copyWith(rect: t.rect.shift(Offset(-origin.dx, -origin.dy))),
        )
        .toList();
    if (stStrokes.isEmpty && stTexts.isEmpty) return;
    final String name = rawName.trim().isEmpty
        ? 'Stamp ${_customStamps.length + 1}'
        : rawName.trim();
    final NoteStampItem item = NoteStampItem(
      id: _uuid.v4(),
      name: name,
      strokes: stStrokes,
      textBoxes: stTexts,
    );
    _customStamps = <NoteStampItem>[..._customStamps, item];
    _persistPreferences();
    _statusMessage = 'Saved "$name" to Math Stamps library.';
    _notify();
  }

  void deleteCustomStamp(String id) {
    _customStamps = _customStamps
        .where((NoteStampItem s) => s.id != id)
        .toList();
    _persistPreferences();
    _notify();
  }

  bool insertStampOntoPage(NoteStampItem stamp) {
    final box = stamp.bounds;
    if (box.isEmpty) return false;
    final builtIn = stamp.id.startsWith('builtin_');
    for (final layer in {
      if (stamp.textBoxes.isNotEmpty) 'Text',
      for (final s in stamp.strokes) builtIn ? inkLayer : s.layer,
    }) {
      if (!allowLayer(layer)) return false;
    }
    final page = currentPage.pageSize;
    final scale = math.min(
      1.0,
      math.min(page.width * .85 / box.width, page.height * .85 / box.height),
    );
    final shift = LassoEngine.translationMatrix(
      page.center(Offset.zero) - box.center * scale,
    )..scaleByDouble(scale, scale, 1, 1);
    final group = _uuid.v4();
    final addedStrokes = [
      for (final s in stamp.strokes)
        s
            .transformed(shift)
            .copyWith(
              id: _uuid.v4(),
              stampId: group,
              layer: builtIn ? inkLayer : s.layer,
            ),
    ];
    final addedTexts = [
      for (final t in stamp.textBoxes)
        t.copyWith(
          id: _uuid.v4(),
          stampId: group,
          rect: MatrixUtils.transformRect(shift, t.rect),
          fontSize: t.fontSize * scale,
        ),
    ];
    final newStrokeIds = addedStrokes.map((s) => s.id).toSet();
    final newTextIds = addedTexts.map((t) => t.id).toSet();
    clearSelection(notify: false);
    _activeTool = ActiveTool.lasso;
    _selectedStrokeIds = newStrokeIds;
    _selectedLassoTextIds = newTextIds;
    _selectedLassoImageIds = const <String>{};
    _selectedLassoTableIds = const <String>{};
    _replaceCurrentPage(
      currentPage.copyWith(
        strokes: <NoteStroke>[...currentPage.strokes, ...addedStrokes],
        textBoxes: <NoteTextBox>[...currentPage.textBoxes, ...addedTexts],
      ),
      recordUndo: true,
    );
    _statusMessage = 'Inserted stamp "${stamp.name}".';
    return true;
  }

  Future<void> handleExternalFilePaths(List<String> paths) async {
    for (final String rawPath in paths) {
      final File f = File(rawPath);
      if (!f.existsSync()) continue;
      final String ext = p
          .extension(rawPath)
          .toLowerCase()
          .replaceFirst('.', '');
      final Uint8List bytes = await f.readAsBytes();
      final PickedFile picked = PickedFile(
        name: p.basename(rawPath),
        bytes: bytes,
        path: rawPath,
      );
      if (ext == 'tmnotes' || ext == 'json') {
        await importNotebookBytes(bytes);
      } else if (ext == 'pdf') {
        await _importPickedAnnotation(picked);
      } else if (picked.isImage) {
        await insertImageBytes(bytes);
      }
    }
  }
}
