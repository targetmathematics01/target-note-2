import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';
import 'package:crypto/crypto.dart';

import '../../../../data/services/update_service.dart';
import '../../../../data/services/local_protection.dart';
import '../../../../data/services/app_preferences_service.dart';
import '../../../../data/services/note_storage_service.dart';
import '../../../../data/services/notebook_sync.dart';
import '../../../../data/services/sync_location.dart';
import '../../../../data/services/ocr_service.dart';
import '../../../../data/services/pdf_export_service.dart';
import '../../../../data/services/platform_file_service.dart';
import '../../../../domain/models/geometry_tool_models.dart';
import '../../../../domain/models/note_models.dart';
import '../../../../domain/use_cases/auto_shape_recognizer.dart';
import '../../../../domain/use_cases/compass_arc_builder.dart';
import '../../../../domain/use_cases/coordinate_axes_builder.dart';
import '../../../../domain/use_cases/eraser_engine.dart';
import '../../../../domain/use_cases/ink_match.dart';
import '../../../../domain/use_cases/function_plotter.dart';
import '../../../../domain/use_cases/highlighter_engine.dart';
import '../../../../domain/use_cases/lasso_engine.dart';
import '../../../../domain/use_cases/alignment_guides.dart';
import '../../../../domain/use_cases/trace_curve_fitter.dart';
import '../../../../domain/use_cases/shape_builder.dart';
import '../../../../domain/use_cases/shape_edit.dart';
import '../../canvas/page_rasterizer.dart';
import '../toolbar_tool.dart';
import 'laser_controller.dart';

part 'notebook_studio.dart';
part 'ink_search.dart';
part 'notebook_shapes.dart';
part 'notebook_move.dart';
part 'notebook_view_model_actions.dart';
part 'notebook_view_model_elements.dart';
part 'notebook_view_model_gestures.dart';
part 'notebook_view_model_io_ocr.dart';

typedef _Edit = ({
  NotePage page,
  List<NotePage>? document,
  int index,
  Set<String>? affected,
  String? focus,
});

class NotebookViewModel extends ChangeNotifier {
  NotebookViewModel({
    NoteStorageService? storageService,
    PlatformFileService? fileService,
    OcrService? ocrService,
    AppPreferencesService? preferencesService,
  }) : _storage = storageService ?? NoteStorageService(),
       _files = fileService ?? PlatformFileService(),
       _ocr = ocrService ?? OcrService(),
       _prefs = preferencesService ?? AppPreferencesService() {
    _document = _createDefaultDocument();
  }

  LocalProtection? protection;
  Future<void> startProtection({bool initial = true}) async {
    final dir = await _storage.rootDirectory();
    if (_closed) return;
    final manager = protection = LocalProtection(_storage, dir);
    _storage.onCommitted = manager.schedule;
    manager.addListener(() {
      if (manager.error != null && !_closed) setStatus(manager.error);
    });
    if (initial) unawaited(manager.all());
  }

  final NoteStorageService _storage;
  final PlatformFileService _files;
  final OcrService _ocr;
  final AppPreferencesService _prefs;
  final Uuid _uuid = const Uuid();

  late final autoSync = NotebookSync(
    _storage,
    ready: () =>
        !_closed &&
        !isDrawing &&
        !canvasContact &&
        !_openingNotebook &&
        !isAutoSaving &&
        !saveFailed &&
        splineCount == 0 &&
        recording == null,
    onReceived: _receivedNotebook,
    readTools: () => {
      'toolbarTools': _toolbarTools.map((tool) => tool.name).toList(),
      'favoritePens': _favoritePenPresets.map((p) => p.toJson()).toList(),
      'savedColors': _savedColors,
    },
    ensureToolsSaved: () => _writePreferences(requiredForSync: true),
    applyTools: (settings) async {
      _toolbarTools = ToolbarTool.restore(settings['toolbarTools']);
      _favoritePenPresets = (settings['favoritePens'] as List)
          .cast<Map<String, dynamic>>()
          .map(PenFavoritePreset.fromJson)
          .toList();
      _savedColors = List<int>.unmodifiable(
        (settings['savedColors'] as List).cast<int>(),
      );
      _notify();
      await _writePreferences(requiredForSync: true);
    },
  );

