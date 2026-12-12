import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:target_note_app/data/services/note_storage_service.dart';
import 'package:target_note_app/data/services/platform_file_service.dart';
import 'package:target_note_app/domain/models/note_models.dart';
import 'package:target_note_app/domain/use_cases/shape_builder.dart';
import 'package:target_note_app/main.dart';
import 'package:target_note_app/ui/features/canvas/painters/shape_handles_painter.dart';
import 'package:target_note_app/ui/features/notebook/view_models/notebook_view_model.dart';

class _Store extends NoteStorageService {
  final saves = <NotebookDocument>[];
  bool fail = false;

  @override
  Future<String> save(NotebookDocument doc) async {
    if (fail) throw StateError('No space');
    saves.add(doc);
    return 'memory';
  }

  @override
  Future<List<NotebookSummary>> listNotebooks() async => [];
}

class _Files extends PlatformFileService {
  List<String>? requested;
  @override
  Future<PickedFile?> pickFile({List<String> extensions = const []}) async {
    requested = extensions;
    return null;
  }
}

void main() {
  const a = Offset(140, 420), b = Offset(340, 270), c = Offset(500, 100);
  const v = Offset(130, -26);
  void add(NotebookViewModel vm, Offset p) {
    vm.onCanvasPointerDown(1, p, 1);
    vm.onCanvasPointerUp(1);
  }

  test(
    'A bend at an existing point updates both segments live and cancels cleanly',
    () {
      final vm = NotebookViewModel(storageService: _Store());
      addTearDown(vm.dispose);
      vm.setShapeTool(DrawingShape.spline);
      for (final p in [a, b, c]) {
        add(vm, p);
      }
      vm.onCanvasPointerDown(1, b, 1);
      vm.onCanvasPointerMove(1, b + v, 1);
      final segments = vm.activeStroke!.bezierSegments;
      expect(segments.first.c2, b - v);
      expect(segments.last.c1, b + v);
      expect(vm.splineKnots[1].tangent, v);
      vm.onCanvasPointerUp(1);
      final curve = vm.activeStroke!;
      vm.hoverSpline(c + v);
      expect(vm.splineGuide, c + v);
      expect(vm.activeStroke, same(curve));
      vm.onCanvasPointerDown(2, b, 1);
      vm.onCanvasPointerMove(2, b - v, 1);
      vm.onCanvasPointerCancel(2);
      expect(vm.splineKnots[1].tangent, v);
      vm.onCanvasPointerDown(2, c + v, 1);
      vm.onCanvasPointerCancel(2);
      expect(vm.splineCount, 3);
      add(vm, c);
      expect(vm.splineCount, 0);
      expect(vm.splineGuide, isNull);
      final saved = NoteStorageService.decode(
        NoteStorageService.encode(vm.document),
      );
      // The permanent stroke gets its own ID when the preview is committed.
      final ink = vm.currentPage.strokes.single;
      expect(ink.toJson(), curve.copyWith(id: ink.id).toJson());
      expect(saved.pages.single.strokes.single.toJson(), ink.toJson());
    },
  );

  testWidgets(
    'First knot shows the tangent before lift, Save commits only ink',
    (t) async {
      final store = _Store();
      final vm = NotebookViewModel(storageService: store);
      vm.setPageBackgroundColor(0xff000000);
      vm.setShapeTool(DrawingShape.spline);
      await t.pumpWidget(TargetNoteApp(viewModel: vm));
      await t.pumpAndSettle();
      vm.onCanvasPointerDown(1, a, 1);
      vm.onCanvasPointerMove(1, a + v, 1);
      await t.pump();
      final overlay = find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is ShapeHandlesPainter,
      );
      final painter =
          t.widget<CustomPaint>(overlay).painter! as ShapeHandlesPainter;
      expect(painter.knots.single.tangent, v);
      expect(painter.dark, isTrue);
      vm.onCanvasPointerUp(1);
      add(vm, b);
      await t.pump();
      await t.tap(find.byTooltip('Save'));
      await t.pumpAndSettle();
      expect(overlay, findsNothing);
      expect(
        store.saves.last.pages.single.strokes.single.bezierSegments.single.c1,
        a + v,
      );
      expect(vm.splineCount, 0);
    },
  );

  testWidgets(
    'Dark swatches, custom color and selected ink agree on dark paper',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1380, 825);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final vm = NotebookViewModel(storageService: _Store());
      vm.setPageBackgroundColor(0xff000000);
      await t.pumpWidget(TargetNoteApp(viewModel: vm));
      await t.pumpAndSettle();
      expect(vm.inkColor.toARGB32(), 0xff00ff00);
      final ordered = <double>[];
      for (final hex in [
        '000000',
        '008000',
        '00C0FF',
        '00FF00',
        '3333CC',
        '808080',
        'FF0000',
        'FF00FF',
        'FF8000',
        'FFFF00',
        'FFFFFF',
      ]) {
        final swatch = find.byKey(ValueKey('ink-#$hex'));
        ordered.add(t.getCenter(swatch).dx);
        await t.tap(swatch);
        await t.pump();
        expect(vm.inkColor.toARGB32(), int.parse('ff$hex', radix: 16));
      }
      expect(ordered, orderedEquals([...ordered]..sort()));
      final custom = find.byKey(const ValueKey('custom-color'));
      expect(t.getCenter(custom).dx, greaterThan(ordered.last));
      await t.tap(custom);
      await t.pumpAndSettle();
      expect(find.text('Ink color'), findsOneWidget);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('ink-#FF8000')));
      await t.pump();
      await t.tap(find.byTooltip('Spline'));
      await t.pumpAndSettle();
      expect(vm.inkColorValue, 0xffff8000);
    },
  );

  testWidgets(
    'File shortcuts stay ordered and preserve a book when saving fails',
    (t) async {
      final store = _Store(), files = _Files();
      final vm = NotebookViewModel(storageService: store, fileService: files)
        ..darkMode = true;
      await t.pumpWidget(TargetNoteApp(viewModel: vm));
      await t.pumpAndSettle();
      final save = find.byTooltip('Save'),
          create = find.byTooltip('New Notebook'),
          open = find.byTooltip('Open Notebook');
      expect(t.getCenter(save).dx, lessThan(t.getCenter(create).dx));
      expect(t.getCenter(create).dx, lessThan(t.getCenter(open).dx));
      final old = vm.document.id;
      vm.renameNotebook('Keep me');
      store.fail = true;
      await t.tap(open);
      await t.pumpAndSettle();
      expect(files.requested, isNull);
      await t.tap(create);
      await t.pumpAndSettle();
      expect(vm.document.id, old);
      store.fail = false;
      await t.tap(open);
      await t.pumpAndSettle();
      expect(files.requested, ['tmnotes', 'json', 'pdf']);
      expect(store.saves.last.title, 'Keep me');
      expect(vm.document.id, old);
      await t.tap(create);
      await t.pumpAndSettle();
      expect(vm.document.id, isNot(old));
      expect(vm.currentPage.backgroundColor, Colors.black);
      expect(vm.inkColorValue, 0xff00ff00);
    },
  );
}
