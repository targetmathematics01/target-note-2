import 'dart:math' as math;
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';

import '../toolbar_tool.dart';
import '../view_models/notebook_view_model.dart';

Future<void> showCustomizeToolbar(
  BuildContext context,
  NotebookViewModel vm,
) async {
  final tools = await showDialog<List<ToolbarTool>>(
    context: context,
    barrierColor: Colors.black26,
    builder: (_) => _ToolbarEditor(vm.toolbarTools),
  );
  if (tools != null && context.mounted) vm.setToolbarTools(tools);
}

class _ToolbarEditor extends StatefulWidget {
  const _ToolbarEditor(this.tools);
  final List<ToolbarTool> tools;
  @override
  State<_ToolbarEditor> createState() => _ToolbarEditorState();
}

class _ToolbarEditorState extends State<_ToolbarEditor> {
  late final selected = [...widget.tools];
  List<ToolbarTool>? originalOrder;
  Offset? _panel;
  Offset _grab = Offset.zero;
  Offset? _previous;
  bool _dragging = false;

  void move(ToolbarTool item, int index) {
    setState(() {
      selected.remove(item);
      selected.insert(index, item);
    });
  }

  @override
  Widget build(BuildContext context) {
    final more = ToolbarTool.values.where((t) => !selected.contains(t));
    final colors = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, box) {
        const pad = 10.0;
        final width = math.min(
          800.0,
          box.maxWidth - (box.maxWidth >= 600 ? 112.0 : 2 * pad),
        );
        // Keep the main menu and tools visible when editing on a tablet.
        final topGap = math.min(164.0, math.max(10.0, box.maxHeight - 262));
        final height = math.min(
          630.0,
          box.maxHeight - topGap - (box.maxHeight >= 550 ? 52.0 : pad),
        );
        final maxX = math.max(pad, box.maxWidth - width - pad);
        final maxY = math.max(pad, box.maxHeight - height - pad);
        Offset bounded(Offset p) =>
            Offset(p.dx.clamp(pad, maxX), p.dy.clamp(pad, maxY));
        final origin = bounded(
          _panel ??
              Offset(
                (box.maxWidth - width) / 2,
                math.max(topGap, (box.maxHeight - height) / 2),
              ),
        );
        return Stack(
          children: [
            Positioned(
              left: origin.dx,
              top: origin.dy,
              width: width,
              height: height,
              child: Material(
                key: const ValueKey('customize-panel'),
                elevation: 12,
                color: colors.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 8, 6, 6),
                      child: Row(
                        children: [
                          Expanded(
                            child: Tooltip(
                              message: 'Drag to move • Double-tap to reset',
                              child: MouseRegion(
                                cursor: SystemMouseCursors.move,
                                child: GestureDetector(
                                  key: const ValueKey('move-customize-panel'),
                                  behavior: HitTestBehavior.opaque,
                                  dragStartBehavior: DragStartBehavior.down,
                                  onPanStart: (d) {
                                    _dragging = true;
                                    _previous = _panel;
                                    _grab = d.globalPosition - origin;
                                  },
                                  onPanUpdate: (d) => setState(
                                    () => _panel = bounded(
                                      d.globalPosition - _grab,
                                    ),
                                  ),
                                  onPanEnd: (_) => _dragging = false,
                                  onPanCancel: () {
                                    if (!_dragging) return;
                                    _dragging = false;
                                    setState(() => _panel = _previous);
                                  },
                                  onDoubleTap: () =>
                                      setState(() => _panel = null),
                                  child: const SizedBox(
                                    height: 46,
                                    child: Row(
                                      children: [
                                        Icon(
                                          Icons.drag_indicator_rounded,
                                          size: 24,
                                        ),
                                        SizedBox(width: 8),
                                        Expanded(
                                          child: FittedBox(
                                            fit: BoxFit.scaleDown,
                                            alignment: Alignment.centerLeft,
                                            child: Text(
                                              'Customize Toolbar',
                                              style: TextStyle(
                                                fontSize: 20,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Cancel',
                            icon: const Icon(Icons.close),
                            onPressed: () => Navigator.pop(context),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                        child: LayoutBuilder(
                          builder: (context, box) {
                            final columns = (box.maxWidth / 180).floor().clamp(
                              box.maxWidth >= 250 ? 2 : 1,
                              4,
                            );
                            final width =
                                (box.maxWidth - 8 * (columns - 1)) / columns;
                            Widget heading(String text, int count) => Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Text(
                                '$text ($count)',
                                style: TextStyle(
                                  color: colors.primary,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 17,
                                ),
                              ),
                            );
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                heading('Toolbar', selected.length),
                                const Text(
                                  'Drag to reorder or tap a tool to put it first. Use − to move it to More.',
                                  style: TextStyle(fontSize: 15, height: 1.4),
                                ),
                                const SizedBox(height: 12),
                                if (selected.isEmpty)
                                  const Text('Only More will be shown.'),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    for (final tool in selected)
                                      _pinned(tool, width),
                                  ],
                                ),
                                const SizedBox(height: 20),
                                heading('More', more.length),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    for (final tool in more)
                                      Draggable<ToolbarTool>(
                                        data: tool,
                                        feedback: Material(
                                          elevation: 4,
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                          child: Padding(
                                            padding: const EdgeInsets.all(12),
                                            child: Text(tool.label),
                                          ),
                                        ),
                                        child: SizedBox(
                                          width: width,
                                          height: 46,
                                          child: OutlinedButton(
                                            key: ValueKey('pin-${tool.name}'),
                                            style: OutlinedButton.styleFrom(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 10,
                                                  ),
                                              shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(10),
                                              ),
                                            ),
                                            onPressed: () => move(tool, 0),
                                            child: Row(
                                              children: [
                                                Icon(tool.icon, size: 20),
                                                const SizedBox(width: 8),
                                                _name(tool),
                                                const SizedBox(width: 4),
                                                const Icon(Icons.add, size: 21),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  'Tools that do not fit also appear in More.',
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                    ),
                    const Divider(height: 1),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: TextButton(
                                  onPressed: () => setState(() {
                                    selected
                                      ..clear()
                                      ..addAll(ToolbarTool.defaults);
                                  }),
                                  child: const Text('Reset defaults'),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          FilledButton(
                            onPressed: () => Navigator.pop(context, selected),
                            child: const Text('Done'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _name(ToolbarTool tool) => Expanded(
    child: FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Text(
        tool.label,
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
    ),
  );

  Widget _pinned(ToolbarTool tool, double width) {
    final colors = Theme.of(context).colorScheme;
    Widget tile({bool hovering = false}) => SizedBox(
      width: width,
      height: 46,
      child: Material(
        color: hovering
            ? colors.primaryContainer
            : colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: Row(
          children: [
            Expanded(
              child: InkWell(
                onTap: () => move(tool, 0),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    const SizedBox(width: 4, height: 46),
                    Icon(
                      Icons.drag_indicator,
                      size: 18,
                      color: colors.onSurfaceVariant,
                    ),
                    const SizedBox(width: 3),
                    if (width >= 165) ...[
                      Icon(tool.icon, size: 19, color: colors.primary),
                      const SizedBox(width: 7),
                    ],
                    _name(tool),
                  ],
                ),
              ),
            ),
            IconButton(
              tooltip: 'Move ${tool.label} to More',
              constraints: const BoxConstraints.tightFor(width: 36, height: 44),
              padding: EdgeInsets.zero,
              onPressed: () => setState(() => selected.remove(tool)),
              icon: const Icon(Icons.remove_circle_outline, size: 19),
            ),
          ],
        ),
      ),
    );
    return DragTarget<ToolbarTool>(
      key: ValueKey('pinned-${tool.name}'),
      onMove: (d) {
        if (d.data != tool && selected.contains(d.data)) {
          move(d.data, selected.indexOf(tool));
        }
      },
      onAcceptWithDetails: (d) {
        if (!selected.contains(d.data)) move(d.data, selected.indexOf(tool));
        originalOrder = null;
      },
      builder: (context, candidates, _) => Draggable<ToolbarTool>(
        data: tool,
        maxSimultaneousDrags: 1,
        onDragStarted: () => originalOrder = [...selected],
        onDraggableCanceled: (_, _) {
          if (!mounted || originalOrder == null) return;
          setState(() {
            selected
              ..clear()
              ..addAll(originalOrder!);
            originalOrder = null;
          });
        },
        feedback: Material(
          elevation: 6,
          borderRadius: BorderRadius.circular(10),
          child: tile(hovering: true),
        ),
        childWhenDragging: Opacity(opacity: .35, child: tile()),
        child: tile(hovering: candidates.isNotEmpty),
      ),
    );
  }
}
