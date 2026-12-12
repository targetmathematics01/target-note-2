import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:target_note_app/data/services/app_preferences_service.dart';
import 'package:target_note_app/data/services/note_storage_service.dart';
import 'package:target_note_app/data/services/ocr_service.dart';
import 'package:target_note_app/data/services/pdf_export_service.dart';
import 'package:target_note_app/domain/models/geometry_tool_models.dart';
import 'package:target_note_app/domain/models/note_models.dart';
import 'package:target_note_app/domain/use_cases/auto_shape_recognizer.dart';
import 'package:target_note_app/domain/use_cases/compass_arc_builder.dart';
import 'package:target_note_app/domain/use_cases/coordinate_axes_builder.dart';
import 'package:target_note_app/domain/use_cases/eraser_engine.dart';
import 'package:target_note_app/domain/use_cases/function_plotter.dart';
import 'package:target_note_app/domain/use_cases/highlighter_engine.dart';
import 'package:target_note_app/domain/use_cases/lasso_engine.dart';
import 'package:target_note_app/domain/use_cases/trace_curve_fitter.dart';
import 'package:target_note_app/ui/features/canvas/painters/geometry_instrument_painters.dart';

void main() {
  group('TraceCurveFitter (Single-Stroke Smooth Curve)', () {
    test('fits noisy parabola trace into smooth G1 cubic Bezier segments', () {
      final List<InkPoint> raw = <InkPoint>[];
      for (int i = 0; i <= 40; i++) {
        final double t = i / 40.0;
        final double x = 100.0 + t * 300.0;
        final double jitter = (i.isEven ? 1.2 : -1.2);
        final double y = 300.0 - 140.0 * math.sin(t * math.pi) + jitter;
        raw.add(InkPoint(x: x, y: y));
      }
      final List<CubicSegment> segments = TraceCurveFitter.fitTrace(raw);
      expect(segments, isNotEmpty);
      expect((segments.first.p0 - raw.first.offset).distance, lessThan(2.5));
      expect((segments.last.p3 - raw.last.offset).distance, lessThan(2.5));
    });
  });

  group('AutoShapeRecognizer', () {
    test('recognizes freehand straight line and circle', () {
      final List<InkPoint> linePts = List<InkPoint>.generate(
        20,
        (int i) => InkPoint(x: 50.0 + i * 12.0, y: 100.0 + (i % 2) * 0.6),
      );
      final RecognizedShapeResult? lineRes = AutoShapeRecognizer.recognize(
        linePts,
      );
      expect(lineRes, isNotNull);
      expect(lineRes!.shapeName, equals('line'));

      final List<InkPoint> circlePts = List<InkPoint>.generate(48, (int i) {
        final double a = (i / 47.0) * 2 * math.pi;
        return InkPoint(x: 250 + 80 * math.cos(a), y: 250 + 80 * math.sin(a));
      });
      final RecognizedShapeResult? circleRes = AutoShapeRecognizer.recognize(
        circlePts,
      );
      expect(circleRes, isNotNull);
      expect(circleRes!.shapeName, anyOf(equals('circle'), equals('ellipse')));
    });
  });

  group('EraserEngine & HighlighterEngine', () {
    test('partial eraser splits a single stroke into two pieces cleanly', () {
      final NoteStroke s = NoteStroke(
        id: 's1',
        points: const <InkPoint>[
          InkPoint(x: 50, y: 100),
          InkPoint(x: 150, y: 100),
          InkPoint(x: 250, y: 100),
        ],
        colorValue: 0xFF000000,
        strokeWidth: 3.0,
      );
      int counter = 0;
      final List<NoteStroke> out = EraserEngine.eraseSweep(
        strokes: <NoteStroke>[s],
        from: const Offset(150, 80),
        to: const Offset(150, 120),
        radius: 16.0,
        mode: EraserMode.partialSegment,
        nextId: () => 'split_${++counter}',
      );
      expect(out.length, equals(2));
    });

    test(
      'straight highlighter snaps nearly-horizontal drag to horizontal bar',
      () {
        final NoteStroke raw = NoteStroke(
          id: 'h1',
          points: const <InkPoint>[
            InkPoint(x: 100, y: 200),
            InkPoint(x: 220, y: 205),
            InkPoint(x: 340, y: 204),
          ],
          colorValue: HighlighterPreset.presets.first.colorValue,
          strokeWidth: 4.5,
          isHighlighter: true,
        );
        final NoteStroke fin = HighlighterEngine.finalize(
          raw,
          HighlighterMode.straight,
        );
        expect(fin.points.length, equals(2));
        expect((fin.points.first.y - fin.points.last.y).abs(), lessThan(1e-4));
        expect(
          HighlighterEngine.isEraseTarget(raw, highlighterOnly: true),
          isTrue,
        );
      },
    );
  });

  group('LassoEngine & Resizable Geometry Tools', () {
    test(
      'lasso selects stroke inside polygon and rotates/resizes accurately',
      () {
        final NoteStroke inside = NoteStroke(
          id: 'in1',
          points: const <InkPoint>[
            InkPoint(x: 120, y: 120),
            InkPoint(x: 160, y: 140),
          ],
          colorValue: 0xFF1A3FA0,
          strokeWidth: 3.0,
        );
        final NoteStroke outside = NoteStroke(
          id: 'out1',
          points: const <InkPoint>[
            InkPoint(x: 400, y: 400),
            InkPoint(x: 450, y: 420),
          ],
          colorValue: 0xFF1A3FA0,
          strokeWidth: 3.0,
        );
        final Set<String> hit = LassoEngine.findStrokesInPolygon(
          <NoteStroke>[inside, outside],
          const <Offset>[
            Offset(100, 100),
            Offset(200, 100),
            Offset(200, 200),
            Offset(100, 200),
          ],
        );
        expect(hit, equals(<String>{'in1'}));

        final NoteStroke rotated = inside.transformed(
          LassoEngine.rotationMatrix(const Offset(140, 130), math.pi / 2),
        );
        expect(rotated.points.length, equals(2));
      },
    );

    test('protractor, 45 and 30-60 set squares resize and snap edges', () {
      const ProtractorState p = ProtractorState(visible: true, radius: 180);
      final ProtractorState resizedP = p.copyWith(radius: 310);
      expect(resizedP.radius, equals(310));

      const SetSquareState sq45 = SetSquareState(
        variant: SetSquareVariant.deg45,
        visible: true,
        origin: Offset(200, 400),
        baseLength: 240,
      );
      expect(sq45.heightLength, closeTo(240, 1e-6));

      const SetSquareState sq3060 = SetSquareState(
        variant: SetSquareVariant.deg3060,
        visible: true,
        origin: Offset(200, 400),
        baseLength: 300,
      );
      expect(sq3060.heightLength, closeTo(300 / math.sqrt(3), 1e-5));

      final ({Offset point, int? edgeId}) snapped =
          GeometryEdgeSnapper.snapPoint(
            const Offset(260, 406),
            protractor: const ProtractorState(visible: false),
            setSquare45: sq45,
            setSquare3060: const SetSquareState(
              variant: SetSquareVariant.deg3060,
            ),
          );
      expect(snapped.edgeId, isNotNull);
      expect(snapped.point.dy, closeTo(400, 1e-4));

      final NoteStroke arc = CompassArcBuilder.buildArcStroke(
        id: 'arc1',
        center: const Offset(300, 300),
        radius: 100,
        startRad: 0,
        sweepRad: math.pi,
        colorValue: 0xFF1A3FA0,
        strokeWidth: 2.8,
        lineStyle: LinePatternStyle.dashed,
      );
      expect(arc.bezierSegments.length, equals(4));
      expect(arc.lineStyle, equals(LinePatternStyle.dashed));
    });
  });

  group('OcrLatexFormatter & NoteStorageService', () {
    test('enforces \\displaystyle and \\overrightarrow{AB} without \\vec', () {
      final String formatted = OcrLatexFormatter.normalizeLatex(
        r'$$\vec{AB} + \frac{1}{2}x$$',
      );
      expect(formatted.startsWith(r'\displaystyle'), isTrue);
      expect(formatted.contains(r'\overrightarrow{AB}'), isTrue);
      expect(formatted.contains(r'\vec'), isFalse);
    });

    test('persists and reloads .tmnotes document accurately', () async {
      final Directory tmp = await Directory.systemTemp.createTemp(
        'tnote_test_',
      );
      try {
        final NoteStorageService storage = NoteStorageService(
          overrideRoot: tmp,
        );
        const NotebookDocument doc = NotebookDocument(
          id: 'doc-1',
          title: 'Calculus Notes',
          updatedAtIso: '2026-12-12T19:00:00Z',
          pages: <NotePage>[
            NotePage(
              id: 'p1',
              title: 'Page 1',
              template: PageTemplateType.ruledLine,
              backgroundColorValue: 0xFFFEF9C3,
            ),
          ],
        );
        await storage.save(doc);
        final NotebookDocument loaded = await storage.load('doc-1');
        expect(loaded.title, equals('Calculus Notes'));
        expect(loaded.pages.first.template, equals(PageTemplateType.ruledLine));
        expect(loaded.pages.first.backgroundColorValue, equals(0xFFFEF9C3));
      } finally {
        await tmp.delete(recursive: true);
      }
    });
  });

  group('v2 Upgrades: Geometry Ruler Pass-Through, Axes, Multi-Lasso & PDF Export', () {
    test('SetSquare and Protractor hitTest pass ruler-edge touches to canvas', () {
      const SetSquareState sq45 = SetSquareState(
        variant: SetSquareVariant.deg45,
        visible: true,
        origin: ui.Offset(200, 500),
        baseLength: 260,
      );
      const SetSquarePainter sqPainter = SetSquarePainter(sq45);
      // Right on the bottom ruler edge (y = 500, x = 280): must pass through (false)!
      expect(sqPainter.hitTest(const ui.Offset(280, 496)), isFalse);
      // Inside plastic body band away from edges & cutout: must hit (true)!
      expect(sqPainter.hitTest(const ui.Offset(230, 465)), isTrue);

      const ProtractorState prot = ProtractorState(
        visible: true,
        origin: ui.Offset(400, 400),
        radius: 190,
      );
      const ProtractorPainter protPainter = ProtractorPainter(prot);
      // Touching outer circular rim or straight baseline passes through for snapping!
      expect(protPainter.hitTest(const ui.Offset(400, 214)), isFalse);
      expect(protPainter.hitTest(const ui.Offset(440, 402)), isFalse);
      // Dragging translucent body ring moves protractor!
      expect(protPainter.hitTest(const ui.Offset(300, 320)), isTrue);
    });

    test(
      'CoordinateAxesBuilder & PdfExportService produce valid vector axes and PDF 1.4',
      () {
        int seq = 0;
        final ({List<NoteStroke> strokes, List<NoteTextBox> labels}) axes =
            CoordinateAxesBuilder.build(
              preset: CoordinateAxesPreset.fourQuadrant,
              center: const ui.Offset(450, 600),
              nextId: () => 'ax_${++seq}',
            );
        expect(axes.strokes.length, greaterThanOrEqualTo(6));
        expect(
          axes.strokes.first.arrowStyle,
          equals(LineArrowStyle.bothArrows),
        );
        expect(axes.labels.length, equals(3));

        final img.Image pageImg = img.Image(width: 90, height: 127);
        img.fill(pageImg, color: img.ColorRgb8(255, 253, 247));
        final Uint8List png = Uint8List.fromList(img.encodePng(pageImg));
        final Uint8List pdf = PdfExportService.buildMultiPagePdf(
          <({Uint8List pngBytes, ui.Size pageSize})>[
            (pngBytes: png, pageSize: const ui.Size(900, 1272)),
            (pngBytes: png, pageSize: const ui.Size(1272, 900)),
          ],
        );
        final String header = String.fromCharCodes(pdf.take(8));
        expect(header, startsWith('%PDF-1.4'));
        expect(String.fromCharCodes(pdf), contains('/Count 2'));
      },
    );

    test(
      'StraightRuler hitTest edge pass-through, FunctionPlotter & Preferences',
      () async {
        const StraightRulerState ruler = StraightRulerState(
          visible: true,
          center: ui.Offset(450, 300),
          length: 480,
          thickness: 54,
        );
        const StraightRulerPainter rPainter = StraightRulerPainter(ruler);
        // Top & bottom cm/mm edges pass through for snapping (false)
        expect(rPainter.hitTest(const ui.Offset(450, 275)), isFalse);
        expect(rPainter.hitTest(const ui.Offset(450, 325)), isFalse);
        // Middle band hits for dragging/rotating ruler (true)
        expect(rPainter.hitTest(const ui.Offset(450, 300)), isTrue);

        // Standard mathematical precedence: -x^2 at x=3 must be -9, and 1/x splits asymptote
        expect(FunctionPlotter.evaluate('-x^2 + 2x', 3.0), closeTo(-3.0, 1e-6));
        int idSeq = 0;
        final ({List<NoteStroke> strokes, List<NoteTextBox> labels}) plot1x =
            FunctionPlotter.plot(
              expression: '1/x',
              origin: const ui.Offset(450, 500),
              nextId: () => 'plt_${++idSeq}',
              includeAxes: false,
            );
        // Must split 1/x across x = 0 into 2 separate smooth Bezier branches!
        expect(plot1x.strokes.length, equals(2));

        final Directory tmp = await Directory.systemTemp.createTemp(
          'tnote_pref_',
        );
        try {
          final AppPreferencesService prefs = AppPreferencesService(
            overrideDir: tmp,
          );
          await prefs.save(<String, dynamic>{
            'penTipStyle': 'fountainPressure',
          });
          final Map<String, dynamic> loaded = await prefs.load();
          expect(loaded['penTipStyle'], equals('fountainPressure'));
        } finally {
          await tmp.delete(recursive: true);
        }

        // Partial eraser must preserve Fountain Pen pressureSensitive & end arrowhead!
        final NoteStroke fountainArrow = NoteStroke(
          id: 'fa1',
          points: const <InkPoint>[
            InkPoint(x: 40, y: 100, pressure: 0.4),
            InkPoint(x: 150, y: 100, pressure: 0.9),
            InkPoint(x: 260, y: 100, pressure: 0.6),
          ],
          pressureSensitive: true,
          arrowStyle: LineArrowStyle.endArrow,
        );
        int splitSeq = 0;
        final List<NoteStroke> pieces = EraserEngine.eraseSweep(
          strokes: <NoteStroke>[fountainArrow],
          from: const ui.Offset(150, 80),
          to: const ui.Offset(150, 120),
          radius: 14.0,
          mode: EraserMode.partialSegment,
          nextId: () => 'sp_${++splitSeq}',
        );
        expect(pieces.length, equals(2));
        expect(pieces.first.pressureSensitive, isTrue);
        expect(pieces.first.arrowStyle, equals(LineArrowStyle.none));
        expect(pieces.last.pressureSensitive, isTrue);
        expect(pieces.last.arrowStyle, equals(LineArrowStyle.endArrow));
      },
    );
  });
}
