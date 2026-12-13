part of 'notebook_view_model.dart';

extension NotebookViewModelIoOcr on NotebookViewModel {
  // ------------------------ Lasso, Text & Table Actions ------------------------
  void clearSelection({bool notify = true}) {
    if (_activeTool == ActiveTool.laser) _activePointerId = null;
    laser.clear();
    if (_activeTool == ActiveTool.move && _moveStart != null) {
      _moveStart = null;
      _activePointerId = null;
    }
    _resetShapeSession();
    _selectedStrokeIds = const <String>{};
    _selectedLassoTextIds = const <String>{};
    _selectedLassoImageIds = const <String>{};
    _selectedLassoTableIds = const <String>{};
    _lassoPolygon = const <Offset>[];
    _selectionPreviewMatrix = null;
    _selectedTextBoxId = null;
    _selectedTableId = null;
    _selectedImageId = null;
    if (notify) _notify();
  }

  void previewLassoTransform(Matrix4? matrix) {
    _selectionPreviewMatrix = matrix;
    _notify();
  }

  void commitLassoTransform(Matrix4 matrix) {
    if (!hasLassoSelection) return;
    final NotePage page = currentPage;
    final List<NoteStroke> updatedStrokes = page.strokes.map((NoteStroke s) {
      return _selectedStrokeIds.contains(s.id) ? s.transformed(matrix) : s;
    }).toList();
    final List<NoteTextBox> updatedTexts = page.textBoxes.map((NoteTextBox t) {
      return _selectedLassoTextIds.contains(t.id) ? t.transformed(matrix) : t;
    }).toList();
    final List<NoteImageElement> updatedImages = page.images.map((
      NoteImageElement im,
    ) {
      return _selectedLassoImageIds.contains(im.id)
          ? im.transformed(matrix)
          : im;
    }).toList();
    final List<NoteTable> updatedTables = page.tables.map((NoteTable tb) {
      return _selectedLassoTableIds.contains(tb.id)
          ? tb.transformed(matrix)
          : tb;
    }).toList();

    _selectionPreviewMatrix = null;
    _replaceCurrentPage(
      page.copyWith(
        strokes: updatedStrokes,
        textBoxes: updatedTexts,
        images: updatedImages,
        tables: updatedTables,
      ),
      recordUndo: true,
    );
  }

  void duplicateLassoSelection() {
    if (!hasLassoSelection) return;
    copySelection();
    pasteClipboard();
  }

  void recolorLassoSelection() => recolorLassoSelectionWith(_inkColorValue);

  void recolorLassoSelectionWith(int chosenColor) {
    if (!hasLassoSelection) return;
    _inkColorValue = chosenColor;
    final NotePage page = currentPage;
    final List<NoteStroke> updatedStrokes = page.strokes.map((NoteStroke s) {
      if (!_selectedStrokeIds.contains(s.id)) return s;
      final int? nextFill = s.fillColorValue != null
          ? Color(chosenColor).withValues(alpha: 0.16).toARGB32()
          : null;
      return s.copyWith(colorValue: chosenColor, fillColorValue: nextFill);
    }).toList();
    final List<NoteTextBox> updatedTexts = page.textBoxes.map((NoteTextBox t) {
      if (!_selectedLassoTextIds.contains(t.id)) return t;
      return t.copyWith(colorValue: chosenColor);
    }).toList();
    _replaceCurrentPage(
      page.copyWith(
        strokes: updatedStrokes,
        textBoxes: updatedTexts,
        tables: [
          for (final t in page.tables)
            _selectedLassoTableIds.contains(t.id)
                ? t.copyWith(textColorValue: chosenColor)
                : t,
        ],
      ),
      recordUndo: true,
    );
  }

  void deleteLassoSelection() {
    if (!hasLassoSelection) return;
    final NotePage page = currentPage;
    final List<NoteStroke> remStrokes = page.strokes
        .where((NoteStroke s) => !_selectedStrokeIds.contains(s.id))
        .toList();
    final List<NoteTextBox> remTexts = page.textBoxes
        .where((NoteTextBox t) => !_selectedLassoTextIds.contains(t.id))
        .toList();
    final List<NoteImageElement> remImages = page.images
        .where((NoteImageElement im) => !_selectedLassoImageIds.contains(im.id))
        .toList();
    final List<NoteTable> remTables = page.tables
        .where((NoteTable tb) => !_selectedLassoTableIds.contains(tb.id))
        .toList();
    _selectedStrokeIds = const <String>{};
    _selectedLassoTextIds = const <String>{};
    _selectedLassoImageIds = const <String>{};
    _selectedLassoTableIds = const <String>{};
    _selectionPreviewMatrix = null;
    _replaceCurrentPage(
      page.copyWith(
        strokes: remStrokes,
        textBoxes: remTexts,
        images: remImages,
        tables: remTables,
      ),
      recordUndo: true,
    );
  }

