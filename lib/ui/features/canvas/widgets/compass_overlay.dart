import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import '../../../../domain/models/geometry_tool_models.dart';
import '../painters/geometry_instrument_painters.dart';

enum _Grip { needle, radius, pencil, body }

/// Keep motion local to the instrument. Publish its position and a single
/// undoable stroke on release, even if several events arrive in one frame.
class CompassOverlay extends StatefulWidget {
  const CompassOverlay({
    super.key,
    required this.state,
    required this.size,
    required this.color,
    required this.width,
    required this.onChanged,
    required this.onCommit,
  });
  final CompassState state;
  final Size size;
  final Color color;
  final double width;
  final ValueChanged<CompassState> onChanged;
  final void Function(Offset, double, double, double) onCommit;
  @override
  State<CompassOverlay> createState() => _CompassOverlayState();
}

class _CompassOverlayState extends State<CompassOverlay> {
  static const _turn = 2 * math.pi;
  static const _mm = 3.7795;
  int? _pointer;
  late _Grip _grip;
  late CompassState _start;
  late Offset _down;
  late Offset _lastPosition;
  Offset? _previousRay;
  double _sweep = 0;
  CompassState? _preview;
  int? _second;
  late double _pinchSpan;
  late double _pinchRadius;
  late Offset _secondPosition;
  bool _allowPinch = false;

  Offset _local(Offset global) =>
      (context.findRenderObject()! as RenderBox).globalToLocal(global);

  void _begin(PointerDownEvent event, _Grip grip) {
    if ((event.buttons & kPrimaryButton) == 0) return;
    final point = _local(event.position);
    if (_pointer != null) {
      if (_allowPinch &&
          _second == null &&
          event.kind == PointerDeviceKind.touch &&
          grip == _Grip.body &&
          _grip == _Grip.body &&
          _sweep == 0) {
        _second = event.pointer;
        _secondPosition = point;
        _pinchSpan = math.max(1, (point - _lastPosition).distance);
        _pinchRadius = _start.radius;
      }
      return;
    }
    _allowPinch = event.kind == PointerDeviceKind.touch;
    _pointer = event.pointer;
    _grip = grip;
    _start = widget.state.copyWith(clearActiveArc: true);
    _down = _lastPosition = point;
    _previousRay = point - _start.pivot;
    _sweep = 0;
  }

  void _move(PointerEvent e) {
    if (e.pointer != _pointer && e.pointer != _second) return;
    final pt = _local(e.position);
    if (e.pointer == _second) {
      _secondPosition = pt;
    } else {
      _lastPosition = pt;
    }
    if (_second != null) {
      final scale = (_lastPosition - _secondPosition).distance / _pinchSpan;
      setState(() => _preview = _start.copyWith(radius: _pinchRadius * scale));
      return;
    }

    final delta = pt - _down;
    final pivot = _start.pivot;
    switch (_grip) {
      case _Grip.needle:
        final moved = pivot + delta;
        setState(
          () => _preview = _start.copyWith(
            pivot: Offset(
              moved.dx.clamp(14, widget.size.width - 14),
              moved.dy.clamp(14, widget.size.height - 14),
            ),
          ),
        );
      case _Grip.radius:
        // Project displacement onto the original arm. Sideways hand motion
        // cannot rotate the compass or feed back into the next sample.
        final unit = Offset.fromDirection(_start.armAngleRad);
        final distance = delta.dx * unit.dx + delta.dy * unit.dy;
        final radius = _start.radius + (distance / _mm).round() * _mm;
        setState(() => _preview = _start.copyWith(radius: radius));
      case _Grip.body:
      case _Grip.pencil:
        final ray = pt - pivot;
        final last = _previousRay;
        // The direction is undefined at the needle. Resume from a new
        // reference outside the dead zone instead of jumping half a turn.
        _previousRay = ray.distance < 12 ? null : ray;
        if (_previousRay == null || last == null) return;
        final dot = last.dx * ray.dx + last.dy * ray.dy;
        final cross = last.dx * ray.dy - last.dy * ray.dx;
        if (dot < 0 && cross.abs() < 10 * (ray - last).distance) return;
        _sweep += math.atan2(cross, dot);
        final sweep = _sweep.clamp(-_turn, _turn);
        setState(
          () => _preview = _start.copyWith(
            armAngleRad: _start.armAngleRad + sweep,
            activeArcStartRad: _start.armAngleRad,
            activeArcSweepRad: sweep,
          ),
        );
    }
  }

