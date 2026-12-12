import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import '../../../domain/models/note_models.dart';
import 'painters/page_template_painter.dart';
import 'widgets/note_text_box_layer.dart';
import 'widgets/note_table_layer.dart';
import 'painters/vector_ink_painter.dart';

/// Off-screen & live RepaintBoundary rasteriser used for PNG/PDF export and OCR.
class PageRasterizer {
  const PageRasterizer._();

  static Future<ui.Image?> decodeAnnotation(
    String? base64Png, {
    int? width,
  }) async {
    if (base64Png == null || base64Png.isEmpty) {
      return null;
    }
    try {
      final ui.Codec codec = await ui.instantiateImageCodec(
        base64Decode(base64Png),
        targetWidth: width,
        allowUpscaling: false,
      );
      try {
        return (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
    } on Object catch (_) {
      return null;
    }
  }

  // Build a clean page independent of the viewport and UI selection handles.
  static Future<Uint8List> renderPagePng(
    NotePage page, {
    double pixelRatio = 2,
    GlobalKey? liveBoundaryKey,
    int? previewDecodeWidth,
  }) async {
    pixelRatio = pixelRatio.clamp(0.001, 8192 / page.pageSize.longestSide);
    final decodeWidth =
        previewDecodeWidth ??
        (page.pageSize.longestSide * pixelRatio <= 240 ? 160 : null);
    final ui.Image? bg = await decodeAnnotation(
      page.annotationImageBase64,
      width: decodeWidth,
    );
    final List<(NoteImageElement, ui.Image)> decodedImages =
        <(NoteImageElement, ui.Image)>[];
    for (final NoteImageElement el in page.images) {
      final ui.Image? im = await decodeAnnotation(
        el.imageBase64,
        width: decodeWidth,
      );
      if (im != null) {
        decodedImages.add((el, im));
      }
    }

    final Size size = page.pageSize;
    final ui.PictureRecorder rec = ui.PictureRecorder();
    final Canvas canvas = Canvas(rec);
    canvas.scale(pixelRatio);

    // 1. Paper Template & Background Annotation
    PageTemplatePainter(
      edgeToEdge: page.edgeToEdge,
      template: page.template,
      backgroundColor: page.backgroundColor,
      spacing: page.gridSpacing,
      quarterTurns: page.quarterTurns,
      annotationImage: bg,
    ).paint(canvas, size);

    // 2. Inserted / Cropped Image Elements
    for (final (NoteImageElement el, ui.Image im) in decodedImages) {
      canvas.save();
      canvas.translate(el.rect.center.dx, el.rect.center.dy);
      canvas.rotate(el.rotation);
      final Rect localDst = Rect.fromCenter(
        center: Offset.zero,
        width: el.rect.width,
        height: el.rect.height,
      );
      final Rect c = el.normalizedCrop;
      final Rect src = Rect.fromLTWH(
        c.left * im.width,
        c.top * im.height,
        (c.width * im.width).clamp(1.0, im.width.toDouble()),
        (c.height * im.height).clamp(1.0, im.height.toDouble()),
      );
      canvas.drawImageRect(
        im,
        src,
        localDst,
        Paint()
          ..color = Colors.white.withValues(alpha: el.opacity.clamp(0.05, 1.0)),
      );
      canvas.restore();
    }

    // 3. Vector Ink + Highlighter + Arrowheads
    VectorInkPainter(strokes: page.strokes, ink: page.ink).paint(canvas, size);

    ui.Image? overlay;
    if (page.textBoxes.isNotEmpty || page.tables.isNotEmpty) {
      overlay = await _richContent(page, pixelRatio);
      canvas.drawImageRect(
        overlay,
        Rect.fromLTWH(
          0,
          0,
          overlay.width.toDouble(),
          overlay.height.toDouble(),
        ),
        Offset.zero & size,
        Paint(),
      );
    }
    final picture = rec.endRecording();
    try {
      final img = await picture.toImage(
        (size.width * pixelRatio).ceil(),
        (size.height * pixelRatio).ceil(),
      );
      return await _png(img);
    } finally {
      picture.dispose();
      overlay?.dispose();
      bg?.dispose();
      for (final entry in decodedImages) {
        entry.$2.dispose();
      }
    }
  }

  static Future<ui.Image> _richContent(NotePage page, double ratio) async {
    final bounds = BoxConstraints.tight(page.pageSize);
    final boundary = RenderRepaintBoundary();
    final view = RenderView(
      view: WidgetsBinding.instance.platformDispatcher.views.first,
      configuration: ViewConfiguration(
        logicalConstraints: bounds,
        physicalConstraints: bounds,
        devicePixelRatio: 1,
      ),
      child: boundary,
    );
    final pipeline = PipelineOwner()..rootNode = view;
    final focus = FocusManager();
    final owner = BuildOwner(focusManager: focus);
    view.prepareInitialFrame();
    final child = Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: MediaQueryData(size: page.pageSize),
        child: Material(
          type: MaterialType.transparency,
          child: DefaultTextStyle(
            style: const TextStyle(
              fontFamily: 'Pyidaungsu',
              color: Colors.black,
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (page.tables.isNotEmpty)
                  NoteTableLayer(
                    ink: page.ink,
                    tables: page.tables,
                    selectedTableId: null,
                    interactive: false,
                    onSelect: (_) {},
                    onBeginTransform: () {},
                    onUpdate: (_) {},
                    onEditCell: (_, _, _) {},
                    onDelete: (_) {},
                  ),
                NoteTextBoxLayer(
                  page: page,
                  textBoxes: page.textBoxes,
                  selectedTextBoxId: null,
                  interactive: false,
                  onSelect: (_) {},
                  onBeginTransform: () {},
                  onUpdate: (_) {},
                  onEditRequested: (_) {},
                  onDelete: (_) {},
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final root = RenderObjectToWidgetAdapter<RenderBox>(
      container: boundary,
      child: child,
    ).attachToRenderTree(owner);
    try {
      owner.buildScope(root);
      owner.finalizeTree();
      pipeline.flushLayout();
      pipeline.flushCompositingBits();
      pipeline.flushPaint();
      return await boundary.toImage(pixelRatio: ratio);
    } finally {
      RenderObjectToWidgetAdapter<RenderBox>(
        container: boundary,
      ).attachToRenderTree(owner, root);
      owner.buildScope(root);
      owner.finalizeTree();
      pipeline.rootNode = null;
      view.child = null;
      boundary.dispose();
      view.dispose();
      pipeline.dispose();
      focus.dispose();
    }
  }

  /// Renders only [strokes] cropped to their bounds on a clean white
  /// background — the ideal input for handwriting Math/Text OCR.
  static Future<Uint8List?> renderStrokesForOcr(
    List<NoteStroke> strokes, {
    double padding = 24,
    double targetHeight = 256,
    bool forceBlackInk = true,
  }) async {
    final List<NoteStroke> ink = strokes
        .where((NoteStroke s) => !s.isHighlighter)
        .toList();
    if (ink.isEmpty) {
      return null;
    }
    Rect bounds = ink.first.bounds;
    for (final NoteStroke s in ink.skip(1)) {
      bounds = bounds.expandToInclude(s.bounds);
    }
    bounds = bounds.inflate(padding);
    final double scale = (targetHeight / bounds.height).clamp(0.6, 4.0);
    final int w = (bounds.width * scale).round().clamp(32, 4096);
    final int h = (bounds.height * scale).round().clamp(32, 4096);

    final ui.PictureRecorder rec = ui.PictureRecorder();
    final Canvas canvas = Canvas(rec);
    canvas.drawRect(
      Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
      Paint()..color = Colors.white,
    );
    canvas.scale(scale);
    canvas.translate(-bounds.left, -bounds.top);
    final List<NoteStroke> prepared = forceBlackInk
        ? ink.map((NoteStroke s) => s.copyWith(colorValue: 0xFF000000)).toList()
        : ink;
    VectorInkPainter(strokes: prepared).paint(canvas, bounds.size);
    final ui.Image img = await rec.endRecording().toImage(w, h);
    return _png(img);
  }

  static Future<Uint8List> _png(ui.Image img) async {
    final ByteData? data = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    return data!.buffer.asUint8List();
  }
}