  NoteTable? get selectedTable =>
      currentPage.tables.where((t) => t.id == _selectedTableId).firstOrNull;
  NoteTextBox? get selectedBox => currentPage.textBoxes
      .where((t) => t.id == _selectedTextBoxId)
      .firstOrNull;

  int get typeColor => activeTool == ActiveTool.table
      ? selectedTable?.textColorValue ?? _tableColor ?? _inkColorValue
      : selectedBox?.colorValue ?? _textColor ?? _inkColorValue;

  double get typeSize => activeTool == ActiveTool.table
      ? selectedTable?.contentSize ?? _tableSize
      : selectedBox?.fontSize ?? _textSize;

  TextAlign get typeAlign => activeTool == ActiveTool.table
      ? selectedTable?.textAlign ?? _tableAlign
      : selectedBox?.textAlign ?? _textAlign;

  void setTypeStyle({
    TextAlign? align,
    double? size,
    int? color,
    bool useInk = false,
  }) {
    if (activeTool == ActiveTool.table) {
      if (!allowLayer('Tables')) return;
      final t = selectedTable;
      if (t == null) {
        if (align != null) _tableAlign = align;
        if (size != null) _tableSize = size;
        if (useInk || color != null) _tableColor = useInk ? null : color;
      } else {
        updateTable(
          t.copyWith(
            textAlign: align,
            fontSize: size,
            textColorValue: useInk ? _inkColorValue : color,
            rowHeights: size == null
                ? null
                : [for (final h in t.rowHeights) math.max(h, size * 1.85 + 10)],
          ),
          recordUndo: true,
        );
        return;
      }
    } else if (activeTool == ActiveTool.text) {
      if (!allowLayer('Text')) return;
      final t = selectedBox;
      if (t == null) {
        if (align != null) _textAlign = align;
        if (size != null) _textSize = size;
        if (useInk || color != null) _textColor = useInk ? null : color;
      } else {
        updateTextBox(
          t.copyWith(
            textAlign: align,
            fontSize: size,
            colorValue: useInk ? _inkColorValue : color,
            rect: size == null
                ? null
                : Rect.fromLTWH(
                    t.rect.left,
                    t.rect.top,
                    t.rect.width,
                    math.max(t.rect.height, size * 1.85 + 20),
                  ),
          ),
          recordUndo: true,
        );
        return;
      }
    }
    _notify();
  }

  NoteTextBox insertTextBoxAt(
    Offset pos, {
    String initialText = 'စာသား / Math ရိုက်ထည့်ပါ',
    bool isLatexMath = false,
  }) {
    final NoteTextBox box = NoteTextBox(
      id: _uuid.v4(),
      rect: Rect.fromLTWH(
        pos.dx.clamp(16.0, math.max(16.0, currentPage.pageSize.width - 376.0)),
        pos.dy.clamp(50.0, math.max(50.0, currentPage.pageSize.height - 136.0)),
        360,
        math.max(100.0, _textSize * 1.85 + 20),
      ),
      text: initialText,
      isLatexMath: isLatexMath,
      colorValue: _textColor ?? _inkColorValue,
      fontSize: _textSize,
      textAlign: _textAlign,
    );
    _selectedTextBoxId = box.id;
    _replaceCurrentPage(
      currentPage.copyWith(
        textBoxes: <NoteTextBox>[...currentPage.textBoxes, box],
      ),
      recordUndo: true,
    );
    return box;
  }

  void selectTextBox(String? id) {
    _selectedTextBoxId = id;
    _notify();
  }

  void updateTextBox(NoteTextBox updated, {bool recordUndo = false}) {
    final List<NoteTextBox> list = currentPage.textBoxes
        .map((NoteTextBox b) => b.id == updated.id ? updated : b)
        .toList();
    _replaceCurrentPage(
      currentPage.copyWith(textBoxes: list),
      recordUndo: recordUndo,
    );
  }