  Future<void> _receivedNotebook(NotebookDocument incoming) async {
    if (_closed) return;
    if (_document.id == incoming.id &&
        !isDrawing &&
        !canvasContact &&
        !isAutoSaving &&
        !saveFailed &&
        splineCount == 0) {
      final oldPage = currentPage.id;
      final fallback = currentPageIndex;
      final index = incoming.pages.indexWhere((page) => page.id == oldPage);
      // The sending device may have a different screen aspect ratio.
      // Keep this window's fill-frame geometry and viewport on incoming edits.
      if (index >= 0 &&
          currentPage.edgeToEdge &&
          incoming.pages[index].edgeToEdge &&
          incoming.pages[index].annotationImageBase64 == null) {
        final pages = List<NotePage>.of(incoming.pages);
        pages[index] = pages[index].copyWith(pageSize: currentPage.pageSize);
        incoming = incoming.copyWith(pages: pages);
      }
      final incomingById = {for (final page in incoming.pages) page.id: page};
      final unchanged = <String>{};
      final tracked = {
        for (final edit in [..._undo, ..._redo])
          if (edit.document == null) edit.page.id,
      };
      for (final page in _document.pages.where((p) => tracked.contains(p.id))) {
        final next = incomingById[page.id];
        if (next != null && pageFingerprint(page) == pageFingerprint(next)) {
          unchanged.add(page.id);
        }
      }
      // A whole-book snapshot must never replay another device's pages.
      for (final history in [_undo, _redo]) {
        history.removeWhere(
          (step) => step.document != null || !unchanged.contains(step.page.id),
        );
      }
      _document = incoming;
      _journalBase = incoming;
      _currentPageIndex = index < 0
          ? fallback.clamp(0, incoming.pages.length - 1)
          : index;
      clearSelection(notify: false);
      final remaining = incoming.pages.map((p) => p.id).toSet();
      _pageBoundaryKeys.removeWhere((id, _) => !remaining.contains(id));
      _notify();
      await _syncCurrentPageAnnotation();
    }
    final file = await _storage.notebookFile(incoming.id);
    _savedNotebooks = [
      NotebookSummary(
        id: incoming.id,
        title: incoming.title,
        updatedAtIso: incoming.updatedAtIso,
        pageCount: incoming.pages.length,
        filePath: file.path,
        folderTag: incoming.folderTag,
      ),
      ..._savedNotebooks.where((item) => item.id != incoming.id),
    ]..sort((a, b) => b.updatedAtIso.compareTo(a.updatedAtIso));
    if (!_closed) setStatus('Synced “${incoming.title}”');
  }

  Future<void> connectSync(SyncLocation target, SyncPick mode) async {
    if (!await _flush()) {
      throw StateError('Finish saving before enabling Auto Sync.');
    }
    await autoSync.connect(target, mode, _document.id);
    final id = autoSync.linkedId;
    if (mode == SyncPick.open &&
        id != null &&
        id != _document.id &&
        !autoSync.failed &&
        !_closed) {
      await switchNotebook(id);
    }
  }

  Directory? recording;
  Stopwatch? _clock;
  bool microphone = false, external = false;
  Timer? _frameTimer;
  Future<void> _frameQueue = Future.value();
  NotePage? _lastFrame;
  static const studioChannel = MethodChannel('target_note/platform_files');
  String inkLayer = 'Ink';
  bool presenting = false,
      floating = false,
      curtain = false,
      spotlight = false,
      expandPaper = false;
  NotePage? reference;
  late NotebookDocument _document;
  List<NotebookSummary> _savedNotebooks = const <NotebookSummary>[];
  int _currentPageIndex = 0;

  // Immutable snapshots share unchanged page, stroke and image objects.
  final _undo = <_Edit>[];
  final _redo = <_Edit>[];

  // Decoded annotation image cache & RepaintBoundary keys keyed by pageId
  final Map<String, ui.Image?> _annotationCache = <String, ui.Image?>{};
  final Map<String, String?> _annotationHashCache = <String, String?>{};
  final Map<String, GlobalKey> _pageBoundaryKeys = <String, GlobalKey>{};

  // Zoom, viewport & input mode state
  double _zoomScale = 1.0;
  bool _zoomLocked = false;
  bool get zoomLocked => _zoomLocked;
  int _zoomRevision = 0;
  ZoomRequest? _pendingZoomRequest;
  PageViewMode _pageViewMode = PageViewMode.singlePage;
  bool _stylusOnlyPalmRejection = false;
  bool _isSpacePanPressed = false;
  bool _compactTeachingMode = false;

  // Active tool & style settings
  List<ToolbarTool> _toolbarTools = ToolbarTool.defaults;
  List<ToolbarTool> get toolbarTools => _toolbarTools;

  void setToolbarTools(Iterable<ToolbarTool> tools) {
    _toolbarTools = List.unmodifiable(tools.toSet());
    _persistPreferences();
    _notify();
  }

  ActiveTool _activeTool = ActiveTool.pen;
  // A manual colour selection always wins, including when switching pages.
  int? _pickedInk;
  bool get useDarkPalette =>
      darkMode || PaperInk.dark(currentPage.backgroundColor);
  List<int> get writingColors =>
      useDarkPalette ? PaperInk.darkPresets : PaperInk.presets;
  int get _inkColorValue =>
      _pickedInk ??
      (useDarkPalette ? PaperInk.darkDefault : PaperInk.presets.first);
  set _inkColorValue(int value) => _pickedInk = value;
  int _highlighterColorValue = HighlighterPreset.presets.first.colorValue;
  StrokeWeightPreset _strokeWeight = StrokeWeightPreset.normal;
  LinePatternStyle _linePatternStyle = LinePatternStyle.solid;
  LineArrowStyle _lineArrowStyle = LineArrowStyle.none;
  PenTipStyle _penTipStyle = PenTipStyle.ballpoint;
  bool _shapeFillEnabled = false;
  TextAlign _tableAlign = TextAlign.left, _textAlign = TextAlign.left;
  int? _tableColor;
  int? _textColor;
  double _tableSize = 26, _textSize = 28;
  CoordinateAxesPreset _axesPreset = CoordinateAxesPreset.fourQuadrant;
  int _laserColorValue = LaserController.colors['Red']!;
  HighlighterMode _highlighterMode = HighlighterMode.freehand;
  EraserMode _eraserMode = EraserMode.partialSegment;
  double _eraserRadius = 16.0;
  bool _eraserHighlighterOnly = false;
  bool _drawAndHoldEnabled = true;

