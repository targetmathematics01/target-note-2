import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:target_note_app/data/services/app_preferences_service.dart';
import 'package:target_note_app/data/services/note_storage_service.dart';
import 'package:target_note_app/data/services/ocr_service.dart';
import 'package:target_note_app/data/services/platform_file_service.dart';
import 'package:target_note_app/domain/models/note_models.dart';
import 'package:target_note_app/domain/use_cases/function_plotter.dart';
import 'package:target_note_app/domain/use_cases/lasso_engine.dart';
import 'package:target_note_app/ui/features/canvas/widgets/note_page_canvas.dart';
import 'package:target_note_app/ui/features/canvas/widgets/single_page_board.dart';
import 'package:target_note_app/ui/features/notebook/view_models/notebook_view_model.dart';
import 'package:target_note_app/ui/features/notebook/widgets/notebook_toolbar.dart';

class _MemoryStore extends NoteStorageService {
  @override
  Future<String> save(NotebookDocument doc) async => 'memory';

  @override
  Future<List<NotebookSummary>> listNotebooks() async => <NotebookSummary>[];
}

class _NoDisk extends _MemoryStore {
  @override
  Future<String> save(NotebookDocument doc) async {
    throw const FileSystemException('Simulated write failure');
  }
}

class _Prefs extends AppPreferencesService {
  @override
  Future<void> save(Map<String, dynamic> prefs) async {}
  @override
  Future<Map<String, dynamic>> load() async => <String, dynamic>{};
}

class _ImageClipboard extends PlatformFileService {
  @override
  Future<Uint8List?> getClipboardImageBytes() async =>
      File('assets/logo.png').readAsBytesSync();
}

class _Open extends PlatformFileService {
  _Open(this.input);
  final PickedFile input;
  @override
  Future<PickedFile?> pickFile({
    List<String> extensions = const <String>[],
  }) async => input;
}

NotebookDocument _doc(String id, String title) => NotebookDocument(
  id: id,
  title: title,
  updatedAtIso: '2026-01-01T00:00:00.000',
  pages: <NotePage>[NotePage(id: 'page-$id', title: 'Page 1')],
);

NoteStorageService _store() {
  final dir = Directory.systemTemp.createTempSync('target_note_review_');
  addTearDown(() => dir.deleteSync(recursive: true));
  return NoteStorageService(overrideRoot: dir);
}

NotebookViewModel _vm({NoteStorageService? storage, NotebookDocument? input}) {
  final vm = NotebookViewModel(
    storageService: storage ?? _store(),
    preferencesService: _Prefs(),
    fileService: input == null
        ? null
        : _Open(
            PickedFile(
              name: 'other.tmnotes',
              bytes: NoteStorageService.encode(input),
            ),
          ),
  );
  addTearDown(vm.dispose);
  return vm;
}

void _size(WidgetTester t, Size size) {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
}

Widget _wrap(NotebookViewModel vm, {bool toolbar = false}) => MaterialApp(
  home: Scaffold(
    body: ListenableBuilder(
      listenable: vm,
      builder: (context, _) {
        if (toolbar) {
          return NotebookToolbar(viewModel: vm, onToggleSidebar: () {});
        }
        return NotePageCanvas(viewModel: vm);
      },
    ),
  ),
);