  void deleteTextBox(String id) {
    if (_selectedTextBoxId == id) _selectedTextBoxId = null;
    final List<NoteTextBox> list = currentPage.textBoxes
        .where((NoteTextBox b) => b.id != id)
        .toList();
    _replaceCurrentPage(
      currentPage.copyWith(textBoxes: list),
      recordUndo: true,
    );
  }

  void insertTableAt(Offset pos, {int rows = 3, int cols = 3}) {
    final rowHeight = math.max(62.0, _tableSize * 1.85 + 10);
    final width = math.min(
      168.0,
      math.max(48.0, (currentPage.pageSize.width - 40) / cols),
    );
    final NoteTable table = NoteTable(
      id: _uuid.v4(),
      origin: Offset(
        pos.dx.clamp(
          16.0,
          math.max(16.0, currentPage.pageSize.width - width * cols - 16),
        ),
        pos.dy.clamp(
          48.0,
          math.max(48.0, currentPage.pageSize.height - rowHeight * rows - 16),
        ),
      ),
      columnWidths: List<double>.filled(cols, width),
      rowHeights: List<double>.filled(rows, rowHeight),
      fontSize: _tableSize,
      textAlign: _tableAlign,
      borderColorValue: _inkColorValue,
      textColorValue: _tableColor ?? _inkColorValue,
      cells: List<List<String>>.generate(
        rows,
        (int r) => List<String>.generate(
          cols,
          (int c) => r == 0 ? 'Col ${c + 1}' : '',
        ),
      ),
    );
    _selectedTableId = table.id;
    _replaceCurrentPage(
      currentPage.copyWith(tables: <NoteTable>[...currentPage.tables, table]),
      recordUndo: true,
    );
  }

  void selectTable(String? id) {
    _selectedTableId = id;
    _notify();
  }

  void updateTable(NoteTable updated, {bool recordUndo = false}) {
    final List<NoteTable> list = currentPage.tables
        .map((NoteTable t) => t.id == updated.id ? updated : t)
        .toList();
    _replaceCurrentPage(
      currentPage.copyWith(tables: list),
      recordUndo: recordUndo,
    );
  }

  void deleteTable(String id) {
    if (_selectedTableId == id) _selectedTableId = null;
    final List<NoteTable> list = currentPage.tables
        .where((NoteTable t) => t.id != id)
        .toList();
    _replaceCurrentPage(currentPage.copyWith(tables: list), recordUndo: true);
  }

  // ------------------------ OCR & File Import/Export ------------------------
  void setOcrChoice(OcrRecognitionChoice choice) {
    _ocrChoice = choice;
    _notify();
  }

  void setOcrEngine(OcrEngineChoice engine) {
    _ocrEngine = engine;
    _notify();
  }

  void setGeminiApiKey(String key) {
    _geminiApiKey = key.trim();
    _notify();
  }

  Future<void> rememberKey() async {
    try {
      await PlatformFileService.ocrKey(_geminiApiKey);
      setStatus('Updated secure storage.');
    } catch (e) {
      setStatus('Key kept in memory only. Secure storage failed.');
    }
    _notify();
  }

  void setLanBridgeUrl(String url) {
    _lanBridgeUrl = url;
    _persistPreferences();
    _notify();
  }

  Future<void> toggleLanBridgeServer() async {
    try {
      if (isLanBridgeHosting) {
        await _ocr.stopLanBridgeServer();
        _statusMessage = 'LAN OCR Bridge stopped.';
      } else {
        final List<String> ips =
            await AppPreferencesService.localLanIpv4Addresses();
        if (ips.isNotEmpty) _localLanIp = ips.first;
        final int port = await _ocr.startLanBridgeServer();
        _statusMessage = 'Hosting LAN OCR Bridge at http://$_localLanIp:$port';
      }
    } on Object catch (e) {
      _statusMessage = 'LAN Bridge error: $e';
    }
    _notify();
  }