  // Resizable geometry instruments
  StraightRulerState _straightRuler = const StraightRulerState();
  ProtractorState _protractor = const ProtractorState();
  SetSquareState _setSquare45 = const SetSquareState(
    variant: SetSquareVariant.deg45,
  );
  SetSquareState _setSquare3060 = const SetSquareState(
    variant: SetSquareVariant.deg3060,
    origin: Offset(460, 560),
  );
  CompassState _compass = const CompassState();

  final _shape = _ShapeSession();

  // Live gesture state
  int? _activePointerId;
  // Raw viewport input also covers resize, rotate and geometry gestures
  // handled outside the drawing engine.
  bool canvasContact = false;
  Offset? _moveStart;
  bool _alignObjects = true;
  AlignmentGuides? _guideTargets;
  ({double? x, double? y})? _guides;
  ({double? x, double? y})? get moveGuides =>
      _moveStart == null ? null : _guides;
  bool get alignObjects => _alignObjects;
  void toggleGuides() {
    _alignObjects = !_alignObjects;
    _guides = null;
    _notify();
  }

  int? _lockedSnapEdgeId;
  List<InkPoint> _rawGesturePoints = <InkPoint>[];
  NoteStroke? _activeStroke;
  bool _strokeSnappedByHold = false;
  Timer? _holdSnapTimer;
  Offset? _lastEraserPoint;
  Offset? _eraserCursor;
  bool _eraserPushedUndo = false;

  // Lasso, Text, Image & Table selection + Clipboard + Laser state
  List<Offset> _lassoPolygon = const <Offset>[];
  Set<String> _selectedStrokeIds = const <String>{};
  Set<String> _selectedLassoTextIds = const <String>{};
  Set<String> _selectedLassoImageIds = const <String>{};
  Set<String> _selectedLassoTableIds = const <String>{};
  Matrix4? _selectionPreviewMatrix;
  String? _selectedTextBoxId;
  String? _selectedTableId;
  String? _selectedImageId;
  NoteClipboardData? _clipboard;
  int? _ignoredSystemClipboardHash;
  final laser = LaserController();

  // OCR settings & status
  OcrRecognitionChoice _ocrChoice = Platform.isAndroid
      ? OcrRecognitionChoice.textOnly
      : OcrRecognitionChoice.mathOnly;
  OcrEngineChoice _ocrEngine = OcrEngineChoice.bundledOffline;
  String _geminiApiKey = '';
  String _lanBridgeUrl = 'http://192.168.1.10:8787';
  String _localLanIp = '127.0.0.1';
  bool _isBusy = false;
  bool _isAutoSaving = false;
  String? _statusMessage;
  Timer? _saveDebounce;
  Timer? _saveDeadline;
  NotebookDocument? _journalBase;
  bool _autoWriteInFlight = false;
  bool get recoveryPending => _storage.recoverySource(_document.id) != null;

  void _showRecovery() {
    final source = _storage.recoverySource(_document.id);
    if (_storage.recoveryBlocked(_document.id)) {
      saveFailed = true;
      _statusMessage =
          'Recovered from $source. Free storage and tap Retry save. Sync paused.';
    } else {
      _statusMessage = source == null
          ? 'Recovered notebook. Review the latest file in Auto Sync.'
          : 'Recovered from $source. Save to keep it. Sync paused until review.';
    }
  }

  // Favorite Pen Presets (4 one-tap slots) & Custom Saved Math Stamps
  List<PenFavoritePreset> _favoritePenPresets = _defaultFavoritePens();
  List<NoteStampItem> _customStamps = const <NoteStampItem>[];

  static List<PenFavoritePreset> _defaultFavoritePens() =>
      const <PenFavoritePreset>[
        PenFavoritePreset(
          label: 'Blue Normal',
          colorValue: 0xFF1A3FA0,
          weightName: 'normal',
        ),
        PenFavoritePreset(
          label: 'Red Thin',
          colorValue: 0xFFDC2626,
          weightName: 'thin',
        ),
        PenFavoritePreset(
          label: 'Slate Fine',
          colorValue: 0xFF0F172A,
          weightName: 'extraThin',
        ),
        PenFavoritePreset(
          label: 'Green Bold',
          colorValue: 0xFF059669,
          weightName: 'thick',
        ),
        PenFavoritePreset(
          label: 'Violet',
          colorValue: 0xFF7C3AED,
          weightName: 'normal',
        ),
        PenFavoritePreset(
          label: 'Orange',
          colorValue: 0xFFD97706,
          weightName: 'thick',
        ),
        PenFavoritePreset(
          label: 'Cyan',
          colorValue: 0xFF0284C7,
          weightName: 'thin',
        ),
        PenFavoritePreset(
          label: 'Pink',
          colorValue: 0xFFBE185D,
          weightName: 'normal',
        ),
      ];

