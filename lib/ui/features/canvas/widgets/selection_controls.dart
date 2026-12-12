import 'dart:math' as math;
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import '../../../../domain/use_cases/resize.dart';

/// Page-space controls keep the toolbar upright and the hit boxes independent
/// of the selected object's clipping, size and rotation.
class SelectionControls extends StatefulWidget {
  const SelectionControls({
    super.key,
    required this.label,
    required this.bounds,
    required this.angle,
    required this.unit,
    required this.actions,
    required this.onResize,
    required this.onRotate,
    this.onBegin,
    this.onEnd,
  });

  final String label;
  final Rect bounds;
  final double angle, unit;
  final Widget actions;
  final VoidCallback? onBegin;
  final void Function(ResizeHandle handle, Offset delta) onResize;
  final ValueChanged<double> onRotate;
  final void Function(bool canceled)? onEnd;

  @override
  State<SelectionControls> createState() => _SelectionControlsState();
}

class _SelectionControlsState extends State<SelectionControls> {
  static const blue = Color(0xff2563eb);
  SelectionControls? _start;
  final _bar = GlobalKey();
  Offset? _placed, _lastPlacement;
  Offset _menuGrab = Offset.zero;
  bool _movingMenu = false;

  Widget _moveMenu() => Tooltip(
    message: 'Drag menu • Double-tap to reset',
    child: MouseRegion(
      cursor: SystemMouseCursors.move,
      child: GestureDetector(
        key: ValueKey('move-actions-${widget.label}'),
        behavior: HitTestBehavior.opaque,
        dragStartBehavior: DragStartBehavior.down,
        onPanStart: (d) {
          final render = _bar.currentContext!.findRenderObject()! as RenderBox;
          _lastPlacement = _placed;
          _menuGrab =
              _local(d.globalPosition) -
              _local(render.localToGlobal(Offset.zero));
          _movingMenu = true;
        },
        onPanUpdate: (d) =>
            setState(() => _placed = _local(d.globalPosition) - _menuGrab),
        onPanEnd: (_) => setState(() => _movingMenu = false),
        onPanCancel: () => setState(() {
          if (!_movingMenu) return;
          _movingMenu = false;
          _placed = _lastPlacement;
        }),
        onDoubleTap: () => setState(() => _placed = null),
        child: const SizedBox(
          width: 34,
          height: 40,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Color(0xff24344c),
              borderRadius: BorderRadius.all(Radius.circular(14)),
            ),
            child: Icon(
              Icons.drag_indicator_rounded,
              color: Color(0xffb9d5f6),
              size: 21,
            ),
          ),
        ),
      ),
    ),
  );

  Offset _down = Offset.zero;
  Offset _local(Offset p) =>
      (context.findRenderObject() as RenderBox).globalToLocal(p);

  void _end(bool canceled) {
    final initial = _start;
    if (initial == null) return;
    setState(() => _start = null);
    initial.onEnd?.call(canceled);
  }

  Widget _grip(ResizeHandle? h, Offset p, Size hit, double unit) {
    final corner = h?.corner ?? false;
    final cursor = h == null
        ? SystemMouseCursors.grab
        : [
            SystemMouseCursors.resizeLeftRight,
            SystemMouseCursors.resizeUpLeftDownRight,
            SystemMouseCursors.resizeUpDown,
            SystemMouseCursors.resizeUpRightDownLeft,
          ][((math.atan2(h.y, h.x) + widget.angle) * 4 / math.pi).round() % 4];
    final key = h?.name ?? 'rotate';
    final tip = h == null
        ? 'Rotate ${widget.label}'
        : h == ResizeHandle.bottomRight
        ? 'Resize ${widget.label}'
        : corner
        ? 'Resize proportionally'
        : h.x == 0
        ? 'Resize height'
        : 'Resize width';
    return Positioned.fromRect(
      key: ValueKey('grip-${widget.label}-$key'),
      rect: Rect.fromCenter(center: p, width: hit.width, height: hit.height),
      child: Listener(
        onPointerCancel: (_) => _end(true),
        child: MouseRegion(
          cursor: cursor,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            dragStartBehavior: DragStartBehavior.down,
            onPanStart: (d) {
              _down = _local(d.globalPosition);
              setState(() => _start = widget);
              widget.onBegin?.call();
            },
            onPanUpdate: (d) {
              final initial = _start;
              if (initial == null) return;
              final pointer = _local(d.globalPosition);
              if (h == null) {
                final c = initial.bounds.center;
                final delta = (pointer - c).direction - (_down - c).direction;
                initial.onRotate(math.atan2(math.sin(delta), math.cos(delta)));
              } else {
                initial.onResize(h, pointer - _down);
              }
            },
            onPanEnd: (_) => _end(false),
            onPanCancel: () => _end(true),
            child: Tooltip(
              message: tip,
              child: Center(
                child: Transform.rotate(
                  angle: h == null ? 0 : widget.angle,
                  child: Container(
                    width:
                        (h == null
                            ? 26
                            : corner
                            ? 14
                            : h.x == 0
                            ? 17
                            : 10) *
                        unit,
                    height:
                        (h == null
                            ? 26
                            : corner
                            ? 14
                            : h.y == 0
                            ? 17
                            : 10) *
                        unit,
                    decoration: BoxDecoration(
                      color: h == null ? blue : Colors.white,
                      borderRadius: BorderRadius.circular(
                        (h == null ? 14 : 5) * unit,
                      ),
                      border: Border.all(
                        color: h == null ? Colors.white : blue,
                        width: 2 * unit,
                      ),
                      boxShadow: const [
                        BoxShadow(color: Colors.black26, blurRadius: 3),
                      ],
                    ),
                    child: h == null
                        ? Icon(
                            Icons.rotate_right,
                            size: 16 * unit,
                            color: Colors.white,
                          )
                        : null,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final page = Offset.zero & constraints.biggest;
      final box = widget.bounds;
      final u = widget.unit;
      final a = widget.angle;
      // Spread grips out on very small selections so each remains reachable.
      final frame = Rect.fromCenter(
        center: box.center,
        width: math.max(box.width, 44 * u),
        height: math.max(box.height, 44 * u),
      );
      final points = {
        for (final h in ResizeHandle.values) h: h.handlePoint(frame, a),
      };
      final safe = page.deflate(15 * u);
      final hit = Size.square(math.min(32 * u, frame.shortestSide * .5));
      final grips = points.values
          .map(
            (p) => Rect.fromCenter(
              center: p,
              width: hit.width,
              height: hit.height,
            ),
          )
          .toList();
      final stems = [
        ResizeHandle.top,
        ResizeHandle.bottom,
        ResizeHandle.right,
        ResizeHandle.left,
      ];
      Offset knob(ResizeHandle h) => h.handlePoint(frame.inflate(38 * u), a);
      final side = stems.firstWhere(
        (h) => safe.contains(knob(h)),
        orElse: () => ResizeHandle.top,
      );
      final base = points[side]!;
      final pin = safe.contains(knob(side))
          ? knob(side)
          : Offset(
              box.center.dx,
              box.center.dy.clamp(
                18 * u,
                math.max(18 * u, page.height - 18 * u),
              ),
            );
      grips.add(Rect.fromCenter(center: pin, width: 34 * u, height: 34 * u));
      final stem = pin - base;
      return Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fromRect(
            rect: Rect.fromCenter(
              center: (pin + base) / 2,
              width: stem.distance,
              height: 2 * u,
            ),
            child: IgnorePointer(
              child: Transform.rotate(
                angle: stem.direction,
                child: const ColoredBox(color: blue),
              ),
            ),
          ),
          if (_start == null)
            Positioned.fill(
              child: CustomSingleChildLayout(
                delegate: _ActionsPosition(
                  grips,
                  box.center,
                  u,
                  _placed,
                  _movingMenu,
                ),
                child: FittedBox(
                  key: _bar,
                  fit: BoxFit.scaleDown,
                  child: KeyedSubtree(
                    key: ValueKey('actions-${widget.label}'),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _moveMenu(),
                        const SizedBox(width: 4),
                        widget.actions,
                      ],
                    ),
                  ),
                ),
              ),
            ),
          for (final entry in points.entries)
            _grip(entry.key, entry.value, hit, math.min(u, hit.width / 18)),
          _grip(null, pin, Size.square(34 * u), u),
        ],
      );
    },
  );
}

/// Choose a gap using the actual measured menu, including text scaling.
class _ActionsPosition extends SingleChildLayoutDelegate {
  _ActionsPosition(
    this.grips,
    this.center,
    this.unit,
    this.placed,
    this.moving,
  );
  final Offset? placed;
  final bool moving;
  final List<Rect> grips;
  final Offset center;
  final double unit;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen().deflate(EdgeInsets.all(6 * unit));

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final pad = 6.0 * unit;
    final x = (placed?.dx ?? center.dx - childSize.width / 2)
        .clamp(pad, math.max(pad, size.width - childSize.width - pad))
        .toDouble();
    final top = grips.map((r) => r.top).reduce(math.min);
    final bottom = grips.map((r) => r.bottom).reduce(math.max);
    final maxY = math.max(pad, size.height - childSize.height - pad);
    if (placed != null) {
      final y = placed!.dy.clamp(pad, maxY).toDouble();
      final requested = Offset(x, y);
      bool fits(Offset origin) =>
          !grips.any((g) => g.inflate(pad / 2).overlaps(origin & childSize));
      if (moving || fits(requested)) return requested;
      // Only adjust a manual position if a control would be hidden.
      final candidates =
          <Offset>[
            for (final g in grips) ...[
              Offset(x, g.top - childSize.height - pad),
              Offset(x, g.bottom + pad),
              Offset(g.left - childSize.width - pad, y),
              Offset(g.right + pad, y),
            ],
          ]..sort(
            (a, b) => (a - requested).distanceSquared.compareTo(
              (b - requested).distanceSquared,
            ),
          );
      for (final c in candidates) {
        if (c.dx >= pad &&
            c.dx + childSize.width <= size.width - pad &&
            c.dy >= pad &&
            c.dy <= maxY &&
            fits(c)) {
          return c;
        }
      }
    }
    final above = top - pad - childSize.height;
    final below = bottom + pad;
    if (above >= pad && above <= maxY) return Offset(x, above);
    if (below <= maxY && below >= pad) return Offset(x, below);
    // Large selections can occupy the entire sheet. Use an interior gap.
    for (final y in [
      pad,
      maxY,
      for (final r in grips) r.bottom + pad,
      for (final r in grips) r.top - pad - childSize.height,
    ]) {
      if (y < pad || y > maxY) continue;
      final menu = Offset(x, y) & childSize;
      if (!grips.any((r) => r.inflate(pad / 2).overlaps(menu))) {
        return menu.topLeft;
      }
    }
    return Offset(x, (grips.last.center.dy < size.height / 2) ? maxY : pad);
  }

  @override
  bool shouldRelayout(_ActionsPosition oldDelegate) => true;
}
