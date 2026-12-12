import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:target_note_app/data/services/note_storage_service.dart';
import 'package:target_note_app/domain/models/geometry_tool_models.dart';
import 'package:target_note_app/main.dart';
import 'package:target_note_app/ui/features/canvas/painters/geometry_instrument_painters.dart';
import 'package:target_note_app/ui/features/notebook/view_models/notebook_view_model.dart';

void main() {
  test('Compass hinge stays continuous at both vertical crossings', () {
    for (final angle in [math.pi / 2, 3 * math.pi / 2]) {
      Offset hinge(double a) =>
          CompassPainter.hingeOf(CompassState(armAngleRad: a));
      expect((hinge(angle - .001) - hinge(angle + .001)).distance, lessThan(1));
    }
  });

  Future<NotebookViewModel> start(WidgetTester tester) async {
    final tmp = Directory.systemTemp.createTempSync('tnote_compass_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    tester.view.physicalSize = const Size(1360, 840);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final vm = NotebookViewModel(
      storageService: NoteStorageService(overrideRoot: tmp),
    );
    vm.setPageBackgroundColor(0xff0f172a);
    vm.updateCompass(
      const CompassState(
        visible: true,
        pivot: Offset(675, 425),
        radius: 180,
        armAngleRad: 0,
      ),
    );
    await tester.pumpWidget(TargetNoteApp(viewModel: vm));
    await tester.pumpAndSettle();
    return vm;
  }

  testWidgets(
    'Compass is in view after the main drawing tools and its keyboard shortcut toggles it',
    (tester) async {
      final vm = await start(tester);
      vm.toggleCompass();
      await tester.pumpAndSettle();
      expect(tester.getCenter(find.text('Compass')).dx, lessThan(800));
      await tester.tap(find.text('Compass'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Draw arc'), findsOneWidget);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(vm.compass.visible, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  for (final kind in [
    PointerDeviceKind.mouse,
    PointerDeviceKind.touch,
    PointerDeviceKind.stylus,
  ]) {
    testWidgets(
      'Pencil commits one fixed-radius circle with $kind, undo and redo',
      (tester) async {
        final vm = await start(tester);
        final before = vm.compass;
        final center = tester.getCenter(find.byTooltip('Move needle'));
        final tip = tester.getCenter(find.byTooltip('Draw arc'));
        final down = tip + const Offset(-3, 5);
        final gesture = await tester.startGesture(down, kind: kind);
        for (int i = 1; i <= 36; i++) {
          final ray = down - center;
          final point =
              center +
              Offset.fromDirection(
                ray.direction + 2 * math.pi * i / 36,
                ray.distance,
              );
          await gesture.moveTo(point);
          await tester.pump();
          expect(
            (tester.getCenter(find.byTooltip('Move needle')) - center).distance,
            lessThan(.01),
          );
          expect(
            (tester.getCenter(find.byTooltip('Draw arc')) - center).distance,
            closeTo((tip - center).distance, .01),
          );
        }
        await gesture.up();
        await tester.pumpAndSettle();
        expect(vm.compass.pivot, before.pivot);
        expect(vm.compass.radius, before.radius);
        final stroke = vm.currentPage.strokes.single;
        expect(stroke.shapeTag, 'compass-circle');
        for (final p in stroke.points) {
          expect(
            (p.offset - before.pivot).distance,
            closeTo(before.radius, .001),
          );
        }
        expect(stroke.bezierSegments, hasLength(8));
        await tester.tap(find.byTooltip('Close compass'));
        await tester.pumpAndSettle();
        expect(vm.compass.visible, isFalse);
        final page = NoteStorageService.decode(
          NoteStorageService.encode(vm.document),
        ).pages.single;
        expect(page.filtered().strokes.single.shapeTag, 'compass-circle');
        vm.undo();
        expect(vm.currentPage.strokes, isEmpty);
        vm.redo();
        expect(vm.currentPage.strokes.single.shapeTag, 'compass-circle');
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets(
    'Radius resists sideways motion and cancel never deposits an arc',
    (tester) async {
      final vm = await start(tester);
      final grip = tester.getCenter(find.byTooltip('Set radius'));
      final drag = await tester.startGesture(grip);
      await drag.moveBy(const Offset(50, 70));
      await tester.pump();
      await drag.up();
      await tester.pumpAndSettle();
      expect(vm.compass.armAngleRad, 0);
      expect(vm.compass.radius, greaterThan(210));
      expect(vm.currentPage.strokes, isEmpty);
      final old = vm.compass;
      final tip = tester.getCenter(find.byTooltip('Draw arc'));
      final center = tester.getCenter(find.byTooltip('Move needle'));
      final pencil = await tester.startGesture(tip);
      await pencil.moveTo(center + Offset(0, (tip - center).distance));
      await tester.pump();
      await pencil.cancel();
      await tester.pumpAndSettle();
      expect(vm.currentPage.strokes, isEmpty);
      expect(vm.compass, old);
      await tester.tap(find.byTooltip('Draw full circle'));
      await tester.pumpAndSettle();
      expect(vm.currentPage.strokes.single.shapeTag, 'compass-circle');
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Dragging a compass leg draws an arc, moving the needle adds no ink',
    (tester) async {
      final vm = await start(tester);
      final pivot = tester.getCenter(find.byTooltip('Move needle'));
      final tip = tester.getCenter(find.byTooltip('Draw arc'));
      final scale = (tip - pivot).distance / vm.compass.radius;
      final hinge =
          pivot +
          (CompassPainter.hingeOf(vm.compass) - vm.compass.pivot) * scale;
      final contact = (tip + hinge) / 2;
      final ray = contact - pivot;
      final leg = await tester.startGesture(contact);
      await leg.moveTo(pivot + Offset(ray.dy, -ray.dx));
      await tester.pump();
      await leg.up();
      await tester.pumpAndSettle();
      expect(vm.currentPage.strokes.single.shapeTag, 'compass-arc');
      expect(vm.compass.armAngleRad, closeTo(-math.pi / 2, .001));
      await tester.drag(find.byTooltip('Move needle'), const Offset(42, 10));
      await tester.pumpAndSettle();
      expect(vm.currentPage.strokes, hasLength(1));
      expect(vm.compass.pivot.dx, closeTo(675 + 42 / scale, .01));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
