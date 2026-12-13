part of 'notebook_view_model.dart';

extension NotebookViewModelActions on NotebookViewModel {
  // ------------------------ Page & Undo/Redo Management ------------------------
  void renameNotebook(String newTitle) {
    final String trimmed = newTitle.trim();
    if (trimmed.isEmpty) return;
    _document = _document.copyWith(
      title: trimmed,
      updatedAtIso: DateTime.now().toIso8601String(),
    );
    _scheduleAutoSave();
    _notify();
  }

  Future<void> _adopt(NotebookDocument doc, {bool persist = true}) async {
    final sourceId = _document.id;
    if (persist) await _storage.save(doc);
    // Loading another book is asynchronous. A stroke may have landed on
    // the old canvas after the initial flush. Drain it before resetting.
    if (_closed || _document.id != sourceId) return;
    if (isDrawing || canvasContact) {
      setStatus('Finish drawing before switching notebooks.');
      return;
    }
    if ((isAutoSaving || saveFailed || splineCount > 0) && !await _flush()) {
      return;
    }
    if (_closed ||
        isDrawing ||
        canvasContact ||
        isAutoSaving ||
        saveFailed ||
        splineCount > 0 ||
        _document.id != sourceId) {
      return;
    }
    _document = doc;
    _resetDocumentState();
    await saveView();
    autoSync.schedule(doc.id);
    _savedNotebooks = await _storage.listNotebooks();
    await _syncCurrentPageAnnotation();
    if (recoveryPending ||
        _savedNotebooks.any((s) => s.id == doc.id && s.recovered)) {
      _showRecovery();
    } else {
      _statusMessage = 'Opened ${doc.title}';
    }
    _notify();
  }

  Future<void> createNewNotebook({String? title}) async {
    if (!await _flush()) return;
    try {
      await _adopt(
        _createDefaultDocument(
          title: title ?? 'Target Note ${_savedNotebooks.length + 1}',
        ),
      );
    } catch (e) {
      setStatus('Create failed: $e');
    }
  }

  Future<void> switchNotebook(String id) async {
    if (id == _document.id || _openingNotebook) return;
    _openingNotebook = true;
    final sourceId = _document.id;
    try {
      if (!await _flush()) return;
      final next = await _storage.load(id);
      if (_closed || sourceId != _document.id) return;
      await _adopt(next, persist: false);
    } catch (e) {
      setStatus('Open failed: $e');
    } finally {
      _openingNotebook = false;
    }
  }

  Future<void> saveNow() async {
    await _flush(manual: true);
  }

  Future<void> importNotebookBytes(
    Uint8List bytes, {
    bool asCopy = false,
  }) async {
    try {
      var doc = NoteStorageService.decode(bytes);
      final duplicate = doc.id == _document.id || await _storage.exists(doc.id);
      if (duplicate && !asCopy) {
        final choice = resolveConflict == null
            ? 'copy'
            : await resolveConflict!(doc.title);
        if (choice == null || choice == 'cancel') return;
        asCopy = choice != 'replace';
      }
      if (asCopy) {
        doc = doc.copyWith(
          id: _uuid.v4(),
          title: '${doc.title} (Copy)',
          updatedAtIso: DateTime.now().toIso8601String(),
          pages: doc.pages.map((pg) => pg.copyWith(id: _uuid.v4())).toList(),
        );
      }
      if (!await _flush()) return;
      await _adopt(doc);
    } catch (e) {
      setStatus('Unable to open notebook: $e');
    }
  }

  Future<List<File>> listArchives(bool trash) =>
      _storage.archives(id: trash ? null : _document.id);
  Future<void> restoreDeleted(File file) async {
    if (!await _flush()) return;
    try {
      final restored = await _storage.restoreDeleted(file, _uuid.v4());
      await _adopt(restored, persist: false);
    } catch (e) {
      setStatus('Restore failed: $e');
    }
  }

  Future<void> restoreCopy(File file) async {
    try {
      await importNotebookBytes(await file.readAsBytes(), asCopy: true);
    } catch (e) {
      setStatus('Restore failed: $e');
    }
  }

  void setNotebookFolderTag(String tag) {
    _document = _document.copyWith(
      folderTag: tag,
      updatedAtIso: DateTime.now().toIso8601String(),
    );
    _scheduleAutoSave();
    _notify();
  }

