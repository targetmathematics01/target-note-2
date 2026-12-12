import 'dart:math' as math;
import 'dart:ui';

/// Factors are limited together, before changing any member of a selection.
class ResizeLimits {
  const ResizeLimits({
    this.lower = const Offset(.18, .18),
    this.upper = const Offset(6, 6),
  });
  final Offset lower;
  final Offset upper;

  factory ResizeLimits.forSize(Size size, Size min, Size max) {
    // An imported item outside our normal limits must not jump on first drag.
    double low(double s, double limit) => s <= 0 ? 1 : math.min(1, limit / s);
    double high(double s, double limit) => s <= 0 ? 1 : math.max(1, limit / s);
    return ResizeLimits(
      lower: Offset(low(size.width, min.width), low(size.height, min.height)),
      upper: Offset(high(size.width, max.width), high(size.height, max.height)),
    );
  }

  ResizeLimits intersect(ResizeLimits other) => ResizeLimits(
    lower: Offset(
      math.max(lower.dx, other.lower.dx),
      math.max(lower.dy, other.lower.dy),
    ),
    upper: Offset(
      math.min(upper.dx, other.upper.dx),
      math.min(upper.dy, other.upper.dy),
    ),
  );
}

Offset turnVector(Offset v, double angle) {
  if (angle == 0) return v;
  final c = math.cos(angle), s = math.sin(angle);
  return Offset(v.dx * c - v.dy * s, v.dx * s + v.dy * c);
}

enum ResizeHandle {
  topLeft(-1, -1),
  topRight(1, -1),
  bottomLeft(-1, 1),
  bottomRight(1, 1),
  left(-1, 0),
  right(1, 0),
  top(0, -1),
  bottom(0, 1);

  const ResizeHandle(this.x, this.y);
  final int x, y;
  bool get corner => x != 0 && y != 0;
  Offset _radius(Rect r) => Offset(x * r.width / 2, y * r.height / 2);
  Offset handlePoint(Rect r, [double rotation = 0]) =>
      r.center + turnVector(_radius(r), rotation);
  Offset anchorPoint(Rect r, [double rotation = 0]) =>
      r.center - turnVector(_radius(r), rotation);

  Offset factors(Rect start, Offset delta, ResizeLimits limits) {
    final span = _radius(start) * 2;
    final low = limits.lower, high = limits.upper;
    if (corner) {
      // Project the displacement onto the original diagonal. This is stable
      // for very wide, very tall, horizontal and vertical selections.
      if (span.distanceSquared < 1e-12) return const Offset(1, 1);
      final k =
          (1.0 +
                  (delta.dx * span.dx + delta.dy * span.dy) /
                      span.distanceSquared)
              .clamp(math.max(low.dx, low.dy), math.min(high.dx, high.dy))
              .toDouble();
      return Offset(k, k);
    }
    return Offset(
      span.dx.abs() < 1e-6
          ? 1
          : (1.0 + delta.dx / span.dx).clamp(low.dx, high.dx),
      span.dy.abs() < 1e-6
          ? 1
          : (1.0 + delta.dy / span.dy).clamp(low.dy, high.dy),
    );
  }

  /// Input is the total displacement in page space since pointer down.
  Rect resize(Rect start, Offset delta, double angle, ResizeLimits limits) {
    final scale = factors(start, turnVector(delta, -angle), limits);
    final width = start.width * scale.dx, height = start.height * scale.dy;
    final shift = Offset(
      x * (width - start.width) / 2,
      y * (height - start.height) / 2,
    );
    return Rect.fromCenter(
      center: start.center + turnVector(shift, angle),
      width: width,
      height: height,
    );
  }
}
