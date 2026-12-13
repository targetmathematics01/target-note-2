import 'dart:async';
import 'package:flutter/foundation.dart' show debugPrint;
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:target_note_app/data/services/app_preferences_service.dart';
import 'package:target_note_app/data/services/note_storage_service.dart';
import 'package:target_note_app/data/services/notebook_sync.dart';
import 'package:target_note_app/data/services/sync_location.dart';
import 'package:target_note_app/data/services/update_service.dart';
import 'package:target_note_app/domain/models/note_models.dart';
import 'package:target_note_app/domain/use_cases/shape_builder.dart';
import 'package:target_note_app/ui/features/notebook/view_models/notebook_view_model.dart';

// Make deterministic interleavings at real I/O boundaries, without changing
// stored bytes, sync decisions, or save results.
class TimedDisk extends NoteStorageService {
  TimedDisk(Directory d) : super(overrideRoot: d);
  void Function()? afterCheck;
  void Function()? duringLoad;
  String? waitFor;
  @override
  Future<void> receive(
    NotebookDocument doc,
    bool Function(NotebookDocument?) accept, {
    bool reviewedBackup = false,
  }) => super.receive(doc, (current) {
    final ok = accept(current);
    if (ok && afterCheck != null) {
      scheduleMicrotask(afterCheck!);
      afterCheck = null;
    }
    return ok;
  }, reviewedBackup: reviewedBackup);
  @override
  Future<NotebookDocument> load(String id) async {
    if (waitFor == id && duringLoad != null) {
      final action = duringLoad!;
      duringLoad = null;
      await Future<void>.delayed(const Duration(milliseconds: 5));
      action();
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    return super.load(id);
  }
}

void draw(NotebookViewModel vm) {
  vm.onCanvasPointerDown(7, const Offset(40, 50), .5);
  vm.onCanvasPointerMove(7, const Offset(130, 160), .5);
  vm.onCanvasPointerUp(7);
}

void spline(NotebookViewModel vm) {
  vm.setShapeTool(DrawingShape.spline);
  for (final point in [
    const Offset(60, 60),
    const Offset(200, 200),
    const Offset(340, 80),
  ]) {
    vm.onCanvasPointerDown(8, point, .5);
    vm.onCanvasPointerUp(8);
  }
  expect(vm.splineCount, 3);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp, cloud;
  late TimedDisk disk;
  late NotebookViewModel vm;
  late SyncLocation folder;
  NotebookViewModel make() => NotebookViewModel(
    storageService: disk,
    preferencesService: AppPreferencesService(overrideDir: temp),
  );
  setUp(() async {
    temp = Directory.systemTemp.createTempSync('tn-audit-');
    cloud = Directory('${temp.path}/provider')..createSync();
    folder = SyncLocation(cloud.path, 'test-drive', folder: true);
    disk = TimedDisk(temp);
    vm = make();
    await vm.initialize();
  });
  tearDown(() async {
    await vm.saveView();
    vm.dispose();
    await temp.delete(recursive: true);
  });
  test(
    'A. A pen stroke arriving while a remote page is written must preserve both edits',
    () async {
      vm.addPage();
      vm.selectPage(0);
      await vm.connectSync(folder, SyncPick.folder);
      final local = vm.document;
      final file = File('${cloud.path}/${local.id}.tmnotes');
      final remote = local.copyWith(
        pages: [
          local.pages[0],
          local.pages[1].copyWith(title: 'remote edited'),
        ],
        updatedAtIso: '2026-12-13T20:05:06Z',
      );
      await file.writeAsBytes(NoteStorageService.encode(remote), flush: true);
      disk.afterCheck = () => draw(vm);
      await vm.autoSync.check(force: true);
      final seen = vm.document.pages[1].title;
      final diskDuring = (await disk.load(local.id)).pages[1].title;
      expect(vm.currentPage.strokes, hasLength(1));
      await vm.saveNow();
      await vm.autoSync.check(force: true);
      final finalCloud = NoteStorageService.decode(await file.readAsBytes());
      debugPrint(
        'PROBE A disk during=$diskDuring; canvas=$seen; final cloud=${finalCloud.pages[1].title}; strokes=${finalCloud.pages[0].strokes.length}; status=${vm.autoSync.stateLabel}',
      );
      expect(finalCloud.pages[1].title, 'remote edited');
    },
  );
  test(
    'B. Ink accepted during a notebook switch must still be present on reopening',
    () async {
      final a = vm.document.id;
      await vm.createNewNotebook(title: 'second');
      final b = vm.document.id;
      var seen = -1;
      disk.waitFor = a;
      disk.duringLoad = () {
        expect(vm.document.id, b);
        draw(vm);
        seen = vm.currentPage.strokes.length;
      };
      await vm.switchNotebook(a);
      await Future<void>.delayed(const Duration(milliseconds: 420));
      await vm.switchNotebook(b);
      debugPrint(
        'PROBE B visible strokes before switch=$seen; reopened=${vm.currentPage.strokes.length}; disk=${(await disk.load(b)).pages.first.strokes.length}',
      );
      expect(vm.currentPage.strokes, hasLength(1));
    },
  );
  test(
    'C. Switching from a three-knot spline to the pen must not silently discard it',
    () async {
      spline(vm);
      vm.setActiveTool(ActiveTool.pen);
      await vm.saveNow();
      final count = (await disk.load(
        vm.document.id,
      )).pages.first.strokes.length;
      debugPrint(
        'PROBE C saved strokes=$count; draft knots=${vm.splineCount}; status=${vm.statusMessage}',
      );
      expect(count, 1);
    },
  );
  test(
    'D. Select page 1 after adding page 2 and drawing on both, undo page 1',
    () async {
      draw(vm);
      vm.addPage();
      draw(vm);
      vm.selectPage(0);
      final before = vm.canUndo;
      vm.undo();
      await vm.saveNow();
      debugPrint(
        'PROBE D canUndo=$before; strokes per page=${vm.document.pages.map((p) => p.strokes.length).toList()}',
      );
      expect(vm.currentPage.strokes, isEmpty);
      expect(vm.document.pages[1].strokes, hasLength(1));
    },
  );
  test(
    'E. A restored local-only backup should have an explicit route to first sync',
    () async {
      final id = vm.document.id;
      draw(vm);
      await vm.saveNow();
      await (await disk.notebookFile(id)).writeAsString('broken');
      await vm.saveView();
      vm.dispose();
      disk = TimedDisk(temp);
      vm = make();
      await vm.initialize();
      expect(await disk.needsReview(id), true);
      await vm.connectSync(folder, SyncPick.folder);
      await vm.autoSync.check(force: true);
      debugPrint(
        'PROBE E status=${vm.autoSync.status}; review buttons=${vm.autoSync.conflicts.length}; files=${cloud.listSync().length}',
      );
      expect(vm.autoSync.conflicts, isNotEmpty);
    },
  );
  test(
    'F. A lost preferences write should not reverse tool sync after restart',
    () async {
      await vm.connectSync(folder, SyncPick.folder);
      await vm.autoSync.setToolSync(folder);
      await vm.saveView();
      final tools = File('${cloud.path}/Target-Note-Tools.json');
      final json =
          jsonDecode(await tools.readAsString()) as Map<String, dynamic>;
      json['savedColors'] = [0xff13579a];
      await tools.writeAsString(jsonEncode(json));
      // A directory obstructs only preferences staging. Notebook/state writes still work.
      final blocked = Directory(
        '${(await disk.rootDirectory()).path}/preferences.json.tmp',
      )..createSync();
      await vm.autoSync.check(force: true);
      expect(vm.savedColors, [0xff13579a]);
      final status = vm.autoSync.stateLabel;
      await vm.saveView();
      vm.dispose();
      await blocked.delete();
      vm = make();
      await vm.initialize();
      await vm.autoSync.check(force: true);
      final after = jsonDecode(await tools.readAsString())['savedColors'];
      debugPrint(
        'PROBE F sync with blocked preferences=$status; after restart uploaded colors=$after; status=${vm.autoSync.stateLabel}',
      );
      expect(after, [0xff13579a]);
    },
  );
  test(
    'G. Rollback checkpoint with a failed archive leaves the previous package intact',
    () async {
      final root = await disk.rootDirectory();
      final app = File('${temp.path}/Sample.app/Contents/MacOS/TargetNote')
        ..createSync(recursive: true)
        ..writeAsStringSync('original');
      await UpdateRollback.checkpoint(
        root,
        executable: app.path,
        platform: 'macos',
        build: 16,
      );
      final current = await UpdateRollback.latest(root);
      expect(current, isNotNull);
      await expectLater(
        UpdateRollback.checkpoint(
          root,
          executable: '${temp.path}/missing/program',
          platform: 'macos',
        ),
        throwsStateError,
      );
      expect((await UpdateRollback.latest(root))!.path, current!.path);
      debugPrint('PROBE G failed checkpoint preserved earlier package');
    },
    skip: !Platform.isMacOS,
  );
  test('H. Visibility when another book is linked', () async {
    final remote = File('${cloud.path}/single.tmnotes');
    await vm.connectSync(
      SyncLocation(remote.path, 'single.tmnotes', folder: false),
      SyncPick.create,
    );
    await vm.createNewNotebook(title: 'Local only');
    draw(vm);
    await vm.saveNow();
    await vm.autoSync.check(force: true);
    final synced = NoteStorageService.decode(await remote.readAsBytes());
    debugPrint(
      'PROBE H current=${vm.document.title}; linked=${synced.title}; status=${vm.autoSync.stateLabel}; linked to current=${vm.autoSync.linkedId == vm.document.id}',
    );
    expect(vm.autoSync.linkedId, isNot(vm.document.id));
    expect(synced.pages.first.strokes, isEmpty);
  });
  test(
    'I. Interrupted same-folder recovery must not replace a newer remote',
    () async {
      await vm.connectSync(folder, SyncPick.folder);
      final id = vm.document.id;
      vm.addPage();
      await vm.saveNow();
      await vm.autoSync.check(force: true);
      await (await disk.notebookFile(id)).writeAsString('broken');
      await vm.saveView();
      vm.dispose();
      disk = TimedDisk(temp);
      vm = make();
      await vm.initialize();
      await vm.autoSync.check(force: true);
      expect(vm.autoSync.conflicts.single.recovery, true);
      expect(
        NoteStorageService.decode(
          await File('${cloud.path}/$id.tmnotes').readAsBytes(),
        ).pages,
        hasLength(2),
      );
      debugPrint('PROBE I old backup correctly held for review');
    },
  );
}
