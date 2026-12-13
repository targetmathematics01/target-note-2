import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:target_note_app/data/services/app_preferences_service.dart';
import 'package:target_note_app/data/services/note_storage_service.dart';
import 'package:target_note_app/data/services/notebook_sync.dart';
import 'package:target_note_app/data/services/sync_location.dart';
import 'package:target_note_app/ui/features/notebook/view_models/notebook_view_model.dart';

import 'audit_test.dart' show TimedDisk, draw;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp, drive;
  late NoteStorageService disk;
  late NotebookViewModel vm;
  late SyncLocation folder;
  late AppPreferencesService settings;
  Future<void> start() async {
    disk = NoteStorageService(overrideRoot: temp);
    settings = AppPreferencesService(overrideDir: temp);
    vm = NotebookViewModel(storageService: disk, preferencesService: settings);
    await vm.initialize();
  }

  Future<void> restart() async {
    await vm.saveView();
    vm.dispose();
    await start();
  }

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('tn-safety-');
    drive = await Directory('${temp.path}/drive').create();
    folder = SyncLocation(drive.path, 'Drive', folder: true);
    await start();
  });
  tearDown(() async {
    await vm.saveNow();
    vm.dispose();
    await temp.delete(recursive: true);
  });
  Future<void> recover() async {
    final id = vm.document.id;
    await vm.saveNow();
    await vm.saveNow();
    await (await disk.notebookFile(id)).writeAsString('damaged');
    await restart();
    expect(await disk.needsReview(id), isTrue);
  }

  for (final single in [true, false]) {
    test('Approve first sync after restart, single file = $single', () async {
      await recover();
      final id = vm.document.id;
      final name = single ? 'selected.tmnotes' : '$id.tmnotes';
      final file = File('${drive.path}/$name');
      if (single) await file.create();
      await vm.connectSync(
        single ? SyncLocation(file.path, name, folder: false) : folder,
        single ? SyncPick.create : SyncPick.folder,
      );
      expect(vm.autoSync.conflicts.single.missingRemote, isTrue);
      await restart();
      await vm.autoSync.check(force: true);
      expect(single ? await file.length() : drive.listSync().length, 0);
      final review = vm.autoSync.conflicts.single;
      expect(review.missingRemote, isTrue);
      await vm.autoSync.resolve(review, {'notebook': false});
      expect(vm.autoSync.stateLabel, 'Synced', reason: vm.autoSync.status);
      expect(await disk.needsReview(id), isFalse);
      expect(NoteStorageService.decode(await file.readAsBytes()).id, id);
      await vm.autoSync.check(force: true);
      expect(vm.autoSync.conflicts, isEmpty);
      expect(drive.listSync(), hasLength(1));
    });
  }

  test('A file arriving during approval requires a new decision', () async {
    await recover();
    final id = vm.document.id;
    await vm.connectSync(folder, SyncPick.folder);
    final old = vm.autoSync.conflicts.single;
    final remote = vm.document.copyWith(title: 'Latest on a second device');
    final file = File('${drive.path}/$id.tmnotes');
    final bytes = NoteStorageService.encode(remote);
    await file.writeAsBytes(bytes);
    await vm.autoSync.resolve(old, {'notebook': false});
    expect(await file.readAsBytes(), bytes);
    expect(await disk.needsReview(id), isTrue);
    final current = vm.autoSync.conflicts.single;
    expect(current.missingRemote, isFalse);
    await expectLater(
      vm.autoSync.resolve(old, {'notebook': false}),
      throwsStateError,
    );
    await vm.autoSync.resolve(current, {'notebook': true});
    expect(vm.document.title, remote.title);
    expect((await disk.load(id)).title, remote.title);
    expect(await disk.needsReview(id), isFalse);
    expect(vm.autoSync.conflicts, isEmpty);
  });

  test('Local changes invalidate first-sync approval', () async {
    await recover();
    await vm.connectSync(folder, SyncPick.folder);
    final old = vm.autoSync.conflicts.single;
    vm.renameNotebook('New local title');
    await vm.saveNow();
    await vm.autoSync.resolve(old, {'notebook': false});
    expect(drive.listSync(), isEmpty);
    expect(vm.autoSync.conflicts.single.local.title, 'New local title');
    expect(await disk.needsReview(vm.document.id), isTrue);
  });

  test(
    'Retry the settings write in the same session before reporting Synced',
    () async {
      await vm.connectSync(folder, SyncPick.folder);
      await vm.autoSync.setToolSync(folder);
      await vm.saveView();
      final tools = File('${drive.path}/Target-Note-Tools.json');
      final data =
          jsonDecode(await tools.readAsString()) as Map<String, dynamic>;
      data['savedColors'] = [0xff123456];
      await tools.writeAsString(jsonEncode(data));
      final blocker = await Directory(
        '${(await disk.rootDirectory()).path}/preferences.json.tmp',
      ).create();
      for (var i = 0; i < 2; i++) {
        await vm.autoSync.check(force: true);
        expect(vm.autoSync.stateLabel, 'Sync issue');
        expect(vm.savedColors, data['savedColors']);
        expect(
          (await settings.load())['savedColors'],
          isNot(data['savedColors']),
        );
      }
      await blocker.delete();
      await vm.autoSync.check(force: true);
      expect(vm.autoSync.stateLabel, 'Synced');
      expect((await settings.load())['savedColors'], data['savedColors']);
    },
  );

  test('Undo on the original page never deletes the new blank page', () async {
    final first = vm.currentPage;
    vm.setPageBackgroundColor(0xff123456);
    vm.addPage();
    final second = vm.currentPage;
    vm.selectPage(0);
    vm.undo();
    expect(vm.currentPage.backgroundColorValue, first.backgroundColorValue);
    expect(vm.document.pages.last.id, second.id);
    vm.selectPage(1);
    vm.undo();
    expect(vm.document.pages, hasLength(1));
    expect(vm.currentPage.backgroundColorValue, first.backgroundColorValue);
    vm.redo();
    expect(vm.document.pages, hasLength(2));
    expect(vm.currentPage.id, second.id);
    vm.selectPage(0);
    vm.redo();
    expect(vm.currentPage.backgroundColorValue, 0xff123456);
  });
  test('Approving an inactive backup repairs the local file once', () async {
    final id = vm.document.id;
    await vm.saveNow();
    await vm.createNewNotebook(title: 'Active book');
    final other = vm.document.id;
    final primary = await disk.notebookFile(id);
    await primary.delete();
    await vm.connectSync(folder, SyncPick.folder);
    final review = vm.autoSync.conflicts.single;
    expect(review.local.id, id);
    await vm.autoSync.resolve(review, {'notebook': false});
    await vm.autoSync.check(force: true);
    expect(vm.autoSync.conflicts, isEmpty);
    expect(vm.document.id, other);
    expect(NoteStorageService.decode(await primary.readAsBytes()).id, id);
    expect(await disk.needsReview(id), isFalse);
  });

  test(
    'Two edits to the same page during receive stay separate for review',
    () async {
      await vm.saveView();
      vm.dispose();
      disk = TimedDisk(temp);
      vm = NotebookViewModel(
        storageService: disk,
        preferencesService: settings,
      );
      await vm.initialize();
      await vm.connectSync(folder, SyncPick.folder);
      final doc = vm.document;
      final remote = doc.copyWith(
        pages: [vm.currentPage.copyWith(title: 'Cloud change')],
      );
      final cloud = File('${drive.path}/${doc.id}.tmnotes');
      final bytes = NoteStorageService.encode(remote);
      await cloud.writeAsBytes(bytes, flush: true);
      (disk as TimedDisk).afterCheck = () => draw(vm);
      await vm.autoSync.check(force: true);
      await vm.saveNow();
      await vm.autoSync.check(force: true);
      expect(vm.autoSync.stateLabel, 'Conflict');
      expect(vm.autoSync.conflicts.single.pageIds, [vm.currentPage.id]);
      expect((await disk.load(doc.id)).pages.first.strokes, hasLength(1));
      expect(await cloud.readAsBytes(), bytes);
    },
  );
}
