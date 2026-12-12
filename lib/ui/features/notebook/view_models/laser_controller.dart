import 'dart:async';
import 'package:flutter/material.dart';

/// A transient beam in page coordinates. The whole path has one opacity.
class LaserBeam {
  LaserBeam._(this._tip, this.color) : path = Path()..moveTo(_tip.dx, _tip.dy);

  final Path path;
  final Color color;
  Offset _tip;
  Offset get tip => _tip;
  bool _dot = true;
  bool get isDot => _dot;
  double _opacity = 1;
  double get opacity => _opacity;
  int? _releasedTick;

  void _extend(Offset point) {
    path.lineTo(point.dx, point.dy);
    _tip = point;
    _dot = false;
  }
}

/// Repaint only the pointer layer while dragging and fading. Never write
/// laser paths into the notebook, undo history or exported page.
class LaserController extends ChangeNotifier {
  static const colors = {
    'Violet': 0xFFB500FF,
    'Blue': 0xFF4525FF,
    'Green': 0xFF00FF44,
    'Gold': 0xFFFFAB00,
    'Red': 0xFFFF102B,
  };

  static const _interval = Duration(milliseconds: 25);
  static const _fadeTicks = 56;
  final _beams = <LaserBeam>[];
  Iterable<LaserBeam> get beams => _beams;
  LaserBeam? _active;
  Timer? _timer;

  void start(Offset point, int color) {
    final beam = LaserBeam._(point, Color(color));
    _active = beam;
    _beams.add(beam);
    notifyListeners();
  }

  void extend(Offset point) {
    final beam = _active;
    if (beam == null || beam.tip == point) return;
    beam._extend(point);
    notifyListeners();
  }

  void release() {
    final beam = _active;
    if (beam == null) return;
    _active = null;
    final timer = _timer ??= Timer.periodic(_interval, _tick);
    beam._releasedTick = timer.tick;
  }

  void cancel() {
    if (_active == null) return;
    _beams.remove(_active);
    _active = null;
    notifyListeners();
  }

  void _tick(Timer timer) {
    for (final beam in _beams) {
      final released = beam._releasedTick;
      if (released == null) continue;
      final age = timer.tick - released;
      beam._opacity = (1 - age / _fadeTicks).clamp(0.0, 1.0);
    }
    _beams.removeWhere((beam) => beam.opacity == 0);
    if (_beams.every((beam) => beam == _active)) _stopTimer();
    notifyListeners();
  }

  void _stopTimer() {
    _timer?.cancel();
    _timer = null;
  }

  void clear() {
    _stopTimer();
    if (_beams.isEmpty) return;
    _active = null;
    _beams.clear();
    notifyListeners();
  }

  @override
  void dispose() {
    _stopTimer();
    super.dispose();
  }
}