  Future<void> duplicateSavedNotebook(String id) async {
    await _storage.save(_document);
    final NotebookDocument src = id == _document.id
        ? _document
        : await _storage.load(id);
    final NotebookDocument copy = src.copyWith(
      id: _uuid.v4(),
      title: '${src.title} (Copy)',
      updatedAtIso: DateTime.now().toIso8601String(),
      pages: src.pages
          .map((NotePage pg) => pg.copyWith(id: _uuid.v4()))
          .toList(),
    );
    await _storage.save(copy);
    autoSync.schedule(copy.id);
    _savedNotebooks = await _storage.listNotebooks();
    _statusMessage = 'Duplicated "${src.title}"';
    _notify();
  }

  Future<void> deleteSavedNotebook(String id) async {
    if (confirmDelete != null &&
        !await confirmDelete!('Move notebook to Recycle Bin?')) {
      return;
    }
    if (!await _flush()) return;
    try {
      await _storage.delete(id);
      _savedNotebooks = await _storage.listNotebooks();
      if (id == _document.id) {
        if (_savedNotebooks.isEmpty) {
          await _adopt(_createDefaultDocument());
        } else {
          await _adopt(
            await _storage.load(_savedNotebooks.first.id),
            persist: false,
          );
        }
      }
      setStatus('Moved to Recycle Bin');
    } catch (e) {
      setStatus('Delete failed: $e');
    }
  }

  void movePage(int index, int delta) {
    final int target = index + delta;
    if (index < 0 ||
        index >= _document.pages.length ||
        target < 0 ||
        target >= _document.pages.length) {
      return;
    }
    _rememberDocument();
    final active = currentPage.id;
    final List<NotePage> pages = List<NotePage>.from(_document.pages);
    final NotePage moved = pages.removeAt(index);
    pages.insert(target, moved);
    _document = _document.copyWith(
      pages: pages,
      updatedAtIso: DateTime.now().toIso8601String(),
    );
    _currentPageIndex = pages.indexWhere((page) => page.id == active);
    clearSelection(notify: false);
    unawaited(_syncCurrentPageAnnotation());
    _scheduleAutoSave();
    _notify();
  }

  void renamePage(int index, String newTitle) {
    final String trimmed = newTitle.trim();
    if (trimmed.isEmpty || index < 0 || index >= _document.pages.length) return;
    _rememberDocument();
    final List<NotePage> pages = List<NotePage>.from(_document.pages);
    pages[index] = pages[index].copyWith(title: trimmed);
    _document = _document.copyWith(
      pages: pages,
      updatedAtIso: DateTime.now().toIso8601String(),
    );
    _scheduleAutoSave();
    _notify();
  }

  bool get isCurrentPageLandscape =>
      currentPage.pageSize.width > currentPage.pageSize.height;

  NotePage _fit(NotePage pg, Size size, {String mode = 'fit'}) {
    if (mode == 'keep') return pg.copyWith(pageSize: size);
    final turn = mode == 'rotate';
    final prev = pg.pageSize;
    final scale = math.min(
      size.width / (turn ? prev.height : prev.width),
      size.height / (turn ? prev.width : prev.height),
    );
    final matrix = Matrix4.identity()
      ..translateByDouble(size.width / 2, size.height / 2, 0, 1)
      ..rotateZ(turn ? math.pi / 2 : 0)
      ..scaleByDouble(scale, scale, 1, 1)
      ..translateByDouble(-prev.width / 2, -prev.height / 2, 0, 1);
    return pg.copyWith(
      pageSize: size,
      quarterTurns: turn ? (pg.quarterTurns + 1) % 4 : pg.quarterTurns,
      strokes: pg.strokes.map((s) => s.transformed(matrix)).toList(),
      images: pg.images.map((s) => s.transformed(matrix)).toList(),
      textBoxes: pg.textBoxes.map((s) => s.transformed(matrix)).toList(),
      tables: pg.tables.map((s) => s.transformed(matrix)).toList(),
    );
  }

  Future<void> toggleCurrentPageOrientation() async {
    final cur = currentPage.pageSize;
    final flipped = Size(cur.height, cur.width);
    final choice = chooseOrientation == null
        ? 'fit'
        : await chooseOrientation!();
    if (choice == null) return;
    if (choice == 'all') {
      _rememberDocument();
      _document = _document.copyWith(
        pages: _document.pages
            .map((p) => _fit(p, flipped).copyWith(edgeToEdge: false))
            .toList(),
      );
      _scheduleAutoSave();
    } else {
      _replaceCurrentPage(
        _fit(currentPage, flipped, mode: choice).copyWith(edgeToEdge: false),
        recordUndo: true,
      );
    }
    requestFitPage();
  }

