import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../domain/models/note_models.dart';
import '../../notebook/view_models/notebook_view_model.dart';
import 'single_page_board.dart';

/// InteractiveViewer normally also applies wheel zoom and release inertia.
/// Only accept its direct drags and pinches. The canvas handles scroll/scale
/// signals and deliberate toolbar commands exactly once via [apply].
class _ViewportController extends TransformationController {
  _ViewportController(this.allowGesture);
  final bool Function() allowGesture;
  @override
  set value(Matrix4 next) {
    if (allowGesture()) super.value = next;
  }

  void apply(Matrix4 next) {
    super.value = next;
  }
}

class NotePageCanvas extends StatefulWidget {
  const NotePageCanvas({super.key, required this.viewModel});

  final NotebookViewModel viewModel;

  @override
  State<NotePageCanvas> createState() => _NotePageCanvasState();
}

class _NotePageCanvasState extends State<NotePageCanvas> {
  static const double _minZoom = 0.01;
  static const double _maxZoom = 4.0;
  static const double _canvasPad = 36.0;
  static const double _frameMargin = 8.0;

  late final _transformController = _ViewportController(_allowGesture);
  final _contacts = <int, PointerDeviceKind>{};
  final _trackpads = <int>{};
  bool _direct = false;

  bool _allowGesture() {
    final vm = widget.viewModel;
    if (!_direct || vm.isDrawing) return false;
    if (_trackpads.isNotEmpty) return _contacts.isEmpty;
    if (_contacts.isEmpty) return false;
    final pan = vm.activeTool == ActiveTool.pan || vm.isSpacePanPressed;
    if (_contacts.length == 1) return pan;
    return _contacts.values.every((kind) => kind == PointerDeviceKind.touch);
  }

  void _lift(PointerEvent e) {
    _contacts.remove(e.pointer);
    _trackpads.remove(e.pointer);
    widget.viewModel.canvasContact =
        _contacts.isNotEmpty || _trackpads.isNotEmpty;
  }

  Size _viewportSize = Size.zero;
  String? _lastPageId;
  Size? _lastPageSize;
  int _lastHandledZoomRevision = 0;
  bool _fitOnResize = true;

  @override
  void initState() {
    super.initState();
    _transformController.addListener(_onMatrixChanged);
  }

  @override
  void dispose() {
    widget.viewModel.canvasContact = false;
    _transformController.removeListener(_onMatrixChanged);
    _transformController.dispose();
    super.dispose();
  }

  double get _currentScale => Offset(
    _transformController.value.storage[0],
    _transformController.value.storage[1],
  ).distance.clamp(_minZoom, _maxZoom);

  void _onMatrixChanged() {
    final vm = widget.viewModel;
    vm.reportViewportZoom(_currentScale);
    if (vm.pageViewMode != PageViewMode.singlePage && vm.activeStroke == null) {
      final middle = _transformController
          .toScene(_viewportSize.center(Offset.zero))
          .dy;
      double y = _canvasPad;
      for (int i = 0; i < vm.document.pages.length; i++) {
        y += vm.document.pages[i].pageSize.height + 50;
        if (y >= middle || i == vm.document.pages.length - 1) {
          if (i != vm.currentPageIndex) vm.selectPage(i);
          break;
        }
      }
    }
    _rememberViewport(vm);
  }

  void _rememberViewport(NotebookViewModel vm) {
    if (!_viewportSize.isEmpty) {
      final center = _transformController.toScene(
        _viewportSize.center(Offset.zero),
      );
      vm.recordViewport(
        _currentScale,
        center - _pageOrigin(vm),
        fit: _fitOnResize && !_direct && !vm.zoomLocked,
      );
    }
  }