  // Public getters
  NotebookDocument get document => _document;
  List<NotebookSummary> get savedNotebooks => _savedNotebooks;
  int get currentPageIndex =>
      _currentPageIndex.clamp(0, _document.pages.length - 1);
  NotePage get currentPage => _document.pages[currentPageIndex];
  ui.Image? get currentAnnotationImage => _annotationCache[currentPage.id];
  ui.Image? annotationImageFor(String pageId) => _annotationCache[pageId];
  GlobalKey boundaryKeyForPage(String pageId) =>
      _pageBoundaryKeys.putIfAbsent(pageId, GlobalKey.new);

  double get zoomScale => _zoomScale;
  ZoomRequest? get pendingZoomRequest => _pendingZoomRequest;
  PageViewMode get pageViewMode => _pageViewMode;
  bool get stylusOnlyPalmRejection => _stylusOnlyPalmRejection;
  bool get isSpacePanPressed => _isSpacePanPressed;
  bool get compactTeachingMode => _compactTeachingMode;

  ActiveTool get activeTool => _activeTool;
  int get inkColorValue => _inkColorValue;
  Color get inkColor => currentPage.ink.color(_inkColorValue);
  int get highlighterColorValue => _highlighterColorValue;
  Color get highlighterColor => currentPage.ink.color(_highlighterColorValue);
  StrokeWeightPreset get strokeWeight => _strokeWeight;
  LinePatternStyle get linePatternStyle => _linePatternStyle;
  LineArrowStyle get lineArrowStyle => _lineArrowStyle;
  PenTipStyle get penTipStyle => _penTipStyle;
  bool get shapeFillEnabled => _shapeFillEnabled;
  CoordinateAxesPreset get axesPreset => _axesPreset;
  int get laserColorValue => _laserColorValue;

  HighlighterMode get highlighterMode => _highlighterMode;
  EraserMode get eraserMode => _eraserMode;
  double get eraserRadius => _eraserRadius;
  bool get eraserHighlighterOnly => _eraserHighlighterOnly;
  bool get drawAndHoldEnabled => _drawAndHoldEnabled;

  StraightRulerState get straightRuler => _straightRuler;
  ProtractorState get protractor => _protractor;
  SetSquareState get setSquare45 => _setSquare45;
  SetSquareState get setSquare3060 => _setSquare3060;
  CompassState get compass => _compass;

  bool get isDrawing => _activePointerId != null;
  NoteStroke? get activeStroke => _activeStroke;
  Offset? get eraserCursor => _eraserCursor;
  List<Offset> get lassoPolygon => _lassoPolygon;
  Set<String> get selectedStrokeIds => _selectedStrokeIds;
  Set<String> get selectedLassoTextIds => _selectedLassoTextIds;
  Set<String> get selectedLassoImageIds => _selectedLassoImageIds;
  Set<String> get selectedLassoTableIds => _selectedLassoTableIds;
  Matrix4? get selectionPreviewMatrix => _selectionPreviewMatrix;
  String? get selectedTextBoxId => _selectedTextBoxId;
  String? get selectedTableId => _selectedTableId;
  String? get selectedImageId => _selectedImageId;
  bool get canPaste => _clipboard != null && !_clipboard!.isEmpty;

  bool get hasLassoSelection =>
      _selectedStrokeIds.isNotEmpty ||
      _selectedLassoTextIds.isNotEmpty ||
      _selectedLassoImageIds.isNotEmpty ||
      _selectedLassoTableIds.isNotEmpty;

  Rect get lassoSelectionBounds => !hasLassoSelection
      ? Rect.zero
      : LassoEngine.computeCombinedPageSelectionBounds(
          page: currentPage,
          strokeIds: _selectedStrokeIds,
          textIds: _selectedLassoTextIds,
          imageIds: _selectedLassoImageIds,
          tableIds: _selectedLassoTableIds,
        );

  OcrRecognitionChoice get ocrChoice => _ocrChoice;
  OcrEngineChoice get ocrEngine => _ocrEngine;
  String get geminiApiKey => _geminiApiKey;
  String get lanBridgeUrl => _lanBridgeUrl;
  bool get isLanBridgeHosting => _ocr.activeLanPort != null;
  int? get lanBridgePort => _ocr.activeLanPort;
  String get lanBridgeDisplayUrl =>
      'http://$_localLanIp:${lanBridgePort ?? 8787}';
  bool get hasLocalOfflineOcr =>
      Platform.isAndroid || _ocr.locateOfflineRuntime() != null;
  bool get isBusy => _isBusy;
  bool get isAutoSaving => _isAutoSaving;
  String? get statusMessage => _statusMessage;
  List<PenFavoritePreset> get favoritePenPresets => _favoritePenPresets;
  List<NoteStampItem> get customStamps => _customStamps;

  bool get canUndo => _historyIndex(_undo) >= 0 || splineCount > 0;
  bool get canRedo => _historyIndex(_redo) >= 0 && splineCount == 0;

