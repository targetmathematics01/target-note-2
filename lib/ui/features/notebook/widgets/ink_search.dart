import 'package:flutter/material.dart';

Future<List<List<Offset>>?> drawInkQuery(BuildContext context) {
  final lines = <List<Offset>>[];
  int? pointer;
  return showDialog<List<List<Offset>>>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) {
        return AlertDialog(
          scrollable: true,
          insetPadding: const EdgeInsets.all(12),
          title: const Text('Find similar handwriting'),
          content: SizedBox(
            width: 500,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Write a short word or symbol using the same stroke order. Up to 24 strokes.',
                ),
                const SizedBox(height: 14),
                Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: (p) {
                    if (pointer == null && lines.length < 24) {
                      pointer = p.pointer;
                      set(() => lines.add([p.localPosition]));
                    }
                  },
                  onPointerMove: (p) {
                    if (pointer == p.pointer) {
                      set(() => lines.last.add(p.localPosition));
                    }
                  },
                  onPointerCancel: (p) {
                    if (pointer == p.pointer) pointer = null;
                  },
                  onPointerUp: (p) {
                    if (pointer == p.pointer) pointer = null;
                  },
                  child: ClipRect(
                    child: ColoredBox(
                      color: Colors.white,
                      child: CustomPaint(
                        painter: _InkPainter(lines),
                        child: const SizedBox(
                          width: double.infinity,
                          height: 160,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: lines.isEmpty
                  ? null
                  : () {
                      pointer = null;
                      set(() => lines.removeLast());
                    },
              child: const Text('Undo'),
            ),
            FilledButton(
              onPressed: lines.isEmpty ? null : () => Navigator.pop(ctx, lines),
              child: const Text('Search ink'),
            ),
          ],
        );
      },
    ),
  );
}

class _InkPainter extends CustomPainter {
  const _InkPainter(this.lines);
  final List<List<Offset>> lines;
  @override
  void paint(Canvas c, Size size) {
    final pen = Paint()
      ..color = const Color(0xff1157ab)
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    for (final line in lines) {
      c.drawCircle(line.first, 1.5, pen);
      for (int i = 1; i < line.length; i++) {
        c.drawLine(line[i - 1], line[i], pen);
      }
    }
  }

  @override
  bool shouldRepaint(_InkPainter oldDelegate) => true;
}