  Offset _pageOrigin(NotebookViewModel vm) {
    if (vm.pageViewMode == PageViewMode.singlePage) {
      return const Offset(_canvasPad, _canvasPad);
    }
    return Offset(
      (_contentLogicalSize(vm).width - vm.currentPage.pageSize.width) / 2,
      _canvasPad +
          22 +
          vm.document.pages
              .take(vm.currentPageIndex)
              .fold<double>(0, (sum, page) => sum + page.pageSize.height + 50),
    );
  }

  Size _contentLogicalSize(NotebookViewModel vm) {
    if (vm.pageViewMode == PageViewMode.singlePage) {
      final Size ps = vm.currentPage.pageSize;
      return Size(ps.width + _canvasPad * 2, ps.height + _canvasPad * 2);
    }
    double maxW = 0;
    double totalH = _canvasPad * 2;
    for (int i = 0; i < vm.document.pages.length; i++) {
      final Size ps = vm.document.pages[i].pageSize;
      maxW = math.max(maxW, ps.width);
      totalH += ps.height + (i > 0 ? 28.0 : 0.0) + 22.0;
    }
    return Size(maxW + _canvasPad * 2, totalH);
  }

  void _applyFitPage(NotebookViewModel vm) {
    if (_viewportSize.isEmpty) return;
    final saved = vm.takeViewport();
    if (saved != null) {
      _fitOnResize = false;
      final target =
          _viewportSize.center(Offset.zero) -
          (saved.center + _pageOrigin(vm)) * saved.scale;
      _transformController.apply(
        Matrix4.identity()
          ..translateByDouble(target.dx, target.dy, 0, 1)
          ..scaleByDouble(saved.scale, saved.scale, saved.scale, 1),
      );
      return;
    }
    // Re-centre a different sheet or a restored session at the locked scale.
    if (vm.zoomLocked) {
      _centerContentAtScale(vm, vm.zoomScale);
      return;
    }
    final single = vm.pageViewMode == PageViewMode.singlePage;
    final available = EdgeInsets.all(
      single ? _frameMargin : 24.0,
    ).deflateSize(_viewportSize);
    if (available.isEmpty) return;
    _fitOnResize = true;
    if (single) vm.adaptPaperToFrame(available);
    final ps = vm.currentPage.pageSize;
    final double sx = available.width / ps.width;
    final double sy = available.height / ps.height;
    final double scale = math.min(sx, sy).clamp(_minZoom, _maxZoom);
    _centerContentAtScale(vm, scale);
  }

  void _applyFitWidth(NotebookViewModel vm) {
    if (_viewportSize.isEmpty || vm.zoomLocked) return;
    final Size ps = vm.currentPage.pageSize;
    _fitOnResize = false;
    final double scale = (_viewportSize.width / ps.width).clamp(
      _minZoom,
      _maxZoom,
    );
    _centerContentAtScale(vm, scale, alignTop: true);
  }

  void _centerContentAtScale(
    NotebookViewModel vm,
    double scale, {
    bool alignTop = false,
  }) {
    final Size content = _contentLogicalSize(vm);
    final double tx = (_viewportSize.width - content.width * scale) * 0.5;
    final prior = vm.pageViewMode == PageViewMode.singlePage
        ? 0.0
        : vm.document.pages
                  .take(vm.currentPageIndex)
                  .fold<double>(0, (a, b) => a + b.pageSize.height + 50) +
              22;
    final double ty = prior > 0
        ? 12 - (prior + _canvasPad) * scale
        : alignTop
        ? -_canvasPad * scale
        : (_viewportSize.height - content.height * scale) * 0.5;
    final Matrix4 m = Matrix4.identity()
      ..translateByDouble(tx, ty, 0.0, 1.0)
      ..scaleByDouble(scale, scale, scale, 1.0);
    _transformController.apply(m);
  }