  static const List<int> inkPalette = PaperInk.presets;
  List<int> _savedColors = const [];
  List<int> get savedColors => _savedColors;
  void setSavedColors(List<int> values) {
    _savedColors = List.unmodifiable(values.toSet().take(12));
    _persistPreferences();
    _notify();
  }

  static const List<int> paperPalette = <int>[
    0xFFFFFDF7,
    0xFFFFFFFF,
    0xFFF8FAFC,
    0xFFFEF9C3,
    0xFFECFDF5,
    0xFFF0F9FF,
    0xFF1E293B,
    0xFF0F172A,
    0xFF000000,
  ];

  NotebookDocument _createDefaultDocument({String title = 'Target Note 1'}) {
    return NotebookDocument(
      id: _uuid.v4(),
      title: title,
      updatedAtIso: DateTime.now().toIso8601String(),
      pages: <NotePage>[
        NotePage(
          id: _uuid.v4(),
          title: 'Page 1',
          edgeToEdge: true,
          backgroundColorValue: darkMode ? 0xff000000 : paperPalette.first,
        ),
      ],
    );
  }

  Future<void> initialize() async {
    try {
      final Map<String, dynamic> savedPrefs = await _prefs.load();
      final views = savedPrefs['notebookViews'];
      if (views is Map<String, dynamic>) {
        for (final e in views.entries) {
          final value = e.value;
          if (value is Map<String, dynamic>) _views[e.key] = value;
        }
      }
      _savedColors = List<int>.unmodifiable(
        (savedPrefs['savedColors'] as List? ?? [])
            .whereType<int>()
            .where((v) => v >= 0xff000000 && v <= 0xffffffff)
            .toSet()
            .take(12),
      );
      _toolbarTools = ToolbarTool.restore(savedPrefs['toolbarTools']);
      // Migrate existing layouts once, leaving other pins in the user's order.
      if (savedPrefs['hasMoveTool'] != true &&
          _toolbarTools.contains(ToolbarTool.text) &&
          !_toolbarTools.contains(ToolbarTool.move)) {
        final pins = [..._toolbarTools]
          ..insert(
            _toolbarTools.indexOf(ToolbarTool.text) + 1,
            ToolbarTool.move,
          );
        _toolbarTools = List.unmodifiable(pins);
      }
      // Bring Lasso out of More once for pre-upgrade custom layouts.
      // Future explicit changes through Customize Toolbar take precedence.
      if (savedPrefs['hasMoveTool'] == true &&
          savedPrefs['hasLassoPin'] != true &&
          !_toolbarTools.contains(ToolbarTool.lasso)) {
        final pins = [..._toolbarTools];
        final move = pins.indexOf(ToolbarTool.move);
        pins.insert(move < 0 ? pins.length : move + 1, ToolbarTool.lasso);
        _toolbarTools = List.unmodifiable(pins);
      }
      final locked = savedPrefs['lockedZoom'];
      if (locked is num && locked.isFinite && locked > 0) {
        _zoomScale = locked.toDouble().clamp(.01, 4.0);
        _zoomLocked = true;
      }
      darkMode = savedPrefs['darkMode'] == true;
      updateFeed = UpdateService.initialFeed(savedPrefs);
      checkAtLaunch = UpdateService.initialAutoCheck(savedPrefs);
      try {
        _geminiApiKey = await PlatformFileService.ocrKey();
      } catch (_) {
        _statusMessage =
            'Secure storage unavailable. Enter a key for this session.';
      }
      _lanBridgeUrl = savedPrefs['lanBridgeUrl'] as String? ?? _lanBridgeUrl;
      _stylusOnlyPalmRejection =
          savedPrefs['palmRejection'] as bool? ?? _stylusOnlyPalmRejection;
      final String? tipName = savedPrefs['penTipStyle'] as String?;
      if (tipName != null) {
        _penTipStyle = PenTipStyle.values.firstWhere(
          (PenTipStyle e) => e.name == tipName,
          orElse: () => PenTipStyle.ballpoint,
        );
      }
      final List<dynamic>? rawPens =
          savedPrefs['favoritePens'] as List<dynamic>?;
      if (rawPens != null && rawPens.length >= 4) {
        _favoritePenPresets = rawPens
            .take(12)
            .map(
              (dynamic e) =>
                  PenFavoritePreset.fromJson(e as Map<String, dynamic>),
            )
            .toList();
      }
      if (_favoritePenPresets.length < 8) {
        _favoritePenPresets = [
          ..._favoritePenPresets,
          ..._defaultFavoritePens().skip(_favoritePenPresets.length),
        ];
      }
      final List<dynamic>? rawStamps =
          savedPrefs['customStamps'] as List<dynamic>?;
      if (rawStamps != null) {
        _customStamps = rawStamps
            .map(
              (dynamic e) => NoteStampItem.fromJson(e as Map<String, dynamic>),
            )
            .toList();
      }
      final List<String> ips =
          await AppPreferencesService.localLanIpv4Addresses();
      if (ips.isNotEmpty) _localLanIp = ips.first;

      _savedNotebooks = await _storage.listNotebooks();
      if (_closed) return;
      if (_savedNotebooks.isNotEmpty) {
        final last = _savedNotebooks.firstWhere(
          (n) => n.id == savedPrefs['lastNotebook'],
          orElse: () => _savedNotebooks.first,
        );
        _document = await _storage.load(last.id);
        if (last.recovered || recoveryPending) _showRecovery();
        _restoreView();
        await _syncCurrentPageAnnotation();
      } else {
        if (darkMode) _document = _createDefaultDocument();
        await _storage.save(_document);
        _savedNotebooks = await _storage.listNotebooks();
      }
      if (!_closed) {
        _journalBase = _document;
        _canSaveView = true;
        _rememberView();
        await autoSync.initialize();
      }
    } on Object catch (e) {
      saveFailed = true;
      _statusMessage = 'Storage init notice: $e';
    }
    notifyListeners();
  }

