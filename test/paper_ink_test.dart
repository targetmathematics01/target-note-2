import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:target_note_app/data/services/app_preferences_service.dart';
import 'package:target_note_app/data/services/note_storage_service.dart';
import 'package:target_note_app/domain/models/note_models.dart';
import 'package:target_note_app/main.dart';
import 'package:target_note_app/ui/features/notebook/view_models/notebook_view_model.dart';

class _MemoryPreferences extends AppPreferencesService {
  Map<String, dynamic> settings = {};
  @override
  Future<void> save(Map<String, dynamic> prefs) async {
    settings = prefs;
  }

  @override
  Future<Map<String, dynamic>> load() async => settings;
}

void main() {
  test('Every standard writing color contrasts on both dark papers', () {
    for (final value in NotebookViewModel.paperPalette) {
      final background = Color(value);
      final ink = PaperInk.forPaper(background);
      for (final c in PaperInk.presets) {
        if (PaperInk.dark(background)) {
          expect(
            (ink.color(c).computeLuminance() + .05) /
                (background.computeLuminance() + .05),
            greaterThan(4.5),
          );
        } else {
          expect(ink.resolve(c), c);
        }
      }
    }
  });
  test('Changing paper preserves raw strokes, favorites and custom colors', () {
    final vm = NotebookViewModel();
    addTearDown(vm.dispose);
    final color = vm.inkColor;
    vm.setActiveTool(ActiveTool.line);
    vm.onCanvasPointerDown(1, const Offset(20, 30), 1);
    vm.onCanvasPointerMove(1, const Offset(200, 30), 1);
    vm.onCanvasPointerUp(1);
    final original = vm.currentPage.strokes.single;
    vm.setPageBackgroundColor(0xff0f172a);
    expect(vm.inkColor.toARGB32(), 0xff00ff00);
    expect(vm.currentPage.ink.resolve(original.colorValue), 0xff79bcff);
    expect(vm.currentPage.strokes.single, same(original));
    expect(vm.currentPage.textInk(0xffffffff), PaperInk.original);
    expect(vm.currentPage.textInk(0), PaperInk.bright);
    expect(vm.currentPage.ink.resolve(0x291a3fa0), 0x2979bcff);
    vm.applyFavoritePenPreset(2);
    expect(vm.inkColor, Colors.white);
    vm.setInkColor(0xff49e9b0);
    expect(vm.inkColor.toARGB32(), 0xff49e9b0);
    vm.setBrightInkOnDark(false);
    vm.addPage();
    expect(vm.currentPage.ink, PaperInk.original);
    vm.setBrightInkOnDark(true);
    vm.applyCurrentStyleToAllPages();
    final restored = NoteStorageService.decode(
      NoteStorageService.encode(vm.document),
    );
    expect(restored.pages.every((p) => p.ink == PaperInk.bright), isTrue);
    vm.selectPage(0);
    vm.setPageBackgroundColor(0xffffffff);
    expect(vm.currentPage.ink.color(original.colorValue), color);
    vm.undo();
    expect(vm.currentPage.ink, PaperInk.bright);
    vm.redo();
    expect(vm.currentPage.ink, PaperInk.original);
  });
  for (final size in [const Size(390, 844), const Size(1280, 800)]) {
    testWidgets('HEX input, saved swatches and marker colors at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final prefs = _MemoryPreferences();
      final vm = NotebookViewModel(preferencesService: prefs);
      await tester.pumpWidget(TargetNoteApp(viewModel: vm));
      await tester.pumpAndSettle();
      const button = ValueKey('custom-color');
      final hex = find.byKey(const ValueKey('color-hex'));
      Future<void> open() async {
        await tester.tap(find.byKey(button));
        await tester.pumpAndSettle();
      }

      await open();
      await tester.enterText(hex, 'nope');
      await tester.pumpAndSettle();
      expect(find.text('Use #RRGGBB'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Apply'))
            .onPressed,
        isNull,
      );
      await tester.enterText(hex, '#39ffbd');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save color'));
      await tester.pumpAndSettle();
      expect(vm.savedColors, [0xff39ffbd]);
      expect(prefs.settings['savedColors'], [0xff39ffbd]);
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      expect(vm.inkColorValue, 0xff39ffbd);
      vm.setActiveTool(ActiveTool.highlighter);
      await tester.pumpAndSettle();
      await open();
      await tester.tap(find.byTooltip('#39FFBD'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      expect(vm.highlighterColorValue, 0xff39ffbd);
      vm.setActiveTool(ActiveTool.laser);
      await tester.pumpAndSettle();
      await open();
      await tester.enterText(hex, 'FA2356');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(vm.laserColorValue, isNot(0xfffa2356));
      expect(tester.takeException(), isNull);
    });
  }
}
