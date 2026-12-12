import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../../../../domain/models/note_models.dart';
import '../../canvas/page_rasterizer.dart';
import '../../canvas/painters/page_template_painter.dart';
import '../../canvas/painters/vector_ink_painter.dart';

class PageThumbnail extends StatefulWidget {
  const PageThumbnail({super.key, required this.page, this.large = false});
  final NotePage page;
  final bool large;
  @override
  State<PageThumbnail> createState() => _ThumbnailState();
}

class _ThumbnailState extends State<PageThumbnail> {
  Future<Uint8List>? image;
  static Future<void> _queue = Future.value();
  int revision = 0;
  Future<Uint8List> thumbnail(NotePage pg, int request) {
    final future = _queue.then((_) {
      if (!mounted || request != revision) {
        return Future<Uint8List>.error(StateError('Stale thumbnail'));
      }
      return PageRasterizer.renderPagePng(
        pg,
        previewDecodeWidth: widget.large ? null : 720,
        pixelRatio: (widget.large ? 1600 : 720) / pg.pageSize.longestSide,
      );
    });
    _queue = future.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return future;
  }

  Timer? debounce;
  void refresh() {
    debounce?.cancel();
    final page = widget.page.filtered();
    revision++;
    if (!widget.large &&
        page.textBoxes.isEmpty &&
        page.tables.isEmpty &&
        page.images.isEmpty &&
        page.annotationImageBase64 == null) {
      image = null;
      return;
    }
    // Keep the previous complete rendering while new ink settles.
    debounce = Timer(const Duration(milliseconds: 220), () {
      if (!mounted) return;
      final nextImage = thumbnail(page, revision);
      setState(() {
        image = nextImage;
      });
    });
  }

  @override
  void initState() {
    super.initState();
    refresh();
  }

  @override
  void didUpdateWidget(PageThumbnail old) {
    super.didUpdateWidget(old);
    if (widget.page.id != old.page.id ||
        widget.page.hidden != old.page.hidden ||
        widget.page.pageSize != old.page.pageSize ||
        widget.page.annotationImageBase64 != old.page.annotationImageBase64) {
      image = null;
    }
    if (widget.page != old.page || widget.large != old.large) refresh();
  }

  @override
  void dispose() {
    debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pg = widget.page.filtered();
    final preview = FittedBox(
      child: CustomPaint(
        size: pg.pageSize,
        painter: PageTemplatePainter(
          edgeToEdge: pg.edgeToEdge,
          quarterTurns: pg.quarterTurns,
          template: pg.template,
          backgroundColor: pg.backgroundColor,
          spacing: pg.gridSpacing,
        ),
        foregroundPainter: VectorInkPainter(strokes: pg.strokes, ink: pg.ink),
      ),
    );
    if (image == null) return preview;
    return FutureBuilder<Uint8List>(
      future: image,
      builder: (ctx, s) => s.hasData
          ? Image.memory(
              s.requireData,
              fit: BoxFit.contain,
              gaplessPlayback: true,
              filterQuality: FilterQuality.high,
            )
          : preview,
    );
  }
}
