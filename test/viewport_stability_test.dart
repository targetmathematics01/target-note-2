import 'dart:io';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:target_note_app/data/services/app_preferences_service.dart';
import 'package:target_note_app/data/services/note_storage_service.dart';
import 'package:target_note_app/domain/models/note_models.dart';
import 'package:target_note_app/domain/use_cases/shape_builder.dart';
import 'package:target_note_app/main.dart';
import 'package:target_note_app/ui/features/notebook/view_models/notebook_view_model.dart';

class _Memory extends NoteStorageService {
  @override
  Future<String> save(NotebookDocument doc) async => 'memory';
}

class _Prefs extends AppPreferencesService {
  @override
  Future<void> save(Map<String, dynamic> prefs) async {}
}

void main() {
  Future<NotebookViewModel> start(WidgetTester t, Size size) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = size;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final vm = NotebookViewModel(
      storageService: _Memory(),
      preferencesService: _Prefs(),
    );
    await t.pumpWidget(TargetNoteApp(viewModel: vm));
    await t.pumpAndSettle();
    return vm;
  }

  testWidgets('real canvas restores pan and zoom when the app restarts', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1220, 820);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final temp = Directory.systemTemp.createTempSync('viewport');
    addTearDown(() => temp.deleteSync(recursive: true));
    Future<NotebookViewModel> launch() async {
      final vm = (await t.runAsync(() async {
        final model = NotebookViewModel(
          storageService: NoteStorageService(overrideRoot: temp),
          preferencesService: AppPreferencesService(overrideDir: temp),
        );
        await model.initialize();
        return model;
      }))!;
      await t.pumpWidget(TargetNoteApp(viewModel: vm));
      await t.pump();
      await t.pump();
      await t.pump();
      return vm;
    }

    final first = await launch();
    first.addPage();
    await t.pump();
    await t.pump();
    await t.pump();
    first.setZoomScale(1.35);
    await t.pump();
    await t.pump();
    await t.pump();
    final sheet = first.currentPage.id;
    final before = find.byKey(first.boundaryKeyForPage(sheet));
    await t.sendEventToBinding(
      PointerScrollEvent(
        position: t.getRect(before).center,
        scrollDelta: const Offset(42, 91),
      ),
    );
    await t.pump();
    await t.pump();
    await t.pump();
    final expected = t.getRect(before);
    await t.runAsync(first.saveNow);
    await t.pumpWidget(const SizedBox.shrink());
    final reopened = await launch();
    expect(reopened.currentPage.id, sheet);
    expect(reopened.zoomScale, closeTo(1.35, .001));
    final actual = t.getRect(find.byKey(reopened.boundaryKeyForPage(sheet)));
    expect((actual.topLeft - expected.topLeft).distance, lessThan(.01));
    await t.runAsync(reopened.saveView);
    await t.pumpWidget(const SizedBox.shrink());
  });

  for (final modifier in [
    LogicalKeyboardKey.metaLeft,
    LogicalKeyboardKey.controlLeft,
  ]) {
    testWidgets('$modifier + S commits an active spline once', (t) async {
      final vm = await start(t, const Size(1200, 800));
      vm.setShapeTool(DrawingShape.spline);
      for (final point in [
        const Offset(50, 60),
        const Offset(110, 150),
        const Offset(280, 65),
      ]) {
        vm.onCanvasPointerDown(1, point, .5);
        vm.onCanvasPointerUp(1);
      }
      await t.pump();
      expect(vm.splineCount, 3);
      await t.sendKeyDownEvent(modifier);
      await t.sendKeyEvent(LogicalKeyboardKey.keyS);
      await t.sendKeyUpEvent(modifier);
      await t.pumpAndSettle();
      expect(vm.splineCount, 0);
      expect(vm.currentPage.strokes, hasLength(1));
      expect(vm.statusMessage, startsWith('Saved'));
    });
  }
  for (final size in const [Size(390, 844), Size(1024, 726), Size(1380, 840)]) {
    testWidgets(
      'No layout drift with every tool, geometry overlay, save, or keyboard at $size',
      (t) async {
        final vm = await start(t, size);
        final paper = find.byKey(vm.boundaryKeyForPage(vm.currentPage.id));
        List<Rect> frames() => [
          t.getRect(paper),
          t.getRect(find.byType(InteractiveViewer).first),
          for (final name in ['Pen', 'Line', 'Undo', 'More'])
            t.getRect(find.byTooltip(name)),
          t.getRect(find.byKey(const ValueKey('zoom-lock'))),
        ];
        final before = frames();
        final scale = vm.zoomScale;
        Future<void> verify(Object name) async {
          await t.pump();
          expect(frames(), before, reason: 'First frame of $name');
          await t.pump(const Duration(milliseconds: 200));
          expect(frames(), before, reason: 'Settled frame of $name');
          expect(vm.zoomScale, scale);
        }

        for (final tool in ActiveTool.values) {
          vm.setActiveTool(tool);
          await verify(tool);
        }
        for (final shape in DrawingShape.values) {
          vm.setShapeTool(shape);
          await verify(shape);
        }
        for (final toggle in [
          vm.toggleStraightRuler,
          vm.toggleProtractor,
          vm.toggleSetSquare45,
          vm.toggleSetSquare3060,
          vm.toggleCompass,
        ]) {
          toggle();
          await verify(toggle);
          toggle();
          await verify(toggle);
        }
        vm.setActiveTool(ActiveTool.table);
        vm.insertTableAt(const Offset(250, 220), rows: 2, cols: 2);
        await verify('insert table');
        final grip = find.byTooltip('Resize table');
        final g = await t.startGesture(
          t.getCenter(grip),
          kind: PointerDeviceKind.stylus,
        );
        await g.moveBy(const Offset(35, 8));
        await verify('resize');
        await t.sendEventToBinding(
          PointerScrollEvent(
            position: before.first.center,
            scrollDelta: const Offset(0, 28),
          ),
        );
        await verify('wheel during resize');
        await g.up();
        await verify('release');
        await t.pump(const Duration(milliseconds: 550));
        await verify('autosave');
        t.view.viewInsets = const FakeViewPadding(bottom: 230);
        await verify('keyboard opens');
        t.view.resetViewInsets();
        await verify('keyboard closes');
        expect(vm.canvasContact, isFalse);
      },
    );
  }
  testWidgets(
    'Pan stops on release and a wheel or scale signal is applied only once',
    (t) async {
      final vm = await start(t, const Size(1280, 780));
      final paper = find.byKey(vm.boundaryKeyForPage(vm.currentPage.id));
      final before = t.getRect(paper);
      final z = vm.zoomScale;
      await t.sendEventToBinding(
        PointerScrollEvent(
          position: before.center,
          scrollDelta: const Offset(0, 24),
        ),
      );
      await t.pumpAndSettle();
      expect(vm.zoomScale, z);
      expect(t.getRect(paper).top, closeTo(before.top - 24, .001));
      await t.sendEventToBinding(
        PointerScaleEvent(position: before.center, scale: 1.15),
      );
      await t.pumpAndSettle();
      expect(vm.zoomScale, closeTo(z * 1.15, .004));
      vm.setActiveTool(ActiveTool.pan);
      await t.pumpAndSettle();
      final prior = t.getRect(paper);
      await t.flingFrom(before.center, const Offset(120, 30), 1800);
      await t.pump();
      final released = t.getRect(paper);
      expect(released.left, greaterThan(prior.left + 20));
      await t.pump(const Duration(milliseconds: 120));
      expect(t.getRect(paper), released);
      await t.pumpAndSettle();
      expect(t.getRect(paper), released);
    },
  );
  testWidgets('Pinch still works and leaves the final scale stationary', (
    t,
  ) async {
    final vm = await start(t, const Size(1280, 780));
    final paper = find.byKey(vm.boundaryKeyForPage(vm.currentPage.id));
    final before = t.getRect(paper);
    final a = await t.startGesture(before.center - const Offset(75, 0));
    final b = await t.startGesture(before.center + const Offset(75, 0));
    for (var i = 0; i < 6; i++) {
      await a.moveBy(const Offset(-12, 0));
      await b.moveBy(const Offset(12, 0));
      await t.pump(const Duration(milliseconds: 12));
    }
    await b.up();
    await a.up();
    await t.pump();
    final released = t.getRect(paper);
    expect(released.width, greaterThan(before.width + 20));
    await t.pumpAndSettle();
    expect(t.getRect(paper), released);
    expect(vm.currentPage.strokes, isEmpty);
  });
}