  final _views = <String, Map<String, dynamic>>{};
  Timer? _viewTimer;
  bool _canSaveView = false;
  ({double scale, Offset center})? _pendingView;

  ({double scale, Offset center})? takeViewport() {
    final view = _pendingView;
    _pendingView = null;
    return view;
  }

  void _restoreView() {
    _pendingView = null;
    _currentPageIndex = 0;
    final v = _views[_document.id];
    if (v == null) return;
    final index = _document.pages.indexWhere((page) => page.id == v['page']);
    if (index < 0) return;
    _currentPageIndex = index;
    _pageViewMode = PageViewMode.values.firstWhere(
      (mode) => mode.name == v['mode'],
      orElse: () => PageViewMode.singlePage,
    );
    final z = v['scale'], x = v['x'], y = v['y'];
    if (z is num &&
        z.isFinite &&
        z >= .01 &&
        z <= 4 &&
        x is num &&
        x.isFinite &&
        x.abs() < 1e8 &&
        y is num &&
        y.isFinite &&
        y.abs() < 1e8) {
      if (!_zoomLocked) _zoomScale = z.toDouble();
      _pendingView = (
        scale: _zoomScale,
        center: Offset(x.toDouble(), y.toDouble()),
      );
    }
  }

  // Store the scene centre relative to the current sheet, independent of
  // window size and of pages inserted above it on another device.
  void recordViewport(double scale, Offset center, {required bool fit}) =>
      _rememberView(scale: scale, center: center, fit: fit);

  void _rememberView({double? scale, Offset? center, bool fit = false}) {
    if (!_canSaveView || _closed) return;
    final v = _views[_document.id];
    if (scale == null &&
        v?['page'] == currentPage.id &&
        v?['mode'] == _pageViewMode.name) {
      return;
    }
    _views[_document.id] = {
      'page': currentPage.id,
      'mode': _pageViewMode.name,
      if (!fit && center != null && scale != null) ...{
        'scale': scale,
        'x': center.dx,
        'y': center.dy,
      },
    };
    _viewTimer?.cancel();
    _viewTimer = Timer(
      const Duration(milliseconds: 400),
      () => unawaited(saveView()),
    );
  }

  Future<void> saveView() async {
    if (!_canSaveView || _closed) return;
    _viewTimer?.cancel();
    _viewTimer = null;
    await _writePreferences();
  }

  void _persistPreferences() {
    unawaited(_writePreferences());
    if (autoSync.syncTools) autoSync.schedule();
  }

  Future<void> _writePreferences({bool requiredForSync = false}) async {
    try {
      await _prefs.save(<String, dynamic>{
        'notebookViews': Map.of(_views),
        'lastNotebook': _document.id,
        'savedColors': _savedColors,
        'hasMoveTool': true,
        'hasLassoPin': true,
        'toolbarTools': _toolbarTools.map((tool) => tool.name).toList(),
        'darkMode': darkMode,
        'updateFeed': updateFeed,
        'updateFeedSet': true,
        'checkAtLaunch': checkAtLaunch,
        'lanBridgeUrl': _lanBridgeUrl,
        if (_zoomLocked) 'lockedZoom': _zoomScale,
        'palmRejection': _stylusOnlyPalmRejection,
        'penTipStyle': _penTipStyle.name,
        'favoritePens': _favoritePenPresets
            .map((PenFavoritePreset p) => p.toJson())
            .toList(),
        'customStamps': _customStamps
            .map((NoteStampItem s) => s.toJson())
            .toList(),
      });
    } catch (e) {
      if (!_closed) {
        setStatus('Settings could not be saved. Check storage and retry.');
      }
      if (requiredForSync) rethrow;
    }
  }

  Future<Directory> get localLibrary => _storage.rootDirectory();
  Future<Directory> prepareUpdate() async {
    if (recording != null || canvasContact || isDrawing) {
      throw StateError('Stop recording and finish drawing first.');
    }
    if (!await _flush(manual: true)) {
      throw StateError('Save your notebook before updating.');
    }
    await autoSync.flush();
    final saved = _revision;
    final checkpoint = await UpdateRollback.checkpoint(await localLibrary);
    if (saved != _revision ||
        isAutoSaving ||
        saveFailed ||
        isDrawing ||
        splineCount > 0) {
      throw StateError('The notebook changed. Save before updating.');
    }
    return checkpoint;
  }

  String updateFeed = UpdateService.defaultFeed;
  bool checkAtLaunch = UpdateService.defaultFeed.isNotEmpty;
  bool showUpdateNotice = false;
  int _updateRequest = 0;

