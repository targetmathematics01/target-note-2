import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:target_note_app/main.dart';
import 'package:target_note_app/data/services/app_preferences_service.dart';
import 'package:target_note_app/data/services/note_storage_service.dart';
import 'package:target_note_app/data/services/sync_location.dart';
import 'package:target_note_app/domain/use_cases/shape_builder.dart';
import 'package:target_note_app/ui/features/notebook/view_models/notebook_view_model.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late NoteStorageService disk;
  late NotebookViewModel vm;
  Future<void> open() async {
    disk = NoteStorageService(overrideRoot: dir);
    vm = NotebookViewModel(
      storageService: disk,
      preferencesService: AppPreferencesService(overrideDir: dir),
    );
    await vm.initialize();
  }

  group('Saved file audit', () {
    setUp(() async {
      dir = Directory.systemTemp.createTempSync('tn-extra-');
      await open();
    });
    tearDown(() async {
      await vm.saveView();
      vm.dispose();
      await dir.delete(recursive: true);
    });
    test('K. Renaming a page while an open spline is visible', () async {
      vm.setShapeTool(DrawingShape.spline);
      for (final point in [
        const Offset(60, 60),
        const Offset(160, 130),
        const Offset(260, 70),
      ]) {
        vm.onCanvasPointerDown(1, point, .5);
        vm.onCanvasPointerUp(1);
      }
      expect(vm.splineCount, 3);
      vm.renamePage(0, 'Test');
      await vm.saveNow();
      final page = (await disk.load(vm.document.id)).pages.single;
      debugPrint(
        'PROBE K after rename: ${page.title}, saved strokes=${page.strokes.length}, draft=${vm.splineCount}',
      );
      expect(page.strokes, hasLength(1));
    });
    test(
      'L. Restoring an older trash entry cannot implicitly replace the newer shared notebook',
      () async {
        final drive = Directory('${dir.path}/provider')..createSync();
        final id = vm.document.id;
        final shared = File('${drive.path}/book.tmnotes');
        final link = SyncLocation(shared.path, 'book.tmnotes', folder: false);
        await vm.connectSync(link, SyncPick.create);
        await vm.deleteSavedNotebook(id);
        final oldest = (await vm.listArchives(true)).single;
        expect(shared.existsSync(), true);
        await vm.autoSync.disconnect();
        await vm.connectSync(link, SyncPick.open);
        expect(vm.document.id, id);
        vm.addPage();
        await vm.saveNow();
        await vm.autoSync.check(force: true);
        final newer = NoteStorageService.decode(await shared.readAsBytes());
        expect(newer.pages, hasLength(2));
        await vm.deleteSavedNotebook(id);
        expect(await vm.listArchives(true), hasLength(2));
        expect(
          NoteStorageService.decode(await shared.readAsBytes()).pages,
          hasLength(2),
        );
        await vm.restoreDeleted(oldest);
        expect(vm.document.pages, hasLength(1));
        await vm.autoSync.check(force: true);
        final after = NoteStorageService.decode(await shared.readAsBytes());
        debugPrint(
          'PROBE L restored old entry: link same id=${id == vm.document.id}; shared pages ${newer.pages.length} -> ${after.pages.length}; reviews=${vm.autoSync.conflicts.length}; ${vm.autoSync.stateLabel}',
        );
        expect(after.pages, hasLength(2));
      },
    );
    test(
      'M. Deleting only the preceding page while undoable content exists',
      () async {
        vm.addPage();
        vm.addPage();
        vm.selectPage(1);
        final id = vm.currentPage.id;
        vm.setPageBackgroundColor(0xff220033);
        await vm.deletePage(0);
        await vm.saveNow();
        expect(vm.currentPage.id, id);
        vm.undo();
        expect(vm.currentPage.id, id);
        vm.redo();
        expect(vm.currentPage.id, id);
        await vm.saveNow();
        debugPrint(
          'PROBE M selected page remained stable through deletion and undo/redo',
        );
      },
    );
  });
  testWidgets(
    'N. Keep visible zoom after switching between equal fixed sheets and reopening',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1300, 840);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      dir = Directory.systemTemp.createTempSync('tn-viewport-');
      addTearDown(() => dir.deleteSync(recursive: true));
      Future<void> settle() async {
        await t.pump();
        await t.pump();
        await t.pump();
      }

      Future<void> show() async {
        await t.runAsync(open);
        await t.pumpWidget(TargetNoteApp(viewModel: vm));
        await settle();
      }

      await show();
      const paper = Size(1600, 900);
      vm.setPageSize(paper);
      vm.addPage(pageSize: paper);
      await settle();
      vm.setZoomScale(1.35);
      await settle();
      vm.selectPage(0);
      await settle();
      final id = vm.currentPage.id;
      final zoom = vm.zoomScale;
      final width = t.getRect(find.byKey(vm.boundaryKeyForPage(id))).width;
      await t.runAsync(vm.saveNow);
      await t.pumpWidget(const SizedBox.shrink());
      await show();
      expect(vm.currentPage.id, id);
      final next = vm.zoomScale;
      final reopenedWidth = t
          .getRect(find.byKey(vm.boundaryKeyForPage(id)))
          .width;
      await t.runAsync(vm.saveView);
      await t.pumpWidget(const SizedBox.shrink());
      debugPrint(
        'PROBE N restart after changing sheets: zoom=$zoom -> $next; rendered width=$width -> $reopenedWidth',
      );
      expect(next, closeTo(zoom, .005));
    },
  );
}