  void _zoomAroundFocalPoint(double targetScale, Offset viewportFocal) {
    if (widget.viewModel.zoomLocked) return;
    _fitOnResize = false;
    final double clamped = targetScale.clamp(_minZoom, _maxZoom);
    final Matrix4 cur = _transformController.value;
    final double oldScale = _currentScale;
    if ((clamped - oldScale).abs() < 0.001) return;

    final double curTx = cur.storage[12];
    final double curTy = cur.storage[13];
    // Keep scene point under viewportFocal stationary during zoom
    final double sceneX = (viewportFocal.dx - curTx) / oldScale;
    final double sceneY = (viewportFocal.dy - curTy) / oldScale;
    final double newTx = viewportFocal.dx - sceneX * clamped;
    final double newTy = viewportFocal.dy - sceneY * clamped;

    _transformController.apply(
      Matrix4.identity()
        ..translateByDouble(newTx, newTy, 0.0, 1.0)
        ..scaleByDouble(clamped, clamped, clamped, 1.0),
    );
  }

  void _panViewportBy(Offset screenDelta) {
    _fitOnResize = false;
    final Matrix4 cur = _transformController.value.clone();
    cur.storage[12] += screenDelta.dx;
    cur.storage[13] += screenDelta.dy;
    _transformController.apply(cur);
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (widget.viewModel.isDrawing || _contacts.isNotEmpty) return;
    if (event is PointerScaleEvent) {
      _zoomAroundFocalPoint(_currentScale * event.scale, event.localPosition);
      return;
    }
    if (event is PointerScrollEvent) {
      final Set<LogicalKeyboardKey> keys =
          HardwareKeyboard.instance.logicalKeysPressed;
      final bool zoomModifier =
          keys.contains(LogicalKeyboardKey.metaLeft) ||
          keys.contains(LogicalKeyboardKey.metaRight) ||
          keys.contains(LogicalKeyboardKey.controlLeft) ||
          keys.contains(LogicalKeyboardKey.controlRight);
      if (zoomModifier) {
        final double factor = math.exp(-event.scrollDelta.dy * 0.0022);
        _zoomAroundFocalPoint(_currentScale * factor, event.localPosition);
      } else {
        // Two-finger trackpad scroll / mouse wheel pans smoothly in any tool!
        _panViewportBy(-event.scrollDelta);
      }
    }
  }

