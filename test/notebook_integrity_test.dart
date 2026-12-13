import 'dart:io';
import 'package:target_note_app/ui/features/notebook/toolbar_tool.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:target_note_app/data/services/app_preferences_service.dart';
import 'package:target_note_app/data/services/note_storage_service.dart';
import 'package:target_note_app/data/services/notebook_sync.dart';
import 'package:target_note_app/data/services/sync_location.dart';
import 'package:target_note_app/domain/models/note_models.dart';
import 'package:target_note_app/domain/use_cases/shape_builder.dart';
import 'package:target_note_app/ui/features/notebook/view_models/notebook_view_model.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp, cloud;
  late NoteStorageService disk;
  NotebookViewModel createVm() {
    final vm = NotebookViewModel(
      storageService: disk,
      preferencesService: AppPreferencesService(overrideDir: temp),
    );
    addTearDown(vm.dispose);
    return vm;
  }

  setUp(() {
    temp = Directory.systemTemp.createTempSync('review');
    addTearDown(() => temp.delete(recursive: true));
    cloud = Directory('${temp.path}/cloud')..createSync();
    disk = NoteStorageService(overrideRoot: temp);
  });
  for (final folder in [true, false]) {
    test('recovery with sync folder=$folder', () async {
      const page = NotePage(id: 'p', title: 'page');
      const initial = NotebookDocument(
        id: 'book',
        title: 'Lesson',
        updatedAtIso: '2026-01-01T00:00:00Z',
        pages: [page],
      );
      NotebookSync newSync() =>
          NotebookSync(disk, ready: () => true, onReceived: (_) async {});
      var sync = newSync();
      await disk.save(initial);
      final file = File('${cloud.path}/book.tmnotes');
      await sync.connect(
        SyncLocation(
          folder ? cloud.path : file.path,
          folder ? 'cloud' : 'book.tmnotes',
          folder: folder,
        ),
        folder ? SyncPick.folder : SyncPick.create,
        initial.id,
      );
      final latest = initial.copyWith(
        updatedAtIso: '2026-01-02T00:00:00Z',
        pages: [
          page,
          const NotePage(id: 'q', title: 'page 2'),
        ],
      );
      await disk.save(latest);
      await sync.check(force: true);
      Future<int> count() async =>
          NoteStorageService.decode(await file.readAsBytes()).pages.length;
      expect(await count(), 2);
      sync.dispose();
      final synthetic = await disk.notebookFile('book');
      expect(synthetic.path, startsWith('${temp.path}/'));
      await synthetic.writeAsString('interrupted');
      disk = NoteStorageService(overrideRoot: temp);
      final vm = createVm();
      await vm.initialize();
      expect(vm.document.pages, hasLength(1));
      await vm.autoSync.check(force: true);
      expect(await count(), 2);
      expect(vm.autoSync.stateLabel, 'Conflict');
      await vm.saveNow();
      final service = NoteStorageService(overrideRoot: temp);
      expect(await service.needsReview('book'), true);
      await vm.autoSync.check(force: true);
      expect(await count(), 2);
      final review = vm.autoSync.conflicts.single;
      expect(review.recovery, true);
      // A decision about yesterday's bytes must never overwrite a new revision.
      final newest = latest.copyWith(
        title: 'Newer lesson',
        updatedAtIso: '2026-03-02T00:00:00Z',
      );
      await file.writeAsBytes(NoteStorageService.encode(newest));
      await vm.autoSync.resolve(review, {'notebook': false});
      expect(await count(), 2);
      expect(vm.autoSync.conflicts.single.remote.title, 'Newer lesson');
      expect(await service.needsReview('book'), true);
      await vm.autoSync.resolve(vm.autoSync.conflicts.single, {
        'notebook': true,
      });
      expect(vm.document.title, 'Newer lesson');
      expect(vm.document.pages, hasLength(2));
      expect(await count(), 2);
      expect(await service.needsReview('book'), false);
      expect(vm.autoSync.stateLabel, 'Synced');
    });
  }
  test('save three-knot spline', () async {
    final vm = createVm();
    vm.setShapeTool(DrawingShape.spline);
    for (final p in const [
      Offset(60, 60),
      Offset(220, 230),
      Offset(350, 110),
    ]) {
      vm.onCanvasPointerDown(1, p, .5);
      vm.onCanvasPointerUp(1);
    }
    await vm.saveNow();
    expect(vm.splineCount, 0);
    expect((await disk.load(vm.document.id)).pages.first.strokes, hasLength(1));
    vm.addPage();
    expect(vm.document.pages.first.strokes, hasLength(1));
    await vm.saveNow();
  });
  test('finish and save three-knot spline', () async {
    final vm = createVm();
    vm.setShapeTool(DrawingShape.spline);
    for (final p in const [
      Offset(60, 60),
      Offset(220, 230),
      Offset(350, 110),
    ]) {
      vm.onCanvasPointerDown(1, p, .5);
      vm.onCanvasPointerUp(1);
    }
    vm.finishSpline();
    await vm.saveNow();
    expect(vm.splineCount, 0);
    expect((await disk.load(vm.document.id)).pages.first.strokes, hasLength(1));
    vm.addPage();
    expect(vm.document.pages.first.strokes, hasLength(1));
    await vm.saveNow();
  });
  test('delete preceding page', () async {
    final vm = createVm();
    vm.addPage();
    vm.addPage();
    vm.selectPage(1);
    final orig = vm.currentPage.id;
    final next = vm.document.pages[2].id;
    await vm.deletePage(0);
    expect(vm.currentPage.id, orig);
    expect(vm.currentPage.id, isNot(next));
    await vm.saveNow();
  });
  test('receive unrelated page edit', () async {
    final vm = createVm();
    vm.addPage();
    vm.selectPage(0);
    vm.onCanvasPointerDown(1, const Offset(100, 100), .5);
    vm.onCanvasPointerMove(1, const Offset(200, 200), .5);
    vm.onCanvasPointerUp(1);
    await vm.saveNow();
    await vm.connectSync(
      SyncLocation(cloud.path, 'cloud', folder: true),
      SyncPick.folder,
    );
    var remote = vm.document;
    final file = File('${cloud.path}/${remote.id}.tmnotes');
    expect(file.existsSync(), true);
    await file.writeAsBytes(
      NoteStorageService.encode(
        remote.copyWith(
          pages: [
            remote.pages[0],
            remote.pages[1].copyWith(title: 'from second device'),
          ],
          updatedAtIso: '2027-02-02T00:00:00Z',
        ),
      ),
    );
    expect(vm.canUndo, true);
    await vm.autoSync.check(force: true);
    expect(vm.canUndo, true);
    vm.undo();
    expect(vm.currentPage.strokes, isEmpty);
    expect(vm.document.pages.last.title, 'from second device');
    vm.redo();
    expect(vm.currentPage.strokes, hasLength(1));
    expect(vm.document.pages.last.title, 'from second device');
    await vm.saveNow();
  });

  test(
    'recovery survives closing the app and choosing local preserves the newer cloud history',
    () async {
      final vm = createVm();
      await vm.initialize();
      final id = vm.document.id;
      final loc = SyncLocation(cloud.path, 'cloud', folder: true);
      await vm.connectSync(loc, SyncPick.folder);
      vm.addPage();
      await vm.saveNow();
      await vm.autoSync.check(force: true);
      final file = await disk.notebookFile(id);
      await file.delete();
      final second = createVm();
      await second.initialize();
      expect(second.document.pages, hasLength(1));
      await second.saveNow();
      final third = createVm();
      await third.initialize();
      await third.autoSync.check(force: true);
      expect(third.autoSync.conflicts.single.recovery, true);
      await third.autoSync.resolve(third.autoSync.conflicts.single, {
        'notebook': false,
      });
      expect((await disk.load(id)).pages, hasLength(1));
      expect(await disk.needsReview(id), false);
      final history = await disk.archives(id: id);
      expect(
        history.any(
          (file) =>
              NoteStorageService.decode(file.readAsBytesSync()).pages.length ==
              2,
        ),
        true,
      );
    },
  );
  test(
    'sync keeps redo on a different page and invalidates changed-page snapshots',
    () async {
      final vm = createVm();
      vm.addPage();
      vm.setPageBackgroundColor(0xffabcdef);
      vm.selectPage(0);
      vm.setPageBackgroundColor(0xff001122);
      vm.undo();
      await vm.saveNow();
      await vm.connectSync(
        SyncLocation(cloud.path, 'cloud', folder: true),
        SyncPick.folder,
      );
      final remote = vm.document;
      final file = File('${cloud.path}/${remote.id}.tmnotes');
      await file.writeAsBytes(
        NoteStorageService.encode(
          remote.copyWith(
            pages: [
              remote.pages[0],
              remote.pages[1].copyWith(title: 'New'),
            ],
            updatedAtIso: '2027-03-02T00:00:00Z',
          ),
        ),
      );
      await vm.autoSync.check(force: true);
      expect(vm.canRedo, true);
      vm.redo();
      expect(vm.currentPage.backgroundColorValue, 0xff001122);
      vm.selectPage(1);
      expect(vm.currentPage.title, 'New');
      expect(vm.canUndo, false);
      await vm.saveNow();
    },
  );
  test('undo and redo edit just the active page', () async {
    final vm = createVm();
    vm.addPage();
    vm.setPageBackgroundColor(0xff001122);
    vm.selectPage(0);
    vm.setPageBackgroundColor(0xff334455);
    vm.selectPage(1);
    vm.undo();
    expect(vm.document.pages.first.backgroundColorValue, 0xff334455);
    expect(vm.currentPage.backgroundColorValue, isNot(0xff001122));
    vm.selectPage(0);
    vm.undo();
    vm.selectPage(1);
    vm.redo();
    expect(vm.currentPage.backgroundColorValue, 0xff001122);
    expect(vm.document.pages.first.backgroundColorValue, isNot(0xff334455));
    await vm.saveNow();
  });
  test('timer saves previous edits without ending active spline', () async {
    final vm = createVm();
    vm.renameNotebook('In progress');
    vm.setShapeTool(DrawingShape.spline);
    for (final point in [const Offset(30, 30), const Offset(140, 120)]) {
      vm.onCanvasPointerDown(1, point, .5);
      vm.onCanvasPointerUp(1);
    }
    await Future<void>.delayed(const Duration(milliseconds: 450));
    expect(vm.splineCount, 2);
    expect((await disk.load(vm.document.id)).title, 'In progress');
    await vm.saveNow();
    expect(vm.currentPage.strokes, hasLength(1));
  });
  test(
    'single knot is a draft, repeated Save never duplicates a curve',
    () async {
      final vm = createVm();
      vm.setShapeTool(DrawingShape.spline);
      vm.onCanvasPointerDown(1, const Offset(60, 60), .5);
      vm.onCanvasPointerUp(1);
      await vm.saveNow();
      expect(vm.splineCount, 1);
      expect(vm.statusMessage, contains('two points'));
      vm.onCanvasPointerDown(1, const Offset(180, 120), .5);
      vm.onCanvasPointerUp(1);
      await vm.saveNow();
      await vm.saveNow();
      expect(
        (await disk.load(vm.document.id)).pages.first.strokes,
        hasLength(1),
      );
    },
  );
  test(
    'per-book view restores page ID, scale and logical centre across restarts',
    () async {
      final vm = createVm();
      await vm.initialize();
      final first = vm.document.id;
      vm.addPage();
      final page = vm.currentPage.id;
      vm.recordViewport(1.75, const Offset(312, 204), fit: false);
      await vm.createNewNotebook(title: 'Second');
      final second = vm.document.id;
      vm.recordViewport(.9, const Offset(100, 110), fit: false);
      await vm.switchNotebook(first);
      expect(vm.currentPage.id, page);
      expect(vm.zoomScale, 1.75);
      expect(vm.takeViewport()?.center, const Offset(312, 204));
      await vm.saveView();
      final reopened = createVm();
      await reopened.initialize();
      expect(reopened.document.id, first);
      expect(reopened.currentPage.id, page);
      expect(reopened.takeViewport(), (
        scale: 1.75,
        center: const Offset(312, 204),
      ));
      await reopened.switchNotebook(second);
      expect(reopened.takeViewport()?.center, const Offset(100, 110));
    },
  );
  test(
    'Recycle Bin restores original ID and does not replace another copy',
    () async {
      final vm = createVm();
      await vm.initialize();
      vm.renameNotebook('Lesson');
      vm.addPage();
      final doc = vm.document;
      await vm.deleteSavedNotebook(doc.id);
      expect(await disk.exists(doc.id), false);
      await vm.restoreDeleted((await vm.listArchives(true)).single);
      expect(vm.document.id, doc.id);
      expect(vm.document.pages, hasLength(2));
      expect(await vm.listArchives(true), isEmpty);
      await vm.deleteSavedNotebook(doc.id);
      await disk.save(doc.copyWith(title: 'Changed'));
      await vm.restoreDeleted((await vm.listArchives(true)).single);
      expect(vm.document.id, isNot(doc.id));
      expect((await disk.load(doc.id)).title, 'Changed');
      expect(await vm.listArchives(true), isEmpty);
      await expectLater(
        disk.restoreDeleted(await disk.notebookFile(doc.id), 'no'),
        throwsFormatException,
      );
    },
  );
  test(
    'large notebook background encoding is byte compatible and last save wins',
    () async {
      final vm = createVm();
      final doc = vm.document.copyWith(
        pages: List.generate(
          550,
          (i) => NotePage(id: 'pg$i', title: 'Math $i'),
        ),
      );
      expect(
        await NoteStorageService.encodeAsync(doc),
        NoteStorageService.encode(doc),
      );
      await Future.wait([
        disk.save(doc),
        disk.save(doc.copyWith(title: 'After')),
      ]);
      expect((await disk.load(doc.id)).title, 'After');
      expect((await disk.load(doc.id)).pages, hasLength(550));
    },
  );
  test(
    'offline, syncing and synced are distinct and reconnect automatically',
    () async {
      final vm = createVm();
      await vm.initialize();
      await vm.connectSync(
        SyncLocation(cloud.path, 'cloud', folder: true),
        SyncPick.folder,
      );
      expect(vm.autoSync.stateLabel, 'Synced');
      final away = await cloud.rename('${cloud.path}-offline');
      final wait = vm.autoSync.check(force: true);
      expect(vm.autoSync.stateLabel, 'Syncing');
      await wait;
      expect(vm.autoSync.stateLabel, 'Offline');
      await away.rename(cloud.path);
      await vm.autoSync.check(force: true);
      expect(vm.autoSync.stateLabel, 'Synced');
    },
  );
  test(
    'opt-in settings sync shares only tools, merges fields, reviews divergent edits',
    () async {
      final a = createVm();
      await a.initialize();
      final loc = SyncLocation(cloud.path, 'cloud', folder: true);
      await a.connectSync(loc, SyncPick.folder);
      final side = File('${cloud.path}/Target-Note-Tools.json');
      expect(side.existsSync(), false);
      a.setToolbarTools([ToolbarTool.line, ToolbarTool.pen]);
      a.setSavedColors([0xff123456]);
      a.setInkColor(0xff102030);
      a.saveCurrentToFavoritePenPreset(0);
      await a.autoSync.setToolSync(loc);
      expect(a.autoSync.failed, false, reason: a.autoSync.status);
      expect(side.existsSync(), true);
      final content = await side.readAsString();
      for (final key in [
        'lanBridgeUrl',
        'updateFeed',
        'notebookViews',
        'gemini',
        'customStamps',
      ]) {
        expect(content, isNot(contains(key)));
      }
      final other = Directory('${temp.path}/device2')..createSync();
      final b = NotebookViewModel(
        storageService: NoteStorageService(overrideRoot: other),
        preferencesService: AppPreferencesService(overrideDir: other),
      );
      addTearDown(b.dispose);
      await b.initialize();
      await b.connectSync(
        SyncLocation(
          '${cloud.path}/${a.document.id}.tmnotes',
          'book.tmnotes',
          folder: false,
        ),
        SyncPick.open,
      );
      await b.autoSync.setToolSync(loc);
      expect(b.toolbarTools, a.toolbarTools);
      expect(b.savedColors, a.savedColors);
      expect(b.favoritePenPresets.first.colorValue, 0xff102030);
      b.setToolbarTools([ToolbarTool.spline]);
      a.setSavedColors([0xff123450]);
      await b.autoSync.check(force: true);
      await a.autoSync.check(force: true);
      expect(a.toolbarTools, [ToolbarTool.spline]);
      await b.autoSync.check(force: true);
      expect(b.savedColors, [0xff123450]);
      a.setSavedColors([0xff777777]);
      b.setSavedColors([0xff333333]);
      await a.autoSync.check(force: true);
      await b.autoSync.check(force: true);
      expect(b.autoSync.toolConflict, true);
      expect(b.autoSync.stateLabel, 'Conflict');
      await b.autoSync.resolveToolConflict(useCloud: true);
      expect(b.savedColors, [0xff777777]);
      expect(b.autoSync.toolConflict, false);
      await b.autoSync.setToolSync(null);
      expect(b.autoSync.syncTools, false);
      await side.writeAsString('{"invalid":true}');
      await a.autoSync.check(force: true);
      expect(a.autoSync.failed, true);
      expect(a.savedColors, [0xff777777]);
      expect(await side.readAsString(), '{"invalid":true}');
    },
  );
}