  void applyCurrentStyleToAllPages() {
    final NotePage ref = currentPage;
    _rememberDocument();
    final List<NotePage> updated = _document.pages
        .map(
          (NotePage p) => _fit(p, ref.pageSize).copyWith(
            edgeToEdge: ref.edgeToEdge && p.annotationImageBase64 == null,
            template: ref.template,
            brightInkOnDark: ref.brightInkOnDark,
            backgroundColorValue: ref.backgroundColorValue,
            gridSpacing: ref.gridSpacing,
          ),
        )
        .toList();
    _document = _document.copyWith(
      pages: updated,
      updatedAtIso: DateTime.now().toIso8601String(),
    );
    _scheduleAutoSave();
    requestFitPage();
    _statusMessage =
        'Applied size, template & background to all ${updated.length} pages.';
    _notify();
  }

  void setPageSize(Size size) => _replaceCurrentPage(
    _fit(currentPage, size).copyWith(edgeToEdge: false),
    recordUndo: true,
  );

  /// A window resize is layout, not a user edit or an undo step.
  void adaptPaperToFrame(Size available) {
    final page = currentPage;
    if (_pageViewMode != PageViewMode.singlePage || _activePointerId != null) {
      return;
    }
    final next = page.sizeForFrame(available);
    if ((page.pageSize.width - next.width).abs() < .001 &&
        (page.pageSize.height - next.height).abs() < .001) {
      return;
    }
    final pages = List<NotePage>.of(_document.pages)
      ..[currentPageIndex] = page.copyWith(pageSize: next);
    _document = _document.copyWith(pages: pages);
    _notify();
  }

  void fillFrame() {
    if (currentPage.annotationImageBase64 != null) {
      setStatus('Use Fit Page for a PDF or image background.');
      requestFitPage();
      return;
    }
    _pageViewMode = PageViewMode.singlePage;
    if (!currentPage.edgeToEdge) {
      if (_activePointerId != null) cancelActiveCanvasGesture();
      clearSelection(notify: false);
      _replaceCurrentPage(
        currentPage.copyWith(edgeToEdge: true),
        recordUndo: true,
      );
    }
    _statusMessage = 'Paper fits the frame automatically';
    requestFitPage();
  }

  void selectPage(int index) {
    if (index < 0 || index >= _document.pages.length) return;
    if (splineCount >= 2) finishSpline();
    _currentPageIndex = index;
    clearSelection(notify: false);
    unawaited(_syncCurrentPageAnnotation());
    _notify();
  }

  void addPage({
    PageTemplateType? template,
    int? backgroundColorValue,
    Size? pageSize,
  }) {
    final NotePage ref = currentPage;
    _rememberDocument();
    final NotePage next = NotePage(
      id: _uuid.v4(),
      title: 'Page ${_document.pages.length + 1}',
      template: template ?? ref.template,
      brightInkOnDark: ref.brightInkOnDark,
      backgroundColorValue: backgroundColorValue ?? ref.backgroundColorValue,
      gridSpacing: ref.gridSpacing,
      pageSize: pageSize ?? defaultPaperSize,
      edgeToEdge: pageSize == null,
    );
    final List<NotePage> pages = List<NotePage>.from(_document.pages)
      ..insert(currentPageIndex + 1, next);
    _document = _document.copyWith(
      pages: pages,
      updatedAtIso: DateTime.now().toIso8601String(),
    );
    _currentPageIndex = currentPageIndex + 1;
    clearSelection(notify: false);
    unawaited(_syncCurrentPageAnnotation());
    _scheduleAutoSave();
    requestFitPage();
  }

  void duplicateCurrentPage() {
    _rememberDocument();
    final NotePage src = currentPage;
    final NotePage copy = src.copyWith(
      id: _uuid.v4(),
      title: '${src.title} (Copy)',
    );
    final List<NotePage> pages = List<NotePage>.from(_document.pages)
      ..insert(currentPageIndex + 1, copy);
    _document = _document.copyWith(
      pages: pages,
      updatedAtIso: DateTime.now().toIso8601String(),
    );
    _currentPageIndex = currentPageIndex + 1;
    clearSelection(notify: false);
    unawaited(_syncCurrentPageAnnotation());
    _scheduleAutoSave();
    _notify();
  }