  void dismissUpdateNotice() {
    if (!showUpdateNotice) return;
    showUpdateNotice = false;
    _notify();
  }

  ReleaseInfo? availableUpdate;
  bool darkMode = false;
  void toggleDark() {
    darkMode = !darkMode;
    _persistPreferences();
    _notify();
  }

  void setUpdateFeed(String value, bool auto) {
    _updateRequest++;
    showUpdateNotice = false;
    updateFeed = value.trim();
    checkAtLaunch = auto && updateFeed.isNotEmpty;
    availableUpdate = null;
    _persistPreferences();
    _notify();
  }

  Future<void> checkUpdates({
    bool silent = false,
    Future<ReleaseInfo?> Function(String) fetch = UpdateService.check,
  }) async {
    final feed = updateFeed;
    if (_closed || feed.isEmpty || (silent && !checkAtLaunch)) return;
    final request = ++_updateRequest;
    try {
      final release = await fetch(feed);
      if (request != _updateRequest || _closed) return;
      availableUpdate = release;
      showUpdateNotice = silent && release != null;
      if (silent) {
        // Preserve save and recovery messages even if a check finishes later.
        _notify();
      } else {
        setStatus(
          release == null
              ? 'Up to date'
              : 'Target Note ${release.version} available',
        );
      }
    } catch (e) {
      if (!silent) rethrow;
    }
  }

  String get pairingCode => _ocr.pairingCode;
  void setPairingCode(String value) {
    _ocr.pairingCode = value.trim();
  }

  bool _closed = false;
  bool saveFailed = false;
  int _revision = 0;
  bool _openingNotebook = false;
  int _cacheRevision = 0;
  Future<String?> Function(String title)? resolveConflict;
  Future<bool> Function(String title)? confirmDelete;
  Future<(int, int)?> Function(String title, int count)? chooseRange;
  Future<String?> Function()? chooseOrientation;
  void _rememberDocument() {
    if (splineCount >= 2) finishSpline();
    _pushUndoSnapshot(structural: true);
  }

  void _resetDocumentState() {
    reference = null;
    inkLayer = 'Ink';
    expandPaper = false;
    clearSelection(notify: false);
    _undo.clear();
    _redo.clear();
    _pageBoundaryKeys.clear();
    _cancelSaveTimers();
    _journalBase = _document;
    _revision++;
    _isAutoSaving = false;
    saveFailed = false;
    _restoreView();
    requestFitPage();
  }

