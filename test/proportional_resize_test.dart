import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:target_note_app/domain/models/note_models.dart';
import 'package:target_note_app/domain/use_cases/alignment_guides.dart';
import 'package:target_note_app/domain/use_cases/lasso_engine.dart';
import 'package:target_note_app/domain/use_cases/resize.dart';
import 'package:target_note_app/ui/features/canvas/widgets/lasso_overlay_widget.dart';
import 'package:target_note_app/ui/features/canvas/widgets/note_text_box_layer.dart';
import 'package:target_note_app/ui/features/canvas/widgets/note_image_layer.dart';
import 'package:target_note_app/ui/features/canvas/widgets/note_table_layer.dart';

void main() {
  const start = Rect.fromLTWH(185, 162, 200, 80);
  for (final handle in ResizeHandle.values) {
    test(
      '${handle.name} respects the opposite anchor, axes and combined limits',
      () {
        final limits = ResizeLimits.forSize(
          start.size,
          const Size(60, 40),
          const Size(360, 260),
        );
        for (final angle in [0.0, .6, math.pi / 2]) {
          for (final k in [2.7, .85, -2.0, 1.0]) {
            final d = Offset(handle.x * 200 * (k - 1), handle.y * 80 * (k - 1));
            final next = handle.resize(
              start,
              turnVector(d, angle),
              angle,
              limits,
            );
            expect(
              (handle.anchorPoint(next, angle) -
                      handle.anchorPoint(start, angle))
                  .distance,
              lessThan(1e-8),
            );
            expect(next.width, inInclusiveRange(59.999, 360.001));
            expect(next.height, inInclusiveRange(39.999, 260.001));
            if (handle.corner) {
              expect(next.width / next.height, closeTo(2.5, 1e-8));
            }
            if (handle.x == 0) expect(next.width, closeTo(start.width, 1e-8));
            if (handle.y == 0) expect(next.height, closeTo(start.height, 1e-8));
            if (k == 1) expect(next, start);
          }
        }
      },
    );
  }

  test(
    'Group text, image, table and horizontal geometry keep proportions at the limit',
    () {
      final matrix = LassoEngine.resizeMatrix(
        initialBounds: start,
        handle: ResizeHandle.topLeft,
        currentPointer: start.bottomRight,
      );
      expect(matrix.storage[0], .18);
      expect(matrix.storage[5], .18);
      const text = NoteTextBox(id: 'b', rect: start, text: 'abc');
      const image = NoteImageElement(id: 'i', rect: start, imageBase64: '');
      const table = NoteTable(
        id: 'a',
        origin: Offset(185, 162),
        columnWidths: [32, 168],
        rowHeights: [80],
        cells: [
          ['', ''],
        ],
      );
      for (final r in [
        text.transformed(matrix).rect,
        image.transformed(matrix).rect,
        table.transformed(matrix).bounds,
      ]) {
        expect(r.width / r.height, closeTo(2.5, 1e-8));
        expect((r.bottomRight - start.bottomRight).distance, lessThan(.001));
      }
      expect(
        ResizeHandle.topLeft.factors(
          const Rect.fromLTWH(0, 0, 200, 0),
          const Offset(-100, 300),
          const ResizeLimits(),
        ),
        const Offset(1.5, 1.5),
      );
    },
  );

  test(
    'Alignment guides snap near the page center and other edges then release',
    () {
      final targets = AlignmentGuides(
        const Rect.fromLTWH(0, 0, 60, 20),
        const Size(800, 600),
        [const Rect.fromLTWH(60, 70, 110, 85)],
      );
      final hit = targets.align(const Offset(368, 157), 3);
      expect(hit.x, 400);
      expect(hit.y, 155);
      expect(hit.delta, const Offset(370, 155));
      expect(targets.align(const Offset(364, 160), 3).x, isNull);
    },
  );

  Finder grip(String object, String point) =>
      find.byKey(ValueKey('grip-$object-$point'));
  void controls(WidgetTester tester, String object) {
    final menu = tester.getRect(find.byKey(ValueKey('actions-$object')));
    for (final point in [...ResizeHandle.values.map((h) => h.name), 'rotate']) {
      final finder = grip(object, point);
      expect(finder.hitTestable(), findsOneWidget, reason: '$object $point');
      expect(
        tester.getRect(finder).overlaps(menu),
        isFalse,
        reason: '$object $point',
      );
    }
  }

  testWidgets(
    'All eight selection handles hit, preview is committed once, cancel clears and rotate is accessible at the top',
    (tester) async {
      Matrix4? preview, commit;
      var commits = 0;
      Widget page(Rect r) => MaterialApp(
        home: Scaffold(
          body: LassoOverlayWidget(
            selectionBounds: r,
            initialRecolorValue: 0,
            onPreviewTransform: (m) => preview = m,
            onCommitTransform: (m) {
              commits++;
              commit = m;
            },
            onRequestOcr: () {},
            onCopy: () {},
            onCut: () {},
            onDuplicate: () {},
            onSaveStamp: () {},
            onRecolorPicked: (_) {},
            onDelete: () {},
          ),
        ),
      );
      for (final r in [
        start,
        const Rect.fromLTWH(124, 18, 88, 48),
        const Rect.fromLTWH(22, 20, 740, 550),
      ]) {
        await tester.pumpWidget(page(r));
        await tester.pumpAndSettle();
        controls(tester, 'Selection');
      }
      await tester.pumpWidget(page(start));
      final knob = grip('Selection', 'rotate');
      final button = find.byKey(const ValueKey('move-actions-Selection'));
      final bar = find.byKey(const ValueKey('actions-Selection'));
      final oldBar = tester.getRect(bar), oldKnob = tester.getRect(knob);
      await tester.drag(
        button,
        const Offset(48, 265),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(tester.getRect(knob), oldKnob);
      expect(tester.getRect(bar), oldBar.shift(const Offset(48, 265)));
      expect(preview, isNull);
      expect(commits, 0);
      controls(tester, 'Selection');
      await tester.tap(button);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(tester.getRect(bar), oldBar);
      for (final h in ResizeHandle.values) {
        final f = grip('Selection', h.name);
        final gesture = await tester.startGesture(
          tester.getCenter(f),
          kind: PointerDeviceKind.mouse,
        );
        await gesture.moveBy(
          Offset(h.x == 0 ? 23 : h.x * 42.0, h.y == 0 ? 13 : h.y * 28.0),
        );
        await tester.pump();
        expect(preview, isNotNull);
        expect(find.byKey(const ValueKey('actions-Selection')), findsNothing);
        if (h.corner) expect(preview!.storage[0], preview!.storage[5]);
        if (h.x == 0) expect(preview!.storage[0], 1);
        if (h.y == 0) expect(preview!.storage[5], 1);
        await gesture.up();
        await tester.pump();
        expect(commit, same(preview));
      }
      expect(commits, 8);
      final drag = await tester.startGesture(
        tester.getCenter(grip('Selection', 'rotate')),
      );
      await drag.moveBy(const Offset(65, 30));
      await tester.pump();
      expect(preview!.storage[1].abs(), greaterThan(.1));
      await drag.cancel();
      await tester.pump();
      expect(commits, 8);
      expect(preview, isNull);
    },
  );

  testWidgets(
    'Rotated text resizes from original stylus down without shifting anchor or stretching the font',
    (tester) async {
      var text = const NoteTextBox(
        id: 't',
        rect: start,
        text: 'A',
        rotation: .42,
      );
      var begins = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (_, set) => NoteTextBoxLayer(
                textBoxes: [text],
                selectedTextBoxId: 't',
                interactive: true,
                onSelect: (_) {},
                onBeginTransform: () {
                  begins++;
                },
                onUpdate: (t) => set(() => text = t),
                onEditRequested: (_) {},
                onDelete: (_) {},
              ),
            ),
          ),
        ),
      );
      controls(tester, 'text');
      final corner = grip('text', 'topLeft');
      final anchor = ResizeHandle.topLeft.anchorPoint(start, text.rotation);
      final down = tester.getCenter(corner);
      final g = await tester.startGesture(down, kind: PointerDeviceKind.stylus);
      await g.moveBy(const Offset(-46, -12));
      await tester.pump();
      await g.moveBy(const Offset(-26, -22));
      await tester.pump();
      expect(text.rect.width, greaterThan(start.width));
      expect(text.rect.width / text.rect.height, closeTo(2.5, 1e-7));
      expect(
        (ResizeHandle.topLeft.anchorPoint(text.rect, text.rotation) - anchor)
            .distance,
        lessThan(.001),
      );
      await g.moveTo(down);
      await g.up();
      await tester.pump();
      expect(text.rect.width, closeTo(200, .001));
      expect(begins, 1);
      await tester.drag(grip('text', 'right'), const Offset(70, 30));
      await tester.pump();
      expect(text.fontSize, 18);
      expect(text.rect.height, closeTo(80, .001));
    },
  );

  testWidgets(
    'Image and table controls stay clear of the rotate target on a narrow page',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 500);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      const r = Rect.fromLTWH(34, 26, 100, 60);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NoteImageLayer(
              images: const [
                NoteImageElement(id: 'i', rect: r, imageBase64: ''),
              ],
              selectedImageId: 'i',
              interactive: true,
              onSelect: (_) {},
              onBeginTransform: () {},
              onUpdate: (_) {},
              onCropRequested: (_) {},
              onDuplicate: (_) {},
              onDelete: (_) {},
            ),
          ),
        ),
      );
      controls(tester, 'image');
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NoteTableLayer(
              tables: const [
                NoteTable(
                  id: 't',
                  origin: Offset(34, 26),
                  columnWidths: [64, 56],
                  rowHeights: [52],
                  cells: [
                    ['', ''],
                  ],
                ),
              ],
              selectedTableId: 't',
              interactive: true,
              onSelect: (_) {},
              onBeginTransform: () {},
              onUpdate: (_) {},
              onEditCell: (_, _, _) {},
              onDelete: (_) {},
            ),
          ),
        ),
      );
      controls(tester, 'table');
    },
  );
}
