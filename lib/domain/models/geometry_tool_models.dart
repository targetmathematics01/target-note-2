import 'dart:math' as math;
import 'package:flutter/material.dart';

enum SetSquareVariant {
  deg45('45°-45°-90° Set Square'),
  deg3060('30°-60°-90° Set Square');

  const SetSquareVariant(this.label);
  final String label;
}

@immutable
class ProtractorState {
  const ProtractorState({
    this.visible = false,
    this.origin = const Offset(420, 440),
    this.radius = 190.0,
    this.rotationRad = 0.0,
    this.rayAngleRad = math.pi / 3, // 60°
  });

  final bool visible;
  final Offset origin; // Crosshair center on straight baseline
  final double radius; // Resizable: 100..440
  final double rotationRad;
  final double rayAngleRad; // 0..pi relative to baseline

  static const double minRadius = 100.0;
  static const double maxRadius = 440.0;

  double get rayAngleDegrees =>
      (rayAngleRad * 180.0 / math.pi).clamp(0.0, 180.0);
  double get rotationDegrees => (rotationRad * 180.0 / math.pi) % 360.0;

  ProtractorState copyWith({
    bool? visible,
    Offset? origin,
    double? radius,
    double? rotationRad,
    double? rayAngleRad,
  }) {
    return ProtractorState(
      visible: visible ?? this.visible,
      origin: origin ?? this.origin,
      radius: (radius ?? this.radius).clamp(minRadius, maxRadius),
      rotationRad: rotationRad ?? this.rotationRad,
      rayAngleRad: (rayAngleRad ?? this.rayAngleRad).clamp(0.0, math.pi),
    );
  }

  /// Straight baseline endpoints in canvas coordinates.
  (Offset, Offset) get baselineSegment {
    final Offset dir = Offset(math.cos(rotationRad), math.sin(rotationRad));
    return (origin - dir * radius, origin + dir * radius);
  }

  /// Guide ray endpoint in canvas coordinates (semi-circle sits on -Y local side).
  Offset get guideRayEndpoint {
    final double worldAngle = rotationRad - rayAngleRad;
    return origin +
        Offset(math.cos(worldAngle), math.sin(worldAngle)) * (radius + 14.0);
  }
}

@immutable
class SetSquareState {
  const SetSquareState({
    required this.variant,
    this.visible = false,
    this.origin = const Offset(220, 520),
    this.baseLength = 260.0,
    this.rotationRad = 0.0,
  });

  final SetSquareVariant variant;
  final bool visible;

  /// Right-angle vertex in page coordinates.
  final Offset origin;

  /// Horizontal leg length (resizable from 130 to 620 px).
  final double baseLength;
  final double rotationRad;

  static const double minBaseLength = 130.0;
  static const double maxBaseLength = 620.0;

  /// Vertical leg length based on exact triangle trigonometry:
  /// - 45°-45°-90°: vertical leg = baseLength (isosceles right triangle)
  /// - 30°-60°-90°: horizontal angle = 30°, vertical angle = 60° -> height = baseLength / sqrt(3)
  double get heightLength => variant == SetSquareVariant.deg45
      ? baseLength
      : baseLength / math.sqrt(3.0);

  double get rotationDegrees => (rotationRad * 180.0 / math.pi) % 360.0;

  SetSquareState copyWith({
    SetSquareVariant? variant,
    bool? visible,
    Offset? origin,
    double? baseLength,
    double? rotationRad,
  }) {
    return SetSquareState(
      variant: variant ?? this.variant,
      visible: visible ?? this.visible,
      origin: origin ?? this.origin,
      baseLength: (baseLength ?? this.baseLength).clamp(
        minBaseLength,
        maxBaseLength,
      ),
      rotationRad: rotationRad ?? this.rotationRad,
    );
  }

