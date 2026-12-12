import 'package:flutter/material.dart';
import '../view_models/notebook_view_model.dart';

enum _FileAction {
  save('Save'),
  create('New Notebook'),
  open('Open Notebook');

  const _FileAction(this.label);
  final String label;
}

/// The fixed slots remain in place during autosave and while the picker is open.
class FileShortcuts extends StatefulWidget {
  const FileShortcuts(this.vm, {super.key, this.compact = false});
  final NotebookViewModel vm;
  final bool compact;

  @override
  State<FileShortcuts> createState() => _FileShortcutsState();
}

class _FileShortcutsState extends State<FileShortcuts> {
  bool busy = false;

  Future<void> run(_FileAction action) async {
    final vm = widget.vm;
    if (busy || vm.isBusy || vm.isDrawing) return;
    setState(() => busy = true);
    try {
      if (vm.splineCount >= 2) vm.finishSpline();
      switch (action) {
        case _FileAction.save:
          await vm.saveNow();
        case _FileAction.create:
          await vm.createNewNotebook();
        case _FileAction.open:
          await vm.openNotebookFile();
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final side = widget.compact ? 21.0 : 24.0;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final action in _FileAction.values)
          SizedBox(
            width: widget.compact ? 34 : 40,
            height: 40,
            child: IconButton(
              tooltip: action.label,
              padding: EdgeInsets.zero,
              onPressed: busy ? null : () => run(action),
              icon: CustomPaint(
                size: Size.square(side),
                painter: _FileIcon(action),
              ),
            ),
          ),
      ],
    );
  }
}

class _FileIcon extends CustomPainter {
  const _FileIcon(this.action);
  final _FileAction action;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    void draw(Path path, Color fill, Color edge) {
      canvas.drawPath(path, Paint()..color = fill);
      canvas.drawPath(
        path,
        Paint()
          ..color = edge
          ..strokeJoin = StrokeJoin.round
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
    }

    const indigo = Color(0xff1455b0), slate = Color(0xff686e7b);
    switch (action) {
      case _FileAction.save:
        draw(
          Path()
            ..moveTo(2, 1.5)
            ..lineTo(19, 1.5)
            ..lineTo(22.5, 5)
            ..lineTo(22.5, 22.5)
            ..lineTo(1.5, 22.5)
            ..lineTo(1.5, 1.5)
            ..close(),
          const Color(0xff5ba5ff),
          indigo,
        );
        for (final y in [1.5, 16.5]) {
          draw(
            Path()..addRect(Rect.fromLTWH(5.5, y, 13, 6)),
            const Color(0xffe8eefc),
            indigo,
          );
        }
      case _FileAction.create:
        final sheet = Path()
          ..moveTo(4, 1.5)
          ..lineTo(14, 1.5)
          ..lineTo(20.5, 8)
          ..lineTo(20.5, 22.5)
          ..lineTo(4, 22.5)
          ..close();
        draw(sheet, const Color(0xffedf0f5), slate);
        draw(
          Path()
            ..moveTo(14, 1.5)
            ..lineTo(14, 8)
            ..lineTo(20.5, 8)
            ..close(),
          Colors.white,
          slate,
        );
      case _FileAction.open:
        draw(
          Path()
            ..moveTo(2, 7)
            ..lineTo(9, 7)
            ..lineTo(10.5, 9)
            ..lineTo(22, 9)
            ..lineTo(22, 20.5)
            ..lineTo(2, 20.5)
            ..close(),
          const Color(0xfff6f7fa),
          slate,
        );
        draw(
          Path()
            ..moveTo(1, 12)
            ..lineTo(23, 12)
            ..lineTo(21, 21.5)
            ..lineTo(3, 21.5)
            ..close(),
          const Color(0xffe6c89f),
          const Color(0xff917452),
        );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FileIcon old) => old.action != action;
}
