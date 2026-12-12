import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:target_note_app/data/services/app_preferences_service.dart';
import 'package:target_note_app/data/services/note_storage_service.dart';
import 'package:target_note_app/domain/models/note_models.dart';
import 'package:target_note_app/main.dart';
import 'package:target_note_app/ui/features/canvas/painters/laser_painter.dart';
import 'package:target_note_app/ui/features/notebook/view_models/laser_controller.dart';
import 'package:target_note_app/ui/features/notebook/view_models/notebook_view_model.dart';

NotebookViewModel _laserModel() {
  final tmp = Directory.systemTemp.createTempSync('tnote_laser_');
  addTearDown(() => tmp.deleteSync(recursive: true));
  return NotebookViewModel(
    storageService: NoteStorageService(overrideRoot: tmp),
    preferencesService: AppPreferencesService(overrideDir: tmp),
  )..setActiveTool(ActiveTool.laser);
}

void main() {
  testWidgets(
    'Long press and slow drawing stay bright. Only released beams fade',
    (tester) async {
      final vm = _laserModel();
      addTearDown(vm.dispose);
      final page = vm.currentPage;
      vm.setLaserColor(0xff00ff44);
      vm.onCanvasPointerDown(1, const Offset(30, 50), .05);
      await tester.pump(const Duration(seconds: 4));
      final beam = vm.laser.beams.single;
      expect(beam.isDot, isTrue);
      expect(beam.opacity, 1);
      var updates = 0;
      vm.addListener(() => updates++);
      vm.onCanvasPointerMove(1, const Offset(100, 50), .95);
      await tester.pump(const Duration(seconds: 3));
      vm.onCanvasPointerMove(1, const Offset(160, 50), .10);
      expect(beam.path.getBounds(), const Rect.fromLTRB(30, 50, 160, 50));
      expect(beam.opacity, 1);
      expect(updates, 0);
      vm.onCanvasPointerUp(1);
      vm.setLaserColor(0xff1a3fa0);
      vm.onCanvasPointerDown(2, const Offset(70, 80), 1);
      updates = 0;
      await tester.pump(const Duration(milliseconds: 700));
      expect(beam.opacity, closeTo(.5, .01));
      expect(beam.color, const Color(0xff00ff44));
      expect(vm.laser.beams.last.color, const Color(0xff1a3fa0));
      expect(vm.laser.beams.last.opacity, 1);
      await tester.pump(const Duration(milliseconds: 700));
      expect(vm.laser.beams.single.isDot, isTrue);
      expect(updates, 0);
      vm.onCanvasPointerUp(2);
      await tester.pump(const Duration(milliseconds: 1400));
      expect(vm.laser.beams, isEmpty);
      expect(vm.currentPage, same(page));
      expect(vm.canUndo, isFalse);
    },
  );

  testWidgets('Cancel, page and tool changes remove temporary marks', (
    tester,
  ) async {
    final vm = _laserModel();
    vm.addPage();
    vm.onCanvasPointerDown(1, const Offset(10, 30), 1);
    vm.onCanvasPointerUp(1);
    vm.onCanvasPointerDown(2, const Offset(20, 40), 1);
    vm.onCanvasPointerCancel(2);
    expect(vm.laser.beams.single.tip, const Offset(10, 30));
    vm.selectPage(0);
    expect(vm.laser.beams, isEmpty);
    vm.onCanvasPointerDown(3, const Offset(10, 30), 1);
    vm.setActiveTool(ActiveTool.pen);
    expect(vm.laser.beams, isEmpty);
    expect(vm.isDrawing, isFalse);
    expect(vm.currentPage.strokes, isEmpty);
    vm.dispose();
  });

  testWidgets(
    'Laser strip fits small devices and stays outside the export boundary',
    (tester) async {
      final vm = _laserModel();
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      for (final width in [320.0, 390.0, 1024.0, 1380.0]) {
        tester.view.physicalSize = Size(width, 830);
        await tester.pumpWidget(TargetNoteApp(viewModel: vm));
        await tester.pumpAndSettle();
        for (final entry in LaserController.colors.entries) {
          final swatch = find.byTooltip('${entry.key} laser');
          await tester.tap(swatch);
          await tester.pump();
          expect(vm.laserColorValue, entry.value);
        }
        expect(tester.takeException(), isNull);
      }
      final paper = find.byKey(vm.boundaryKeyForPage(vm.currentPage.id));
      final laser = find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is LaserPainter,
      );
      expect(laser, findsOneWidget);
      expect(find.descendant(of: paper, matching: laser), findsNothing);
      final frame = tester.getRect(paper);
      final g = await tester.startGesture(frame.center);
      await g.moveBy(const Offset(107, -28));
      await tester.pump();
      expect(vm.laser.beams.single.isDot, isFalse);
      await g.up();
      await tester.pump(const Duration(seconds: 2));
      expect(tester.getRect(paper), frame);
      expect(vm.laser.beams, isEmpty);
      expect(vm.currentPage.strokes, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Screen width, hot centre and glow are uniform at every zoom and during fade',
    (tester) async {
      for (final zoom in [.25, 1.0, 4.0]) {
        final vm = _laserModel();
        addTearDown(vm.dispose);
        vm.setLaserColor(0xffff102b);
        vm.onCanvasPointerDown(1, const Offset(16, 40) / zoom, .1);
        for (var x = 17; x <= 100; x++) {
          vm.onCanvasPointerMove(1, Offset(x.toDouble(), 40) / zoom, .9);
        }
        vm.onCanvasPointerMove(1, const Offset(224, 40) / zoom, .15);
        vm.onCanvasPointerUp(1);
        for (final fade in [false, true]) {
          if (fade) await tester.pump(const Duration(milliseconds: 700));
          final recorder = ui.PictureRecorder();
          final canvas = Canvas(recorder)..scale(zoom);
          LaserPainter(
            vm.laser,
            zoom,
          ).paint(canvas, const Size(240, 80) / zoom);
          final picture = recorder.endRecording();
          final pixels = await tester.runAsync(() async {
            final image = await picture.toImage(240, 80);
            try {
              return await image.toByteData();
            } finally {
              image.dispose();
            }
          });
          picture.dispose();
          for (final x in [64, 160]) {
            Color at(int y) {
              final idx = 4 * (240 * y + x);
              return Color.fromARGB(
                pixels!.getUint8(idx + 3),
                pixels.getUint8(idx),
                pixels.getUint8(idx + 1),
                pixels.getUint8(idx + 2),
              );
            }

            final centre = at(40);
            expect(centre.a, closeTo(fade ? .5 : 1.0, .02));
            expect(centre.g, greaterThan(centre.a * .8));
            expect(at(46).r, greaterThan(at(46).g * 4));
            expect(at(46).a, greaterThan(.2 * centre.a));
            expect(at(60).a, lessThan(.08 * centre.a));
            final width = List.generate(
              80,
              at,
            ).where((c) => c.a > centre.a * .90).length;
            expect(width, inInclusiveRange(6, 8));
          }
        }
        await tester.pump(const Duration(milliseconds: 700));
        expect(vm.laser.beams, isEmpty);
      }
    },
  );
}