  Future<OcrResult> runOcrOnSelectionOrPage() async {
    _isBusy = true;
    _statusMessage = 'Running ${_ocrChoice.label}...';
    _notify();
    try {
      final visible = currentPage.filtered();
      Uint8List? png;
      if (_selectedStrokeIds.isNotEmpty) {
        final List<NoteStroke> sel = currentPage.strokes
            .where((NoteStroke s) => _selectedStrokeIds.contains(s.id))
            .toList();
        png = await PageRasterizer.renderStrokesForOcr(sel);
      } else if (visible.strokes.isNotEmpty &&
          visible.annotationImageBase64 == null) {
        png = await PageRasterizer.renderStrokesForOcr(visible.strokes);
      }
      png ??= await PageRasterizer.renderPagePng(
        currentPage.filtered(),
        pixelRatio: 2.0,
        liveBoundaryKey: _pageBoundaryKeys[currentPage.id],
      );

      final OcrResult res = await _ocr.recognize(
        pngBytes: png,
        choice: _ocrChoice,
        engine: _ocrEngine,
        geminiApiKey: _geminiApiKey,
        lanBridgeUrl: _lanBridgeUrl,
      );
      _statusMessage = 'OCR complete (${res.engineLabel})';
      return res;
    } finally {
      _isBusy = false;
      _notify();
    }
  }

  void insertOcrResultAsTextBox(
    OcrResult result, {
    bool replaceSelectedStrokes = false,
  }) {
    if (!allowLayer('Text') || !_finishBeforeToolChange()) return;
    final Rect targetRect = _selectedStrokeIds.isNotEmpty
        ? lassoSelectionBounds
        : const Rect.fromLTWH(80, 120, 420, 96);
    List<NoteStroke> strokes = currentPage.strokes;
    if (replaceSelectedStrokes && _selectedStrokeIds.isNotEmpty) {
      strokes = strokes
          .where((NoteStroke s) => !_selectedStrokeIds.contains(s.id))
          .toList();
      _selectedStrokeIds = const <String>{};
    }
    final NoteTextBox box = NoteTextBox(
      id: _uuid.v4(),
      rect: Rect.fromLTWH(
        targetRect.left.clamp(16.0, currentPage.pageSize.width - 280.0),
        targetRect.top.clamp(16.0, currentPage.pageSize.height - 96.0),
        math.max(260.0, targetRect.width + 40.0),
        math.max(76.0, targetRect.height + 24.0),
      ),
      text: result.text,
      isLatexMath: result.isLatexMath,
      colorValue: _inkColorValue,
    );
    _selectedTextBoxId = box.id;
    if (usingShapes) _resetShapeSession();
    _activeTool = ActiveTool.text;
    _replaceCurrentPage(
      currentPage.copyWith(
        strokes: strokes,
        textBoxes: <NoteTextBox>[...currentPage.textBoxes, box],
      ),
      recordUndo: true,
    );
  }

  Future<void> importAnnotationFile() async {
    final PickedFile? picked = await _files.pickFile(
      extensions: const <String>['png', 'jpg', 'jpeg', 'pdf'],
    );
    if (picked == null) return;
    await _importPickedAnnotation(picked);
  }

  Future<Size> _detectPageSizeForPng(Uint8List pngBytes, Size fallback) async {
    // PNG dimensions live in IHDR. Avoid allocating a second full image for every PDF page.
    if (pngBytes.length >= 24 &&
        pngBytes[0] == 137 &&
        pngBytes[1] == 80 &&
        pngBytes[2] == 78 &&
        pngBytes[3] == 71) {
      final header = ByteData.sublistView(pngBytes);
      final w = header.getUint32(16), h = header.getUint32(20);
      if (w > 0 && h > 0) {
        return w <= h * 1.05
            ? const Size(900, 1272)
            : w / h > 1.55
            ? const Size(1440, 810)
            : const Size(1272, 900);
      }
    }
    final ui.Image? img = await PageRasterizer.decodeAnnotation(
      base64Encode(pngBytes),
    );
    if (img == null) return fallback;
    final bool landscape = img.width > img.height * 1.05;
    final double ratio = img.width / math.max(1, img.height);
    img.dispose();
    if (landscape) {
      return ratio > 1.55 ? const Size(1440, 810) : const Size(1272, 900);
    }
    return const Size(900, 1272);
  }

