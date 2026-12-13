import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:target_note_app/data/services/local_protection.dart';
import 'package:target_note_app/data/services/app_preferences_service.dart';
import 'package:target_note_app/data/services/note_storage_service.dart';
import 'package:target_note_app/data/services/notebook_sync.dart';
import 'package:target_note_app/data/services/sync_location.dart';
import 'package:target_note_app/domain/models/note_models.dart';
import 'package:target_note_app/domain/use_cases/ink_match.dart';
import 'package:target_note_app/ui/features/notebook/view_models/notebook_view_model.dart';
import 'package:target_note_app/ui/features/notebook/widgets/math_lab.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const stroke = NoteStroke(
    id: 'n',
    points: [
      InkPoint(x: 10, y: 10),
      InkPoint(x: 20, y: 30),
      InkPoint(x: 30, y: 10),
    ],
  );
  const page = NotePage(id: 'p', title: 'Test', strokes: [stroke]);
  const original = NotebookDocument(
    id: 'one',
    title: 'First',
    updatedAtIso: '2026-01-01T00:00:00Z',
    pages: [page],
  );
  late NoteStorageService storage;
  late Directory tmp;
  late NotebookSync sync;
  late Directory folder;
  late File file;
  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('tn-backup-');
    folder = Directory('${tmp.path}/drive')..createSync();
    storage = NoteStorageService(overrideRoot: tmp);
    await storage.save(original);
    file = File('${folder.path}/one.tmnotes');
    sync = NotebookSync(storage, ready: () => true, onReceived: (_) async {});
  });
  tearDown(() async {
    sync.dispose();
    await tmp.delete(recursive: true);
  });
  Future<void> connect() => sync.connect(
    SyncLocation(folder.path, 'drive', folder: true),
    SyncPick.folder,
    'one',
  );
  test(
    'A local-only unreadable book never produces a successful full-library sync',
    () async {
      await (await storage.notebookFile('damaged')).writeAsString('oops');
      await connect();
      expect(sync.failed, isTrue);
      expect(sync.status, contains('damaged'));
      expect(sync.stateLabel, isNot('Synced'));
    },
  );
  for (final folderMode in [true, false]) {
    test(
      'Restore to Cloud must be explicitly approved and cannot overwrite late files (folder=$folderMode)',
      () async {
        if (folderMode) {
          await connect();
        } else {
          await sync.connect(
            SyncLocation(file.path, 'one.tmnotes', folder: false),
            SyncPick.create,
            'one',
          );
        }
        await file.delete();
        await sync.check(force: true);
        expect(await file.exists(), isFalse);
        final review = sync.conflicts.single;
        expect(review.missingRemote, isTrue);
        expect(review.recovery, isFalse);
        await file.writeAsBytes(
          NoteStorageService.encode(original.copyWith(title: 'Late')),
        );
        await sync.resolve(review, {'notebook': false});
        expect(
          NoteStorageService.decode(await file.readAsBytes()).title,
          'Late',
        );
        await file.delete();
        await sync.check(force: true);
        await sync.resolve(sync.conflicts.single, {'notebook': false});
        expect(sync.failed, isFalse);
        expect(
          NoteStorageService.decode(await file.readAsBytes()).title,
          'Late',
        );
      },
    );
  }
  test('Keep other-device ink in History before replacing it', () async {
    await connect();
    final here = original.copyWith(
      pages: [
        page.copyWith(strokes: [stroke.copyWith(id: 'here')]),
      ],
    );
    final there = original.copyWith(
      pages: [
        page.copyWith(strokes: [stroke.copyWith(id: 'there')]),
      ],
    );
    await storage.save(here);
    await file.writeAsBytes(NoteStorageService.encode(there));
    await sync.check(force: true);
    await sync.resolve(sync.conflicts.single, {'p': false});
    expect(
      syncDigest(NoteStorageService.decode(await file.readAsBytes())),
      syncDigest(here),
    );
    final versions = await storage.archives(id: 'one');
    expect(
      versions.any(
        (f) =>
            syncDigest(NoteStorageService.decode(f.readAsBytesSync())) ==
            syncDigest(there),
      ),
      isTrue,
    );
  });
  test(
    'Keep two independently readable snapshots outside private storage with opt out',
    () async {
      final m = LocalProtection(storage, await storage.rootDirectory());
      storage.onCommitted = m.schedule;
      await m.all();
      for (final name in ['Second', 'Third', 'Fourth']) {
        await storage.save(original.copyWith(title: name));
        await m.flush();
      }
      expect(m.error, isNull);
      final files = m.destination.listSync().whereType<File>().toList();
      expect(files, hasLength(2));
      expect(
        files.map((f) => NoteStorageService.decode(f.readAsBytesSync()).title),
        unorderedEquals(['Third', 'Fourth']),
      );
      expect((await m.usage())['Device backups'], greaterThan(0));
      await m.setEnabled(false);
      await storage.save(original);
      await m.flush();
      await m.library.delete(recursive: true);
      expect(
        files.map((f) => NoteStorageService.decode(f.readAsBytesSync()).title),
        unorderedEquals(['Third', 'Fourth']),
      );
      m.dispose();
    },
  );
  test(
    'Local error record omits message, source file paths and document contents',
    () async {
      CrashReports.root = tmp;
      CrashReports.record(
        Exception('private document text'),
        StackTrace.fromString(
          'file:///Documents/private.dart\npackage:target_note_app/main.dart:9:2',
        ),
      );
      final log = await CrashReports.read(tmp);
      expect(log, contains('main.dart:9:2'));
      expect(log, isNot(contains('private')));
      CrashReports.root = null;
    },
  );
  test(
    'Find similar pen strokes independent of scale, bounds, speed, direction and hidden answers',
    () {
      const query = [
        [Offset(150, 100), Offset(100, 200), Offset(50, 100)],
      ];
      final hits = InkMatch.rank(query, [
        page,
        page.copyWith(hidden: {'Ink'}),
        page.copyWith(
          strokes: [
            stroke.copyWith(
              points: const [InkPoint(x: 0, y: 0), InkPoint(x: 80, y: 0)],
            ),
          ],
        ),
      ]);
      expect(hits.map((h) => h.page), [0]);
    },
  );
  test('Graph metadata survives serialization and a move', () {
    const graph = NoteImageElement(
      id: 'g',
      rect: Rect.fromLTWH(0, 0, 24, 16),
      imageBase64: '',
      graph: {'expression': 'sin(x)', 'a': 2.0, 'normal': true},
    );
    final saved = NoteImageElement.fromJson(
      jsonDecode(jsonEncode(graph.toJson())) as Map<String, dynamic>,
    );
    expect(
      saved.copyWith(rect: graph.rect.shift(const Offset(20, 40))).graph,
      graph.graph,
    );
    expect(saved.toJson(), graph.toJson());
  });
  testWidgets('Reopen equation and update in place without moving the image', (
    t,
  ) async {
    final vm = NotebookViewModel(
      storageService: storage,
      preferencesService: AppPreferencesService(overrideDir: tmp),
    );

    const im = NoteImageElement(
      id: 'g',
      rect: Rect.fromLTWH(100, 20, 280, 160),
      imageBase64: '',
      graph: {'expression': 'x^2', 'a': 2.0, 'normal': true},
    );
    final doc = original.copyWith(
      pages: [
        page.copyWith(images: [im]),
      ],
    );
    await t.runAsync(() async {
      await storage.save(doc);
      await vm.initialize();
    });
    final entry = vm.currentPage.images.first;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (c) => TextButton(
              onPressed: () => showMathLab(c, vm, 'graph', editing: entry),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('Open'));
    await t.pumpAndSettle();
    expect(find.text('x^2'), findsOneWidget);
    await t.enterText(find.byType(TextFormField), 'x^3');
    await t.pump();
    await t.runAsync(() async {
      t
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Update graph'),
          )
          .onPressed!();
      final clock = Stopwatch()..start();
      while (vm.currentPage.images.first.graph?['expression'] != 'x^3' &&
          clock.elapsed.inSeconds < 6) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    });
    await t.pumpAndSettle();
    expect(vm.currentPage.images, hasLength(1));
    expect(vm.currentPage.images.first.graph?['expression'], 'x^3');
    expect(vm.currentPage.images.first.rect, entry.rect);
    await t.runAsync(() async {
      vm.undo();
      expect(vm.currentPage.images.first.graph?['expression'], 'x^2');
      await vm.saveNow();
      vm.dispose();
    });
  });
}
