import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../../../domain/models/note_models.dart';
import '../../../../domain/use_cases/resize.dart';
import '../../notebook/view_models/notebook_view_model.dart';
import '../../notebook/widgets/image_crop_dialog.dart';
import '../../notebook/widgets/math_lab.dart';
import '../../notebook/widgets/math_textbox_dialog.dart';
import '../../notebook/widgets/notebook_dialogs.dart';
import '../../notebook/widgets/notebook_ocr_dialog.dart';
import '../../notebook/widgets/stamps_and_pens_widgets.dart';
import '../painters/laser_painter.dart';
import '../painters/page_template_painter.dart';
import '../painters/vector_ink_painter.dart';
import '../painters/shape_handles_painter.dart';
import 'geometry_tools_layer.dart';
import 'lasso_overlay_widget.dart';
import 'note_image_layer.dart';
import 'note_table_layer.dart';
import 'note_text_box_layer.dart';

/// Renders a single [NotePage] card with multi-touch pinch cancellation,
/// optional stylus-only palm rejection, and clean [RepaintBoundary] export isolation.
class SinglePageBoard extends StatefulWidget {
  const SinglePageBoard({
    super.key,
    required this.viewModel,
    required this.page,
    required this.pageIndex,
    required this.isCurrentPage,
    required this.onTouchPanDelta,
  });

  final NotebookViewModel viewModel;
  final NotePage page;
  final int pageIndex;
  final bool isCurrentPage;
  final ValueChanged<Offset> onTouchPanDelta;

  @override
  State<SinglePageBoard> createState() => _SinglePageBoardState();
}

class _SinglePageBoardState extends State<SinglePageBoard> {
  final Set<int> _downPointers = <int>{};
  int? _palmPanPointerId;
  int? _penPointer;
  final Set<int> _ignoredTouches = <int>{};

  double _normalizePressure(PointerEvent event) {
    if (event.kind == PointerDeviceKind.stylus ||
        event.kind == PointerDeviceKind.invertedStylus) {
      return event.pressure.clamp(0.15, 1.0);
    }
    return 0.5;
  }

  void _handlePointerDown(PointerDownEvent e, NotebookViewModel vm) {
    if (e.kind == PointerDeviceKind.stylus ||
        e.kind == PointerDeviceKind.invertedStylus) {
      if (_downPointers.isNotEmpty) vm.cancelActiveCanvasGesture();
      _ignoredTouches.addAll(_downPointers);
      _downPointers.clear();
      _palmPanPointerId = null;
      _penPointer = e.pointer;
    } else if (_penPointer != null ||
        (vm.zoomLocked && vm.isDrawing && e.kind == PointerDeviceKind.touch)) {
      _ignoredTouches.add(e.pointer);
      return;
    }
    _downPointers.add(e.pointer);
    // Multi-touch pinch guard: cancel any 1-finger stroke immediately when 2nd finger lands!
    if (_ignoredTouches.contains(e.pointer)) return;
    if (_downPointers.length >= 2) {
      _palmPanPointerId = null;
      vm.cancelActiveCanvasGesture();
      return;
    }
    // Middle-mouse drag or Palm-Rejection finger touch pans viewport instead of drawing
    final bool middleMouse =
        e.kind == PointerDeviceKind.mouse &&
        (e.buttons & kMiddleMouseButton) != 0;
    final bool palmRejectedTouch =
        vm.stylusOnlyPalmRejection && e.kind == PointerDeviceKind.touch;
    // The viewer already owns ordinary Pan drags. Applying the same delta
    // here would double the distance on tablets with palm rejection enabled.
    if (middleMouse ||
        (palmRejectedTouch &&
            vm.activeTool != ActiveTool.pan &&
            !vm.isSpacePanPressed)) {
      _palmPanPointerId = e.pointer;
      return;
    }
    vm.onCanvasPointerDown(
      e.pointer,
      e.localPosition,
      _normalizePressure(e),
      pageIndex: widget.pageIndex,
    );
  }