  Future<void> _importPickedAnnotation(PickedFile picked) async {
    _isBusy = true;
    _statusMessage = 'Importing ${picked.name}...';
    _notify();
    try {
      if (picked.isPdf) {
        final count = await _files.pdfPageCount(picked.bytes);
        if (count < 1) throw const FormatException('No readable PDF pages.');
        final range = chooseRange == null || count == 1
            ? (0, count)
            : await chooseRange!('Import PDF pages', count);
        if (range == null) {
          setStatus('Import cancelled');
          return;
        }
        final imported = <NotePage>[];
        final many = range.$2 - range.$1 > 200;
        var bytesRead = 0;
        for (int index = range.$1; index < range.$2; index += 4) {
          setStatus('Importing ${index + 1} / ${range.$2}…');
          final batch = await _files.renderPdfPages(
            picked.bytes,
            startPage: index,
            targetWidth: many ? 1200 : 1800,
            maxPages: math.min(4, range.$2 - index),
          );
          if (batch.length != math.min(4, range.$2 - index)) {
            throw StateError('Unreadable PDF page in batch ${index + 1}');
          }
          for (final png in batch) {
            bytesRead += png.length;
            if (bytesRead > (Platform.isAndroid ? 80 : 240) * 1024 * 1024) {
              throw StateError(
                'This scan is large. Import a smaller range of pages.',
              );
            }
            final size = await _detectPageSizeForPng(png, currentPage.pageSize);
            imported.add(
              NotePage(
                id: _uuid.v4(),
                title: '${picked.name} (${range.$1 + imported.length + 1})',
                pageSize: size,
                template: PageTemplateType.blank,
                annotationImageBase64: base64Encode(png),
              ),
            );
          }
        }
        _rememberDocument();
        final pages = List.of(_document.pages);
        final pg = currentPage;
        final blank =
            pg.strokes.isEmpty &&
            pg.textBoxes.isEmpty &&
            pg.images.isEmpty &&
            pg.tables.isEmpty &&
            pg.annotationImageBase64 == null;
        int insertion = currentPageIndex;
        if (blank) {
          pages.removeAt(insertion);
        } else {
          insertion++;
        }
        pages.insertAll(insertion, imported);
        _currentPageIndex = insertion;
        _document = _document.copyWith(
          pages: pages,
          updatedAtIso: DateTime.now().toIso8601String(),
        );
        clearSelection(notify: false);
        await _syncCurrentPageAnnotation();
        requestFitPage();
        _scheduleAutoSave();
        _statusMessage = 'Imported ${imported.length} PDF page(s).';
      } else {
        _replaceCurrentPage(
          currentPage.copyWith(
            edgeToEdge: false,
            annotationImageBase64: base64Encode(picked.bytes),
            quarterTurns: 0,
          ),
          recordUndo: true,
        );
        await _syncCurrentPageAnnotation();
        _statusMessage = 'Imported image annotation.';
      }
    } on Object catch (e) {
      _statusMessage = 'Import failed: $e';
    } finally {
      _isBusy = false;
      _notify();
    }
  }

  Future<void> exportCurrentPagePng() async {
    _isBusy = true;
    _notify();
    try {
      final Uint8List png = await PageRasterizer.renderPagePng(
        currentPage.filtered(),
        pixelRatio: 2.0,
        liveBoundaryKey: _pageBoundaryKeys[currentPage.id],
      );
      final String? saved = await _files.saveFile(
        suggestedName: '${_document.title}_page_${currentPageIndex + 1}.png',
        bytes: png,
      );
      if (saved != null) _statusMessage = 'Saved PNG: $saved';
    } on Object catch (e) {
      _statusMessage = 'Export failed: $e';
    } finally {
      _isBusy = false;
      _notify();
    }
  }

  Future<void> exportNotebookFile() async {
    final Uint8List bytes = NoteStorageService.encode(_document);
    final String? saved = await _files.saveFile(
      suggestedName: '${_document.title}.tmnotes',
      bytes: bytes,
    );
    if (saved != null) setStatus('Saved notebook: $saved');
  }

  Future<void> openNotebookFile() async {
    if ((isAutoSaving || saveFailed || splineCount >= 2) && !await _flush()) {
      return;
    }
    final PickedFile? picked = await _files.pickFile(
      extensions: const <String>['tmnotes', 'json', 'pdf'],
    );
    if (picked == null) return;
    if (picked.isPdf) {
      await _importPickedAnnotation(picked);
      return;
    }
    await importNotebookBytes(picked.bytes);
  }
}