  /// Returns the 3 triangle vertices [A (90°), B (horizontal leg tip), C (vertical leg tip)]
  /// in canvas coordinates. Local +X is right, local -Y is up from the 90° corner.
  List<Offset> get worldVertices {
    final double cosA = math.cos(rotationRad);
    final double sinA = math.sin(rotationRad);
    final Offset xAxis = Offset(cosA, sinA);
    final Offset upAxis = Offset(
      sinA,
      -cosA,
    ); // local (0, -1) rotated by rotationRad

    final Offset a = origin;
    final Offset b = origin + xAxis * baseLength;
    final Offset c = origin + upAxis * heightLength;
    return <Offset>[a, b, c];
  }

  Offset get centroid {
    final List<Offset> v = worldVertices;
    return Offset(
      (v[0].dx + v[1].dx + v[2].dx) / 3.0,
      (v[0].dy + v[1].dy + v[2].dy) / 3.0,
    );
  }
}

@immutable
class CompassState {
  const CompassState({
    this.visible = false,
    this.pivot = const Offset(450, 520),
    this.radius = 150.0,
    this.armAngleRad = -math.pi / 6,
    this.activeArcStartRad,
    this.activeArcSweepRad = 0.0,
  });

  final bool visible;
  final Offset pivot;
  final double radius; // Resizable: 32..440
  final double armAngleRad;
  final double? activeArcStartRad;
  final double activeArcSweepRad;

  static const double minRadius = 32.0;
  static const double maxRadius = 440.0;

  Offset get pencilTip =>
      pivot + Offset(math.cos(armAngleRad), math.sin(armAngleRad)) * radius;

  double get radiusCm => radius / 37.795;

  CompassState copyWith({
    bool? visible,
    Offset? pivot,
    double? radius,
    double? armAngleRad,
    double? activeArcStartRad,
    bool clearActiveArc = false,
    double? activeArcSweepRad,
  }) {
    return CompassState(
      visible: visible ?? this.visible,
      pivot: pivot ?? this.pivot,
      radius: (radius ?? this.radius).clamp(minRadius, maxRadius),
      armAngleRad: armAngleRad ?? this.armAngleRad,
      activeArcStartRad: clearActiveArc
          ? null
          : (activeArcStartRad ?? this.activeArcStartRad),
      activeArcSweepRad: clearActiveArc
          ? 0.0
          : (activeArcSweepRad ?? this.activeArcSweepRad),
    );
  }
}

@immutable
class StraightRulerState {
  const StraightRulerState({
    this.visible = false,
    this.center = const Offset(450, 340),
    this.length = 480.0,
    this.thickness = 54.0,
    this.rotationRad = 0.0,
  });

  final bool visible;
  final Offset center;
  final double length; // Resizable: 180..820 px (~5..22 cm+)
  final double thickness;
  final double rotationRad;

  static const double minLength = 180.0;
  static const double maxLength = 820.0;

  double get rotationDegrees => (rotationRad * 180.0 / math.pi) % 360.0;

  StraightRulerState copyWith({
    bool? visible,
    Offset? center,
    double? length,
    double? thickness,
    double? rotationRad,
  }) {
    return StraightRulerState(
      visible: visible ?? this.visible,
      center: center ?? this.center,
      length: (length ?? this.length).clamp(minLength, maxLength),
      thickness: thickness ?? this.thickness,
      rotationRad: rotationRad ?? this.rotationRad,
    );
  }

  (Offset, Offset) get topEdge {
    final Offset u = Offset(math.cos(rotationRad), math.sin(rotationRad));
    final Offset n = Offset(-u.dy, u.dx) * (-thickness * 0.5);
    return (center - u * (length * 0.5) + n, center + u * (length * 0.5) + n);
  }

  (Offset, Offset) get bottomEdge {
    final Offset u = Offset(math.cos(rotationRad), math.sin(rotationRad));
    final Offset n = Offset(-u.dy, u.dx) * (thickness * 0.5);
    return (center - u * (length * 0.5) + n, center + u * (length * 0.5) + n);
  }
}

class GeometryEdgeSnapper {
  const GeometryEdgeSnapper._();

