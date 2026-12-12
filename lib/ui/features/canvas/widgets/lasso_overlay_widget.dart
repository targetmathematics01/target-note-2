import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart' show DragStartBehavior;
import '../../../../domain/use_cases/resize.dart';
import 'selection_controls.dart';
import '../../../../domain/use_cases/lasso_engine.dart';
import '../../../../domain/models/paper_ink.dart';
import '../../notebook/widgets/recolor_popup.dart';

class LassoOverlayWidget extends StatefulWidget {
  const LassoOverlayWidget({
    super.key,
    this.unit = 1,
    this.inset = 0,
    this.limits = const ResizeLimits(),
    required this.selectionBounds,
    this.ink = PaperInk.original,
    required this.initialRecolorValue,
    required this.onPreviewTransform,
    required this.onCommitTransform,
    required this.onRequestOcr,
    required this.onCopy,
    required this.onCut,
    required this.onDuplicate,
    required this.onSaveStamp,
    required this.onRecolorPicked,
    required this.onDelete,
  });

  final Rect selectionBounds;
  final double unit, inset;
  final ResizeLimits limits;
  final PaperInk ink;
  final int initialRecolorValue;
  final ValueChanged<Matrix4?> onPreviewTransform;
  final ValueChanged<Matrix4> onCommitTransform;
  final VoidCallback onRequestOcr;
  final VoidCallback onCopy;
  final VoidCallback onCut;
  final VoidCallback onDuplicate;
  final VoidCallback onSaveStamp;
  final ValueChanged<int> onRecolorPicked;
  final VoidCallback onDelete;

  @override
  State<LassoOverlayWidget> createState() => _LassoOverlayWidgetState();
}

class _LassoOverlayWidgetState extends State<LassoOverlayWidget> {
  Matrix4? _preview;
  double _angle = 0;
  Offset _move = Offset.zero;

  void _show(Matrix4 matrix, {double angle = 0}) {
    setState(() {
      _preview = matrix;
      _angle = angle;
    });
    widget.onPreviewTransform(matrix);
  }

  void _finish(bool cancel) {
    final m = _preview;
    setState(() {
      _move = Offset.zero;
      _preview = null;
      _angle = 0;
    });
    if (cancel || m == null || m.isIdentity()) {
      widget.onPreviewTransform(null);
    } else {
      widget.onCommitTransform(m);
    }
  }

  @override
  Widget build(BuildContext context) {
    final base = widget.selectionBounds;
    if (base.isEmpty) return const SizedBox.shrink();
    final content = base.shortestSide > widget.inset * 2
        ? base.deflate(widget.inset)
        : base;
    final rect = _preview == null || _angle != 0
        ? base
        : MatrixUtils.transformRect(
            _preview!,
            content,
          ).inflate((base.width - content.width) / 2);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fromRect(
          rect: rect,
          child: Transform.rotate(
            angle: _angle,
            child: Listener(
              onPointerCancel: (_) => _finish(true),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                dragStartBehavior: DragStartBehavior.down,
                onPanStart: (_) => _move = Offset.zero,
                onPanUpdate: (d) {
                  _move += d.delta;
                  _show(LassoEngine.translationMatrix(_move));
                },
                onPanCancel: () => _finish(true),
                onPanEnd: (_) => _finish(_move.distance < .5),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: const Color(0x0d2563eb),
                    border: Border.all(
                      color: const Color(0xff2563eb),
                      width: 1.6 * widget.unit,
                    ),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: SelectionControls(
            label: 'Selection',
            bounds: rect,
            angle: _angle,
            unit: widget.unit,
            onRotate: (angle) => _show(
              LassoEngine.rotationMatrix(base.center, angle),
              angle: angle,
            ),
            onResize: (h, d) => _show(
              LassoEngine.resizeMatrix(
                initialBounds: content,
                handle: h,
                currentPointer: h.handlePoint(content) + d,
                limits: widget.limits,
              ),
            ),
            onEnd: _finish,
            actions: Material(
              elevation: 6,
              borderRadius: BorderRadius.circular(24),
              color: const Color(0xFF0F172A),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    TextButton.icon(
                      onPressed: widget.onRequestOcr,
                      style: TextButton.styleFrom(
                        foregroundColor: const Color(0xFF38BDF8),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        minimumSize: const Size(0, 32),
                      ),
                      icon: const Icon(Icons.auto_awesome, size: 16),
                      label: const Text(
                        'OCR (Math/Text)',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    _actionIcon(
                      Icons.content_copy,
                      'Copy (Cmd/Ctrl+C)',
                      widget.onCopy,
                    ),
                    _actionIcon(
                      Icons.content_cut,
                      'Cut (Cmd/Ctrl+X)',
                      widget.onCut,
                    ),
                    Builder(
                      builder: (BuildContext btnCtx) => IconButton(
                        tooltip: 'Recolor Selection...',
                        constraints: const BoxConstraints(
                          minWidth: 34,
                          minHeight: 32,
                        ),
                        padding: EdgeInsets.zero,
                        icon: const Icon(
                          Icons.palette_outlined,
                          size: 17,
                          color: Color(0xFFFBBF24),
                        ),
                        onPressed: () async {
                          final int? picked = await showRecolorPopup(
                            btnCtx,
                            initialColor: widget.initialRecolorValue,
                            ink: widget.ink,
                          );
                          if (picked != null) {
                            widget.onRecolorPicked(picked);
                          }
                        },
                      ),
                    ),
                    _actionIcon(
                      Icons.copy_rounded,
                      'Duplicate',
                      widget.onDuplicate,
                    ),
                    _actionIcon(
                      Icons.bookmark_add_outlined,
                      'Save as Reusable Stamp',
                      widget.onSaveStamp,
                      color: const Color(0xFF34D399),
                    ),
                    _actionIcon(
                      Icons.delete_outline,
                      'Delete',
                      widget.onDelete,
                      color: const Color(0xFFFB7185),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (_angle != 0)
          Positioned(
            left: base.center.dx - 30,
            top: base.center.dy - 12,
            child: IgnorePointer(
              child: ColoredBox(
                color: const Color(0xff0f172a),
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: Text(
                    '${(_angle * 180 / math.pi).toStringAsFixed(1)}°',
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _actionIcon(
    IconData icon,
    String tip,
    VoidCallback onTap, {
    Color color = Colors.white,
  }) {
    return IconButton(
      tooltip: tip,
      onPressed: onTap,
      constraints: const BoxConstraints(minWidth: 34, minHeight: 32),
      padding: EdgeInsets.zero,
      icon: Icon(icon, size: 17, color: color),
    );
  }
}