  void _syncPendingZoomRequest(NotebookViewModel vm) {
    final ZoomRequest? req = vm.pendingZoomRequest;
    if (req == null || req.revision == _lastHandledZoomRevision) return;
    _lastHandledZoomRevision = req.revision;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || req.revision != _lastHandledZoomRevision) return;
      switch (req.type) {
        case ZoomActionType.fitPage:
          _applyFitPage(vm);
        case ZoomActionType.fitWidth:
          _applyFitWidth(vm);
        case ZoomActionType.setScale:
          final Offset center = Offset(
            _viewportSize.width * 0.5,
            _viewportSize.height * 0.5,
          );
          _zoomAroundFocalPoint(req.targetScale, center);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final NotebookViewModel vm = widget.viewModel;
    final bool isPanMode =
        vm.activeTool == ActiveTool.pan || vm.isSpacePanPressed;
    final Size contentSize = _contentLogicalSize(vm);

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final resized = _viewportSize != constraints.biggest;
        _viewportSize = constraints.biggest;
        if (_viewportSize.width > 80 && _viewportSize.height > 80) {
          // Fit a different paper format on navigation, but never move the
          // viewport when writing expands the current sheet.
          final page = vm.currentPage;
          final changedFormat =
              vm.pageViewMode == PageViewMode.singlePage &&
              page.id != _lastPageId &&
              (page.edgeToEdge || page.pageSize != _lastPageSize);
          final pending = vm.pendingZoomRequest?.revision ?? 0;
          final refit =
              resized &&
              _fitOnResize &&
              vm.pageViewMode == PageViewMode.singlePage &&
              !vm.isDrawing &&
              !vm.canvasContact;
          if ((_lastPageId == null || changedFormat || refit) &&
              pending == _lastHandledZoomRevision) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted &&
                  !vm.isDrawing &&
                  !vm.canvasContact &&
                  pending == (vm.pendingZoomRequest?.revision ?? 0) &&
                  page.id == vm.currentPage.id) {
                _applyFitPage(vm);
              }
            });
          }
          // Switching between equal fixed sheets leaves the matrix unchanged,
          // so the controller will not emit a viewport notification.
          if (_lastPageId != null &&
              _lastPageId != page.id &&
              !changedFormat &&
              !refit &&
              vm.pageViewMode == PageViewMode.singlePage &&
              pending == _lastHandledZoomRevision) {
            _rememberViewport(vm);
          }
          _lastPageId = page.id;
          _lastPageSize = page.pageSize;
        }
        _syncPendingZoomRequest(vm);

        return MouseRegion(
          cursor: isPanMode ? SystemMouseCursors.grab : MouseCursor.defer,
          child: Listener(
            onPointerDown: (e) {
              _contacts[e.pointer] = e.kind;
              vm.canvasContact = true;
            },
            onPointerUp: _lift,
            onPointerCancel: _lift,
            onPointerPanZoomStart: (e) {
              _trackpads.add(e.pointer);
              vm.canvasContact = true;
            },
            onPointerPanZoomEnd: _lift,
            onPointerSignal: _handlePointerSignal,
            child: ColoredBox(
              color: vm.darkMode
                  ? const Color(0xFF1E293B)
                  : const Color(0xFFCBD5E1),
              child: InteractiveViewer(
                transformationController: _transformController,
                constrained: false,
                onInteractionStart: (details) {
                  _direct = details.pointerCount > 0 || _trackpads.isNotEmpty;
                },
                onInteractionEnd: (_) => _direct = false,
                onInteractionUpdate: (details) {
                  if (_allowGesture() &&
                      (isPanMode || details.pointerCount > 1)) {
                    _fitOnResize = false;
                  }
                },
                // Palm contact and scroll signals must not move the paper
                // while the pen is writing. Two-finger touch cancels the stroke.
                panEnabled: isPanMode && !vm.isDrawing,
                scaleEnabled: !vm.zoomLocked && !vm.isDrawing,
                minScale: _minZoom,
                maxScale: _maxZoom,
                boundaryMargin: const EdgeInsets.all(1400),
                child: SizedBox(
                  width: contentSize.width,
                  height: contentSize.height,
                  child: Padding(
                    padding: const EdgeInsets.all(_canvasPad),
                    child: vm.pageViewMode == PageViewMode.singlePage
                        ? Center(
                            child: SinglePageBoard(
                              viewModel: vm,
                              page: vm.currentPage,
                              pageIndex: vm.currentPageIndex,
                              isCurrentPage: true,
                              onTouchPanDelta: _panViewportBy,
                            ),
                          )
                        : Column(
                            children: List<Widget>.generate(
                              vm.document.pages.length,
                              (int idx) {
                                final NotePage p = vm.document.pages[idx];
                                final bool active = idx == vm.currentPageIndex;
                                return Padding(
                                  padding: EdgeInsets.only(
                                    bottom: idx < vm.document.pages.length - 1
                                        ? 28.0
                                        : 0.0,
                                  ),
                                  child: Column(
                                    children: <Widget>[
                                      Padding(
                                        padding: const EdgeInsets.only(
                                          bottom: 6,
                                        ),
                                        child: Text(
                                          '${idx + 1}. ${p.title}',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: active
                                                ? FontWeight.w700
                                                : FontWeight.w500,
                                            color: active
                                                ? const Color(0xFF1D4ED8)
                                                : const Color(0xFF475569),
                                          ),
                                        ),
                                      ),
                                      SinglePageBoard(
                                        viewModel: vm,
                                        page: p,
                                        pageIndex: idx,
                                        isCurrentPage: active,
                                        onTouchPanDelta: _panViewportBy,
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