  /// Projects [point] onto the closest active Ruler, Set Square or Protractor edge
  /// if within [snapThreshold] pixels. Locks onto [lockedEdgeIndex] when provided.
  static ({Offset point, int? edgeId}) snapPoint(
    Offset point, {
    required ProtractorState protractor,
    required SetSquareState setSquare45,
    required SetSquareState setSquare3060,
    StraightRulerState straightRuler = const StraightRulerState(),
    double snapThreshold = 18.0,
    int? lockedEdgeId,
  }) {
    final List<(int, Offset, Offset, bool)> segments =
        <(int, Offset, Offset, bool)>[];

    if (straightRuler.visible) {
      final (Offset t0, Offset t1) = straightRuler.topEdge;
      final (Offset b0, Offset b1) = straightRuler.bottomEdge;
      segments.add((50, t0, t1, false));
      segments.add((51, b0, b1, false));
    }

    if (protractor.visible) {
      final (Offset p0, Offset p1) = protractor.baselineSegment;
      segments.add((100, p0, p1, false));
      segments.add((
        101,
        protractor.origin,
        protractor.guideRayEndpoint,
        false,
      ));
      // Circular rim of protractor (id = 102)
      segments.add((
        102,
        protractor.origin,
        Offset(protractor.radius, protractor.rotationRad),
        true,
      ));
    }

    if (setSquare45.visible) {
      final List<Offset> v = setSquare45.worldVertices;
      segments.add((200, v[0], v[1], false));
      segments.add((201, v[1], v[2], false));
      segments.add((202, v[2], v[0], false));
    }

    if (setSquare3060.visible) {
      final List<Offset> v = setSquare3060.worldVertices;
      segments.add((300, v[0], v[1], false));
      segments.add((301, v[1], v[2], false));
      segments.add((302, v[2], v[0], false));
    }

    if (segments.isEmpty) {
      return (point: point, edgeId: null);
    }

    if (lockedEdgeId != null) {
      for (final (int id, Offset a, Offset b, bool isArc) in segments) {
        if (id == lockedEdgeId) {
          final Offset projected = isArc
              ? _projectOntoProtractorArc(point, a, b.dx, b.dy)
              : _projectOntoSegment(point, a, b);
          if ((projected - point).distance <= snapThreshold * 2.8) {
            return (point: projected, edgeId: id);
          }
        }
      }
    }

    double bestDist = snapThreshold;
    Offset bestPoint = point;
    int? bestId;

    for (final (int id, Offset a, Offset b, bool isArc) in segments) {
      final Offset candidate = isArc
          ? _projectOntoProtractorArc(point, a, b.dx, b.dy)
          : _projectOntoSegment(point, a, b);
      final double dist = (candidate - point).distance;
      if (dist <= bestDist) {
        bestDist = dist;
        bestPoint = candidate;
        bestId = id;
      }
    }

    return (point: bestPoint, edgeId: bestId);
  }

  static Offset _projectOntoSegment(Offset p, Offset a, Offset b) {
    final Offset ab = b - a;
    final double lenSq = ab.dx * ab.dx + ab.dy * ab.dy;
    if (lenSq < 1e-6) {
      return a;
    }
    final double t = (((p.dx - a.dx) * ab.dx + (p.dy - a.dy) * ab.dy) / lenSq)
        .clamp(0.0, 1.0);
    return a + ab * t;
  }

  static Offset _projectOntoProtractorArc(
    Offset p,
    Offset center,
    double radius,
    double rotationRad,
  ) {
    final Offset rel = p - center;
    // Transform into protractor local space where semi-circle is y <= 0
    final double cosR = math.cos(-rotationRad);
    final double sinR = math.sin(-rotationRad);
    final double lx = rel.dx * cosR - rel.dy * sinR;
    final double ly = rel.dx * sinR + rel.dy * cosR;
    double localAngle = math.atan2(ly, lx);
    // Protractor arc spans [-pi, 0] in local space
    if (localAngle > 0) {
      localAngle = lx >= 0 ? 0.0 : -math.pi;
    }
    final double worldAngle = localAngle + rotationRad;
    return center + Offset(math.cos(worldAngle), math.sin(worldAngle)) * radius;
  }
}