  void _evict(String key) {
    _annotationHashCache.remove(key);
    final old = _annotationCache.remove(key);
    if (old != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        old.dispose();
      });
    }
  }

  Future<void> _syncCurrentPageAnnotation() async {
    final ticket = ++_cacheRevision;
    final pages = _document.pages;
    final idx = currentPageIndex;
    final wanted = <String>{};
    for (final i in [idx, idx + 1, idx - 1, idx + 2, idx - 2]) {
      if (i >= 0 &&
          i < pages.length &&
          pages[i].annotationImageBase64 != null) {
        wanted.add(pages[i].id);
      }
    }
    for (final id in _annotationCache.keys.toList()) {
      if (!wanted.contains(id)) _evict(id);
    }
    for (final id in wanted) {
      final b64 = pages.firstWhere((pg) => pg.id == id).annotationImageBase64;
      if (_annotationHashCache[id] == b64) continue;
      final image = await PageRasterizer.decodeAnnotation(b64);
      if (_closed || ticket != _cacheRevision) {
        image?.dispose();
        return;
      }
      _evict(id);
      _annotationHashCache[id] = b64;
      _annotationCache[id] = image;
      _notify();
    }
  }

  int _historyIndex(List<_Edit> steps) {
    for (int i = steps.length - 1; i >= 0; i--) {
      final step = steps[i];
      if (step.document == null) {
        if (step.page.id == currentPage.id) return i;
      } else {
        // A structural action is undone from the page it selected. Switching
        // back to an unchanged page should expose that page's own ink.
        if (i == steps.length - 1 && step.focus == currentPage.id) return i;
        if (step.affected?.contains(currentPage.id) ?? true) return -1;
      }
    }
    return -1;
  }

  _Edit _snapshot(bool structural, {Set<String>? affected, String? focus}) => (
    focus: focus,
    affected: affected,
    page: currentPage,
    document: structural ? _document.pages : null,
    index: currentPageIndex,
  );

  void _pushUndoSnapshot({bool structural = false}) {
    _undo.add(_snapshot(structural));
    if (_undo.length > 60) _undo.removeAt(0);
    if (structural || _redo.any((step) => step.document != null)) {
      _redo.clear();
    } else {
      _redo.removeWhere((step) => step.page.id == currentPage.id);
    }
  }

  void _replaceCurrentPage(NotePage updated, {bool recordUndo = false}) {
    if (recordUndo) {
      _pushUndoSnapshot();
    }
    final List<NotePage> pages = List<NotePage>.from(_document.pages);
    pages[currentPageIndex] = updated;
    _document = _document.copyWith(
      pages: pages,
      updatedAtIso: DateTime.now().toIso8601String(),
    );
    _scheduleAutoSave();
    _notify();
  }

  void _scheduleAutoSave() {
    // Complete the structural snapshot once, after the mutation. Shared
    // immutable pages can keep their own earlier undo/redo entries.
    final step = _undo.lastOrNull;
    if (step != null && step.document != null && step.affected == null) {
      final old = {for (final page in step.document!) page.id: page};
      final affected = <String>{};
      for (final page in _document.pages) {
        if (!identical(old.remove(page.id), page)) affected.add(page.id);
      }
      affected.addAll(old.keys);
      _undo.last = (
        page: step.page,
        document: step.document,
        index: step.index,
        affected: affected,
        focus: currentPage.id,
      );
    }
    _revision++;
    _isAutoSaving = true;
    final before = _journalBase;
    if (before != null && before.id == _document.id) {
      if (before.updatedAtIso == _document.updatedAtIso) {
        _document = _document.copyWith(
          updatedAtIso: DateTime.parse(
            before.updatedAtIso,
          ).add(const Duration(microseconds: 1)).toIso8601String(),
        );
      }
      try {
        _storage.recordEdit(before, _document);
        _journalBase = _document;
      } on Object {
        // Keep editing in memory and try the full save. The next journal
        // entry will include everything since the last successful append.
        saveFailed = true;
        _statusMessage = 'Recovery write failed. Check storage and retry save.';
      }
    }
    _armAutoSave();
  }

  void _cancelSaveTimers() {
    _saveDeadline?.cancel();
    _saveDeadline = null;
    _saveDebounce?.cancel();
    _saveDebounce = null;
  }

  void _armAutoSave() {
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 320), _autoSave);
    // Continuous input can postpone the idle timer indefinitely.
    _saveDeadline ??= Timer(const Duration(seconds: 2), _autoSave);
  }

  Future<void> _autoSave() async {
    _cancelSaveTimers();
    if (_autoWriteInFlight) {
      // Coalesce a slow save's trailing edits. A manual flush or switch
      // can still cancel this retry while the previous write drains.
      _saveDebounce = Timer(const Duration(milliseconds: 320), _autoSave);
      return;
    }
    _autoWriteInFlight = true;
    try {
      await _flush(autosave: true);
    } finally {
      _autoWriteInFlight = false;
    }
  }

  Future<bool> _flush({bool manual = false, bool autosave = false}) async {
    if (!autosave && splineCount >= 2) finishSpline();
    if (!autosave && splineCount > 0) {
      setStatus(
        'Finish the spline with at least two points or cancel it before saving.',
      );
      return false;
    }
    _cancelSaveTimers();
    final current = ++_revision;
    final doc = _document;
    _isAutoSaving = true;
    _notify();
    try {
      final path = await _storage.save(doc);
      if (!autosave) await saveView();
      if (_closed || current != _revision) return false;
      _journalBase = doc;
      final previous = _savedNotebooks.where((n) => n.id != doc.id);
      _savedNotebooks = [
        NotebookSummary(
          id: doc.id,
          title: doc.title,
          updatedAtIso: doc.updatedAtIso,
          pageCount: doc.pages.length,
          filePath: path,
          recovered: _savedNotebooks.any(
            (item) => item.id == doc.id && item.recovered,
          ),
          folderTag: doc.folderTag,
        ),
        ...previous,
      ];
      if (manual || saveFailed) _statusMessage = 'Saved "${doc.title}"';
      saveFailed = false;
      autoSync.schedule(doc.id);
      return true;
    } catch (e) {
      if (current == _revision) {
        saveFailed = true;
        _statusMessage = 'Save failed. Tap Retry. $e';
      }
      return false;
    } finally {
      if (current == _revision) {
        _isAutoSaving = false;
        _notify();
      }
    }
  }

  void _notify() {
    if (_closed) return;
    _rememberView();
    if ((recording != null || external) && _lastFrame != currentPage) {
      _lastFrame = currentPage;
      _frameTimer ??= Timer(const Duration(milliseconds: 250), () {
        _frameTimer = null;
        _captureFrame();
      });
    }
    notifyListeners();
  }

  void setStatus(String? message) {
    _statusMessage = message;
    _notify();
  }

  @override
  void dispose() {
    if (_viewTimer != null) unawaited(saveView());
    _closed = true;
    _frameTimer?.cancel();
    if (microphone) {
      unawaited(
        NotebookViewModel.studioChannel.invokeMethod<void>('stopAudio'),
      );
    }
    for (final img in _annotationCache.values) {
      img?.dispose();
    }
    _holdSnapTimer?.cancel();
    _cancelSaveTimers();
    _storage.endEditing(_document.id);
    laser.dispose();
    autoSync.dispose();
    _storage.onCommitted = null;
    protection?.dispose();
    _ocr.stopLanBridgeServer();
    super.dispose();
  }
}

Future<Uint8List> buildPdfInBackground(
  List<({Uint8List pngBytes, Size pageSize})> pages,
  List<List<NoteStroke>> vectors,
) => Isolate.run(
  () => PdfExportService.buildMultiPagePdf(pages, vectorInk: vectors),
);
