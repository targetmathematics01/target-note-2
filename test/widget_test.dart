import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:target_note_app/data/services/note_storage_service.dart';
import 'package:target_note_app/domain/models/note_models.dart';
import 'package:target_note_app/main.dart';
import 'package:target_note_app/ui/features/notebook/view_models/notebook_view_model.dart';

void expectAutomaticFrame(WidgetTester tester, NotebookViewModel vm) {
  final viewport = tester.getRect(find.byType(InteractiveViewer).first);
  final paper = tester.getRect(
    find.byKey(vm.boundaryKeyForPage(vm.currentPage.id)),
  );
  expect(vm.currentPage.edgeToEdge, isTrue);
  expect(paper.left - viewport.left, closeTo(8, .01));
  expect(paper.top - viewport.top, closeTo(8, .01));
  expect(viewport.right - paper.right, closeTo(8, .01));
  expect(viewport.bottom - paper.bottom, closeTo(8, .01));
}

void main() {
  testWidgets(
    'Default paper fits with a small even margin on launch and resize',
    (tester) async {
      tester.view.physicalSize = const Size(1380, 825);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final tmp = Directory.systemTemp.createTempSync('tnote_margin_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final vm = NotebookViewModel(
        storageService: NoteStorageService(overrideRoot: tmp),
      );
      final originalTime = vm.document.updatedAtIso;
      await tester.pumpWidget(TargetNoteApp(viewModel: vm));
      await tester.pumpAndSettle();
      expectAutomaticFrame(tester, vm);
      final initial = vm.currentPage.pageSize;
      for (final size in const [
        Size(1070, 920),
        Size(390, 844),
        Size(1380, 825),
      ]) {
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        expectAutomaticFrame(tester, vm);
      }
      expect(vm.currentPage.pageSize, initial);
      expect(vm.canUndo, isFalse);
      expect(vm.document.updatedAtIso, originalTime);
      final viewport = tester.getRect(find.byType(InteractiveViewer).first);
      await tester.dragFrom(
        viewport.bottomRight - const Offset(14, 14),
        const Offset(-58, -27),
      );
      await tester.pumpAndSettle();
      final ink = vm.currentPage.strokes.single;
      tester.view.physicalSize = const Size(810, 970);
      await tester.pumpAndSettle();
      expectAutomaticFrame(tester, vm);
      expect(vm.currentPage.strokes.single, same(ink));
      expect(
        vm.currentPage.pageSize.width,
        greaterThanOrEqualTo(ink.bounds.right - .001),
      );
      expect(
        vm.currentPage.pageSize.height,
        greaterThanOrEqualTo(ink.bounds.bottom - .001),
      );
      vm.undo();
      await tester.pumpAndSettle();
      expect(vm.currentPage.strokes, isEmpty);
      expectAutomaticFrame(tester, vm);
      vm.setPageSize(defaultPaperSize);
      vm.requestFitPage();
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(1340, 850);
      await tester.pumpAndSettle();
      expect(vm.currentPage.pageSize, defaultPaperSize);
      expect(vm.currentPage.edgeToEdge, isFalse);
      expect(NotePage.fromJson(vm.currentPage.toJson()).edgeToEdge, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('Fill Frame makes former margins writable without moving ink', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1380, 825);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final tmp = Directory.systemTemp.createTempSync('tnote_frame_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final vm = NotebookViewModel(
      storageService: NoteStorageService(overrideRoot: tmp),
    );
    vm.setPageSize(PageSizePreset.a4Landscape.size);
    vm.onCanvasPointerDown(1, const Offset(220, 180), 1);
    vm.onCanvasPointerMove(1, const Offset(320, 380), 1);
    vm.onCanvasPointerUp(1);
    final original = vm.currentPage;
    await tester.pumpWidget(TargetNoteApp(viewModel: vm));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fill Frame'));
    await tester.pumpAndSettle();
    expectAutomaticFrame(tester, vm);
    final viewport = tester.getRect(find.byType(InteractiveViewer).first);
    expect(vm.currentPage.pageSize.width, greaterThan(original.pageSize.width));
    expect(vm.currentPage.strokes.single, same(original.strokes.single));
    await tester.dragFrom(
      viewport.topRight + const Offset(-16, 42),
      const Offset(-22, 50),
    );
    await tester.pumpAndSettle();
    expect(
      vm.currentPage.strokes.last.points.first.x,
      greaterThan(original.pageSize.width),
    );
    final saved = NoteStorageService.decode(
      NoteStorageService.encode(vm.document),
    );
    expect(saved.pages.single.edgeToEdge, isTrue);
    expect(saved.pages.single.pageSize, vm.currentPage.pageSize);
    vm.undo();
    vm.undo();
    expect(vm.currentPage.pageSize, original.pageSize);
    expect(vm.currentPage.edgeToEdge, isFalse);
    vm.addPage();
    expect(vm.currentPage.pageSize, defaultPaperSize);
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Add New Page fits the workspace after an A4 portrait sheet', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final tmp = Directory.systemTemp.createTempSync('tnote_aspect_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final vm = NotebookViewModel(
      storageService: NoteStorageService(overrideRoot: tmp),
    );
    vm.setPageSize(PageSizePreset.a4Portrait.size);
    await tester.pumpWidget(TargetNoteApp(viewModel: vm));
    await tester.pumpAndSettle();
    void expectPageFits(Size size) {
      final page = find.byKey(vm.boundaryKeyForPage(vm.currentPage.id));
      expect(tester.getSize(page), size);
      final viewport = tester.getRect(find.byType(InteractiveViewer).first);
      final rendered = tester.getRect(page);
      expect(
        rendered.width / rendered.height,
        closeTo(size.aspectRatio, 0.001),
      );
      expect(viewport.contains(rendered.topLeft), isTrue);
      expect(viewport.contains(rendered.bottomRight), isTrue);
    }

    expectPageFits(const Size(900, 1272));
    await tester.tap(find.byTooltip('Add New Page'));
    await tester.pumpAndSettle();
    expectAutomaticFrame(tester, vm);
    final preview = find.byKey(const ValueKey('page-select-2'));
    expect(preview, findsOneWidget);
    expect(find.byKey(const ValueKey('page-number-2')), findsOneWidget);
    expect(find.textContaining('Frame •'), findsNothing);
    expect(
      tester.getRect(preview).height,
      closeTo(
        (tester.getRect(preview).width - 36) /
            vm.currentPage.pageSize.aspectRatio,
        .1,
      ),
    );
    vm.selectPage(0);
    await tester.pumpAndSettle();
    expectPageFits(const Size(900, 1272));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Target Note workspace renders tools and switches active tool', (
    WidgetTester tester,
  ) async {
    final Directory? tmp = await tester.runAsync(
      () => Directory.systemTemp.createTemp('tnote_ui_'),
    );
    addTearDown(() async {
      if (tmp != null && tmp.existsSync()) {
        await tmp.delete(recursive: true);
      }
    });

    final NotebookViewModel vm = NotebookViewModel(
      storageService: NoteStorageService(overrideRoot: tmp),
    );

    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(TargetNoteApp(viewModel: vm));
    await tester.pumpAndSettle();

    expect(find.text('Target Note 1'), findsOneWidget);
    expect(find.text('Curve'), findsOneWidget);
    expect(find.text('Highlighter'), findsOneWidget);
    expect(find.text('Protractor'), findsNothing);
    expect(find.text('Geometry'), findsOneWidget);

    await tester.tap(find.text('Curve'));
    await tester.pump();
    expect(vm.activeTool, equals(ActiveTool.curve));

    await tester.tap(find.text('Geometry'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Protractor'));
    await tester.pump();
    expect(vm.protractor.visible, isTrue);
  });
}