  void _finish(PointerEvent e) {
    if (e.pointer != _pointer && e.pointer != _second) return;
    final result = _preview;
    _pointer = _second = null;
    setState(() => _preview = null);
    if (e is PointerCancelEvent || result == null) return;
    final sweep = result.activeArcSweepRad;
    final full = sweep.abs() >= _turn - .035;
    widget.onChanged(
      result.copyWith(
        armAngleRad: full ? _start.armAngleRad : result.armAngleRad,
        clearActiveArc: true,
      ),
    );
    if (result.activeArcStartRad != null &&
        sweep.abs() * result.radius >= .75) {
      widget.onCommit(_start.pivot, _start.radius, _start.armAngleRad, sweep);
    }
  }

  Widget _capture(_Grip grip, Widget child) {
    // Claim this pointer on contact, before the canvas zoom/pan recognizer.
    // Empty space is deliberately left available to normal pen strokes.
    return RawGestureDetector(
      behavior: HitTestBehavior.deferToChild,
      gestures: {
        EagerGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
              EagerGestureRecognizer.new,
              (_) {},
            ),
      },
      child: Listener(
        behavior: grip == _Grip.body
            ? HitTestBehavior.deferToChild
            : HitTestBehavior.opaque,
        onPointerPanZoomStart: (e) {
          if (_pointer != null) return;
          _pointer = e.pointer;
          _grip = grip;
          _allowPinch = false;
          _start = widget.state.copyWith(clearActiveArc: true);
        },
        onPointerPanZoomUpdate: (e) {
          if (e.pointer != _pointer) return;
          setState(
            () => _preview = _start.copyWith(
              radius: _start.radius * e.scale,
              armAngleRad: _start.armAngleRad + e.rotation,
            ),
          );
        },
        onPointerPanZoomEnd: _finish,
        onPointerDown: (e) => _begin(e, grip),
        onPointerMove: _move,
        onPointerUp: _finish,
        onPointerCancel: _finish,
        child: child,
      ),
    );
  }

  Widget _handle(
    _Grip grip,
    Offset at,
    double diameter,
    String label,
    IconData icon, {
    Color? color,
    double rotation = 0,
  }) {
    final fill = color ?? const Color(0xff184574);
    return Positioned(
      left: at.dx - diameter / 2,
      top: at.dy - diameter / 2,
      width: diameter,
      height: diameter,
      child: Tooltip(
        message: label,
        child: MouseRegion(
          cursor: SystemMouseCursors.grab,
          child: _capture(
            grip,
            DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: fill,
                border: Border.all(color: Colors.white, width: 1.6),
                boxShadow: const [
                  BoxShadow(color: Colors.black38, blurRadius: 4),
                ],
              ),
              child: Transform.rotate(
                angle: rotation,
                child: Icon(
                  icon,
                  size: diameter * .58,
                  color: fill.computeLuminance() > .4
                      ? const Color(0xff0f172a)
                      : Colors.white,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = _preview ?? widget.state;
    final direction = Offset.fromDirection(c.armAngleRad);
    final tip = c.pencilTip;
    final center = c.pivot;
    final controlY = center.dy - c.radius - 80;
    final badge = 'r = ${c.radiusCm.toStringAsFixed(1)} cm';
    final angle = (c.activeArcSweepRad.abs() * 180 / math.pi).round();
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: _capture(
            _Grip.body,
            CustomPaint(
              painter: CompassPainter(
                state: c,
                inkColor: widget.color,
                inkWidth: widget.width,
              ),
            ),
          ),
        ),
        Positioned(
          left: (center.dx - 110).clamp(
            0,
            math.max(0, widget.size.width - 220),
          ),
          top: center.dy >= 100
              ? math.max(8, controlY)
              : math.min(widget.size.height - 48, center.dy + c.radius + 52),
          child: Material(
            color: const Color(0xff12365a),
            borderRadius: BorderRadius.circular(24),
            elevation: 3,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 124,
                  child: Text(
                    angle == 0 ? badge : '$badge  ·  $angle°',
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Draw full circle',
                  icon: const Icon(
                    Icons.circle_outlined,
                    color: Color(0xff8be9ff),
                  ),
                  onPressed: () {
                    if (_pointer == null) {
                      widget.onCommit(c.pivot, c.radius, c.armAngleRad, _turn);
                    }
                  },
                ),
                IconButton(
                  tooltip: 'Close compass',
                  icon: const Icon(Icons.close, color: Colors.white),
                  onPressed: () => widget.onChanged(
                    c.copyWith(visible: false, clearActiveArc: true),
                  ),
                ),
              ],
            ),
          ),
        ),
        _handle(_Grip.needle, center, 28, 'Move needle', Icons.gps_fixed),
        _handle(
          _Grip.radius,
          tip + direction * 40,
          32,
          'Set radius',
          Icons.swap_horiz_rounded,
          rotation: c.armAngleRad,
        ),
        _handle(
          _Grip.pencil,
          tip,
          34,
          'Draw arc',
          Icons.edit_rounded,
          color: widget.color,
        ),
      ],
    );
  }
}
