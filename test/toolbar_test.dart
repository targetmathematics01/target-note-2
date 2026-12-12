import 'dart:io';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:target_note_app/data/services/app_preferences_service.dart';
import 'package:target_note_app/data/services/note_storage_service.dart';
import 'package:target_note_app/domain/models/note_models.dart';
import 'package:target_note_app/domain/use_cases/shape_builder.dart';
import 'package:target_note_app/main.dart';
import 'package:target_note_app/ui/features/notebook/toolbar_tool.dart';
import 'package:target_note_app/ui/features/notebook/view_models/notebook_view_model.dart';

class _Prefs extends AppPreferencesService {
  Map<String, dynamic> data = {};
  @override
  Future<void> save(Map<String, dynamic> prefs) async {
    data = prefs;
  }

  @override
  Future<Map<String, dynamic>> load() async => data;
}

class _Memory extends NoteStorageService {
  @override
  Future<String> save(NotebookDocument doc) async => 'memory';
}

void main() {
  const tools = [
    'Pen',
    'Auto Shape',
    'Curve',
    'Spline',
    'Line',
    'Arrows',
    'Text',
  ];

  Future<NotebookViewModel> start(
    WidgetTester t, {
    double width = 1380,
    _Prefs? prefs,
  }) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = Size(width, 840);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final vm = NotebookViewModel(
      storageService: _Memory(),
      preferencesService: prefs ?? _Prefs(),
    );
    await t.pumpWidget(TargetNoteApp(viewModel: vm));
    await t.pumpAndSettle();
    return vm;
  }

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.tap(f);
    await t.pumpAndSettle();
  }

  test(
    'Custom order survives reopening, ignores duplicates and old tool IDs',
    () async {
      final tmp = await Directory.systemTemp.createTemp('tnote_toolbar_');
      addTearDown(() => tmp.delete(recursive: true));
      final prefs = AppPreferencesService(overrideDir: tmp);
      final storage = NoteStorageService(overrideRoot: tmp);
      final first = NotebookViewModel(
        storageService: storage,
        preferencesService: prefs,
      );
      addTearDown(first.dispose);
      final choice = [
        ToolbarTool.spline,
        ToolbarTool.autoShape,
        ToolbarTool.arrows,
      ];
      first.setToolbarTools(choice);
      first.toggleDark();
      await _drain(prefs);
      final second = NotebookViewModel(
        storageService: storage,
        preferencesService: AppPreferencesService(overrideDir: tmp),
      );
      addTearDown(second.dispose);
      await second.initialize();
      expect(second.toolbarTools, choice);
      expect(second.darkMode, isTrue);
      expect(ToolbarTool.restore(['stale', 'pen', 'pen']), [ToolbarTool.pen]);
      expect(ToolbarTool.restore(['stale']), ToolbarTool.defaults);
      expect(ToolbarTool.restore([]), isEmpty);
    },
  );

  for (final width in [320.0, 390.0, 1380.0]) {
    testWidgets('Shortcuts and menus stay in place at $width', (t) async {
      final vm = await start(t, width: width);
      final positions = [
        for (final name in tools) t.getCenter(find.byTooltip(name)).dx,
      ];
      expect(positions, orderedEquals([...positions]..sort()));
      final paper = find.byKey(vm.boundaryKeyForPage(vm.currentPage.id));
      final initial = t.getRect(paper);
      expect(find.byTooltip('Shapes'), findsNothing);
      await tap(t, find.byTooltip('Auto Shape'));
      expect(vm.activeTool, ActiveTool.autoShape);
      await tap(t, find.byTooltip('Curve'));
      expect(vm.activeTool, ActiveTool.curve);
      await tap(t, find.byTooltip('Spline'));
      expect(vm.shapeTool, DrawingShape.spline);
      await tap(t, find.byTooltip('Arrows'));
      await tap(t, find.text('Double arrow'));
      expect(vm.shapeTool, DrawingShape.doubleArrow);
      await tap(t, find.byTooltip('Text'));
      expect(vm.activeTool, ActiveTool.text);
      expect(t.getRect(paper), initial);
      expect([
        for (final name in tools) t.getCenter(find.byTooltip(name)).dx,
      ], positions);
      await tap(t, find.byTooltip('More'));
      await tap(t, find.text('Customize Toolbar'));
      await tap(t, find.byTooltip('Move Auto Shape to More'));
      final shapes = find.byKey(const ValueKey('pin-shapes'));
      await t.ensureVisible(shapes);
      await t.pumpAndSettle();
      await tap(t, shapes);
      await tap(t, find.widgetWithText(FilledButton, 'Done'));
      expect(vm.toolbarTools.first, ToolbarTool.shapes);
      expect(find.byTooltip('Auto Shape'), findsNothing);
      await tap(t, find.byTooltip('More'));
      await tap(t, find.text('Customize Toolbar'));
      await tap(t, find.text('Reset defaults'));
      await tap(t, find.widgetWithText(FilledButton, 'Done'));
      expect(vm.toolbarTools, ToolbarTool.defaults);
    });
  }

  testWidgets(
    'Lasso is directly accessible across widths, including a late custom pin',
    (t) async {
      final vm = await start(t);
      expect(
        ToolbarTool.defaults.indexOf(ToolbarTool.lasso),
        ToolbarTool.defaults.indexOf(ToolbarTool.move) + 1,
      );
      vm.setToolbarTools([
        ...ToolbarTool.defaults.where((tool) => tool != ToolbarTool.lasso),
        ToolbarTool.lasso,
      ]);
      for (final width in [
        320.0,
        390.0,
        736.0,
        892.0,
        1024.0,
        1120.0,
        1380.0,
      ]) {
        t.view.physicalSize = Size(width, 800);
        vm.setActiveTool(ActiveTool.pen);
        await t.pumpAndSettle();
        final lasso = find.byTooltip('Lasso');
        expect(lasso.hitTestable(), findsOneWidget, reason: 'width $width');
        final origin = t.getRect(lasso);
        final paper = find.byKey(vm.boundaryKeyForPage(vm.currentPage.id));
        final before = t.getRect(paper);
        await tap(t, lasso);
        expect(vm.activeTool, ActiveTool.lasso);
        expect(t.getRect(lasso), origin);
        expect(t.getRect(paper), before);
        await tap(t, find.byTooltip('More'));
        expect(find.text('Lasso').hitTestable(), findsNothing);
        await t.tapAt(const Offset(4, 4));
        await t.pumpAndSettle();
      }
      vm.toggleCompactTeachingMode();
      t.view.physicalSize = const Size(320, 720);
      await t.pumpAndSettle();
      expect(find.byTooltip('Lasso').hitTestable(), findsOneWidget);
      vm.setToolbarTools([ToolbarTool.pen]);
      await t.pumpAndSettle();
      expect(find.byTooltip('Lasso'), findsNothing);
    },
  );

  test(
    'Upgrade restores a hidden Lasso without reordering other pins',
    () async {
      final tmp = await Directory.systemTemp.createTemp('tnote_pin_');
      addTearDown(() => tmp.delete(recursive: true));
      final prefs = _Prefs()
        ..data = {
          'hasMoveTool': true,
          'toolbarTools': ['pen', 'move', 'table'],
        };
      final vm = NotebookViewModel(
        storageService: NoteStorageService(overrideRoot: tmp),
        preferencesService: prefs,
      );
      addTearDown(vm.dispose);
      await vm.initialize();
      expect(vm.toolbarTools, [
        ToolbarTool.pen,
        ToolbarTool.move,
        ToolbarTool.lasso,
        ToolbarTool.table,
      ]);
      vm.setToolbarTools([ToolbarTool.table, ToolbarTool.pen]);
      expect(prefs.data['hasLassoPin'], isTrue);
    },
  );

  for (final w in [320.0, 360.0, 390.0, 620.0, 736.0, 1120.0, 1380.0]) {
    testWidgets(
      'Logo, sidebar and full screen stay adjacent and exit restores the board at $w',
      (t) async {
        final vm = await start(t, width: w);
        final paper = find.byKey(vm.boundaryKeyForPage(vm.currentPage.id));
        final before = t.getRect(paper);
        Rect bounds(String key) => t.getRect(find.byKey(ValueKey(key)));
        expect(
          bounds('app-logo').right,
          lessThanOrEqualTo(bounds('sidebar-toggle').left),
        );
        expect(
          bounds('sidebar-toggle').right,
          closeTo(bounds('full-screen').left, .001),
        );
        expect(
          bounds('full-screen').right,
          lessThanOrEqualTo(t.getRect(find.byTooltip('Save')).left),
        );
        await tap(t, find.byKey(const ValueKey('full-screen')));
        expect(vm.compactTeachingMode, isTrue);
        expect(find.byTooltip('Lasso').hitTestable(), findsOneWidget);
        await tap(t, find.byTooltip('Exit Full Screen'));
        expect(vm.compactTeachingMode, isFalse);
        expect(t.getRect(paper), before);
      },
    );
  }
  testWidgets(
    'Customize panel moves by the header, clamps to the window and resets without moving tools',
    (t) async {
      final vm = await start(t, width: 1120);
      final paper = find.byKey(vm.boundaryKeyForPage(vm.currentPage.id));
      final before = t.getRect(paper);
      final toolsBottom = t.getRect(find.byTooltip('More')).bottom;
      final toolsBefore = vm.toolbarTools;
      await tap(t, find.byTooltip('More'));
      await tap(t, find.text('Customize Toolbar'));
      final handle = find.byKey(const ValueKey('move-customize-panel'));
      final panel = find.byKey(const ValueKey('customize-panel'));
      final panelStart = t.getRect(panel);
      expect(panelStart.top, greaterThan(toolsBottom));
      await t.drag(
        handle,
        const Offset(72, -64),
        kind: PointerDeviceKind.stylus,
      );
      await t.pumpAndSettle();
      expect(t.getRect(panel), panelStart.shift(const Offset(72, -64)));
      expect(t.getRect(paper), before);
      expect(vm.toolbarTools, toolsBefore);
      await t.drag(handle, const Offset(-1900, 1200));
      await t.pumpAndSettle();
      expect(t.getRect(panel).left, 10);
      expect(t.getRect(panel).bottom, 830);
      await t.tap(handle);
      await t.pump(const Duration(milliseconds: 60));
      await t.tap(handle);
      await t.pumpAndSettle();
      expect(t.getRect(panel), panelStart);
      await tap(t, find.byTooltip('Cancel'));
      expect(t.getRect(paper), before);
      expect(vm.toolbarTools, toolsBefore);
    },
  );
  testWidgets(
    'Customize supports drag between slots and from More, with cancellation',
    (t) async {
      final vm = await start(t);
      Future<void> editor() async {
        await tap(t, find.byTooltip('More'));
        await tap(t, find.text('Customize Toolbar'));
      }

      Offset at(String key) => t.getCenter(find.byKey(ValueKey(key)));
      await editor();
      await t.dragFrom(at('pinned-line'), at('pinned-pen') - at('pinned-line'));
      await t.pumpAndSettle();
      expect(at('pinned-line').dx, lessThan(at('pinned-pen').dx));
      await tap(t, find.byTooltip('Cancel'));
      expect(vm.toolbarTools, ToolbarTool.defaults);
      await editor();
      await t.dragFrom(
        at('pin-shapes'),
        at('pinned-autoShape') - at('pin-shapes'),
      );
      await t.pumpAndSettle();
      await tap(t, find.widgetWithText(FilledButton, 'Done'));
      expect(vm.toolbarTools[1], ToolbarTool.shapes);
    },
  );

  testWidgets('Light toolbar taps tolerate jitter and select on release', (
    t,
  ) async {
    final vm = await start(t);
    final paper = find.byKey(vm.boundaryKeyForPage(vm.currentPage.id));
    final initial = t.getRect(paper);
    for (final kind in [
      PointerDeviceKind.mouse,
      PointerDeviceKind.stylus,
      PointerDeviceKind.touch,
    ]) {
      for (final tool in [
        ToolbarTool.curve,
        ToolbarTool.text,
        ToolbarTool.line,
        ToolbarTool.pen,
      ]) {
        final rect = t.getRect(find.byTooltip(tool.label));
        final pointer = TestPointer(14, kind);
        await t.sendEventToBinding(
          pointer.down(rect.center).copyWith(pressure: .01),
        );
        await t.sendEventToBinding(
          pointer.move(rect.center + const Offset(8, -4)),
        );
        await t.sendEventToBinding(pointer.up());
        expect(
          vm.activeTool,
          tool.active,
          reason: '$kind should select ${tool.name} on release',
        );
        await t.pump();
        expect(vm.toolbarTools, ToolbarTool.defaults);
        expect(t.getRect(paper), initial);
        await t.sendEventToBinding(pointer.removePointer());
      }
    }
  });

  testWidgets(
    'Top and bottom padding select tools and menus, cancel does nothing',
    (t) async {
      final vm = await start(t);
      Offset at(String name) => t.getCenter(find.byTooltip(name));
      await t.tapAt(at('Line') + const Offset(0, -21));
      expect(vm.activeTool, ActiveTool.line);
      await t.pump();
      final pen = await t.startGesture(
        at('Pen'),
        kind: PointerDeviceKind.stylus,
      );
      await pen.cancel();
      await t.pump();
      expect(vm.activeTool, ActiveTool.line);
      final menu = await t.startGesture(
        at('Arrows') + const Offset(0, 21),
        kind: PointerDeviceKind.mouse,
      );
      await menu.moveBy(const Offset(6, -3));
      await menu.up();
      await t.pumpAndSettle();
      await tap(t, find.text('Double arrow'));
      expect(vm.shapeTool, DrawingShape.doubleArrow);
      expect(vm.toolbarTools, ToolbarTool.defaults);
    },
  );

  testWidgets(
    'Toolbar drag makes room before drop, persists on drop and cancels outside',
    (t) async {
      final prefs = _Prefs();
      final vm = await start(t, prefs: prefs);
      Offset at(String name) => t.getCenter(find.byTooltip(name));
      final original = at('Auto Shape');
      final line = at('Line');
      final drag = await t.startGesture(
        at('Pen'),
        kind: PointerDeviceKind.mouse,
      );
      await drag.moveTo(original);
      await t.pump();
      await drag.moveTo(line);
      await t.pump();
      await t.pump(const Duration(milliseconds: 160));
      expect(at('Auto Shape').dx, lessThan(original.dx));
      expect(vm.toolbarTools.first, ToolbarTool.pen);
      expect(prefs.data, isEmpty);
      await drag.up();
      await t.pumpAndSettle();
      expect(vm.toolbarTools.take(5), [
        ToolbarTool.autoShape,
        ToolbarTool.curve,
        ToolbarTool.spline,
        ToolbarTool.line,
        ToolbarTool.pen,
      ]);
      expect(ToolbarTool.restore(prefs.data['toolbarTools']), vm.toolbarTools);
      final before = vm.toolbarTools;
      await t.dragFrom(at('Text'), const Offset(90, 120));
      await t.pumpAndSettle();
      expect(vm.toolbarTools, before);
      await t.dragFrom(at('Line'), at('More') - at('Line'));
      await t.pumpAndSettle();
      expect(vm.toolbarTools, isNot(contains(ToolbarTool.line)));
      await tap(t, find.byTooltip('More'));
      await tap(t, find.text('Line'));
      expect(vm.activeTool, ActiveTool.line);
      expect(vm.currentPage.strokes, isEmpty);
    },
  );

  testWidgets(
    'Writing stays anchored through pen motion, palm contact, scroll and autosave',
    (t) async {
      final vm = await start(t);
      final paper = find.byKey(vm.boundaryKeyForPage(vm.currentPage.id));
      for (final scale in [vm.zoomScale, 1.25]) {
        vm.setZoomScale(scale);
        await t.pumpAndSettle();
        List<Rect> layout() => [
          t.getRect(paper),
          t.getRect(find.byType(InteractiveViewer).first),
          t.getRect(find.byTooltip('Undo')),
          t.getRect(find.byKey(const ValueKey('save-status'))),
          for (final item in [...tools, 'More', 'Geometry'])
            t.getRect(find.byTooltip(item)),
        ];
        final before = layout();
        final origin = t.getCenter(paper);
        final stylus = await t.startGesture(
          origin,
          kind: PointerDeviceKind.stylus,
        );
        await t.pump();
        expect(layout(), before);
        final palm = await t.startGesture(
          origin + const Offset(-120, 80),
          kind: PointerDeviceKind.touch,
        );
        await palm.moveBy(const Offset(-125, 44));
        await t.pump();
        await t.sendEventToBinding(
          PointerScrollEvent(
            position: origin,
            scrollDelta: const Offset(0, 24),
          ),
        );
        for (var n = 0; n < 8; n++) {
          await stylus.moveBy(Offset(12, n.isEven ? 14 : -10));
          await t.pump(const Duration(milliseconds: 30));
          expect(layout(), before);
        }
        await palm.up();
        await stylus.up();
        await t.pump();
        expect(find.text('Saving...'), findsOneWidget);
        expect(layout(), before);
        await t.pump(const Duration(milliseconds: 500));
        await t.pump();
        expect(find.text('Saved'), findsOneWidget);
        expect(layout(), before);
        expect(vm.zoomScale, closeTo(scale, .004));
      }
      expect(vm.currentPage.strokes, hasLength(2));
    },
  );
}

Future<Map<String, dynamic>> _drain(AppPreferencesService prefs) async {
  for (int i = 0; i < 100; i++) {
    final saved = await prefs.load();
    if (saved['darkMode'] == true) return saved;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  throw StateError('Toolbar preferences were not saved.');
}
