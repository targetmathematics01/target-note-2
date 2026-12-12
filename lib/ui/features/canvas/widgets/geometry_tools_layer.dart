import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../../domain/models/geometry_tool_models.dart';
import '../painters/geometry_instrument_painters.dart';
import 'compass_overlay.dart';

/// Interactive overlay for Protractor, 45° / 30°-60° Set Squares and Compass.
///
/// The compass has a dedicated pivot handle. Other instruments move by body drag.
/// Transparent regions pass pointer events through to the ink canvas below.
class GeometryToolsLayer extends StatefulWidget {
  const GeometryToolsLayer({
    super.key,
    required this.pageSize,
    required this.protractor,
    required this.setSquare45,
    required this.setSquare3060,
    required this.compass,
    this.straightRuler = const StraightRulerState(),
    required this.inkColor,
    required this.inkWidth,
    required this.onProtractorChanged,
    required this.onSetSquareChanged,
    required this.onCompassChanged,
    this.onStraightRulerChanged,
    required this.onCompassArcCommitted,
  });

  final Size pageSize;
  final ProtractorState protractor;
  final SetSquareState setSquare45;
  final SetSquareState setSquare3060;
  final CompassState compass;
  final StraightRulerState straightRuler;
  final Color inkColor;
  final double inkWidth;
  final ValueChanged<ProtractorState> onProtractorChanged;
  final ValueChanged<SetSquareState> onSetSquareChanged;
  final ValueChanged<CompassState> onCompassChanged;
  final ValueChanged<StraightRulerState>? onStraightRulerChanged;
  final void Function(
    Offset center,
    double radius,
    double startRad,
    double sweepRad,
  )
  onCompassArcCommitted;

  @override
  State<GeometryToolsLayer> createState() => _GeometryToolsLayerState();
}

class _GeometryToolsLayerState extends State<GeometryToolsLayer> {
  static const double _pxPerMm = 3.7795;

  // Live working copies during gestures (avoid lost deltas at 120–240 Hz).
  ProtractorState? _liveProtractor;
  SetSquareState? _live45;
  SetSquareState? _live3060;
  StraightRulerState? _liveRuler;

  // Gesture snapshots.
  Offset _focalStart = Offset.zero;
  ProtractorState? _protractorStart;
  SetSquareState? _squareStart;
  StraightRulerState? _rulerStart;
  String? _badge;

  ProtractorState get _protractor => _liveProtractor ?? widget.protractor;
  SetSquareState get _sq45 => _live45 ?? widget.setSquare45;
  SetSquareState get _sq3060 => _live3060 ?? widget.setSquare3060;
  StraightRulerState get _ruler => _liveRuler ?? widget.straightRuler;

  Offset _toLocal(Offset global) {
    final RenderObject? ro = context.findRenderObject();
    return ro is RenderBox ? ro.globalToLocal(global) : global;
  }

  static double _snapAngle(double rad) {
    final double deg = rad * 180.0 / math.pi;
    final double nearest = (deg / 15.0).roundToDouble() * 15.0;
    if ((deg - nearest).abs() < 1.6) {
      return nearest * math.pi / 180.0;
    }
    return rad;
  }

  static String _deg(double rad) {
    double d = (rad * 180.0 / math.pi) % 360.0;
    if (d < 0) {
      d += 360.0;
    }
    return '${d.toStringAsFixed(d.truncateToDouble() == d ? 0 : 1)}°';
  }

  // ------------------------------------------------------------------ emit
  void _emitProtractor(ProtractorState s) {
    setState(() => _liveProtractor = s);
    widget.onProtractorChanged(s);
  }

  void _emitSquare(SetSquareState s) {
    setState(() {
      if (s.variant == SetSquareVariant.deg45) {
        _live45 = s;
      } else {
        _live3060 = s;
      }
    });
    widget.onSetSquareChanged(s);
  }

  void _emitRuler(StraightRulerState s) {
    setState(() => _liveRuler = s);
    widget.onStraightRulerChanged?.call(s);
  }

