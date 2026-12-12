import 'dart:io';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:target_note_app/data/services/app_preferences_service.dart';
import 'package:target_note_app/data/services/note_storage_service.dart';
import 'package:target_note_app/data/services/platform_file_service.dart';
import 'package:target_note_app/domain/models/note_models.dart';
import 'package:target_note_app/domain/use_cases/shape_builder.dart';
import 'package:target_note_app/domain/use_cases/spatial_stamps.dart';
import 'package:target_note_app/main.dart';
import 'package:target_note_app/ui/features/notebook/toolbar_tool.dart';
import 'package:target_note_app/ui/features/notebook/view_models/notebook_view_model.dart';
import 'package:target_note_app/ui/features/notebook/widgets/stamps_and_pens_widgets.dart';

class _Prefs extends AppPreferencesService {
  Map<String, dynamic> data = {};
  @override
  Future<void> save(Map<String, dynamic> prefs) async {
    data = prefs;
  }

  @override
  Future<Map<String, dynamic>> load() async => data;
}

class _Files extends PlatformFileService {
  @override
  Future<Uint8List?> getClipboardImageBytes() async => null;
}

NotebookViewModel _model({_Prefs? prefs}) {
  final tmp = Directory.systemTemp.createTempSync('tnote_move_');
  addTearDown(() => tmp.deleteSync(recursive: true));
  return NotebookViewModel(
    storageService: NoteStorageService(overrideRoot: tmp),
    fileService: _Files(),
    preferencesService: prefs ?? _Prefs(),
  );
}

void drag(NotebookViewModel vm, Offset from, Offset to) {
  vm.onCanvasPointerDown(1, from, 1);
  vm.onCanvasPointerMove(1, to, 1);
  vm.onCanvasPointerUp(1);
}

