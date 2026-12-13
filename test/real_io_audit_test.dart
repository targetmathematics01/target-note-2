import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:target_note_app/main.dart';
import 'package:target_note_app/data/services/app_preferences_service.dart';
import 'package:target_note_app/data/services/note_storage_service.dart';
import 'package:target_note_app/data/services/sync_location.dart';
import 'package:target_note_app/domain/models/note_models.dart';
import 'package:target_note_app/domain/use_cases/shape_builder.dart';
import 'package:target_note_app/ui/features/notebook/view_models/notebook_view_model.dart';

void draw(NotebookViewModel vm, {double dx = 20}) {
  vm.onCanvasPointerDown(3, Offset(dx, 60), .5);
  vm.onCanvasPointerMove(3, Offset(dx + 81, 130), .5);
  vm.onCanvasPointerUp(3);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp, drive;
  late NoteStorageService disk;
  late NotebookViewModel vm;
  Future<void> start() async {
    temp = Directory.systemTemp.createTempSync('tn-io-');
    drive = Directory('${temp.path}/drive')..createSync();
    disk = NoteStorageService(overrideRoot: temp);
    vm = NotebookViewModel(
      storageService: disk,
      preferencesService: AppPreferencesService(overrideDir: temp),
    );
    await vm.initialize();
  }

  group('Production I/O', () {
    setUp(start);
    tearDown(() async {
      await vm.saveView();
      vm.dispose();
      await temp.delete(recursive: true);
    });
    test('A real disk accepts ink during remote receive', () async {
      vm.addPage();
      draw(vm);
      vm.selectPage(0);
      await vm.connectSync(
        SyncLocation(drive.path, 'provider', folder: true),
        SyncPick.folder,
      );
      final doc = vm.document;
      final shared = File('${drive.path}/${doc.id}.tmnotes');
      final p2 = doc.pages[1];
      final changed = doc.copyWith(
        pages: [
          doc.pages.first,
          p2.copyWith(
            strokes: [
              ...p2.strokes,
              p2.strokes.first.copyWith(id: 'new-ink-on-second-page'),
            ],
          ),
          ...List.generate(
            650,
            (i) => NotePage(id: 'added$i', title: 'Remote page $i'),
          ),
        ],
        updatedAtIso: '2026-12-13T21:54:00Z',
      );
      await shared.writeAsBytes(
        NoteStorageService.encode(changed),
        flush: true,
      );
      final local = await disk.notebookFile(doc.id);
      final writing = File('${local.path}.tmp');
      int samples = 0;
      final timer = Timer.periodic(const Duration(milliseconds: 1), (t) {
        samples++;
        if (writing.existsSync()) {
          t.cancel();
          draw(vm, dx: 130);
        }
      });
      try {
        await vm.autoSync.check(force: true);
      } finally {
        timer.cancel();
      }
      final intermediate = await disk.load(doc.id);
      final vmCount = vm.document.pages.length;
      final ink = vm.document.pages.first.strokes.length;
      if (ink == 0) fail('Timing window missed, retry');
      await vm.saveNow();
      await vm.autoSync.check(force: true);
      final after = NoteStorageService.decode(await shared.readAsBytes());
      debugPrint(
        'PROBE A real disk (samples $samples) incoming pages=${changed.pages.length}; disk during=${intermediate.pages.length}; canvas=$vmCount; cloud after=${after.pages.length}; strokes page2 before/after=${changed.pages[1].strokes.length}/${after.pages[1].strokes.length}; local page1 ink=$ink; state=${vm.autoSync.stateLabel}',
      );
      expect(after.pages.length, changed.pages.length);
      expect(after.pages[1].strokes, hasLength(2));
    });
    test('B real file switch and pen input', () async {
      final dest = vm.document.copyWith(
        id: 'otherBook',
        title: 'Other',
        pages: List.generate(
          700,
          (i) => NotePage(id: 'page$i', title: 'Page $i'),
        ),
      );
      await disk.save(dest);
      final origin = vm.document.id;
      bool seenBusy = false, triggered = false;
      int visible = 0;
      void listener() {
        if (vm.isAutoSaving) seenBusy = true;
        if (!triggered &&
            seenBusy &&
            !vm.isAutoSaving &&
            vm.document.id == origin) {
          triggered = true;
          Timer.run(() {
            if (vm.document.id == origin) {
              draw(vm);
              visible = vm.currentPage.strokes.length;
            }
          });
        }
      }

      vm.addListener(listener);
      await vm.switchNotebook(dest.id);
      vm.removeListener(listener);
      expect(vm.document.id, dest.id);
      expect(visible, 1);
      await Future<void>.delayed(const Duration(milliseconds: 450));
      await vm.switchNotebook(origin);
      debugPrint(
        'PROBE B real disk before=$visible; after=${vm.currentPage.strokes.length}; saved=${(await disk.load(origin)).pages.first.strokes.length}',
      );
      expect(vm.currentPage.strokes, hasLength(1));
    });
    test(
      'J local recovery without cloud cannot create single file either',
      () async {
        final id = vm.document.id;
        draw(vm);
        await vm.saveNow();
        await (await disk.notebookFile(id)).delete();
        await vm.saveView();
        vm.dispose();
        disk = NoteStorageService(overrideRoot: temp);
        vm = NotebookViewModel(
          storageService: disk,
          preferencesService: AppPreferencesService(overrideDir: temp),
        );
        await vm.initialize();
        final file = File('${drive.path}/first.tmnotes');
        try {
          await vm.connectSync(
            SyncLocation(file.path, 'first.tmnotes', folder: false),
            SyncPick.create,
          );
        } catch (e) {
          debugPrint(
            'PROBE J new single file after recovery=$e; review count=${vm.autoSync.conflicts.length}',
          );
        }
        expect(await disk.needsReview(id), true);
        expect(vm.autoSync.enabled || vm.autoSync.conflicts.isNotEmpty, true);
      },
    );
  });
  testWidgets('C real toolbar spline then pen', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1380, 840);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    await t.runAsync(start);
    addTearDown(() => temp.deleteSync(recursive: true));
    await t.pumpWidget(TargetNoteApp(viewModel: vm));
    await t.pump();
    await t.pump();
    await t.tap(find.byTooltip('Spline'));
    await t.pump();
    expect(vm.shapeTool, DrawingShape.spline);
    final rect = t.getRect(
      find.byKey(vm.boundaryKeyForPage(vm.currentPage.id)),
    );
    for (final delta in [
      const Offset(-120, -80),
      const Offset(0, 80),
      const Offset(120, -80),
    ]) {
      await t.tapAt(rect.center + delta);
      await t.pump();
    }
    final n = vm.splineCount;
    await t.tap(find.byTooltip('Pen'));
    await t.pump();
    await t.runAsync(vm.saveNow);
    final strokes = vm.currentPage.strokes.length;
    final status = vm.statusMessage;
    await t.pumpWidget(const SizedBox.shrink());
    debugPrint(
      'PROBE C via taps knots before Pen=$n; stroke count=$strokes; status=$status',
    );
    expect(n, 3);
    expect(strokes, 1);
  });
  testWidgets('H real toolbar active book differs from the synced book', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1380, 840);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    await t.runAsync(() async {
      await start();
      final shared = File('${drive.path}/a.tmnotes');
      await vm.connectSync(
        SyncLocation(shared.path, 'a.tmnotes', folder: false),
        SyncPick.create,
      );
      await vm.createNewNotebook(title: 'Offline');
      draw(vm);
      await vm.saveNow();
      await vm.autoSync.check(force: true);
    });
    addTearDown(() => temp.deleteSync(recursive: true));
    await t.pumpWidget(TargetNoteApp(viewModel: vm));
    await t.pump();
    await t.pump();
    final linked = vm.autoSync.linkedId == vm.document.id;
    final label = t
        .widget<Text>(
          find.descendant(
            of: find.byKey(const ValueKey('save-status')),
            matching: find.byType(Text),
          ),
        )
        .data;
    debugPrint('PROBE H via real toolbar active linked=$linked; label=$label');
    await t.runAsync(vm.saveView);
    await t.pumpWidget(const SizedBox.shrink());
    expect(linked, false);
    expect(label, isNot('Synced'));
  });
}
