import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/note_models.dart';
import 'shape_builder.dart';

/// Each diagram is normal notebook ink, so it scales without rasterizing.
enum SpatialStamp {
  cone('Cone'),
  cuboid('Cuboid'),
  tetrahedron('Tetrahedron'),
  sphere('Sphere'),
  rectangularPyramid('Rectangular-based pyramid'),
  squarePyramid('Square-based pyramid'),
  hemisphere('Hemisphere'),
  cylinder('Cylinder'),
  cube('Cube'),
  triangularPrism('Triangular prism'),
  hexagonalPrism('Hexagonal prism'),
  frustum('Conical frustum'),
  axes('Axes', space: true),
  plane('Plane', space: true),
  normal('Plane and normal', space: true),
  intersection('Intersection of two planes', space: true),
  parallel('Parallel planes', space: true),
  perpendicular('Perpendicular planes', space: true),
  piercing('Line through a plane', space: true),
  vector('Position vector', space: true);

  const SpatialStamp(this.label, {this.space = false});
  final String label;
  final bool space;

  String get id => this == cylinder ? 'builtin_cyl' : 'builtin_3d_$name';

  NoteStampItem build({
    int color = 0xff1a3fa0,
    bool hiddenEdges = true,
    bool labels = true,
  }) {
    final d = _Diagram(color, hiddenEdges, labels);
    switch (this) {
      case cone:
        d.roundSolid(0);
      case frustum:
        d.roundSolid(.52);
      case cylinder:
        d.roundSolid(1);
      case sphere:
        d.ball(false);
      case hemisphere:
        d.ball(true);
      case cuboid:
        d.polyhedron(d.rectangle(222, 124), 114);
      case cube:
        d.polyhedron(d.rectangle(159, 159), 159);
      case tetrahedron:
        d.polyhedron(d.regular(3, 132), 132 * math.sqrt(2), pyramid: true);
      case squarePyramid:
        d.polyhedron(d.rectangle(168, 168), 186, pyramid: true);
      case rectangularPyramid:
        d.polyhedron(d.rectangle(236, 114), 155, pyramid: true);
      case triangularPrism:
        d.polyhedron(d.regular(3, 123), 137);
      case hexagonalPrism:
        d.polyhedron(d.regular(6, 110), 152);
      case axes:
        d.coordinates(false);
      case vector:
        d.coordinates(true);
      case plane:
        d.plane();
      case normal:
        d.planeNormal();
      case intersection:
        d.crossing(false);
      case perpendicular:
        d.crossing(true);
      case parallel:
        d.plane(center: const Offset(0, -51));
        d.plane(center: const Offset(0, 51), color: d.secondary);
      case piercing:
        d.pierce();
    }
    return NoteStampItem(
      id: id,
      name: '3D $label',
      strokes: d.strokes,
      textBoxes: d.text,
    );
  }
}

class _Diagram {
  _Diagram(this.ink, this.hiddenEdges, this.labels);
  final int ink;
  final bool hiddenEdges, labels;
  final strokes = <NoteStroke>[];
  final text = <NoteTextBox>[];
  static const o = Offset.zero;
  late final double hue = HSVColor.fromColor(Color(ink)).hue;
  late final int accent = hue < 35 || hue > 326 ? 0xff0284c7 : 0xffdc2626;
  late final int secondary = hue >= 170 && hue < 265 || accent == 0xff0284c7
      ? 0xff7c3aed
      : 0xff0284c7;

  NoteStroke _stroke({
    int? color,
    bool back = false,
    bool arrow = false,
    bool fill = false,
    double width = 3.2,
  }) => NoteStroke(
    id: 'edge_${strokes.length}',
    points: const [],
    colorValue: color ?? ink,
    strokeWidth: back ? 2.35 : width,
    shapeTag: 'polyline',
    lineStyle: back ? LinePatternStyle.dashed : LinePatternStyle.solid,
    arrowStyle: arrow ? LineArrowStyle.endArrow : LineArrowStyle.none,
    fillColorValue: fill ? ((color ?? ink) & 0xffffff) | 0x1e000000 : null,
  );

  void line(
    List<Offset> points, {
    int? color,
    bool back = false,
    bool arrow = false,
    bool fill = false,
    double width = 3.2,
  }) {
    if (back && !hiddenEdges) return;
    strokes.add(
      _stroke(
        color: color,
        back: back,
        arrow: arrow,
        fill: fill,
        width: width,
      ).copyWith(
        points: [for (final p in points) InkPoint(x: p.dx, y: p.dy)],
      ),
    );
  }

  void label(String name, Offset center, {int? color}) {
    if (!labels) return;
    text.add(
      NoteTextBox(
        id: 'label_${text.length}',
        rect: Rect.fromCenter(center: center, width: 58, height: 54),
        text: name,
        isLatexMath: true,
        fontSize: 25,
        textAlign: TextAlign.center,
        colorValue: color ?? ink,
      ),
    );
  }

