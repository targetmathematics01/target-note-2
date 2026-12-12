import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:target_note_app/data/services/app_preferences_service.dart';
import 'package:target_note_app/data/services/note_storage_service.dart';
import 'package:target_note_app/data/services/notebook_sync.dart';
import 'package:target_note_app/data/services/sync_location.dart';
import 'package:target_note_app/main.dart';
import 'package:target_note_app/ui/features/notebook/view_models/notebook_view_model.dart';
import 'package:target_note_app/ui/features/notebook/widgets/page_thumbnail.dart';

void main() {
  late Directory temp;
  late NoteStorageService storage;
  late Directory drive;
  late NotebookViewModel vm;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('tn_sync_');
    drive = Directory('${temp.path}/Demo Drive')..createSync();
    storage = NoteStorageService(overrideRoot: temp);
    vm = NotebookViewModel(
      storageService: storage,
      preferencesService: AppPreferencesService(overrideDir: temp),
    );
  });
  tearDown(() {
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });

  test(
    'File link persists, publishes after saves, pulls into the same ID and chooses the latest conflicting edit',
    () async {
      addTearDown(vm.dispose);
      final file = File('${drive.path}/Math.tmnotes');
      final link = SyncLocation(file.path, 'Math.tmnotes', folder: false);
      final id = vm.document.id;
      vm.renameNotebook('First');
      await vm.connectSync(link, SyncPick.create);
      expect(vm.autoSync.failed, isFalse, reason: vm.autoSync.status);
      expect(NoteStorageService.decode(await file.readAsBytes()).id, id);
      vm.renameNotebook('After save');
      await vm.saveNow();
      await Future<void>.delayed(const Duration(milliseconds: 1550));
      await vm.autoSync.flush();
      expect(
        NoteStorageService.decode(await file.readAsBytes()).title,
        'After save',
      );

      final other = vm.document.copyWith(
        title: 'Newer on tablet',
        updatedAtIso: '2099-05-01T00:00:00Z',
      );
      await file.writeAsBytes(NoteStorageService.encode(other));
      vm.renameNotebook('Local changes');
      await vm.saveNow();
      await vm.autoSync.check();
      expect(vm.document.title, 'Newer on tablet');
      expect(vm.document.id, id);
      expect(await storage.listNotebooks(), hasLength(1));
      expect(
        (await storage.archives(id: id)).any(
          (f) =>
              NoteStorageService.decode(f.readAsBytesSync()).title ==
              'Local changes',
        ),
        isTrue,
      );
      await file.writeAsBytes(
        NoteStorageService.encode(
          other.copyWith(
            title: 'Old offline',
            updatedAtIso: '2001-01-01T00:00:00Z',
          ),
        ),
      );
      vm.renameNotebook('Latest here');
      await vm.saveNow();
      await vm.autoSync.check();
      expect(
        NoteStorageService.decode(await file.readAsBytes()).title,
        'Latest here',
      );
      expect((await storage.listNotebooks()).single.id, id);
      final restored = NotebookSync(
        storage,
        ready: () => true,
        onReceived: (_) async {},
      );
      addTearDown(restored.dispose);
      await restored.initialize();
      expect(restored.location!.path, file.path);
      expect(restored.linkedId, id);
      await restored.check();
      expect(restored.status, 'Up to date');
      await restored.disconnect();
      expect(await file.exists(), isTrue);
    },
  );

  test(
    'Folder sync exchanges new books, tolerates offline storage and ignores repeat scans and deletions',
    () async {
      addTearDown(vm.dispose);
      final location = SyncLocation(drive.path, 'Demo Drive', folder: true);
      final first = vm.document.id;
      await vm.saveNow();
      await vm.createNewNotebook(title: 'Second');
      final second = vm.document.id;
      final remote = vm.document.copyWith(id: 'third', title: 'Incoming');
      await File(
        '${drive.path}/Named by user.tmnotes',
      ).writeAsBytes(NoteStorageService.encode(remote));
      await vm.connectSync(location, SyncPick.folder);
      expect(vm.autoSync.failed, isFalse, reason: vm.autoSync.status);
      expect(
        (await storage.listNotebooks()).map((e) => e.id),
        unorderedEquals([first, second, 'third']),
      );
      await vm.autoSync.check();
      expect(drive.listSync(), hasLength(3));
      expect(vm.document.id, second);
      final offline = await drive.rename('${drive.path}.offline');
      vm.renameNotebook('Offline edits');
      await vm.saveNow();
      await vm.autoSync.check();
      expect(vm.autoSync.failed, isTrue);
      expect(vm.saveFailed, isFalse);
      await offline.rename(drive.path);
      await vm.autoSync.check();
      expect(vm.autoSync.failed, isFalse);
      expect(
        NoteStorageService.decode(
          await File('${drive.path}/$second.tmnotes').readAsBytes(),
        ).title,
        'Offline edits',
      );
      await storage.delete(first);
      await vm.autoSync.check();
      expect(await storage.exists(first), isFalse);
      expect(await File('${drive.path}/$first.tmnotes').exists(), isTrue);
      await vm.createNewNotebook(title: 'Third here');
      await vm.autoSync.flush();
      expect(
        await File('${drive.path}/${vm.document.id}.tmnotes').exists(),
        isTrue,
      );
      await vm.autoSync.disconnect();
      expect(vm.autoSync.enabled, isFalse);
    },
  );

  test(
    'Link existing opens only that book and never overwrites unreadable data',
    () async {
      addTearDown(vm.dispose);
      final remote = vm.document.copyWith(id: 'linked', title: 'Opened file');
      final file = File('${drive.path}/linked.tmnotes')
        ..writeAsBytesSync(NoteStorageService.encode(remote));
      final target = SyncLocation(file.path, 'linked.tmnotes', folder: false);
      await vm.connectSync(target, SyncPick.open);
      expect(vm.document.id, remote.id);
      await vm.createNewNotebook(title: 'Unrelated');
      await vm.saveNow();
      await vm.autoSync.flush();
      expect(
        NoteStorageService.decode(await file.readAsBytes()).title,
        'Opened file',
      );
      await file.writeAsString('unreadable');
      await vm.autoSync.check();
      expect(vm.autoSync.failed, isTrue);
      expect(await file.readAsString(), 'unreadable');
      await vm.autoSync.disconnect();
      await expectLater(
        vm.connectSync(target, SyncPick.create),
        throwsStateError,
      );
      expect(await file.readAsString(), 'unreadable');
      expect(vm.autoSync.enabled, isFalse);
    },
  );

  test(
    'Waiting for a stroke, layout-only resize and external file race',
    () async {
      addTearDown(vm.dispose);
      final file = File('${drive.path}/pending.tmnotes');
      final target = SyncLocation(file.path, 'pending.tmnotes', folder: false);
      await vm.connectSync(target, SyncPick.create);
      final doc = vm.document;
      vm.adaptPaperToFrame(const Size(900, 1200));
      expect(syncDigest(vm.document), syncDigest(doc));
      await file.writeAsBytes(
        NoteStorageService.encode(
          doc.copyWith(title: 'Incoming', updatedAtIso: '2099-01-01T00:00:00Z'),
        ),
      );
      vm.onCanvasPointerDown(8, const Offset(20, 20), .5);
      await vm.autoSync.check();
      expect(vm.document.title, isNot('Incoming'));
      vm.onCanvasPointerCancel(8);
      await vm.autoSync.check();
      expect(vm.document.title, 'Incoming');
      await expectLater(
        target.write(
          'pending.tmnotes',
          NoteStorageService.encode(doc),
          'stale',
        ),
        throwsStateError,
      );
      expect(
        NoteStorageService.decode(await file.readAsBytes()).title,
        'Incoming',
      );
    },
  );

  for (final width in [320.0, 1024.0, 1380.0]) {
    testWidgets('Full page previews, menu and Auto Sync at $width', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 920);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      vm.darkMode = true;
      vm.setPageSize(const Size(900, 1272));
      vm.addPage(pageSize: const Size(1600, 900));
      vm.selectPage(0);
      await tester.runAsync(() async {
        await vm.saveNow();
      });
      await tester.pumpWidget(TargetNoteApp(viewModel: vm));
      await tester.pumpAndSettle();
      if (width < 840) {
        await tester.tap(find.byTooltip('Pages'));
        await tester.pumpAndSettle();
      }
      final thumb = find.byType(PageThumbnail);
      expect(thumb, findsNWidgets(2));
      final first = tester.getRect(thumb.first);
      expect(first.width, greaterThan(170));
      expect(first.width / first.height, closeTo(900 / 1272, .002));
      final number = tester.getRect(
        find.byKey(const ValueKey('page-number-1')),
      );
      expect(number.top, greaterThan(first.bottom));
      expect(number.center.dx, closeTo(first.center.dx, 1));
      expect(tester.getSize(thumb.last).aspectRatio, closeTo(16 / 9, .002));
      await tester.longPress(thumb.last);
      await tester.pumpAndSettle();
      expect(find.text('Rename Page'), findsOneWidget);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Page Grid Overview'));
      await tester.pumpAndSettle();
      expect(find.byType(PageThumbnail), findsNWidgets(4));
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      await tester.tap(thumb.last);
      await tester.pumpAndSettle();
      expect(vm.currentPageIndex, 1);
      await tester.tap(find.byTooltip('File & settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Auto Sync'));
      await tester.pumpAndSettle();
      expect(find.text('Link existing file'), findsOneWidget);
      await tester.tap(find.text('All notebooks'));
      await tester.pumpAndSettle();
      expect(find.text('Choose sync folder'), findsOneWidget);
      expect(vm.autoSync.enabled, isFalse);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
