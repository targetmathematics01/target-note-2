import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:target_note_app/data/services/app_preferences_service.dart';
import 'package:target_note_app/data/services/note_storage_service.dart';
import 'package:target_note_app/ui/features/notebook/view_models/notebook_view_model.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late NoteStorageService disk;
  late NotebookViewModel vm;
  late File mainFile;
  late File staged;
  late File journal;
  late String id;

  Future<void> open() async {
    disk = NoteStorageService(overrideRoot: root);
    vm = NotebookViewModel(
      storageService: disk,
      preferencesService: AppPreferencesService(overrideDir: root),
    );
    await vm.initialize();
  }

  Future<void> restart() async {
    await vm.saveView();
    vm.dispose(); // No document save or lifecycle callbacks.
    await open();
  }

  void stroke(int i) {
    vm.onCanvasPointerDown(1, Offset(50.0 + i, 20), .5);
    vm.onCanvasPointerMove(1, Offset(90.0 + i, 90), .5);
    vm.onCanvasPointerUp(1);
  }

  setUp(() async {
    root = await Directory.systemTemp.createTemp('tn-crash-');
    await open();
    id = vm.document.id;
    mainFile = await disk.notebookFile(id);
    staged = File('${mainFile.path}.tmp');
    journal = File('${mainFile.path}.journal');
    stroke(0);
    await vm.saveNow();
  });

  tearDown(() async {
    await vm.saveView();
    vm.dispose();
    await root.delete(recursive: true);
  });

  test(
    'all 40 completed strokes survive before the debounce and replay once',
    () async {
      for (var i = 1; i <= 40; i++) {
        stroke(i);
      }
      final expected = vm.document.toJson();
      final oldJournal = await journal.readAsBytes();
      expect(
        NoteStorageService.decode(
          await mainFile.readAsBytes(),
        ).pages.single.strokes,
        hasLength(1),
      );
      await restart();
      expect(vm.document.toJson(), expected);
      expect(vm.recoveryPending, isTrue);
      expect(await disk.needsReview(id), isTrue);
      await restart();
      expect(vm.document.toJson(), expected);
      await vm.saveNow();
      expect(await journal.exists(), isFalse);
      expect(await disk.needsReview(id), isTrue);
      // Process interrupted after rename but before log removal.
      await journal.writeAsBytes(oldJournal);
      await restart();
      expect(vm.document.toJson(), expected);
      expect(vm.recoveryPending, isFalse);
    },
  );

  test('replay keeps page order, metadata and edits including undo', () async {
    vm.renameNotebook('အတန်း ၁');
    vm.setNotebookFolderTag('Geometry');
    vm.addPage();
    stroke(5);
    stroke(6);
    vm.undo();
    vm.renamePage(1, 'Second');
    vm.movePage(1, -1);
    vm.addPage();
    await vm.deletePage(1);
    final expected = vm.document.toJson();
    await restart();
    expect(vm.document.toJson(), expected);
  });

  test('a partial last journal entry leaves earlier edits usable', () async {
    stroke(1);
    final intact = vm.document.toJson();
    stroke(2);
    final bytes = await journal.readAsBytes();
    await journal.writeAsBytes(bytes.sublist(0, bytes.length - 39));
    await restart();
    expect(vm.document.toJson(), intact);
    stroke(3);
    final after = vm.document.toJson();
    await restart();
    expect(vm.document.toJson(), after);
  });

  test(
    'an older save must not discard ink added while the write was queued',
    () async {
      stroke(1);
      final saving = disk.save(vm.document);
      stroke(2);
      final expected = vm.document.toJson();
      await vm.saveView();
      vm.dispose();
      await saving;
      await open();
      expect(vm.document.toJson(), expected);
      expect(vm.currentPage.strokes, hasLength(3));
    },
  );

  test('rapid continuous input checkpoints without waiting for idle', () async {
    for (var i = 1; i <= 27; i++) {
      stroke(i);
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    final saved = NoteStorageService.decode(await mainFile.readAsBytes());
    expect(saved.pages.single.strokes.length, greaterThan(1));
    final expected = vm.document.toJson();
    await restart();
    expect(vm.document.toJson(), expected);
  });

  test(
    'interrupted save stays readable through failed retry, repair and restart',
    () async {
      final original = await mainFile.readAsBytes();
      final newDoc = vm.document.copyWith(
        title: 'New',
        updatedAtIso: '2099-01-01T00:00:00Z',
      );
      final newer = NoteStorageService.encode(newDoc);
      await staged.writeAsBytes(newer);
      await restart();
      expect(vm.document.title, 'New');
      expect(vm.statusMessage, contains('interrupted'));
      expect(await disk.needsReview(id), isTrue);
      final blocker = await Directory('${mainFile.path}.retry').create();
      await vm.saveNow();
      expect(vm.saveFailed, isTrue);
      expect(await staged.readAsBytes(), newer);
      expect(await mainFile.readAsBytes(), original);
      await blocker.delete();
      await vm.saveNow();
      expect(vm.saveFailed, isFalse);
      expect(await staged.exists(), isFalse);
      expect(await File('${mainFile.path}.bak').readAsBytes(), original);
      await restart();
      expect(vm.document.toJson(), newDoc.toJson());
    },
  );

  test(
    'invalid, stale and unrelated staging files cannot replace valid work',
    () async {
      final expected = vm.document;
      for (final data in [
        [1, 2, 3],
        NoteStorageService.encode(
          expected.copyWith(title: 'Old', updatedAtIso: '2000-01-01T00:00:00Z'),
        ),
        NoteStorageService.encode(
          expected.copyWith(
            id: 'different',
            updatedAtIso: '2099-01-01T00:00:00Z',
          ),
        ),
      ]) {
        await staged.writeAsBytes(data);
        await restart();
        expect(vm.document.toJson(), expected.toJson());
        expect(await disk.needsReview(id), isFalse);
      }
    },
  );

  test(
    'a complete temporary file is listed even if the first rename never ran',
    () async {
      final expected = vm.document;
      await mainFile.rename(staged.path);
      await File('${mainFile.path}.bak').delete();
      await restart();
      expect(vm.document.toJson(), expected.toJson());
      expect(vm.savedNotebooks.single.recovered, isTrue);
      await vm.saveNow();
      expect(await mainFile.exists(), isTrue);
      expect(await staged.exists(), isFalse);
    },
  );

  test(
    'damaged main and backup use the latest valid History of the same book',
    () async {
      final good = vm.document.copyWith(title: 'Last valid');
      await disk.archiveVersion(good);
      final history = (await disk.archives(id: id)).singleWhere(
        (f) =>
            f.path.endsWith('.tmnotes') &&
            NoteStorageService.decode(f.readAsBytesSync()).title == good.title,
      );
      final corrupt = File('${history.parent.path}/corrupt.tmnotes');
      final foreign = File('${history.parent.path}/foreign.tmnotes');
      await corrupt.writeAsString('partial');
      await foreign.writeAsBytes(
        NoteStorageService.encode(good.copyWith(id: 'wrong')),
      );
      await history.setLastModified(
        DateTime.now().add(const Duration(seconds: 1)),
      );
      await corrupt.setLastModified(
        DateTime.now().add(const Duration(seconds: 2)),
      );
      await foreign.setLastModified(
        DateTime.now().add(const Duration(seconds: 3)),
      );
      await mainFile.writeAsString('{');
      await File('${mainFile.path}.bak').writeAsString('{');
      await restart();
      expect(vm.document.toJson(), good.toJson());
      expect(vm.savedNotebooks.single.id, id);
      expect(vm.statusMessage, contains('History'));
      expect(
        (await vm.listArchives(false)).map((f) => f.path),
        contains(history.path),
      );
      await vm.saveNow();
      await restart();
      expect(vm.document.toJson(), good.toJson());
      expect(await disk.needsReview(id), isTrue);
    },
  );

  test(
    'no room for review marker keeps the backup visible and guards sync through retry',
    () async {
      final original = await mainFile.readAsBytes();
      stroke(2);
      await vm.saveNow();
      await mainFile.writeAsString('torn');
      final blocker = await Directory('${mainFile.path}.review').create();
      await restart();
      expect(vm.document.id, id);
      expect(vm.currentPage.strokes, hasLength(1));
      expect(vm.saveFailed, isTrue);
      expect(await disk.needsReview(id), isTrue);
      await expectLater(
        disk.receive(vm.document, (_) => true),
        throwsStateError,
      );
      await vm.saveNow();
      expect(vm.saveFailed, isTrue);
      expect(await File('${mainFile.path}.bak').readAsBytes(), original);
      await blocker.delete();
      await vm.saveNow();
      expect(vm.saveFailed, isFalse);
      expect(vm.savedNotebooks.single.id, id);
      await restart();
      expect(await disk.needsReview(id), isTrue);
      expect(vm.document.id, id);
      expect(vm.currentPage.strokes, hasLength(1));
    },
  );
}