  Future<void> deletePage(int index) async {
    if (index < 0 || index >= _document.pages.length) return;
    final book = _document.id;
    final deleting = _document.pages[index].id;
    if (confirmDelete != null && !await confirmDelete!('Delete this page?')) {
      return;
    }
    if (_document.id != book) return;
    index = _document.pages.indexWhere((page) => page.id == deleting);
    if (index < 0) return;
    final active = currentPage.id;
    _rememberDocument();
    if (_document.pages.length == 1) {
      _replaceCurrentPage(
        NotePage(
          id: _uuid.v4(),
          title: 'Page 1',
          edgeToEdge: true,
          gridSpacing: currentPage.gridSpacing,
          template: currentPage.template,
          brightInkOnDark: currentPage.brightInkOnDark,
          backgroundColorValue: currentPage.backgroundColorValue,
        ),
      );
      clearSelection();
      unawaited(_syncCurrentPageAnnotation());
      return;
    }
    final List<NotePage> pages = List<NotePage>.from(_document.pages)
      ..removeAt(index);
    _document = _document.copyWith(
      pages: pages,
      updatedAtIso: DateTime.now().toIso8601String(),
    );
    _currentPageIndex = active == deleting
        ? index.clamp(0, pages.length - 1)
        : pages.indexWhere((page) => page.id == active);
    clearSelection(notify: false);
    unawaited(_syncCurrentPageAnnotation());
    _scheduleAutoSave();
    _notify();
  }

  void undo() =>
      splineCount > 0 ? removeSplinePoint() : _restoreHistory(_undo, _redo);
  void redo() {
    if (canRedo) _restoreHistory(_redo, _undo);
  }

  void _restoreHistory(List<_Edit> from, List<_Edit> to) {
    final at = _historyIndex(from);
    if (at < 0) return;
    final step = from.removeAt(at);
    to.add(
      _snapshot(
        step.document != null,
        affected: step.affected,
        focus: step.page.id,
      ),
    );
    final index = step.document == null ? currentPageIndex : step.index;
    final live = {for (final page in _document.pages) page.id: page};
    // Structural history owns ordering, additions, deletions and pages it
    // modified. Never replay old content for an unrelated page.
    final pages = step.document == null
        ? (List.of(_document.pages)..[index] = step.page)
        : [
            for (final page in step.document!)
              if (step.affected!.contains(page.id))
                page
              else
                live[page.id] ?? page,
          ];
    final fit =
        currentPage.id != pages[index].id ||
        currentPage.edgeToEdge != pages[index].edgeToEdge ||
        currentPage.pageSize != pages[index].pageSize;
    _document = _document.copyWith(
      pages: pages,
      updatedAtIso: DateTime.now().toIso8601String(),
    );
    _currentPageIndex = index;
    clearSelection(notify: false);
    unawaited(_syncCurrentPageAnnotation());
    _scheduleAutoSave();
    if (fit) {
      requestFitPage();
    } else {
      _notify();
    }
  }

  void setPageTemplate(PageTemplateType template) => _replaceCurrentPage(
    currentPage.copyWith(template: template),
    recordUndo: true,
  );

  void setBrightInkOnDark(bool enabled) => _replaceCurrentPage(
    currentPage.copyWith(brightInkOnDark: enabled),
    recordUndo: true,
  );

  void setPageBackgroundColor(int colorValue) => _replaceCurrentPage(
    currentPage.copyWith(backgroundColorValue: colorValue),
    recordUndo: true,
  );

  void setPageGridSpacing(double spacing) => _replaceCurrentPage(
    currentPage.copyWith(gridSpacing: spacing.clamp(16.0, 72.0)),
    recordUndo: false,
  );

  void clearCurrentPageInk() {
    clearSelection(notify: false);
    _replaceCurrentPage(
      currentPage.copyWith(
        strokes: currentPage.strokes
            .where((s) => !currentPage.editable(s.layer))
            .toList(),
        textBoxes: currentPage.editable('Text') ? [] : null,
        tables: currentPage.editable('Tables') ? [] : null,
        images: currentPage.editable('Images')
            ? currentPage.images.where((i) => i.locked).toList()
            : null,
      ),
      recordUndo: true,
    );
  }

  // ------------------------ Tool, Style & Geometry Setters ------------------------
  void setActiveTool(ActiveTool tool) {
    if (!_finishBeforeToolChange()) return;
    if (usingShapes) {
      _resetShapeSession();
    } else if (_activePointerId != null) {
      cancelActiveCanvasGesture();
    }
    if (tool != _activeTool) laser.clear();
    _activeTool = tool;
    if (tool != ActiveTool.lasso) {
      _selectedStrokeIds = const <String>{};
      _selectedLassoTextIds = const <String>{};
      _selectedLassoImageIds = const <String>{};
      _selectedLassoTableIds = const <String>{};
      _lassoPolygon = const <Offset>[];
      _selectionPreviewMatrix = null;
    }
    if (tool != ActiveTool.text) _selectedTextBoxId = null;
    if (tool != ActiveTool.table) _selectedTableId = null;
    if (tool != ActiveTool.image) _selectedImageId = null;
    _eraserCursor = null;
    _notify();
  }