  void _handlePointerMove(PointerMoveEvent e, NotebookViewModel vm) {
    if (_ignoredTouches.contains(e.pointer)) return;
    if (_downPointers.length >= 2) {
      vm.cancelActiveCanvasGesture();
      return;
    }
    if (_palmPanPointerId == e.pointer) {
      widget.onTouchPanDelta(e.delta);
      return;
    }
    vm.onCanvasPointerMove(e.pointer, e.localPosition, _normalizePressure(e));
  }

  void _handlePointerUp(PointerUpEvent e, NotebookViewModel vm) {
    if (_ignoredTouches.remove(e.pointer)) return;
    if (_penPointer == e.pointer) _penPointer = null;
    _downPointers.remove(e.pointer);
    if (_palmPanPointerId == e.pointer) {
      _palmPanPointerId = null;
      return;
    }
    if (vm.usingShapes ||
        vm.activeTool == ActiveTool.move ||
        vm.activeTool == ActiveTool.laser) {
      vm.onCanvasPointerMove(e.pointer, e.localPosition, _normalizePressure(e));
    }
    vm.onCanvasPointerUp(e.pointer);
  }

  void _handlePointerCancel(PointerCancelEvent e, NotebookViewModel vm) {
    if (_ignoredTouches.remove(e.pointer)) return;
    if (_penPointer == e.pointer) _penPointer = null;
    _downPointers.remove(e.pointer);
    if (_palmPanPointerId == e.pointer) {
      _palmPanPointerId = null;
      return;
    }
    vm.onCanvasPointerCancel(e.pointer);
  }