  void _endGesture() {
    setState(() {
      _liveProtractor = null;
      _live45 = null;
      _live3060 = null;
      _liveRuler = null;
      _protractorStart = null;
      _squareStart = null;
      _rulerStart = null;
      _badge = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final List<Widget> children = <Widget>[];
    if (_ruler.visible) {
      children.addAll(_buildStraightRuler(_ruler));
    }
    if (_sq45.visible) {
      children.addAll(_buildSetSquare(_sq45));
    }
    if (_sq3060.visible) {
      children.addAll(_buildSetSquare(_sq3060));
    }
    if (_protractor.visible) {
      children.addAll(_buildProtractor(_protractor));
    }
    if (widget.compass.visible) {
      children.add(
        Positioned.fill(
          child: CompassOverlay(
            state: widget.compass,
            size: widget.pageSize,
            color: widget.inkColor,
            width: widget.inkWidth,
            onChanged: widget.onCompassChanged,
            onCommit: widget.onCompassArcCommitted,
          ),
        ),
      );
    }
    return SizedBox.fromSize(
      size: widget.pageSize,
      child: Stack(clipBehavior: Clip.none, children: children),
    );
  }

  // ----------------------------------------------------------- straight ruler
  List<Widget> _buildStraightRuler(StraightRulerState r) {
    final Offset u = Offset(math.cos(r.rotationRad), math.sin(r.rotationRad));
    final Offset rightEnd = r.center + u * (r.length * 0.5 + 24.0);
    final Offset leftEnd = r.center - u * (r.length * 0.5 + 24.0);
    final Offset rotPos =
        r.center + Offset(-u.dy, u.dx) * (r.thickness * 0.5 + 26.0);

    return <Widget>[
      Positioned.fill(
        child: GestureDetector(
          behavior: HitTestBehavior.deferToChild,
          onScaleStart: (ScaleStartDetails d) {
            _rulerStart = _ruler;
            _focalStart = _toLocal(d.focalPoint);
          },
          onScaleUpdate: (ScaleUpdateDetails d) {
            final StraightRulerState s0 = _rulerStart ?? _ruler;
            final Offset focal = _toLocal(d.focalPoint);
            final double rot = _snapAngle(s0.rotationRad + d.rotation);
            _badge = d.pointerCount > 1
                ? '${(s0.length * d.scale / _pxPerMm / 10).toStringAsFixed(1)} cm · ${_deg(rot)}'
                : null;
            _emitRuler(
              s0.copyWith(
                center: s0.center + (focal - _focalStart),
                length: s0.length * d.scale,
                rotationRad: rot,
              ),
            );
          },
          onScaleEnd: (_) => _endGesture(),
          child: CustomPaint(
            size: widget.pageSize,
            painter: StraightRulerPainter(r),
          ),
        ),
      ),
      _handle(
        at: rightEnd,
        icon: Icons.open_in_full_rounded,
        size: 30,
        tooltip: 'Resize Ruler Length',
        onMove: (Offset pt) {
          final StraightRulerState cur = _ruler;
          final double newLen = ((pt - cur.center).distance - 24.0) * 2.0;
          _badge =
              '${(newLen / _pxPerMm / 10).clamp(1.0, 99.0).toStringAsFixed(1)} cm';
          _emitRuler(cur.copyWith(length: newLen));
        },
      ),
      _handle(
        at: rotPos,
        icon: Icons.rotate_right_rounded,
        size: 30,
        tooltip: 'Rotate Ruler',
        onMove: (Offset pt) {
          final StraightRulerState cur = _ruler;
          final double rot = _snapAngle(
            math.atan2(pt.dy - cur.center.dy, pt.dx - cur.center.dx) -
                math.pi / 2,
          );
          _badge = _deg(rot);
          _emitRuler(cur.copyWith(rotationRad: rot));
        },
      ),
      _closeButton(
        at: leftEnd,
        onTap: () =>
            widget.onStraightRulerChanged?.call(r.copyWith(visible: false)),
      ),
      if (_badge != null && _liveRuler != null)
        _badgeWidget(at: r.center + const Offset(0, -44), text: _badge!),
    ];
  }

  // -------------------------------------------------------------- protractor
  List<Widget> _buildProtractor(ProtractorState p) {
    final Offset dir = Offset(math.cos(p.rotationRad), math.sin(p.rotationRad));
    final double resizeAngle = p.rotationRad - 3 * math.pi / 4;
    return <Widget>[
      Positioned.fill(
        child: GestureDetector(
          behavior: HitTestBehavior.deferToChild,
          onScaleStart: (ScaleStartDetails d) {
            _protractorStart = _protractor;
            _focalStart = _toLocal(d.focalPoint);
          },
          onScaleUpdate: (ScaleUpdateDetails d) {
            final ProtractorState s0 = _protractorStart ?? _protractor;
            final Offset focal = _toLocal(d.focalPoint);
            final double rot = _snapAngle(s0.rotationRad + d.rotation);
            _badge = d.pointerCount > 1
                ? 'r ${(s0.radius * d.scale / _pxPerMm / 10).toStringAsFixed(1)} cm · ${_deg(rot)}'
                : null;
            _emitProtractor(
              s0.copyWith(
                origin: s0.origin + (focal - _focalStart),
                radius: s0.radius * d.scale,
                rotationRad: rot,
              ),
            );
          },
          onScaleEnd: (_) => _endGesture(),
          child: CustomPaint(
            size: widget.pageSize,
            painter: ProtractorPainter(p),
          ),
        ),
      ),
      _handle(
        at: p.origin + dir * (p.radius + 30),
        icon: Icons.rotate_right_rounded,
        tooltip: 'Rotate',
        onMove: (Offset pt) {
          final double rot = _snapAngle(
            math.atan2(pt.dy - p.origin.dy, pt.dx - p.origin.dx),
          );
          _badge = _deg(rot);
          _emitProtractor(_protractor.copyWith(rotationRad: rot));
        },
      ),
      _handle(
        at:
            p.origin +
            Offset(math.cos(resizeAngle), math.sin(resizeAngle)) *
                (p.radius + 26),
        icon: Icons.open_in_full_rounded,
        tooltip: 'Resize',
        onMove: (Offset pt) {
          final double r = (pt - _protractor.origin).distance - 26;
          _badge =
              'r ${(r / _pxPerMm / 10).clamp(0.0, 99.0).toStringAsFixed(1)} cm';
          _emitProtractor(_protractor.copyWith(radius: r));
        },
      ),
      _handle(
        at: p.guideRayEndpoint,
        icon: Icons.straighten_rounded,
        color: const Color(0xFFE11D48),
        size: 30,
        tooltip: 'Measure angle',
        onMove: (Offset pt) {
          final ProtractorState cur = _protractor;
          final Offset rel = pt - cur.origin;
          final double c = math.cos(-cur.rotationRad);
          final double s = math.sin(-cur.rotationRad);
          final double lx = rel.dx * c - rel.dy * s;
          final double ly = rel.dx * s + rel.dy * c;
          double a = math.atan2(-ly, lx);
          if (a < 0) {
            a = lx >= 0 ? 0.0 : math.pi;
          }
          final double snapped =
              (a * 180 / math.pi).roundToDouble() * math.pi / 180;
          _emitProtractor(cur.copyWith(rayAngleRad: snapped));
        },
      ),
      _closeButton(
        at: p.origin - dir * (p.radius + 30),
        onTap: () => widget.onProtractorChanged(p.copyWith(visible: false)),
      ),
      _badgeWidget(
        at:
            p.guideRayEndpoint +
            Offset(
                  math.cos(p.rotationRad - p.rayAngleRad),
                  math.sin(p.rotationRad - p.rayAngleRad),
                ) *
                34,
        text: '${p.rayAngleDegrees.round()}°',
        color: const Color(0xFFE11D48),
      ),
      if (_badge != null && _liveProtractor != null)
        _badgeWidget(at: p.origin + const Offset(0, 44), text: _badge!),
    ];
  }

  // -------------------------------------------------------------- set square
  List<Widget> _buildSetSquare(SetSquareState sq) {
    final List<Offset> v = sq.worldVertices;
    final Offset ux = (v[1] - v[0]) / (v[1] - v[0]).distance;
    final Offset uy = (v[2] - v[0]) / (v[2] - v[0]).distance;
    final bool is45 = sq.variant == SetSquareVariant.deg45;
    SetSquareState current() => is45 ? _sq45 : _sq3060;
    final bool live = is45 ? _live45 != null : _live3060 != null;

    return <Widget>[
      Positioned.fill(
        child: GestureDetector(
          behavior: HitTestBehavior.deferToChild,
          onScaleStart: (ScaleStartDetails d) {
            _squareStart = current();
            _focalStart = _toLocal(d.focalPoint);
          },
          onScaleUpdate: (ScaleUpdateDetails d) {
            final SetSquareState s0 = _squareStart ?? current();
            final Offset focal = _toLocal(d.focalPoint);
            final double rot = _snapAngle(s0.rotationRad + d.rotation);
            _badge = d.pointerCount > 1
                ? '${(s0.baseLength * d.scale / _pxPerMm / 10).toStringAsFixed(1)} cm · ${_deg(rot)}'
                : null;
            _emitSquare(
              s0.copyWith(
                origin: s0.origin + (focal - _focalStart),
                baseLength: s0.baseLength * d.scale,
                rotationRad: rot,
              ),
            );
          },
          onScaleEnd: (_) => _endGesture(),
          child: CustomPaint(
            size: widget.pageSize,
            painter: SetSquarePainter(sq),
          ),
        ),
      ),
      _handle(
        at: v[1] + ux * 28,
        icon: Icons.open_in_full_rounded,
        tooltip: 'Resize',
        onMove: (Offset pt) {
          final SetSquareState cur = current();
          final List<Offset> cv = cur.worldVertices;
          final Offset cux = (cv[1] - cv[0]) / (cv[1] - cv[0]).distance;
          final Offset rel = pt - cv[0];
          final double len = rel.dx * cux.dx + rel.dy * cux.dy - 28;
          _badge =
              '${(len / _pxPerMm / 10).clamp(0.0, 99.0).toStringAsFixed(1)} cm';
          _emitSquare(cur.copyWith(baseLength: len));
        },
      ),
      _handle(
        at: v[2] + uy * 30,
        icon: Icons.rotate_right_rounded,
        tooltip: 'Rotate',
        onMove: (Offset pt) {
          final SetSquareState cur = current();
          final double rot = _snapAngle(
            math.atan2(pt.dy - cur.origin.dy, pt.dx - cur.origin.dx) +
                math.pi / 2,
          );
          _badge = _deg(rot);
          _emitSquare(cur.copyWith(rotationRad: rot));
        },
      ),
      _closeButton(
        at: v[0] - (ux + uy) / (ux + uy).distance * 28,
        onTap: () => widget.onSetSquareChanged(sq.copyWith(visible: false)),
      ),
      if (_badge != null && live) _badgeWidget(at: sq.centroid, text: _badge!),
    ];
  }

  // ------------------------------------------------------------------ widgets
  Widget _handle({
    required Offset at,
    required IconData icon,
    required void Function(Offset local) onMove,
    Color color = const Color(0xFF0F3D6E),
    double size = 34,
    String? tooltip,
  }) {
    return Positioned(
      left: at.dx - size / 2,
      top: at.dy - size / 2,
      width: size,
      height: size,
      child: Tooltip(
        message: tooltip ?? '',
        waitDuration: const Duration(milliseconds: 600),
        child: MouseRegion(
          cursor: SystemMouseCursors.grab,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanUpdate: (DragUpdateDetails d) =>
                onMove(_toLocal(d.globalPosition)),
            onPanEnd: (_) => _endGesture(),
            onPanCancel: () => _endGesture(),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                border: Border.all(color: color, width: 1.8),
                boxShadow: const <BoxShadow>[
                  BoxShadow(
                    color: Color(0x33000000),
                    blurRadius: 6,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: Icon(icon, size: size * 0.5, color: color),
            ),
          ),
        ),
      ),
    );
  }

  Widget _closeButton({required Offset at, required VoidCallback onTap}) {
    return Positioned(
      left: at.dx - 13,
      top: at.dy - 13,
      width: 26,
      height: 26,
      child: GestureDetector(
        onTap: onTap,
        child: const DecoratedBox(
          decoration: BoxDecoration(
            color: Color(0xFF334155),
            shape: BoxShape.circle,
          ),
          child: Icon(Icons.close_rounded, size: 16, color: Colors.white),
        ),
      ),
    );
  }

  Widget _badgeWidget({
    required Offset at,
    required String text,
    Color color = const Color(0xFF0F3D6E),
  }) {
    return Positioned(
      left: at.dx - 70,
      top: at.dy - 13,
      width: 140,
      height: 26,
      child: IgnorePointer(
        child: Center(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(13),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              child: Text(
                text,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
