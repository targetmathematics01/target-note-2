import 'dart:math' as math;
import 'dart:ui' as ui;
import '../../../../domain/models/note_models.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import '../../../../domain/use_cases/function_plotter.dart';
import '../view_models/notebook_view_model.dart';

const _solids = [
  'Cube',
  'Cuboid',
  'Triangular prism',
  'Pyramid',
  'Cylinder',
  'Cone',
  'Sphere',
  'Surface of revolution',
];
const _figures = [
  'Regular polygon',
  'Parallel & perpendicular',
  'Midpoint & bisector',
  'Angle bisector',
  'Tangent to a circle',
];
const _colors = [
  Color(0xff1d4ed8),
  Color(0xffdb4b2d),
  Color(0xff047857),
  Color(0xff7c3aed),
];
const _dark = Color(0xff172544);
typedef _Fn = double Function(double);

Future<void> showMathLab(
  BuildContext context,
  NotebookViewModel vm,
  String mode, {
  NoteImageElement? editing,
}) async {
  final graph = mode == 'graph', solid = mode == '3d';
  String shape = solid ? _solids.first : _figures.first;
  String expression = 'a*x^2+b*x+c\nx+1';
  double a = 1,
      b = 0,
      c = -2,
      probe = 1,
      lo = -1,
      hi = 2,
      angle = solid ? 32 : 0,
      tilt = 24,
      zoom = 1,
      sides = 5,
      cut = 0,
      xShift = 0,
      yShift = 0,
      opening = 60;
  bool tangent = false,
      normal = false,
      area = false,
      markers = true,
      section = false,
      flip = false;
  final saved = editing?.graph;
  if (saved != null && graph) {
    double number(String key, double fallback, double min, double max) {
      final n = saved[key];
      return n is num && n.isFinite ? n.clamp(min, max).toDouble() : fallback;
    }

    if (saved['expression'] is String &&
        (saved['expression'] as String).length <= 200) {
      expression = saved['expression'] as String;
    }
    a = number('a', a, -4, 4);
    b = number('b', b, -4, 4);
    c = number('c', c, -4, 4);
    probe = number('probe', probe, -5, 5);
    lo = number('lo', lo, -5, 5);
    hi = number('hi', hi, -5, 5);
    zoom = number('zoom', zoom, .5, 2);
    xShift = number('xShift', xShift, -4, 4);
    yShift = number('yShift', yShift, -4, 4);
    if (saved['tangent'] is bool) tangent = saved['tangent'] as bool;
    if (saved['normal'] is bool) normal = saved['normal'] as bool;
    if (saved['area'] is bool) area = saved['area'] as bool;
    if (saved['markers'] is bool) markers = saved['markers'] as bool;
    if (saved['flip'] is bool) flip = saved['flip'] as bool;
  }
  final page = vm.currentPage.id;
  bool busy = false;
  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) {
        final functions = <_Fn>[];
        final names = <String>[];
        String? error;
        if (graph) {
          try {
            for (final line
                in expression
                    .split(RegExp('[;\n]'))
                    .map((s) => s.trim())
                    .where((s) => s.isNotEmpty)) {
              if (names.length == 4) {
                throw const FormatException('Use up to four functions.');
              }
              final raw = line.replaceFirst(RegExp(r'^y\s*=\s*'), '');
              final expanded = raw.replaceAllMapped(
                RegExp(r'\b[abc]\b'),
                (m) =>
                    '(${({'a': a, 'b': b, 'c': c}[m[0]])!.toStringAsFixed(3)})',
              );
              final f = FunctionPlotter.compile(expanded);
              f(1.23);
              final dx = xShift, dy = yShift, sign = flip ? -1 : 1;
              functions.add((x) => sign * f(x - dx) + dy);
              names.add(raw);
            }
            if (functions.isEmpty) {
              throw const FormatException('Enter y as a function of x.');
            }
            if (area && lo >= hi) {
              throw const FormatException(
                'The upper bound must exceed the lower bound.',
              );
            }
          } catch (e) {
            error = '$e';
          }
        }
        final painter = _Diagram(
          mode: mode,
          shape: shape,
          angle: angle * math.pi / 180,
          tilt: tilt * math.pi / 180,
          zoom: zoom,
          sides: sides.round(),
          cut: section ? cut : null,
          opening: opening * math.pi / 180,
          flip: flip,
          dx: xShift,
          dy: yShift,
          functions: functions,
          probe: probe,
          tangent: tangent,
          normal: normal,
          area: area ? (lo, hi) : null,
          markers: markers,
          caption: graph
              ? 'a = ${fmt(a)}   b = ${fmt(b)}   c = ${fmt(c)}   Δx = ${fmt(xShift)}   Δy = ${fmt(yShift)}'
              : shape,
          names: names,
        );
        Widget slide(
          String key,
          double value,
          double min,
          double max,
          ValueChanged<double> change, {
          int steps = 80,
        }) => Row(
          children: [
            SizedBox(width: 64, child: Text(key)),
            Expanded(
              child: Slider(
                value: value,
                min: min,
                max: max,
                divisions: steps,
                onChanged: (n) => set(() => change(n)),
              ),
            ),
            SizedBox(
              width: 46,
              child: Text(fmt(value), textAlign: TextAlign.end),
            ),
          ],
        );
        Widget option(String name, bool value, ValueChanged<bool> change) =>
            FilterChip(
              label: Text(name),
              selected: value,
              onSelected: (v) => set(() => change(v)),
            );
        final preview = AspectRatio(
          aspectRatio: 1.5,
          child: GestureDetector(
            onPanUpdate: (e) {
              if (!solid) return;
              set(() {
                angle = ((angle + e.delta.dx + 180) % 360) - 180;
                tilt = (tilt - e.delta.dy).clamp(-85, 85);
              });
            },
            child: ClipRect(
              child: CustomPaint(painter: painter, size: Size.infinite),
            ),
          ),
        );
        final controls = Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (graph) ...[
              TextFormField(
                initialValue: expression,
                maxLines: 3,
                minLines: 2,
                maxLength: 200,
                decoration: const InputDecoration(
                  labelText: 'One function per line • radians',
                  hintText: 'a*x^2+b*x+c',
                ),
                onChanged: (s) => set(() => expression = s),
              ),
              if (error != null)
                Text(error, style: const TextStyle(color: Colors.red)),
              slide('a', a, -4, 4, (v) => a = v),
              slide('b', b, -4, 4, (v) => b = v),
              slide('c', c, -4, 4, (v) => c = v),
              Wrap(
                spacing: 6,
                children: [
                  option('Key points', markers, (v) => markers = v),
                  option('Tangent', tangent, (v) => tangent = v),
                  option('Normal', normal, (v) => normal = v),
                  option('Area', area, (v) => area = v),
                ],
              ),
              if (tangent || normal)
                slide('At x', probe, -5, 5, (v) => probe = v, steps: 100),
              if (area) ...[
                slide('From', lo, -5, 5, (v) => lo = v, steps: 100),
                slide('To', hi, -5, 5, (v) => hi = v, steps: 100),
              ],
              const Text(
                'Key points are numerical estimates. Lines and shaded area use the first curve.',
                style: TextStyle(fontSize: 12),
              ),
            ] else ...[
              DropdownButton<String>(
                isExpanded: true,
                value: shape,
                items: [
                  for (final name in (solid ? _solids : _figures))
                    DropdownMenuItem(value: name, child: Text(name)),
                ],
                onChanged: (s) => set(() => shape = s!),
              ),
              if (solid) ...[
                const Text('Drag the model to rotate.'),
                slide('Tilt', tilt, -85, 85, (v) => tilt = v, steps: 170),
                option('Cross-section', section, (v) => section = v),
                if (section)
                  slide('Height', cut, -.95, .95, (v) => cut = v, steps: 38),
                if (shape == 'Surface of revolution')
                  const Text(
                    'Revolve r = 0.4 + 0.6z² about the z-axis for −1 ≤ z ≤ 1.',
                  ),
              ],
              if (shape == 'Regular polygon')
                slide('Sides', sides, 3, 16, (v) => sides = v, steps: 13),
              if (shape == 'Angle bisector')
                slide(
                  'Angle',
                  opening,
                  10,
                  170,
                  (v) => opening = v,
                  steps: 160,
                ),
              slide('Rotate', angle, -180, 180, (v) => angle = v, steps: 360),
            ],
            if (!solid) ...[
              slide('Shift x', xShift, -4, 4, (v) => xShift = v),
              slide('Shift y', yShift, -4, 4, (v) => yShift = v),
              option('Reflect in x-axis', flip, (v) => flip = v),
            ],
            slide('Zoom', zoom, .5, 2, (v) => zoom = v, steps: 30),
          ],
        );
        return AlertDialog(
          insetPadding: const EdgeInsets.all(12),
          contentPadding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
          title: Text(
            graph
                ? 'Graph lab'
                : solid
                ? '3D solids'
                : 'Geometry',
          ),
          content: SizedBox(
            width: 900,
            height: 550,
            child: LayoutBuilder(
              builder: (context, box) {
                if (box.maxWidth >= 700) {
                  return Row(
                    children: [
                      Expanded(flex: 6, child: preview),
                      const SizedBox(width: 16),
                      Expanded(
                        flex: 4,
                        child: SingleChildScrollView(child: controls),
                      ),
                    ],
                  );
                }
                return Column(
                  children: [
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: box.maxHeight * .46,
                      ),
                      child: preview,
                    ),
                    Expanded(child: SingleChildScrollView(child: controls)),
                  ],
                );
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: error != null || busy
                  ? null
                  : () async {
                      set(() => busy = true);
                      try {
                        final recorder = ui.PictureRecorder();
                        painter.paint(Canvas(recorder), const Size(1500, 1000));
                        final picture = recorder.endRecording();
                        final image = await picture.toImage(1500, 1000);
                        picture.dispose();
                        final bytes = await image.toByteData(
                          format: ui.ImageByteFormat.png,
                        );
                        image.dispose();
                        if (bytes != null && ctx.mounted) {
                          final png = bytes.buffer.asUint8List();
                          final spec = graph
                              ? <String, dynamic>{
                                  'v': 1,
                                  'a': a,
                                  'b': b,
                                  'c': c,
                                  'probe': probe,
                                  'lo': lo,
                                  'hi': hi,
                                  'zoom': zoom,
                                  'xShift': xShift,
                                  'yShift': yShift,
                                  'tangent': tangent,
                                  'normal': normal,
                                  'area': area,
                                  'markers': markers,
                                  'flip': flip,
                                  'expression': expression,
                                }
                              : null;
                          if (vm.currentPage.id != page ||
                              !vm.allowLayer('Images')) {
                            throw StateError(
                              'Reopen the original page and unlock Images.',
                            );
                          }
                          if (editing != null) {
                            if (editing.locked ||
                                !vm.currentPage.images.contains(editing)) {
                              throw StateError(
                                'The diagram has changed. Open it again.',
                              );
                            }
                            vm.updateImage(
                              editing.copyWith(
                                imageBase64: base64Encode(png),
                                graph: spec,
                              ),
                              recordUndo: true,
                            );
                          } else {
                            await vm.insertImageBytes(png, graph: spec);
                          }
                        }
                        if (ctx.mounted) Navigator.pop(ctx);
                      } catch (e) {
                        vm.setStatus('Could not insert diagram. $e');
                        if (ctx.mounted) set(() => busy = false);
                      }
                    },
              child: Text(editing == null ? 'Insert image' : 'Update graph'),
            ),
          ],
        );
      },
    ),
  );
}