  void setInkColor(int colorValue) {
    _inkColorValue = colorValue;
    _updateShapeStyle();
  }

  void setHighlighterColor(int colorValue) {
    _highlighterColorValue = colorValue;
    _notify();
  }

  void setStrokeWeight(StrokeWeightPreset preset) {
    _strokeWeight = preset;
    _updateShapeStyle(weight: true);
  }

  void setLinePatternStyle(LinePatternStyle style) {
    _linePatternStyle = style;
    _updateShapeStyle();
  }

  void setHighlighterMode(HighlighterMode mode) {
    _highlighterMode = mode;
    _notify();
  }

  void setEraserMode(EraserMode mode) {
    _eraserMode = mode;
    _notify();
  }

  void setEraserRadius(double radius) {
    _eraserRadius = radius.clamp(6.0, 48.0);
    _notify();
  }

  void setEraserHighlighterOnly(bool value) {
    _eraserHighlighterOnly = value;
    _notify();
  }

  void setDrawAndHoldEnabled(bool enabled) {
    _drawAndHoldEnabled = enabled;
    _notify();
  }

  void clearCurrentPageBackgroundImage() =>
      clearPageBackgroundImageAt(currentPageIndex);

  void clearPageBackgroundImageAt(int index) {
    if (index < 0 || index >= _document.pages.length) return;
    final NotePage target = _document.pages[index];
    if (!target.editable('PDF / background') ||
        target.annotationImageBase64 == null) {
      return;
    }
    if (index == currentPageIndex) {
      _replaceCurrentPage(
        target.copyWith(clearAnnotationImage: true),
        recordUndo: true,
      );
    } else {
      _rememberDocument();
      final List<NotePage> pages = List<NotePage>.from(_document.pages);
      pages[index] = target.copyWith(clearAnnotationImage: true);
      _document = _document.copyWith(
        pages: pages,
        updatedAtIso: DateTime.now().toIso8601String(),
      );
      _scheduleAutoSave();
    }
    _evict(target.id);
    _statusMessage = 'Cleared background PDF/image on ${target.title}.';
    _notify();
  }

  void setPenTipStyle(PenTipStyle style) {
    _penTipStyle = style;
    _persistPreferences();
    _notify();
  }

  void setShapeFillEnabled(bool enabled) {
    _shapeFillEnabled = enabled;
    _updateShapeStyle();
  }

  void toggleCompactTeachingMode() {
    _compactTeachingMode = !_compactTeachingMode;
    _notify();
  }

  void toggleStraightRuler() {
    _straightRuler = _straightRuler.copyWith(visible: !_straightRuler.visible);
    _notify();
  }

  void updateStraightRuler(StraightRulerState next) {
    _straightRuler = next;
    _notify();
  }

  void toggleProtractor() {
    _protractor = _protractor.copyWith(visible: !_protractor.visible);
    _notify();
  }

  void toggleSetSquare45() {
    _setSquare45 = _setSquare45.copyWith(visible: !_setSquare45.visible);
    _notify();
  }

  void toggleSetSquare3060() {
    _setSquare3060 = _setSquare3060.copyWith(visible: !_setSquare3060.visible);
    _notify();
  }

  void toggleCompass() {
    _compass = _compass.copyWith(
      visible: !_compass.visible,
      clearActiveArc: true,
    );
    _notify();
  }

  void updateProtractor(ProtractorState next) {
    _protractor = next;
    _notify();
  }

  void updateSetSquare(SetSquareState next) {
    if (next.variant == SetSquareVariant.deg45) {
      _setSquare45 = next;
    } else {
      _setSquare3060 = next;
    }
    _notify();
  }

  void updateCompass(CompassState next) {
    _compass = next;
    _notify();
  }

  void commitCompassArc(
    Offset center,
    double radius,
    double startRad,
    double sweepRad,
  ) {
    if (sweepRad.abs() * radius < 0.75 || !allowLayer(inkLayer)) return;
    final NoteStroke arc = CompassArcBuilder.buildArcStroke(
      id: _uuid.v4(),
      center: center,
      radius: radius,
      startRad: startRad,
      sweepRad: sweepRad,
      colorValue: _inkColorValue,
      strokeWidth: _strokeWeight.width,
      lineStyle: _linePatternStyle,
    );
    _replaceCurrentPage(
      currentPage.copyWith(
        strokes: <NoteStroke>[
          ...currentPage.strokes,
          arc.copyWith(layer: inkLayer),
        ],
      ),
      recordUndo: true,
    );
  }
}