void main() {
  test(
    'Move leaves locked diagrams alone, translates unlocked images and keeps spline bends',
    () async {
      final vm = _model();
      addTearDown(vm.dispose);
      const rect = Rect.fromLTWH(400, 300, 150, 110);
      const delta = Offset(34, 21);
      final imported = vm.document.copyWith(
        pages: [
          vm.currentPage.copyWith(
            images: [
              const NoteImageElement(
                id: 'photo',
                rect: rect,
                imageBase64: '',
                locked: true,
              ),
            ],
          ),
        ],
      );
      await vm.importNotebookBytes(
        NoteStorageService.encode(imported),
        asCopy: true,
      );
      vm.setActiveTool(ActiveTool.move);
      drag(vm, rect.center, rect.center + delta);
      expect(vm.currentPage.images.single.rect, rect);
      vm.updateImage(vm.currentPage.images.single.copyWith(locked: false));
      drag(vm, rect.center, rect.center + delta);
      expect(vm.currentPage.images.single.rect, rect.shift(delta));
      vm.setShapeTool(DrawingShape.spline);
      const a = Offset(80, 210), b = Offset(230, 50);
      drag(vm, a, a);
      drag(vm, b, b + const Offset(50, 0));
      vm.setActiveTool(ActiveTool.move);
      expect(
        vm.currentPage.strokes.single.bezierSegments.single.c2,
        b - const Offset(50, 0),
      );
      drag(vm, b, b + delta);
      expect(
        vm.currentPage.strokes.single.bezierSegments.single.c2,
        b + delta - const Offset(50, 0),
      );
    },
  );
  test(
    '20 spatial stamps are distinct, editable and round-trip as grouped ink',
    () {
      final vm = _model();
      addTearDown(vm.dispose);
      final ids = BuiltinMathStamps.defaults().map((s) => s.id).toSet();
      expect(ids, hasLength(22));
      expect(ids, containsAll(['builtin_cyl', 'builtin_rtri', 'builtin_venn']));
      vm.inkLayer = 'Teacher';
      for (final kind in SpatialStamp.values) {
        final stamp = kind.build(color: 0xff00ff00);
        expect(stamp.strokes, isNotEmpty);
        expect(stamp.strokes.first.colorValue, 0xff00ff00, reason: stamp.name);
        expect(stamp.bounds.isFinite, isTrue);
        expect(stamp.bounds.isEmpty, isFalse);
        if (!kind.space) {
          expect(
            stamp.strokes.any((s) => s.lineStyle == LinePatternStyle.dashed),
            isTrue,
            reason: stamp.name,
          );
          expect(
            kind
                .build(hiddenEdges: false)
                .strokes
                .every((s) => s.lineStyle == LinePatternStyle.solid),
            isTrue,
          );
        }
        expect(kind.build(labels: false).textBoxes, isEmpty);
        expect(vm.insertStampOntoPage(stamp), isTrue);
        expect(vm.selectedStrokeIds, hasLength(stamp.strokes.length));
        expect(vm.selectedLassoTextIds, hasLength(stamp.textBoxes.length));
        expect(
          vm.currentPage.strokes.every((s) => s.layer == 'Teacher'),
          isTrue,
        );
        final restored = NoteStorageService.decode(
          NoteStorageService.encode(vm.document),
        ).pages.single;
        final group = restored.strokes.first.stampId;
        expect(group, isNotNull);
        expect(restored.strokes.every((s) => s.stampId == group), isTrue);
        expect(restored.textBoxes.every((s) => s.stampId == group), isTrue);
        expect(
          restored.strokes.map((s) => s.toJson()),
          vm.currentPage.strokes.map((s) => s.toJson()),
        );
        vm.undo();
        expect(vm.currentPage.strokes, isEmpty);
        expect(vm.currentPage.textBoxes, isEmpty);
      }
    },
  );

  test(
    'Move by label drags its whole diagram, handles undo, copies, locked layers and cancel',
    () {
      final vm = _model();
      addTearDown(vm.dispose);
      final stamp = SpatialStamp.axes.build();
      vm.insertStampOntoPage(stamp);
      vm.setActiveTool(ActiveTool.move);
      final first = vm.currentPage;
      final from = first.textBoxes.first.rect.center;
      const move = Offset(112, 44);
      vm.onCanvasPointerDown(8, from, 1);
      vm.onCanvasPointerMove(8, from + move, 1);
      expect(vm.selectionPreviewMatrix, isNotNull);
      expect(vm.currentPage, same(first));
      vm.onCanvasPointerCancel(8);
      expect(vm.selectionPreviewMatrix, isNull);
      expect(vm.currentPage, same(first));
      drag(vm, from, from + move);
      for (final (i, s) in first.strokes.indexed) {
        expect(
          vm.currentPage.strokes[i].points.first.offset,
          s.points.first.offset + move,
        );
      }
      expect(
        vm.currentPage.textBoxes.last.rect,
        first.textBoxes.last.rect.shift(move),
      );
      vm.undo();
      expect(vm.currentPage.textBoxes.first.rect.center, from);
      vm.redo();
      drag(vm, from + move, from + move);
      vm.duplicateLassoSelection();
      expect(
        vm.currentPage.strokes.map((s) => s.stampId).toSet(),
        hasLength(2),
      );
      final copy = vm.currentPage.textBoxes.last;
      drag(vm, copy.rect.center, copy.rect.center + move);
      expect(vm.currentPage.textBoxes.first.rect.center, from + move);
      expect(
        vm.currentPage.textBoxes.last.rect.center,
        copy.rect.center + move,
      );
      vm.toggleLayer('Text', lock: true);
      final before = vm.currentPage;
      final origin = before.strokes.first.points.first.offset;
      drag(vm, origin, origin + move);
      expect(vm.currentPage, same(before));
      expect(vm.insertStampOntoPage(stamp), isFalse);
      expect(vm.hasLassoSelection, isFalse);
    },
  );

  test('Move hit testing picks ink, text, table and ignores blank paper', () {
    final vm = _model();
    addTearDown(vm.dispose);
    const a = Offset(120, 120), b = Offset(200, 120), d = Offset(39, 32);
    drag(vm, a, b);
    vm.setActiveTool(ActiveTool.move);
    drag(vm, a, a + d);
    expect(vm.currentPage.strokes.single.points.first.offset, a + d);
    final t = vm.insertTextBoxAt(const Offset(120, 240));
    vm.setActiveTool(ActiveTool.move);
    drag(vm, t.rect.center, t.rect.center + d);
    expect(vm.currentPage.textBoxes.single.rect.center, t.rect.center + d);
    vm.insertTableAt(const Offset(550, 250));
    final center = vm.currentPage.tables.single.bounds.center;
    vm.setActiveTool(ActiveTool.move);
    drag(vm, center, center + d);
    expect(vm.currentPage.tables.single.bounds.center, center + d);
    final page = vm.currentPage;
    drag(vm, const Offset(10, 10), b);
    expect(vm.hasLassoSelection, isFalse);
    expect(vm.currentPage, same(page));
  });

  test(
    'Tangent tips and shaft bend both sides without adding knots, clicks make corners',
    () {
      final vm = _model();
      addTearDown(vm.dispose);
      vm.setShapeTool(DrawingShape.spline);
      const a = Offset(165, 595),
          b = Offset(470, 104),
          c = Offset(762, 595),
          v = Offset(174, -4);
      drag(vm, a, a);
      drag(vm, b, b);
      expect(vm.activeStroke!.bezierSegments.single.c1, a);
      expect(vm.activeStroke!.bezierSegments.single.c2, b);
      drag(vm, b, b + v);
      drag(vm, c, c);
      void check(Offset tangent) {
        expect(vm.splineCount, 3);
        final parts = vm.activeStroke!.bezierSegments;
        expect(parts.first.c2, b - tangent);
        expect(parts.last.c1, b + tangent);
        expect(parts.first.p3, b);
      }

      check(v);
      const diff = Offset(12, 11);
      vm.onCanvasPointerDown(2, b - v, 1);
      vm.onCanvasPointerMove(2, b - v - diff, 1);
      check(v + diff);
      vm.onCanvasPointerCancel(2);
      check(v);
      drag(vm, b + v, b + v + diff);
      check(v + diff);
      final half = b + (v + diff) / 2;
      drag(vm, half, half - diff);
      check(v);
      vm.finishSpline();
      vm.setShapeTool(DrawingShape.edit);
      drag(vm, b, b);
      drag(vm, b - v, b - v + diff);
      final parts = vm.currentPage.strokes.single.bezierSegments;
      expect(parts.first.c2, b - v + diff);
      expect(parts.last.c1, b + v - diff);
    },
  );

  test(
    'Zoom lock, exact scale and individual toolbar settings survive restart',
    () async {
      final prefs = _Prefs()
        ..data = {
          'toolbarTools': ['text', 'line', 'pen'],
        };
      final first = _model(prefs: prefs);
      addTearDown(first.dispose);
      await first.initialize();
      expect(first.toolbarTools, [
        ToolbarTool.text,
        ToolbarTool.move,
        ToolbarTool.line,
        ToolbarTool.pen,
      ]);
      first.setToolbarTools([ToolbarTool.text, ToolbarTool.pen]);
      first.setZoomScale(1.345);
      first.toggleZoomLock();
      final next = _model(prefs: prefs);
      addTearDown(next.dispose);
      await next.initialize();
      expect(next.toolbarTools, [ToolbarTool.text, ToolbarTool.pen]);
      expect(next.zoomLocked, isTrue);
      next.zoomOut();
      next.setZoomScale(2);
      next.resetZoom100();
      next.reportViewportZoom(2);
      expect(next.zoomScale, 1.345);
      next.toggleZoomLock();
      next.zoomIn();
      expect(next.zoomScale, greaterThan(1.345));
      expect(prefs.data.containsKey('lockedZoom'), isFalse);
    },
  );

  for (final size in const [
    Size(320, 620),
    Size(390, 844),
    Size(844, 390),
    Size(1380, 825),
  ]) {
    testWidgets('Stamp picker, zoom lock and direct move at $size', (t) async {
      final vm = _model();
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = size;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.pumpWidget(TargetNoteApp(viewModel: vm));
      await t.pumpAndSettle();
      Finder key(String name) => find.byKey(ValueKey(name));
      Future<void> tap(Finder finder) async {
        await t.tap(finder);
        await t.pumpAndSettle();
      }

      final paper = find.byKey(vm.boundaryKeyForPage(vm.currentPage.id));
      final before = t.getRect(paper);
      await tap(key('zoom-lock'));
      expect(
        t
            .widget<InteractiveViewer>(find.byType(InteractiveViewer).first)
            .scaleEnabled,
        isFalse,
      );
      vm.zoomIn();
      vm.requestFitWidth();
      await t.pumpAndSettle();
      expect(t.getRect(paper), before);
      await t.sendEventToBinding(
        PointerScaleEvent(position: before.center, scale: 1.7),
      );
      await t.pumpAndSettle();
      expect(t.getRect(paper), before);
      final first = await t.startGesture(before.center);
      await t.pump();
      final second = await t.startGesture(before.center + const Offset(-35, 0));
      await second.moveBy(const Offset(-50, 0));
      await first.moveBy(const Offset(40, 0));
      await t.pump();
      await second.up();
      await first.up();
      await t.pumpAndSettle();
      expect(vm.currentPage.strokes, hasLength(1));
      expect(t.getRect(paper), before);
      vm.undo();
      await t.pumpAndSettle();
      await tap(key('zoom-lock'));
      expect(
        t
            .widget<InteractiveViewer>(find.byType(InteractiveViewer).first)
            .scaleEnabled,
        isTrue,
      );
      if (size.width < 1110) {
        await tap(find.byTooltip('File & settings'));
        await tap(find.text('Math Stamps'));
      } else {
        await tap(find.byTooltip('Math Stamps & Saved Stickers'));
      }
      expect(key('builtin_3d_cone'), findsOneWidget);
      if (size.width < 1110) {
        await tap(find.byTooltip('Next stamps'));
        await tap(find.byTooltip('Previous stamps'));
      }
      await tap(key('stamps-space'));
      await tap(key('builtin_3d_axes'));
      expect(vm.currentPage.textBoxes.map((e) => e.text), ['x', 'y', 'z', 'O']);
      if (size.width > 350) {
        await tap(find.byTooltip('Move'));
      } else {
        await t.sendKeyEvent(LogicalKeyboardKey.keyV);
        await t.pumpAndSettle();
      }
      expect(vm.activeTool, ActiveTool.move);
      final old = vm.currentPage.strokes.first.points.first.offset;
      final p =
          t.getTopLeft(paper) +
          old * (t.getRect(paper).width / vm.currentPage.pageSize.width);
      await t.dragFrom(p, const Offset(24, 12));
      await t.pumpAndSettle();
      expect(
        vm.currentPage.strokes.first.points.first.offset.dx,
        greaterThan(old.dx),
      );
      expect(vm.currentPage.strokes, hasLength(3));
      expect(t.getRect(paper), before);
      await t.pumpWidget(const SizedBox.shrink());
    });
  }
}