void main() {
  for (final width in [740.0, 1110.0, 1380.0]) {
    testWidgets(
      'Saving and Saved keep every toolbar button in place at $width',
      (t) async {
        _size(t, Size(width, 810));
        final vm = _vm(storage: _MemoryStore());
        await t.pumpWidget(_wrap(vm, toolbar: true));
        final badge = find.byKey(const ValueKey('save-status'));
        List<Rect> positions() => [
          t.getRect(badge),
          t.getRect(find.byTooltip('Undo')),
          t.getRect(find.byIcon(Icons.redo).first),
          t.getRect(find.byTooltip('File & settings')),
        ];
        final original = positions();
        expect(find.text('Saved'), findsOneWidget);
        for (var i = 0; i < 2; i++) {
          vm.onCanvasPointerDown(1, const Offset(60, 60), 1);
          vm.onCanvasPointerMove(1, const Offset(160, 100), 1);
          vm.onCanvasPointerUp(1);
          await t.pump();
          expect(find.text('Saving...'), findsOneWidget);
          expect(positions(), original);
          await t.pump(const Duration(milliseconds: 400));
          await t.pump();
          expect(find.text('Saved'), findsOneWidget);
          expect(positions(), original);
        }
      },
    );
  }

  testWidgets('01 A failed autosave must not show Saved', (t) async {
    _size(t, const Size(1500, 900));
    final vm = _vm(storage: _NoDisk());
    await t.pumpWidget(_wrap(vm, toolbar: true));
    final undo = t.getRect(find.byTooltip('Undo'));
    vm.setPageBackgroundColor(0xff123456);
    await t.pump();
    await t.pump(const Duration(milliseconds: 750));
    await t.pump();
    expect(find.text('Saved'), findsNothing);
    expect(find.text('Retry save'), findsOneWidget);
    expect(t.getRect(find.byTooltip('Undo')), undo);
    await t.tap(find.text('Retry save'));
    await t.pumpAndSettle();
    expect(vm.saveFailed, isTrue);
    expect(t.getRect(find.byTooltip('Undo')), undo);
  });

  test('02 A failed manual save must clear the busy indicator', () async {
    final vm = _vm(storage: _NoDisk());
    try {
      await vm.saveNow();
    } on FileSystemException {
      /* Check UI state. */
    }
    expect(vm.isAutoSaving, isFalse);
  });

  test('03 Library keeps a recoverable notebook visible', () async {
    final storage = _store();
    final doc = _doc('recover', 'Good');
    await storage.save(doc);
    final path = await storage.save(doc.copyWith(title: 'Newer'));
    await File(path).writeAsString('incomplete');
    expect((await storage.load(doc.id)).title, 'Good');
    expect((await storage.listNotebooks()).map((e) => e.id), contains(doc.id));
  });

  test('04 Empty notebooks are rejected or get a usable page', () {
    final bytes = Uint8List.fromList(utf8.encode('{"id":"sample","pages":[]}'));
    try {
      final doc = NoteStorageService.decode(bytes);
      expect(doc.pages, isNotEmpty);
    } on FormatException {
      return;
    }
  });

  test(
    '05 Opening a file preserves changes in the previous notebook',
    () async {
      final storage = _store();
      final vm = _vm(
        storage: storage,
        input: _doc('another', 'Another notebook'),
      );
      final id = vm.document.id;
      await vm.saveNow();
      vm.renameNotebook('Latest edit');
      await vm.openNotebookFile();
      await Future<void>.delayed(const Duration(milliseconds: 700));
      expect(vm.document.id, 'another');
      expect((await storage.load(id)).title, 'Latest edit');
    },
  );

  test(
    '06 Opening an older copy must preserve the local editable version',
    () async {
      final storage = _store();
      final older = _doc('shared', 'Older export');
      await storage.save(
        older.copyWith(
          title: 'New local work',
          updatedAtIso: '2026-11-01T00:00:00.000',
        ),
      );
      final vm = _vm(storage: storage, input: older);
      await vm.openNotebookFile();
      expect((await storage.load(older.id)).title, 'New local work');
    },
  );

  test(
    '07 Two simultaneous saves of one notebook finish without I/O errors',
    () async {
      final storage = _store();
      final doc = _doc('overlap', 'One');
      await storage.save(doc);
      await Future.wait(<Future<String>>[
        storage.save(doc),
        storage.save(doc.copyWith(title: 'Two')),
      ]);
      expect((await storage.load(doc.id)).title, 'Two');
    },
  );

  test('08 A square root plot produces a balanced LaTeX label', () {
    int next = 0;
    final p = FunctionPlotter.plot(
      expression: 'sqrt(x)',
      origin: const Offset(200, 200),
      nextId: () => 's${next++}',
      includeAxes: false,
    );
    expect(p.labels.single.text, contains(r'\sqrt{x}'));
  });

  test('09 Text OCR preserves both inequality signs and both values', () {
    final text = OcrLatexFormatter.htmlToText(
      '<p><math>x &lt; 2, y &gt; 3</math></p>',
      keepMathDelimiters: true,
    );
    expect(text, contains('x < 2, y > 3'));
  });

  testWidgets('10 Fit Page zoom matches the visible scale', (t) async {
    _size(t, const Size(900, 700));
    final vm = _vm(storage: _MemoryStore());
    await t.pumpWidget(_wrap(vm));
    await t.pumpAndSettle();
    final viewer = t.widget<InteractiveViewer>(find.byType(InteractiveViewer));
    final actual = viewer.transformationController!.value.storage[0];
    expect(vm.zoomScale, closeTo(actual, 0.005));
  });

  testWidgets('11 Palm rejection keeps a stylus stroke when a finger lands', (
    t,
  ) async {
    _size(t, const Size(900, 700));
    final vm = _vm(storage: _MemoryStore())..togglePalmRejection();
    await t.pumpWidget(_wrap(vm));
    await t.pumpAndSettle();
    final center = t.getCenter(find.byType(SinglePageBoard));
    final pen = await t.startGesture(
      center,
      kind: PointerDeviceKind.stylus,
      pointer: 1,
    );
    await pen.moveBy(const Offset(30, 12));
    expect(vm.activeStroke, isNotNull);
    final touch = await t.startGesture(
      center + const Offset(60, 80),
      kind: PointerDeviceKind.touch,
      pointer: 2,
    );
    await touch.up();
    await pen.up();
    await t.pump(const Duration(milliseconds: 700));
    expect(vm.currentPage.strokes, hasLength(1));
  });

  testWidgets('12 Toolbar fits a 390-pixel viewport', (t) async {
    _size(t, const Size(390, 844));
    final vm = _vm(storage: _MemoryStore());
    await t.pumpWidget(_wrap(vm, toolbar: true));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });

  testWidgets('13 Tap Delete Box on the selected text item', (t) async {
    _size(t, const Size(900, 800));
    final vm = _vm(storage: _MemoryStore())..setActiveTool(ActiveTool.text);
    final box = vm.insertTextBoxAt(const Offset(260, 400));
    await t.pumpWidget(_wrap(vm));
    await t.pumpAndSettle();
    final button = find.byTooltip('Delete Box');
    expect(button, findsOneWidget);
    await t.tapAt(t.getCenter(button));
    await t.pump(const Duration(milliseconds: 700));
    expect(vm.currentPage.textBoxes.map((b) => b.id), isNot(contains(box.id)));
    expect(vm.currentPage.textBoxes, isEmpty);
  });

  testWidgets('14 Pan mode can select an existing image by tapping it', (
    t,
  ) async {
    _size(t, const Size(900, 800));
    final vm = _vm(storage: _MemoryStore());
    final bytes = File('assets/logo.png').readAsBytesSync();
    await t.runAsync(
      () => vm.insertImageBytes(bytes, at: const Offset(450, 600)),
    );
    final item = vm.currentPage.images.single;
    vm.setActiveTool(ActiveTool.pan);
    await t.pumpWidget(_wrap(vm));
    await t.pumpAndSettle();
    final board = t.renderObject<RenderBox>(find.byType(SinglePageBoard));
    await t.tapAt(board.localToGlobal(item.rect.center));
    await t.pump(const Duration(milliseconds: 450));
    expect(vm.selectedImageId, item.id);
  });

  testWidgets('15 A stylus stroke without a second touch is stored', (t) async {
    _size(t, const Size(900, 700));
    final vm = _vm(storage: _MemoryStore())..togglePalmRejection();
    await t.pumpWidget(_wrap(vm));
    await t.pumpAndSettle();
    final center = t.getCenter(find.byType(SinglePageBoard));
    final pen = await t.startGesture(
      center,
      kind: PointerDeviceKind.stylus,
      pointer: 1,
    );
    await pen.moveBy(const Offset(30, 12));
    await pen.up();
    await t.pump(const Duration(milliseconds: 700));
    expect(vm.currentPage.strokes, hasLength(1));
  });

  test('16 A manual save round-trips a Burmese notebook title', () async {
    final store = _store();
    final vm = _vm(storage: store)..renameNotebook('သင်္ချာ မှတ်စု');
    await vm.saveNow();
    expect((await store.load(vm.document.id)).title, 'သင်္ချာ မှတ်စု');
  });

  void line(NotebookViewModel vm) {
    vm.setActiveTool(ActiveTool.line);
    vm.onCanvasPointerDown(1, const Offset(200, 200), 0.5);
    vm.onCanvasPointerMove(1, const Offset(400, 200), 0.5);
    vm.onCanvasPointerUp(1);
  }

  void circleSelection(NotebookViewModel vm) {
    vm.setActiveTool(ActiveTool.lasso);
    vm.onCanvasPointerDown(4, const Offset(100, 100), 0.5);
    for (final p in const [
      Offset(700, 100),
      Offset(700, 450),
      Offset(100, 450),
      Offset(100, 100),
    ]) {
      vm.onCanvasPointerMove(4, p, 0.5);
    }
    vm.onCanvasPointerUp(4);
  }

  test('17 Partial erasing trims a straight line at its endpoint', () {
    final vm = _vm();
    line(vm);
    vm.setActiveTool(ActiveTool.eraser);
    vm.onCanvasPointerDown(2, const Offset(400, 200), 0.5);
    vm.onCanvasPointerUp(2);
    expect(vm.currentPage.strokes.single.points.last.x, lessThan(400));
  });
  test('18 Whole stroke erase removes a line and undo restores it', () {
    final vm = _vm();
    line(vm);
    vm.setActiveTool(ActiveTool.eraser);
    vm.setEraserMode(EraserMode.wholeStroke);
    vm.onCanvasPointerDown(2, const Offset(300, 200), 0.5);
    vm.onCanvasPointerUp(2);
    expect(vm.currentPage.strokes, isEmpty);
    vm.undo();
    expect(vm.currentPage.strokes, hasLength(1));
  });
  test('19 Lasso rotation about a table centre keeps that centre fixed', () {
    final vm = _vm();
    vm.insertTableAt(const Offset(200, 200));
    final mid = vm.currentPage.tables.single.bounds.center;
    circleSelection(vm);
    expect(vm.selectedLassoTableIds, hasLength(1));
    vm.commitLassoTransform(LassoEngine.rotationMatrix(mid, math.pi / 2));
    expect(
      (vm.currentPage.tables.single.bounds.center - mid).distance,
      lessThan(0.01),
    );
  });
  test(
    '20 Lasso paste prefers the just-copied line over an older system image',
    () async {
      final vm = NotebookViewModel(
        storageService: _store(),
        fileService: _ImageClipboard(),
        preferencesService: _Prefs(),
      );
      addTearDown(vm.dispose);
      line(vm);
      circleSelection(vm);
      expect(vm.selectedStrokeIds, hasLength(1));
      vm.copySelection();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await vm.pasteFromClipboardOrSystem();
      expect(vm.currentPage.strokes, hasLength(2));
      expect(vm.currentPage.images, isEmpty);
    },
  );
  test('21 The drawn x-axis covers the selected interval from 0 to 10', () {
    final vm = _vm();
    vm.plotFunctionOnCurrentPage(
      expression: 'sqrt(x)',
      xMin: 0,
      xMax: 10,
      yMin: 0,
      yMax: 5,
    );
    final axis = vm.currentPage.strokes.firstWhere(
      (s) => s.shapeTag == 'axis-x',
    );
    final curve = vm.currentPage.strokes.firstWhere(
      (s) => s.shapeTag == 'plot-curve',
    );
    expect(axis.points.last.x, greaterThanOrEqualTo(curve.points.last.x));
  });
  test(
    '22 An invalid y range cannot report a successful plot with no curve',
    () {
      final vm = _vm();
      try {
        vm.plotFunctionOnCurrentPage(expression: 'x^2', yMin: 5, yMax: -5);
      } on ArgumentError {
        return;
      } on FormatException {
        return;
      }
      expect(vm.statusMessage ?? '', isNot(startsWith('Plotted')));
    },
  );
  test(
    '23 Changing orientation retains bottom-page writing inside the page',
    () {
      final vm = _vm();
      vm.setPageSize(const Size(900, 1272));
      vm.insertTextBoxAt(const Offset(150, 1100), initialText: 'Example');
      vm.toggleCurrentPageOrientation();
      expect(
        vm.currentPage.textBoxes.single.rect.bottom,
        lessThanOrEqualTo(vm.currentPage.pageSize.height),
      );
    },
  );
  test('24 The selected tool can undo and redo a line', () {
    final vm = _vm();
    line(vm);
    vm.undo();
    expect(vm.currentPage.strokes, isEmpty);
    vm.redo();
    expect(vm.currentPage.strokes.single.points.last.x, closeTo(400, 0.01));
  });
  test('25 The plotter separates reciprocal branches', () {
    final vm = _vm();
    vm.plotFunctionOnCurrentPage(expression: '1/x', includeAxes: false);
    expect(vm.currentPage.strokes, hasLength(2));
  });
}
