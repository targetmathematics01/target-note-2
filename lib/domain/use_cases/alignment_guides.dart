import 'dart:ui';

/// Cache visible targets for the duration of a drag. Pointer motion is always
/// measured from the original object, so leaving a guide releases it smoothly.
class AlignmentGuides {
  AlignmentGuides(this.original, Size page, Iterable<Rect> objects) {
    for (final r in [Offset.zero & page, ...objects]) {
      _x.addAll([r.left, r.center.dx, r.right]);
      _y.addAll([r.top, r.center.dy, r.bottom]);
    }
  }
  final Rect original;
  final _x = <double>{}, _y = <double>{};

  ({Offset delta, double? x, double? y}) align(Offset delta, double tolerance) {
    (double, double?) best(List<double> moving, Set<double> targets) {
      double correction = 0;
      double? line;
      for (final target in targets) {
        for (final point in moving) {
          final d = target - point;
          if (d.abs() <= tolerance &&
              (line == null || d.abs() < correction.abs())) {
            correction = d;
            line = target;
          }
        }
      }
      return (correction, line);
    }

    final r = original.shift(delta);
    final x = best([r.center.dx, r.left, r.right], _x);
    final y = best([r.center.dy, r.top, r.bottom], _y);
    return (delta: delta + Offset(x.$1, y.$1), x: x.$2, y: y.$2);
  }
}
