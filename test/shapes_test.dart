import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:target_note_app/data/services/note_storage_service.dart';
import 'package:target_note_app/domain/models/note_models.dart';
import 'package:target_note_app/domain/use_cases/shape_builder.dart';
import 'package:target_note_app/domain/use_cases/shape_edit.dart';
import 'package:target_note_app/main.dart';
import 'package:target_note_app/ui/features/notebook/view_models/notebook_view_model.dart';

void main() {
  const base = NoteStroke(id: 's', points: []);
  const a = Offset(100, 200), b = Offset(300, 80);
  test('Exact graph samples in either drag direction', () {
    for (final (start, end) in [(a, b), (b, a), (const Offset(20, 10), b)]) {
      for (final shape in [DrawingShape.parabola, DrawingShape.cubic]) {
        final s = ShapeBuilder.drag(base, shape, start, end)!;
        final pts = s.bezierSegments.single.samplePoints(steps: 20);
        for (final (i, p) in pts.indexed) {
          final t = i / 20;
          expect(p.x, closeTo(start.dx + (end.dx - start.dx) * t, 1e-6));
          final y = shape == DrawingShape.cubic
              ? (1 + math.pow(2 * t - 1, 3)) / 2
              : 4 * t * (1 - t);
          expect(p.y, closeTo(start.dy + (end.dy - start.dy) * y, 1e-6));
        }
      }
    }
  });
  NotebookViewModel model() {
    final tmp = Directory.systemTemp.createTempSync('tnote_shapes_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    return NotebookViewModel(
      storageService: NoteStorageService(overrideRoot: tmp),
    );
  }

  void drag(NotebookViewModel vm, Offset start, Offset end) {
    vm.onCanvasPointerDown(1, start, 1);
    vm.onCanvasPointerMove(1, end, 1);
    vm.onCanvasPointerUp(1);
  }

  test('All drag shapes preview and serialize using one undo step', () {
    final vm = model();
    addTearDown(vm.dispose);
    vm.setShapeFillEnabled(true);
    vm.setLinePatternStyle(LinePatternStyle.dashed);
    vm.setPolygonSides(9);
    vm.setSweepDegrees(120);
    for (final kind in DrawingShape.values.where(
      (s) => ![
        DrawingShape.edit,
        DrawingShape.auto,
        DrawingShape.spline,
      ].contains(s),
    )) {
      vm.setShapeTool(kind);
      vm.onCanvasPointerDown(1, a, 1);
      vm.onCanvasPointerMove(1, b, 1);
      expect(vm.currentPage.strokes, isEmpty);
      final live = vm.activeStroke!;
      vm.onCanvasPointerUp(1);
      expect(vm.currentPage.strokes.single, same(live));
      expect(live.fillColorValue != null, kind.closed);
      expect(live.lineStyle, LinePatternStyle.dashed);
      if (kind == DrawingShape.polygon) {
        expect(live.bezierSegments, hasLength(9));
      }
      if (kind == DrawingShape.doubleArrow) {
        expect(live.arrowStyle, LineArrowStyle.bothArrows);
      }
      if (kind == DrawingShape.arrow) {
        expect(live.arrowStyle, LineArrowStyle.endArrow);
      }
      if (kind.closed) {
        expect(
          (live.points.first.offset - live.points.last.offset).distance,
          lessThan(.001),
        );
      }
      final saved = NoteStorageService.decode(
        NoteStorageService.encode(vm.document),
      );
      expect(saved.pages.single.strokes.single.toJson(), live.toJson());
      vm.undo();
      expect(vm.currentPage.strokes, isEmpty);
      vm.redo();
      expect(vm.currentPage.strokes.single.shapeTag, kind.name);
      vm.undo();
    }
  });
  test('Shape edits move, resize, rotate, recolor and respect layers', () {
    final vm = model();
    addTearDown(vm.dispose);
    vm.setShapeTool(DrawingShape.rectangle);
    drag(vm, a, b);
    vm.setShapeTool(DrawingShape.edit);
    final center = vm.currentPage.strokes.single.bounds.center;
    drag(vm, center, center + const Offset(40, 60));
    final moved = vm.editedShape!;
    expect(
      (moved.bounds.center - center - const Offset(40, 60)).distance,
      lessThan(.0001),
    );
    Offset handle(HandleKind kind) => ShapeHandle.forStroke(
      vm.editedShape!,
      vm.handleScale,
      vm.currentPage.pageSize,
    ).firstWhere((h) => h.kind == kind).position;
    final corner = handle(HandleKind.resize);
    drag(vm, corner, corner - const Offset(50, 40));
    final resized = vm.editedShape!;
    expect(resized.bounds.width, greaterThan(moved.bounds.width));
    final top = handle(HandleKind.rotate);
    drag(vm, top, resized.bounds.centerRight);
    expect(vm.editedShape!.bounds.height, closeTo(resized.bounds.width, .001));
    vm.setInkColor(0xff123456);
    vm.setShapeFillEnabled(true);
    expect(vm.editedShape!.fillColorValue, isNotNull);
    vm.undo();
    expect(vm.currentPage.strokes.single.colorValue, 0xff123456);
    vm.toggleLayer('Ink', lock: true);
    drag(vm, a, b);
    expect(vm.editedShape, isNull);
    vm.setShapeTool(DrawingShape.cubic);
    drag(vm, a, b);
    expect(vm.currentPage.strokes, hasLength(1));
  });
  test(
    'Closed spline knots and independent handles survive editing and saving',
    () {
      final vm = model();
      addTearDown(vm.dispose);
      vm.setShapeTool(DrawingShape.spline);
      vm.setShapeFillEnabled(true);
      drag(vm, a, a);
      drag(vm, b, b + const Offset(60, 10));
      drag(vm, const Offset(300, 300), const Offset(300, 300));
      drag(vm, a, a);
      expect(vm.splineCount, 0);
      final s = vm.currentPage.strokes.single;
      expect(s.fillColorValue, isNotNull);
      expect(s.bezierSegments, hasLength(3));
      expect(s.bezierSegments[1].c1, b + const Offset(60, 10));
      vm.setShapeTool(DrawingShape.edit);
      drag(vm, a, a);
      drag(vm, a, const Offset(140, 160));
      expect(vm.editedShape!.points.first.offset, const Offset(140, 160));
      expect(vm.editedShape!.points.last.offset, const Offset(140, 160));
      drag(vm, b + const Offset(60, 10), b + const Offset(90, 20));
      final saved = NoteStorageService.decode(
        NoteStorageService.encode(vm.document),
      );
      expect(
        saved.pages.single.strokes.single.bezierSegments[1].c1,
        b + const Offset(90, 20),
      );
      vm.undo();
      expect(
        vm.currentPage.strokes.single.bezierSegments[1].c1,
        b + const Offset(60, 10),
      );
    },
  );
  test('Cancellation and page changes leave no stray points or ink', () {
    final vm = model();
    addTearDown(vm.dispose);
    vm.setShapeTool(DrawingShape.spline);
    drag(vm, a, a);
    vm.onCanvasPointerDown(2, b, .6);
    vm.cancelActiveCanvasGesture();
    expect(vm.splineCount, 1);
    vm.duplicateCurrentPage();
    expect(vm.activeStroke, isNull);
    vm.setShapeTool(DrawingShape.square);
    drag(vm, a, a);
    vm.onCanvasPointerDown(3, a, .6);
    vm.onCanvasPointerMove(3, b, .6);
    vm.setActiveTool(ActiveTool.pen);
    vm.onCanvasPointerUp(3);
    expect(vm.currentPage.strokes, isEmpty);
  });
  test(
    'Table and text style follow ink, override independently and persist',
    () {
      final vm = model();
      addTearDown(vm.dispose);
      vm.setInkColor(0xff059669);
      vm.setActiveTool(ActiveTool.table);
      vm.insertTableAt(a);
      expect(vm.selectedTable!.headerColorValue, 0);
      expect(vm.selectedTable!.textColorValue, vm.inkColorValue);
      expect(vm.selectedTable!.fontSize, 26);
      vm.setTypeStyle(color: 0xffa12233, size: 32, align: TextAlign.center);
      vm.setActiveTool(ActiveTool.text);
      vm.insertTextBoxAt(b);
      expect(vm.selectedBox!.fontSize, 28);
      expect(vm.selectedBox!.backgroundColorValue, 0);
      vm.setTypeStyle(align: TextAlign.right);
      final page = NoteStorageService.decode(
        NoteStorageService.encode(vm.document),
      ).pages.single;
      expect(page.tables.single.textAlign, TextAlign.center);
      expect(page.tables.single.textColorValue, 0xffa12233);
      expect(page.tables.single.fontSize, 32);
      expect(page.textBoxes.single.textAlign, TextAlign.right);
      expect(page.textBoxes.single.colorValue, 0xff059669);
      final old = page.tables.single.toJson()
        ..remove('align')
        ..remove('fontSize');
      expect(NoteTable.fromJson(old).textAlign, TextAlign.left);
    },
  );

  testWidgets(
    'Table resize preserves aspect, never clips long math and reverses cleanly',
    (tester) async {
      final vm = model();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1360, 840);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      vm.setActiveTool(ActiveTool.table);
      vm.insertTableAt(const Offset(300, 160), rows: 2, cols: 2);
      vm.updateTable(
        vm.selectedTable!.copyWith(
          cells: const [
            ['A moderately long label', r'$\frac{1}{x+1}$'],
            ['Short', 'မြန်မာစာ'],
          ],
        ),
      );
      await tester.pumpWidget(TargetNoteApp(viewModel: vm));
      await tester.pumpAndSettle();
      final before = vm.selectedTable!;
      final grip = find.byTooltip('Resize table');
      final origin = tester.getCenter(grip);
      final gesture = await tester.startGesture(
        origin,
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveBy(const Offset(-80, -12));
      await tester.pump();
      final smaller = vm.selectedTable!;
      expect(smaller.contentSize, lessThan(before.contentSize));
      expect(smaller.totalWidth, lessThan(before.totalWidth));
      final item = find.byKey(ValueKey('cell-${before.id}-0-0'));
      expect(tester.widget<FittedBox>(item).fit, BoxFit.scaleDown);
      final transform = tester
          .renderObject(find.text('A moderately long label'))
          .getTransformTo(null);
      expect(transform.storage[0], closeTo(transform.storage[5], .00001));
      final saved = NoteStorageService.decode(
        NoteStorageService.encode(vm.document),
      ).pages.single.tables.single;
      expect(saved.contentSize, closeTo(smaller.contentSize, .01));
      await gesture.moveTo(origin);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(vm.selectedTable!.contentSize, closeTo(before.contentSize, .001));
      await tester.drag(
        grip,
        const Offset(100, 60),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(vm.selectedTable!.contentSize, greaterThan(before.contentSize));
      vm.undo();
      expect(
        vm.currentPage.tables.single.contentSize,
        closeTo(before.contentSize, .001),
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final size in const [
    Size(1360, 840),
    Size(390, 844),
    Size(320, 620),
    Size(844, 390),
  ]) {
    testWidgets(
      'One-tap menus, Shift, shape input and type controls at $size',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final vm = model();
        await tester.pumpWidget(TargetNoteApp(viewModel: vm));
        await tester.pumpAndSettle();
        for (final k in [DrawingShape.cubic, DrawingShape.rectangle]) {
          expect(find.byTooltip('Shapes'), findsNothing);
          await tester.tap(find.byTooltip('More'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Shapes'));
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(ValueKey('shape-${k.name}')));
          await tester.pumpAndSettle();
          expect(vm.shapeTool, k);
          expect(find.byKey(const ValueKey('shape-ellipse')), findsNothing);
          final page = find.byKey(vm.boundaryKeyForPage(vm.currentPage.id));
          final p = tester.getCenter(page);
          final g = await tester.startGesture(
            p - const Offset(35, 22),
            kind: k == DrawingShape.cubic
                ? PointerDeviceKind.stylus
                : PointerDeviceKind.mouse,
          );
          if (k == DrawingShape.rectangle) {
            await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
          }
          await g.moveTo(p + const Offset(35, 22));
          await tester.pump();
          expect(vm.activeStroke?.shapeTag, k.name);
          await g.up();
          if (k == DrawingShape.rectangle) {
            await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
          }
          await tester.pumpAndSettle();
          expect(vm.currentPage.strokes.last.shapeTag, k.name);
        }
        expect(
          vm.currentPage.strokes.last.bounds.width,
          closeTo(vm.currentPage.strokes.last.bounds.height, .001),
        );
        await tester.tap(find.byTooltip('Geometry'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Ruler'));
        await tester.pumpAndSettle();
        expect(vm.straightRuler.visible, isTrue);
        expect(find.text('Protractor'), findsNothing);
        vm.toggleStraightRuler();
        if (find.byTooltip('Table').evaluate().isEmpty) {
          await tester.tap(find.byTooltip('More'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Table'));
        } else {
          await tester.tap(find.byTooltip('Table'));
        }
        await tester.pumpAndSettle();
        expect(vm.activeTool, ActiveTool.table);
        vm.insertTableAt(a);
        await tester.pumpAndSettle();
        if (size.width < 411) {
          await tester.tap(find.byTooltip('Alignment'));
          await tester.pumpAndSettle();
          await tester.tap(
            find.ancestor(
              of: find.text('Centre'),
              matching: find.byType(CheckedPopupMenuItem<TextAlign>),
            ),
          );
        } else {
          await tester.tap(find.byTooltip('Centre'));
        }
        await tester.pumpAndSettle();
        expect(vm.selectedTable!.textAlign, TextAlign.center);
        await tester.tap(find.byTooltip('Done'));
        await tester.pumpAndSettle();
        expect(vm.selectedTable, isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