  void arc(
    Offset center,
    double rx,
    double ry,
    double start,
    double sweep, {
    bool back = false,
  }) {
    if (back && !hiddenEdges) return;
    strokes.add(
      ShapeBuilder.withSegments(
        _stroke(back: back).copyWith(shapeTag: 'arc'),
        ShapeBuilder.ellipseArc(center, rx, ry, start, sweep),
      ),
    );
  }

  void ball(bool half) {
    arc(o, 112, 112, math.pi, half ? math.pi : 2 * math.pi);
    arc(o, 112, 31, math.pi, math.pi, back: true);
    arc(o, 112, 31, 0, math.pi);
  }

  void roundSolid(double ratio) {
    const rx = 98.0, ry = 28.0;
    final h = ratio == 0 ? 192.0 : 147.0;
    final top = Offset(0, -h);
    // The two silhouette generators touch the ellipses tangentially.
    final angle = -math.asin(ry * (1 - ratio) / h);
    arc(o, rx, ry, math.pi - angle, math.pi + 2 * angle, back: true);
    arc(o, rx, ry, angle, math.pi - 2 * angle);
    if (ratio > 0) arc(top, rx * ratio, ry * ratio, 0, 2 * math.pi);
    for (final side in [-1, 1]) {
      final base = Offset(side * rx * math.cos(angle), ry * math.sin(angle));
      line([base, top + base * ratio]);
    }
  }

  // Orthographic projection. The base vertices run counterclockwise in
  // model coordinates; a projected edge running right faces the viewer.
  Offset project(double x, double y) {
    const az = .52, elevation = .39;
    return Offset(
      x * math.cos(az) + y * math.sin(az),
      (x * math.sin(az) - y * math.cos(az)) * math.sin(elevation),
    );
  }

  List<Offset> rectangle(double w, double h) => [
    project(-w / 2, -h / 2),
    project(w / 2, -h / 2),
    project(w / 2, h / 2),
    project(-w / 2, h / 2),
  ];

  List<Offset> regular(int n, double radius) => [
    for (int i = 0; i < n; i++)
      project(
        radius * math.cos(2 * math.pi * i / n - 1.25),
        radius * math.sin(2 * math.pi * i / n - 1.25),
      ),
  ];

  void polyhedron(List<Offset> base, double height, {bool pyramid = false}) {
    final lift = Offset(0, -height * math.cos(.39));
    final n = base.length;
    bool front(int i) => base[i % n].dx < base[(i + 1) % n].dx;
    for (int i = 0; i < n; i++) {
      final a = base[i], b = base[(i + 1) % n];
      line([a, b], back: !front(i));
      line([a, pyramid ? lift : a + lift], back: !front(i) && !front(i - 1));
      if (!pyramid) line([a + lift, b + lift]);
    }
  }

  void plane({
    Offset center = o,
    Offset u = const Offset(114, 0),
    Offset v = const Offset(43, -43),
    int? color,
  }) {
    final start = center - u - v;
    line(
      [start, center + u - v, center + u + v, center - u + v, start],
      color: color,
      fill: true,
    );
  }

  void planeNormal() {
    plane();
    line([o, const Offset(0, -137)], arrow: true, color: accent, width: 4);
    line(
      [o, const Offset(17, 0), const Offset(17, -17), const Offset(0, -17)],
      color: accent,
      width: 2.6,
    );
    label('n', const Offset(21, -130), color: accent);
  }

  void crossing(bool perpendicular) {
    final u = perpendicular ? const Offset(107, 0) : const Offset(105, -17);
    plane(u: u, v: const Offset(44, -44));
    plane(
      u: u,
      v: perpendicular ? const Offset(0, 100) : const Offset(33, 96),
      color: secondary,
    );
    if (perpendicular) {
      line(
        [o, const Offset(20, -20), const Offset(20, -41), const Offset(0, -21)],
        color: accent,
        width: 2.8,
      );
    }
    line([-u * 1.36, u * 1.36], color: accent, width: 4.4);
  }

  void pierce() {
    plane();
    const v = Offset(64, -108);
    line([-v, -v * (43 / 108)], color: accent);
    line([-v * (43 / 108), o], color: accent, back: true);
    line([o, v], color: accent, arrow: true);
    line([o], color: accent, width: 10);
    label('P', const Offset(22, 10), color: accent);
  }

  void coordinates(bool vector) {
    const x = Offset(-109, 76), y = Offset(150, 0), z = Offset(0, -135);
    for (final end in [x, y, z]) {
      line([o, end], arrow: true);
    }
    label('x', x + const Offset(-17, 4));
    label('y', y + const Offset(17, 0));
    label('z', z + const Offset(0, -15));
    label('O', const Offset(-17, -14));
    if (vector) {
      final a = x * .5, b = y * .88, q = a + b, p = q + z * .9;
      line([a, q, b], back: true);
      line([q, p], back: true);
      line([o, p], color: accent, arrow: true, width: 4);
      label('P', p + const Offset(17, -7), color: accent);
    }
  }
}