  @override
  Widget build(BuildContext context) {
    final NotebookViewModel vm = widget.viewModel;
    final NotePage page = widget.page.filtered();
    final Size pageSize = page.pageSize;
    final bool isCurrent = widget.isCurrentPage;
    final moving = vm.activeTool == ActiveTool.move;
    final transform = isCurrent ? vm.selectionPreviewMatrix : null;
    final framed =
        page.edgeToEdge && vm.pageViewMode == PageViewMode.singlePage;
    final preview = isCurrent ? vm.editPreview : null;
    final handles = isCurrent
        ? (vm.editedShape ?? (vm.splineCount > 0 ? vm.activeStroke : null))
        : null;
    // Allow direct Tap / Double-Tap on existing TextBoxes, Images, and Tables
    // without switching tools whenever Pan/Select mode is active!
    final bool directObjectMode = vm.activeTool == ActiveTool.pan;
    final bool textInteractive =
        isCurrent &&
        page.editable('Text') &&
        (directObjectMode ||
            vm.activeTool == ActiveTool.text ||
            vm.selectedTextBoxId != null);
    final bool tableInteractive =
        isCurrent &&
        page.editable('Tables') &&
        (directObjectMode ||
            vm.activeTool == ActiveTool.table ||
            vm.selectedTableId != null);
    final bool imageInteractive =
        isCurrent &&
        page.editable('Images') &&
        (directObjectMode ||
            vm.activeTool == ActiveTool.image ||
            vm.selectedImageId != null);

    return DecoratedBox(
      decoration: BoxDecoration(
        boxShadow: <BoxShadow>[
          if (framed)
            const BoxShadow(color: Color(0x29000000), blurRadius: 6)
          else
            BoxShadow(
              color: isCurrent
                  ? const Color(0x401D4ED8)
                  : const Color(0x2E000000),
              blurRadius: isCurrent ? 20 : 14,
              offset: const Offset(0, 6),
            ),
        ],
        border: framed
            ? null
            : Border.all(
                color: isCurrent ? const Color(0xFF2563EB) : Colors.black12,
                width: isCurrent ? 1.8 : 0.8,
              ),
      ),
      child: SizedBox(
        width: pageSize.width,
        height: pageSize.height,
        child: ClipRect(
          child: Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              // Exportable RepaintBoundary (Paper + Annotation + Images + Ink + Tables + Text/Math)
              Positioned.fill(
                child: RepaintBoundary(
                  key: vm.boundaryKeyForPage(page.id),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: <Widget>[
                      // Layer 1: Paper Template & Imported PDF/Image Background
                      Positioned.fill(
                        child: CustomPaint(
                          painter: PageTemplatePainter(
                            edgeToEdge: page.edgeToEdge,
                            template: page.template,
                            backgroundColor: page.backgroundColor,
                            spacing: page.gridSpacing,
                            quarterTurns: page.quarterTurns,
                            annotationImage: page.annotationImageBase64 == null
                                ? null
                                : vm.annotationImageFor(page.id),
                          ),
                        ),
                      ),

                      // Controls and content get the first hit. This also keeps a
                      // rotated image grip from triggering the image picker.
                      Positioned.fill(
                        child: MouseRegion(
                          opaque: false,
                          cursor: moving
                              ? SystemMouseCursors.move
                              : MouseCursor.defer,
                          onExit: isCurrent && vm.splineCount > 0
                              ? (_) => vm.hoverSpline(null)
                              : null,
                          child: Listener(
                            behavior: HitTestBehavior.opaque,
                            onPointerHover: isCurrent && vm.splineCount > 0
                                ? (e) => vm.hoverSpline(e.localPosition)
                                : null,
                            onPointerDown: (PointerDownEvent e) =>
                                _handlePointerDown(e, vm),
                            onPointerMove: (PointerMoveEvent e) =>
                                _handlePointerMove(e, vm),
                            onPointerUp: (PointerUpEvent e) =>
                                _handlePointerUp(e, vm),
                            onPointerCancel: (PointerCancelEvent e) =>
                                _handlePointerCancel(e, vm),
                          ),
                        ),
                      ),

                      // Layer 2: Inserted & Cropped Diagram Images (underneath ink so teachers can annotate over diagrams!)
                      Positioned.fill(
                        child: NoteImageLayer(
                          unit: vm.handleScale.clamp(.6, 2.0),
                          images: transform == null
                              ? page.images
                              : [
                                  for (final e in page.images)
                                    vm.selectedLassoImageIds.contains(e.id)
                                        ? e.transformed(transform)
                                        : e,
                                ],
                          selectedImageId: isCurrent
                              ? vm.selectedImageId
                              : null,
                          interactive: imageInteractive,
                          onSelect: (String? id) {
                            if (!isCurrent) vm.selectPage(widget.pageIndex);
                            vm.selectImage(id);
                          },
                          onBeginTransform: vm.recordUndoSnapshot,
                          onUpdate: vm.updateImage,
                          onDuplicate: vm.duplicateImage,
                          onDelete: vm.deleteImage,
                          onCropRequested: (NoteImageElement el) async {
                            if (el.graph != null) {
                              if (!el.locked && vm.allowLayer('Images')) {
                                await showMathLab(
                                  context,
                                  vm,
                                  'graph',
                                  editing: el,
                                );
                              }
                              return;
                            }
                            final NoteImageElement? cropped =
                                await showImageCropDialog(context, el);
                            if (cropped != null) {
                              vm.updateImage(cropped, recordUndo: true);
                            }
                          },
                        ),
                      ),

                      // Layer 3: Ink is painted over images without consuming their hits.
                      Positioned.fill(
                        child: IgnorePointer(
                          child: CustomPaint(
                            painter: VectorInkPainter(
                              ink: page.ink,
                              strokes: preview == null
                                  ? page.strokes
                                  : [
                                      for (final stroke in page.strokes)
                                        stroke.id == preview.id
                                            ? preview
                                            : stroke,
                                    ],
                              activeStroke: isCurrent ? vm.activeStroke : null,
                              selectedStrokeIds: isCurrent
                                  ? vm.selectedStrokeIds
                                  : const <String>{},
                              selectionPreviewMatrix: isCurrent
                                  ? vm.selectionPreviewMatrix
                                  : null,
                              lassoPolygon: isCurrent
                                  ? vm.lassoPolygon
                                  : const <Offset>[],
                              eraserCursor: isCurrent ? vm.eraserCursor : null,
                              eraserRadius: vm.eraserRadius,
                            ),
                          ),
                        ),
                      ),

                      // Layer 4: Interactive Tables (with inline \displaystyle Math support)
                      Positioned.fill(
                        child: NoteTableLayer(
                          unit: vm.handleScale.clamp(.6, 2.0),
                          ink: page.ink,
                          tables: transform == null
                              ? page.tables
                              : [
                                  for (final e in page.tables)
                                    vm.selectedLassoTableIds.contains(e.id)
                                        ? e.transformed(transform)
                                        : e,
                                ],
                          selectedTableId: isCurrent
                              ? vm.selectedTableId
                              : null,
                          interactive: tableInteractive,
                          onSelect: vm.selectTable,
                          onBeginTransform: vm.recordUndoSnapshot,
                          onUpdate: vm.updateTable,
                          onDelete: vm.deleteTable,
                          onEditCell:
                              (NoteTable table, int row, int col) async {
                                final String initial = table.cells[row][col];
                                final String? edited =
                                    await showTableCellEditorDialog(
                                      context,
                                      initial,
                                    );
                                if (edited == null) return;
                                final List<List<String>> cells = table.cells
                                    .map(
                                      (List<String> r) => List<String>.from(r),
                                    )
                                    .toList();
                                cells[row][col] = edited;
                                vm.updateTable(
                                  table.copyWith(cells: cells),
                                  recordUndo: true,
                                );
                              },
                        ),
                      ),

                      // Layer 5: Movable / Rotatable Text & LaTeX (\displaystyle) Boxes
                      Positioned.fill(
                        child: NoteTextBoxLayer(
                          unit: vm.handleScale.clamp(.6, 2.0),
                          page: page,
                          textBoxes: transform == null
                              ? page.textBoxes
                              : [
                                  for (final e in page.textBoxes)
                                    vm.selectedLassoTextIds.contains(e.id)
                                        ? e.transformed(transform)
                                        : e,
                                ],
                          selectedTextBoxId: isCurrent
                              ? vm.selectedTextBoxId
                              : null,
                          interactive: textInteractive,
                          onSelect: vm.selectTextBox,
                          onBeginTransform: vm.recordUndoSnapshot,
                          onUpdate: vm.updateTextBox,
                          onDelete: vm.deleteTextBox,
                          onEditRequested: (NoteTextBox box) async {
                            final NoteTextBox? edited =
                                await showRichTextBoxEditorDialog(
                                  context,
                                  box,
                                  page: page,
                                );
                            if (edited != null) {
                              vm.updateTextBox(edited, recordUndo: true);
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // Laser covers text, images and ink but stays outside page exports.
              if (isCurrent && vm.activeTool == ActiveTool.laser)
                Positioned.fill(
                  child: IgnorePointer(
                    child: RepaintBoundary(
                      child: CustomPaint(
                        painter: LaserPainter(vm.laser, vm.zoomScale),
                      ),
                    ),
                  ),
                ),
              if (handles != null)
                Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(
                      painter: ShapeHandlesPainter(
                        handles,
                        vm.handleScale,
                        knots: vm.splineKnots,
                        guide: vm.splineGuide,
                        activeHandle: vm.editingHandle,
                        dark: PaperInk.dark(page.backgroundColor),
                      ),
                    ),
                  ),
                ),
              // Layer 6 (UI Overlay): Resizable Protractor, Set Squares (45° & 30°-60°), and Compass
              if (isCurrent)
                Positioned.fill(
                  child: GeometryToolsLayer(
                    key: ValueKey(page.id),
                    pageSize: pageSize,
                    protractor: vm.protractor,
                    setSquare45: vm.setSquare45,
                    setSquare3060: vm.setSquare3060,
                    compass: vm.compass,
                    straightRuler: vm.straightRuler,
                    inkColor: vm.inkColor,
                    inkWidth: vm.strokeWeight.width,
                    onProtractorChanged: vm.updateProtractor,
                    onSetSquareChanged: vm.updateSetSquare,
                    onCompassChanged: vm.updateCompass,
                    onStraightRulerChanged: vm.updateStraightRuler,
                    onCompassArcCommitted: vm.commitCompassArc,
                  ),
                ),

              // Layer 7 (UI Overlay): Multi-Object Lasso Selection Overlay
              if (isCurrent && moving && vm.moveGuides != null) ...[
                if (vm.moveGuides?.x case final x?)
                  Positioned(
                    left: x - .65 * vm.handleScale,
                    top: 0,
                    bottom: 0,
                    width: 1.3 * vm.handleScale,
                    child: const IgnorePointer(
                      child: ColoredBox(color: Color(0xffeb43a3)),
                    ),
                  ),
                if (vm.moveGuides?.y case final y?)
                  Positioned(
                    top: y - .65 * vm.handleScale,
                    left: 0,
                    right: 0,
                    height: 1.3 * vm.handleScale,
                    child: const IgnorePointer(
                      child: ColoredBox(color: Color(0xffeb43a3)),
                    ),
                  ),
              ],
              if (isCurrent && vm.hasLassoSelection && moving)
                Positioned.fromRect(
                  rect: transform == null
                      ? vm.lassoSelectionBounds
                      : MatrixUtils.transformRect(
                          transform,
                          vm.lassoSelectionBounds,
                        ),
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(
                          color: const Color(0xff3b82f6),
                          width: 1.5 * vm.handleScale,
                        ),
                      ),
                    ),
                  ),
                ),
              if (isCurrent && vm.hasLassoSelection && !moving)
                Positioned.fill(
                  child: LassoOverlayWidget(
                    unit: vm.handleScale.clamp(.6, 2.0),
                    selectionBounds: vm.lassoSelectionBounds,
                    inset: 8,
                    limits: _limits(page, vm),
                    ink: page.ink,
                    initialRecolorValue: vm.inkColorValue,
                    onPreviewTransform: vm.previewLassoTransform,
                    onCommitTransform: vm.commitLassoTransform,
                    onRequestOcr: () => showOcrChoiceDialog(context, vm),
                    onCopy: vm.copySelection,
                    onCut: vm.cutSelection,
                    onDuplicate: vm.duplicateLassoSelection,
                    onSaveStamp: () => showStampsDrawerDialog(context, vm),
                    onRecolorPicked: vm.recolorLassoSelectionWith,
                    onDelete: vm.deleteLassoSelection,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  ResizeLimits _limits(NotePage page, NotebookViewModel vm) {
    var limits = const ResizeLimits();
    void include(Size size, Size min, Size max) {
      limits = limits.intersect(ResizeLimits.forSize(size, min, max));
    }

    for (final i in page.images) {
      if (vm.selectedLassoImageIds.contains(i.id)) {
        include(i.rect.size, const Size(12, 12), const Size(3200, 3200));
      }
    }
    for (final t in page.textBoxes) {
      if (vm.selectedLassoTextIds.contains(t.id)) {
        include(t.rect.size, const Size(8, 8), const Size(2200, 1800));
      }
    }
    for (final t in page.tables) {
      if (!vm.selectedLassoTableIds.contains(t.id)) continue;
      for (final w in t.columnWidths) {
        include(Size(w, 1), const Size(8, 0), const Size(2400, 6));
      }
      for (final h in t.rowHeights) {
        include(Size(1, h), const Size(0, 8), const Size(6, 1600));
      }
    }
    return limits;
  }
}