String fmt(double v) => v.abs() < .005
    ? '0'
    : v.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');

class _Diagram extends CustomPainter {
  _Diagram({
    required this.mode,
    required this.shape,
    required this.angle,
    required this.tilt,
    required this.zoom,
    required this.sides,
    required this.cut,
    required this.opening,
    required this.flip,
    required this.dx,
    required this.dy,
    required this.functions,
    required this.probe,
    required this.tangent,
    required this.normal,
    required this.area,
    required this.markers,
    required this.caption,
    required this.names,
  });
  final String mode, shape, caption;
  final double angle, tilt, zoom, opening, dx, dy, probe;
  final double? cut;
  final int sides;
  final bool flip, tangent, normal, markers;
  final (double, double)? area;
  final List<_Fn> functions;
  final List<String> names;
  late Canvas canvas;
  void label(String text, Offset at, [Color color = _dark, double size = 13]) {
    final t = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: size,
          fontWeight: FontWeight.w600,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: 570);
    t.paint(canvas, at);
    t.dispose();
  }

  void line(Offset p, Offset q, [Color color = _dark, double w = 1.7]) =>
      canvas.drawLine(
        p,
        q,
        Paint()
          ..color = color
          ..strokeWidth = w
          ..strokeCap = StrokeCap.round,
      );
  void point(Offset p, String name, [Color color = _dark]) {
    canvas.drawCircle(p, 4, Paint()..color = color);
    label(name, p + const Offset(6, -17), color, 12);
  }

  @override
  void paint(Canvas c, Size size) {
    canvas = c;
    c.save();
    c.scale(size.width / 600, size.height / 400);
    c.drawRect(
      const Rect.fromLTWH(0, 0, 600, 400),
      Paint()..color = Colors.white,
    );
    c.clipRect(const Rect.fromLTWH(0, 0, 600, 400));
    c.translate(300, 200);
    if (mode == 'graph') {
      graph();
    } else if (mode == '3d') {
      solid();
    } else {
      geometry();
    }
    c.drawRect(
      const Rect.fromLTWH(-300, 176, 600, 24),
      Paint()..color = const Color(0xf2ffffff),
    );
    label(caption, const Offset(-288, 178));
    c.restore();
  }

  void graph() {
    final unit = 32 * zoom;
    Offset pos(double x, double y) => Offset(x * unit, -y * unit);
    for (int i = -19; i <= 19; i++) {
      final ink = i == 0 ? _dark : const Color(0xffdce5f1);
      line(
        pos(i.toDouble(), -14),
        pos(i.toDouble(), 14),
        ink,
        i == 0 ? 1.5 : 1,
      );
      line(
        pos(-20, i.toDouble()),
        pos(20, i.toDouble()),
        ink,
        i == 0 ? 1.5 : 1,
      );
      if (i != 0 && (unit >= 28 || i.isEven)) {
        label('$i', pos(i.toDouble(), 0) + const Offset(-4, 3), _dark, 10);
        label('$i', pos(0, i.toDouble()) + const Offset(4, -7), _dark, 10);
      }
    }
    if (functions.isEmpty) return;
    final f = functions.first;
    bool valid(double y) => y.isFinite && y.abs() * unit < 450;
    if (area != null) {
      final (l, h) = area!;
      final step = (h - l) / 400;
      double sum = 0;
      bool finite = true;
      for (int j = 0; j < 400; j++) {
        final x = l + (j + .5) * step, y = f(x);
        if (!y.isFinite) {
          finite = false;
          continue;
        }
        sum += y.abs() * step;
        line(
          pos(x, 0),
          pos(x, y.clamp(-15, 15)),
          _colors[0].withValues(alpha: .13),
          step * unit + .4,
        );
      }
      if (finite) {
        label('Area ≈ ${fmt(sum)}', const Offset(145, 145), _colors[0]);
      }
    }
    final points = <Offset>[];
    final labels = <(Offset, String, Color)>[];
    void mark(double x, double y, Color color) {
      final p = pos(x, y);
      if (!p.isFinite ||
          p.dx.abs() > 292 ||
          p.dy.abs() > 170 ||
          points.length > 12 ||
          points.any((q) => (p - q).distance < 2)) {
        return;
      }
      points.add(p);
      labels.add((p, '(${fmt(x)}, ${fmt(y)})', color));
    }

    for (final (j, fn) in functions.indexed) {
      final color = _colors[j];
      double? prev, prev2;
      final step = 1 / unit;
      for (int i = -300; i <= 300; i++) {
        final x = i * step, y = fn(x);
        if (valid(y) &&
            prev != null &&
            valid(prev) &&
            (prev - y).abs() * unit < 110) {
          line(pos(x - step, prev), pos(x, y), color, 2.4);
          if (markers) {
            if (i == 0) mark(0, y, color);
            if (prev2 != null &&
                valid(prev2) &&
                (prev - prev2) * (y - prev) < 0) {
              mark(x - step, prev, color);
            }
            for (int k = -1; k < j; k++) {
              final last = prev - (k == -1 ? 0 : functions[k](x - step)),
                  now = y - (k == -1 ? 0 : functions[k](x));
              if (now * last <= 0 &&
                  last != now &&
                  last.isFinite &&
                  now.isFinite) {
                final z = x - step * now / (now - last);
                final val = fn(z);
                if ((val - (k == -1 ? 0 : functions[k](z))).abs() < .02) {
                  mark(z, val, color);
                }
              }
            }
          }
        }
        prev2 = prev;
        prev = y;
      }
    }
    final used = <Rect>[];
    for (final (pos, name, col) in labels) {
      canvas.drawCircle(pos, 3.5, Paint()..color = col);
      final width = 8 + name.length * 6.15;
      for (final offset in [
        const Offset(6, -24),
        Offset(-width - 6, -24),
        const Offset(6, 6),
        Offset(-width - 6, 6),
        const Offset(6, 24),
        Offset(-width - 6, -44),
      ]) {
        final rect = (pos + offset) & Size(width, 17);
        if (rect.left < -299 ||
            rect.right > 299 ||
            rect.top < -193 ||
            rect.bottom > 174 ||
            used.any((r) => r.overlaps(rect)) ||
            points.any(rect.contains)) {
          continue;
        }
        used.add(rect);
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, const Radius.circular(3)),
          Paint()..color = const Color(0xeeffffff),
        );
        label(name, rect.topLeft + const Offset(2, 0), col, 11);
        break;
      }
    }
    if (tangent || normal) {
      final y = f(probe), m = (f(probe + .0001) - f(probe - .0001)) / .0002;
      if (valid(y) && m.isFinite) {
        final q = pos(probe, y);
        final d = Offset(1, -m) / (math.sqrt(1 + m * m)) * 700;
        if (tangent) line(q - d, q + d, _colors[2], 2);
        if (normal) {
          final n = Offset(-d.dy, d.dx);
          line(q - n, q + n, _colors[3], 2);
        }
        point(q, 'm ≈ ${fmt(m)}');
      }
    }
    for (final (i, name) in names.indexed) {
      label(
        'y = ${flip ? '-' : ''}($name)',
        Offset(-288, -196 + i * 17.0),
        _colors[i],
      );
    }
  }

  void geometry() {
    canvas.save();
    canvas.translate(dx * 32, -dy * 32);
    canvas.rotate(-angle);
    canvas.scale(zoom, flip ? -zoom : zoom);
    const a = Offset(-134, 0), b = Offset(134, 0), o = Offset.zero;
    const blue = Color(0xff1d4ed8), red = Color(0xffc2410c);
    if (shape == 'Regular polygon') {
      final vertices = List.generate(
        sides,
        (i) => Offset.fromDirection(i * 2 * math.pi / sides - math.pi / 2, 144),
      );
      for (int i = 0; i < sides; i++) {
        line(vertices[i], vertices[(i + 1) % sides], blue, 2.6);
        line(o, vertices[i], const Color(0xff94a3b8), 1);
      }
    } else if (shape == 'Angle bisector') {
      line(o, const Offset(155, 0));
      line(o, Offset.fromDirection(-opening, 155));
      line(o, Offset.fromDirection(-opening / 2, 178), red, 2.6);
      canvas.drawArc(
        const Rect.fromLTRB(-50, -50, 50, 50),
        0,
        -opening,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..color = blue
          ..strokeWidth = 2,
      );
    } else if (shape == 'Tangent to a circle') {
      canvas.drawCircle(
        o,
        116,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.3
          ..color = blue,
      );
      line(o, const Offset(0, -116));
      line(const Offset(-155, -116), const Offset(155, -116), red, 2.5);
      line(const Offset(14, -116), const Offset(14, -102));
      line(const Offset(0, -102), const Offset(14, -102));
    } else {
      line(a, b, blue, 2.5);
      if (shape == 'Parallel & perpendicular') {
        line(a + const Offset(0, -90), b + const Offset(0, -90), blue, 2.5);
      }
      line(const Offset(0, -150), const Offset(0, 150), red, 2.5);
      for (final x in [-67.0, 67.0]) {
        line(Offset(x, -7), Offset(x, 7));
      }
      canvas.drawCircle(o, 4, Paint()..color = red);
    }
    canvas.restore();
    if (shape == 'Regular polygon') {
      label(
        'n = $sides   •   Interior angle = ${fmt(180 - 360 / sides)}°',
        const Offset(-285, -192),
      );
    }
    if (shape == 'Angle bisector') {
      label(
        'Each angle = ${fmt(opening * 90 / math.pi)}°',
        const Offset(-285, -192),
      );
    }
  }

  void solid() {
    Offset project(double x, double y, double z) {
      final u = x * math.cos(angle) - y * math.sin(angle),
          v = x * math.sin(angle) + y * math.cos(angle);
      return Offset(u, v * math.sin(tilt) - z * math.cos(tilt)) * 91 * zoom;
    }

    final round = _solids.indexOf(shape) >= 4;
    final count = round
        ? 64
        : shape == 'Triangular prism'
        ? 3
        : 4;
    List<Offset> ring(double z) {
      final radius = switch (shape) {
        'Cone' || 'Pyramid' => (1 - z) * .5,
        'Sphere' => math.sqrt(math.max(0, 1 - z * z)),
        'Surface of revolution' => .4 + .6 * z * z,
        _ => 1.0,
      };
      return List.generate(count, (i) {
        final t = i * 2 * math.pi / count + (count == 4 ? math.pi / 4 : 0);
        final r = radius * (count == 4 ? math.sqrt2 : 1.0);
        return project(
          math.cos(t) * r * (shape == 'Cuboid' ? 1.55 : 1),
          math.sin(t) * r,
          z,
        );
      });
    }

    final steps = round ? 16 : 1;
    var prev = ring(-1);
    for (int j = 0; j <= steps; j++) {
      final row = ring(-1 + 2 * j / steps);
      for (int i = 0; i < count; i++) {
        final rim = j == 0 || j == steps;
        line(
          row[i],
          row[(i + 1) % count],
          rim ? _dark : const Color(0xff80a7d3),
          rim ? 2 : 1,
        );
        if (!round || i % 4 == 0) {
          line(prev[i], row[i], _colors[0], round ? 1.15 : 2);
        }
      }
      prev = row;
    }
    if (cut != null) {
      final path = Path()..addPolygon(ring(cut!), true);
      canvas.drawPath(path, Paint()..color = const Color(0x77fb923c));
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.8
          ..color = _colors[1],
      );
      label('z = ${fmt(cut!)}', const Offset(-285, -190), _colors[1]);
    }
    for (final (i, v) in [
      project(.42, 0, 0),
      project(0, .42, 0),
      project(0, 0, .42),
    ].indexed) {
      const origin = Offset(223, 110);
      line(origin, origin + v, _colors[i], 2);
      label('xyz'[i], origin + v, _colors[i]);
    }
  }

  @override
  bool shouldRepaint(_Diagram old) => true;
}
