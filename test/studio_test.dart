import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:target_note_app/data/services/note_storage_service.dart';
import 'package:target_note_app/domain/models/note_models.dart';
import 'package:target_note_app/main.dart';
import 'package:target_note_app/ui/features/notebook/view_models/notebook_view_model.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('Notebook studio', () {
    late Directory dir;
    late NotebookViewModel vm;
    late NoteStorageService storage;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('target-note-studio');
      storage = NoteStorageService(overrideRoot: dir);
      vm = NotebookViewModel(storageService: storage);
    });
    tearDown(() async {
      vm.dispose();
      await dir.delete(recursive: true);
    });
    void draw({Offset at = const Offset(20, 20)}) {
      vm.onCanvasPointerDown(42, at, 1);
      vm.onCanvasPointerMove(42, at + const Offset(40, 0), 1);
      vm.onCanvasPointerUp(42);
    }

    test(
      'New notebooks and blank sheets adapt from the pre-layout size',
      () async {
        const board = Size(1440, 810);
        expect(vm.currentPage.edgeToEdge, isTrue);
        expect(vm.currentPage.pageSize, board);
        expect(PageSizePreset.teaching16x9.size, board);
        vm.setPageSize(PageSizePreset.a4Portrait.size);
        vm.setPageBackgroundColor(0xff0f172a);
        vm.setPageTemplate(PageTemplateType.dotGrid);
        vm.setPageGridSpacing(40);
        draw();
        final oldPage = vm.currentPage;
        vm.addPage();
        expect(vm.document.pages.first, same(oldPage));
        expect(vm.currentPage.edgeToEdge, isTrue);
        expect(vm.currentPage.pageSize, board);
        expect(vm.currentPage.pageSize.aspectRatio, 16 / 9);
        expect(vm.currentPage.backgroundColor, oldPage.backgroundColor);
        expect(vm.currentPage.gridSpacing, 40);
        expect(vm.currentPage.template, PageTemplateType.dotGrid);
        expect(vm.currentPage.strokes, isEmpty);
        vm.undo();
        expect(vm.currentPage, same(oldPage));
        vm.redo();
        expect(vm.currentPage.edgeToEdge, isTrue);
        expect(vm.currentPage.pageSize, board);
        final id = vm.document.id;
        await vm.createNewNotebook();
        expect(vm.document.id, isNot(id));
        expect(vm.currentPage.edgeToEdge, isTrue);
        expect(vm.currentPage.pageSize, board);
        final saved = await storage.load(id);
        expect(saved.pages.first.pageSize, const Size(900, 1272));
        expect(saved.pages.first.strokes, hasLength(1));
        expect(saved.pages.last.pageSize, board);
      },
    );

    test(
      'Explicit paper sizes, duplicates and legacy files keep their size',
      () async {
        const custom = Size(1150, 630);
        vm.addPage(pageSize: custom);
        vm.duplicateCurrentPage();
        expect(vm.currentPage.pageSize, custom);
        final data = vm.currentPage.toJson();
        expect(NotePage.fromJson(data).pageSize, custom);
        data.remove('pageSize');
        expect(NotePage.fromJson(data).pageSize, const Size(1272, 900));
        await vm.saveNow();
      },
    );

    test(
      'Legacy boards fill the frame, fixed presets and backgrounds stay fixed',
      () {
        for (final preset in PageSizePreset.values) {
          final data = NotePage(
            id: 'p',
            title: '1',
            pageSize: preset.size,
          ).toJson();
          expect(NotePage.fromJson(data).edgeToEdge, isFalse);
          data.remove('edgeToEdge');
          final legacy = NotePage.fromJson(data);
          expect(legacy.edgeToEdge, preset != PageSizePreset.a4Portrait);
          data['annotationImageBase64'] = 'aQ==';
          final pdf = NotePage.fromJson(data);
          expect(pdf.edgeToEdge, isFalse);
          expect(pdf.sizeForFrame(const Size(1112, 684)), preset.size);
        }
      },
    );

    test('Rotated objects and hidden ink remain on adaptive paper', () {
      vm.inkLayer = 'Answers';
      draw(at: const Offset(1360, 32));
      vm.toggleLayer('Answers');
      final page = vm.currentPage.copyWith(
        textBoxes: const [
          NoteTextBox(
            id: 't',
            rect: Rect.fromLTWH(380, 650, 240, 40),
            rotation: 1.5707963267948966,
            text: 'Note',
          ),
        ],
      );
      final wide = page.sizeForFrame(const Size(1200, 400));
      expect(wide.height, greaterThanOrEqualTo(790 - .001));
      final tall = page.sizeForFrame(const Size(400, 1200));
      expect(tall.width, greaterThanOrEqualTo(1400));
      expect(
        page.copyWith(pageSize: tall).sizeForFrame(const Size(1200, 400)),
        wide,
      );
    });

    test('Removing the last page starts a fresh adaptive sheet', () async {
      vm.setPageSize(PageSizePreset.a4Landscape.size);
      await vm.deletePage(0);
      expect(vm.currentPage.edgeToEdge, isTrue);
      expect(vm.currentPage.pageSize, const Size(1440, 810));
      vm.undo();
      expect(vm.currentPage.pageSize, const Size(1272, 900));
      await vm.saveNow();
    });

    test(
      'Hidden answers survive a notebook roundtrip without entering export',
      () async {
        vm.inkLayer = 'Answers';
        draw();
        vm.toggleLayer('Answers');
        vm.bookmark();
        final page = NoteStorageService.decode(
          NoteStorageService.encode(vm.document),
        ).pages.single;
        expect(page.strokes.single.layer, 'Answers');
        expect(page.filtered().strokes, isEmpty);
        expect(page.bookmarked, isTrue);
        vm.inkLayer = 'Ink';
        draw();
        vm.clearCurrentPageInk();
        expect(vm.currentPage.strokes.single.layer, 'Answers');
        vm.toggleLayer('Answers');
        vm.toggleLayer('Answers', lock: true);
        vm.setActiveTool(ActiveTool.eraser);
        draw();
        expect(vm.currentPage.strokes.single.layer, 'Answers');
        await vm.saveNow();
      },
    );
    test(
      'Undo restores deleted pages before undoing earlier ink, with safe branching',
      () async {
        draw();
        final first = vm.currentPage.id;
        vm.addPage();
        final second = vm.currentPage.id;
        draw();
        await vm.deletePage(1);
        expect(vm.currentPage.id, first);
        vm.undo();
        expect(vm.currentPage.id, second);
        expect(vm.currentPage.strokes, hasLength(1));
        vm.undo();
        expect(vm.currentPage.strokes, isEmpty);
        vm.redo();
        vm.redo();
        expect(vm.currentPage.id, first);
        vm.undo();
        vm.bookmark();
        expect(vm.canRedo, isFalse);
        await vm.saveNow();
      },
    );
    test(
      'Expandable paper extends the right edge and undo restores the size',
      () async {
        vm.expandPaper = true;
        final width = vm.currentPage.pageSize.width;
        draw(at: Offset(width - 45, 60));
        expect(vm.currentPage.pageSize.width, greaterThan(width));
        vm.undo();
        expect(vm.currentPage.pageSize.width, width);
        await vm.saveNow();
      },
    );
    test(
      'Manual sync adopts remote edits and keeps the latest edit in the same notebook',
      () async {
        vm.renameNotebook('Start');
        await vm.syncFolder(dir);
        final source = Directory(
          '${dir.path}/Target Note sync',
        ).listSync().whereType<File>().single;
        final id = vm.document.id;
        await source.writeAsBytes(
          NoteStorageService.encode(vm.document.copyWith(title: 'Remote')),
        );
        await vm.syncFolder(dir);
        expect(vm.document.title, 'Remote');
        await source.writeAsBytes(
          NoteStorageService.encode(
            vm.document.copyWith(
              title: 'Remote 2',
              updatedAtIso: '2020-01-01T00:00:00Z',
            ),
          ),
        );
        vm.renameNotebook('Local');
        await vm.syncFolder(dir);
        expect(vm.document.id, id);
        expect(vm.document.title, 'Local');
        expect((await storage.load(id)).title, 'Local');
        expect(
          NoteStorageService.decode(await source.readAsBytes()).title,
          'Local',
        );
      },
    );
    test(
      'Search, templates, versioned folder backup, trash and restore as copy',
      () async {
        vm.setNotebookFolderTag('Grade 12/Algebra/01');
        vm.insertTextBoxAt(
          const Offset(50, 150),
          initialText: 'Quadratic equation',
        );
        vm.bookmark();
        await vm.saveNow();
        final original = vm.document.id;
        await vm.saveTemplate('Quadratics');
        final source = (await vm.libraryDir(
          'Templates',
        )).listSync().whereType<File>().single;
        await vm.addTemplate(source);
        expect(vm.currentPage.title, 'Quadratics');
        expect(vm.currentPage.id, isNot(vm.document.pages.first.id));
        await vm.backupTo(dir);
        await vm.backupTo(dir);
        expect(
          Directory('${dir.path}/Target Note backups').listSync(),
          hasLength(2),
        );
        expect(await vm.listArchives(false), isNotEmpty);
        await vm.createNewNotebook();
        final matches = await vm.findPages(
          'EQUATION',
          bookmarks: true,
          folder: 'Grade 12',
        );
        expect(matches.single.id, original);
        await vm.deleteSavedNotebook(original);
        expect(await storage.exists(original), isFalse);
        await vm.restoreCopy((await vm.listArchives(true)).single);
        expect(vm.document.id, isNot(original));
        expect(
          vm.document.pages.first.textBoxes.single.text,
          'Quadratic equation',
        );
        await vm.saveNow();
      },
    );
  });
  for (final size in [const Size(390, 844), const Size(1180, 780)]) {
    testWidgets('Studio and updater accessible on $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      final vm = NotebookViewModel();
      await tester.pumpWidget(TargetNoteApp(viewModel: vm));
      await tester.pumpAndSettle();
      for (final lab in [
        'Graph lab',
        'Geometry',
        '3D solids',
        'Layers & answers',
      ]) {
        await tester.tap(find.byTooltip('Teaching studio & library'));
        await tester.pumpAndSettle();
        final action = find.descendant(
          of: find.byType(ActionChip),
          matching: find.text(lab),
        );
        await tester.ensureVisible(action);
        await tester.tap(action);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        if (lab == 'Graph lab') {
          await tester.enterText(find.byType(TextFormField), 'sin(x)\nx/2');
          await tester.pumpAndSettle();
          for (final name in ['Tangent', 'Normal', 'Area']) {
            final chip = find.widgetWithText(FilterChip, name);
            await tester.ensureVisible(chip);
            await tester.tap(chip);
            await tester.pumpAndSettle();
          }
        }
        await tester.tap(
          find.text(lab == 'Layers & answers' ? 'Done' : 'Cancel'),
        );
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byTooltip('File & settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Check for updates…'));
      await tester.pumpAndSettle();
      expect(find.text('Software updates'), findsOneWidget);
      await tester.enterText(
        find.byType(TextField),
        'http://example.org/not-secure.json',
      );
      await tester.tap(find.text('Save & check'));
      await tester.pumpAndSettle();
      expect(find.textContaining('HTTPS update feed'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
