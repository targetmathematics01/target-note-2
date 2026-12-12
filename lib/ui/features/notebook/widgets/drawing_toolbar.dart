import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import '../../../../domain/models/note_models.dart';
import '../../../../domain/use_cases/shape_builder.dart';
import '../../../../domain/use_cases/highlighter_engine.dart';
import '../view_models/notebook_view_model.dart';
import '../view_models/laser_controller.dart';
import 'color_picker_dialog.dart';
import 'customize_toolbar.dart';
import '../toolbar_tool.dart';
import 'shape_palette.dart';
import 'page_overview_and_plot_dialogs.dart';
import 'stamps_and_pens_widgets.dart';

typedef _Tool = ({String name, IconData icon, bool on, VoidCallback action});

class DrawingToolbar extends StatelessWidget {
  const DrawingToolbar(this.vm, {super.key});
  final NotebookViewModel vm;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xff1e293b),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: LayoutBuilder(
          builder: (context, box) {
            final compact = vm.compactTeachingMode;
            final width = box.maxWidth - (compact ? 108 : 0);
            final labels = width >= 880;
            final size = (width / (width >= 350 ? 11 : 10))
                .floorToDouble()
                .clamp(30.0, 42.0);
            final geometry = <_Tool>[
              (
                name: 'Ruler',
                icon: Icons.straighten_rounded,
                on: vm.straightRuler.visible,
                action: vm.toggleStraightRuler,
              ),
              (
                name: 'Protractor',
                icon: Icons.architecture,
                on: vm.protractor.visible,
                action: vm.toggleProtractor,
              ),
              (
                name: '45° Square',
                icon: Icons.change_history,
                on: vm.setSquare45.visible,
                action: vm.toggleSetSquare45,
              ),
              (
                name: '30°–60°',
                icon: Icons.signal_cellular_0_bar,
                on: vm.setSquare3060.visible,
                action: vm.toggleSetSquare3060,
              ),
            ];
            final arrows = <_Tool>[
              for (final shape in [
                DrawingShape.arrow,
                DrawingShape.doubleArrow,
              ])
                (
                  name: shape.label,
                  icon: shape == DrawingShape.arrow
                      ? Icons.north_east_rounded
                      : Icons.swap_horiz_rounded,
                  on: vm.usingShapes && vm.shapeTool == shape,
                  action: () => vm.setShapeTool(shape),
                ),
            ];
            final pins = vm.toolbarTools;
            const group = ToolbarTool.geometry;
            _Tool button(ToolbarTool t) => (
              name: t.label,
              icon: t.icon,
              on: switch (t) {
                ToolbarTool.compass => vm.compass.visible,
                ToolbarTool.spline =>
                  vm.usingShapes && vm.shapeTool == DrawingShape.spline,
                ToolbarTool.arrows => arrows.any((item) => item.on),
                ToolbarTool.shapes =>
                  vm.usingShapes &&
                      vm.shapeTool != DrawingShape.spline &&
                      !arrows.any((item) => item.on),
                ToolbarTool.geometry => geometry.any((item) => item.on),
                _ => vm.activeTool == t.active,
              },
              action: () {
                switch (t) {
                  case ToolbarTool.compass:
                    vm.toggleCompass();
                  case ToolbarTool.geometry:
                    _toolGrid(context, geometry);
                  case ToolbarTool.spline:
                    if (!(vm.usingShapes &&
                        vm.shapeTool == DrawingShape.spline)) {
                      vm.setShapeTool(DrawingShape.spline);
                    }
                  case ToolbarTool.arrows:
                    _toolGrid(context, arrows);
                  case ToolbarTool.shapes:
                    showShapePalette(context, vm);
                  default:
                    vm.setActiveTool(t.active!);
                }
              },
            );
            // Reserve More even when everything fits so customization stays
            // reachable. Keep the geometry dropdown accessible at small widths.
            final visible = <ToolbarTool>[];
            final moreWidth = labels ? 90.0 : size;
            final geoWidth = labels ? 122.0 : size;
            double span(ToolbarTool t) {
              if (t == group) return geoWidth;
              if (!labels) return size;
              return 39 +
                  t.label.length * 7.8 +
                  (t == ToolbarTool.arrows ? 16 : 0);
            }

            // Reserve Lasso before calculating the overflow. Walk the original
            // order, so a custom placement remains draggable and never shifts
            // merely because the active tool changed.
            var left = width - moreWidth;
            final reserved = <ToolbarTool>{};
            for (final tool in [ToolbarTool.lasso, group]) {
              if (pins.contains(tool) && left >= span(tool)) {
                reserved.add(tool);
                left -= span(tool);
              }
            }
            for (final t in pins) {
              if (reserved.contains(t)) {
                visible.add(t);
              } else if (left >= span(t)) {
                visible.add(t);
                left -= span(t);
              }
            }
            final other = <_Tool>[
              (
                name: 'Customize Toolbar',
                icon: Icons.tune_rounded,
                on: false,
                action: () => showCustomizeToolbar(context, vm),
              ),
              for (final t in ToolbarTool.values)
                if (!pins.contains(t)) button(t),
              for (final t in pins)
                if (!visible.contains(t)) button(t),
            ];
            Widget face(
              String title,
              IconData icon,
              bool active,
              double w, {
              bool menu = false,
            }) => SizedBox(
              width: w,
              height: 46,
              child: _PressFeedback(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 2,
                    vertical: 5,
                  ),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: active
                          ? (menu
                                ? const Color(0xff0d9488)
                                : const Color(0xff2563eb))
                          : menu
                          ? Colors.white10
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              icon,
                              color: Colors.white,
                              size: labels ? 19 : 21,
                            ),
                            if (labels) ...[
                              const SizedBox(width: 5),
                              Text(
                                title,
                                style: const TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                            if (menu)
                              Icon(
                                Icons.arrow_drop_down,
                                color: Colors.white,
                                size: labels ? 18 : 14,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
            Widget menu(
              String name,
              IconData icon,
              List<_Tool> tools,
              double w,
            ) {
              final trigger = face(
                name,
                icon,
                tools.any((t) => t.on),
                w,
                menu: true,
              );
              if (tools.length * 48 + 48 > MediaQuery.sizeOf(context).height) {
                return Tooltip(
                  message: name,
                  child: InkWell(
                    onTap: () => _toolGrid(context, tools),
                    child: trigger,
                  ),
                );
              }
              return PopupMenuButton<int>(
                tooltip: name,
                constraints: const BoxConstraints(minWidth: 240, maxWidth: 272),
                position: PopupMenuPosition.under,
                onSelected: (i) => tools[i].action(),
                itemBuilder: (_) => [
                  for (final (i, t) in tools.indexed) ...[
                    if (i == 1 && name == 'More') const PopupMenuDivider(),
                    PopupMenuItem(
                      value: i,
                      child: Row(
                        children: [
                          Icon(t.icon, size: 23),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              t.name,
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (t.on) const Icon(Icons.check, color: Colors.teal),
                        ],
                      ),
                    ),
                  ],
                ],
                child: trigger,
              );
            }

            Widget pinned(ToolbarTool item) {
              if (item == group) {
                return menu(group.label, group.icon, geometry, geoWidth);
              }
              if (item == ToolbarTool.arrows) {
                return menu(item.label, item.icon, arrows, span(item));
              }
              final t = button(item);
              return Tooltip(
                message: t.name,
                child: InkWell(
                  onTap: t.action,
                  borderRadius: BorderRadius.circular(8),
                  child: face(t.name, t.icon, t.on, span(item)),
                ),
              );
            }

            return Row(
              children: [
                if (compact) ...[
                  for (final b in <(String, IconData, VoidCallback)>[
                    (
                      'Exit Full Screen',
                      Icons.fullscreen_exit,
                      vm.toggleCompactTeachingMode,
                    ),
                    ('Undo', Icons.undo, vm.undo),
                    ('Redo', Icons.redo, vm.redo),
                  ])
                    SizedBox.square(
                      dimension: 36,
                      child: IconButton(
                        padding: EdgeInsets.zero,
                        tooltip: b.$1,
                        onPressed: b.$3,
                        icon: Icon(b.$2, color: Colors.white, size: 18),
                      ),
                    ),
                ],
                Expanded(
                  child: IgnorePointer(
                    ignoring: vm.isDrawing,
                    child: _ToolStrip(
                      vm: vm,
                      visible: visible,
                      span: span,
                      buildTool: pinned,
                      moreWidth: moreWidth,
                      more: menu('More', Icons.more_horiz, other, moreWidth),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Future<void> _toolGrid(BuildContext context, List<_Tool> tools) async {
    final choice = await showDialog<_Tool>(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        child: SizedBox(
          width: 720,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: LayoutBuilder(
              builder: (context, box) {
                final count = (box.maxWidth / 156).floor().clamp(2, 4);
                final tileWidth = (box.maxWidth - (count - 1) * 6) / count;
                return SingleChildScrollView(
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final t in tools)
                        SizedBox(
                          width: tileWidth,
                          height: 48,
                          child: FilledButton.tonal(
                            style: FilledButton.styleFrom(
                              backgroundColor: t.on
                                  ? const Color(0xff2563eb)
                                  : null,
                              foregroundColor: t.on ? Colors.white : null,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(9),
                              ),
                            ),
                            onPressed: () => Navigator.pop(ctx, t),
                            child: Row(
                              children: [
                                Icon(t.icon, size: 19),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerLeft,
                                    child: Text(
                                      t.name,
                                      style: const TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
    if (choice != null && context.mounted) choice.action();
  }
}

class DrawingOptions extends StatelessWidget {
  const DrawingOptions(this.vm, {super.key});
  final NotebookViewModel vm;

  Widget _laserOptions(double width) {
    final compact = width < 380;
    final target =
        ((width - (compact ? 46 : 120)) / LaserController.colors.length).clamp(
          32.0,
          46.0,
        );
    return FittedBox(
      alignment: Alignment.centerLeft,
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          CustomColorButton(vm, compact: compact),
          const SizedBox(width: 8),
          for (final entry in LaserController.colors.entries)
            _laserSwatch(entry.key, entry.value, target),
        ],
      ),
    );
  }

  Widget _laserSwatch(String name, int value, double target) {
    final color = Color(value);
    final selected = vm.laserColorValue == value;
    return Tooltip(
      message: '$name laser',
      child: Semantics(
        selected: selected,
        button: true,
        child: InkWell(
          onTap: () => vm.setLaserColor(value),
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: target,
            height: 46,
            child: Center(
              child: Container(
                width: 32,
                height: 32,
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    width: 2,
                    color: selected
                        ? (vm.darkMode ? Colors.white : const Color(0xff0f172a))
                        : Colors.transparent,
                  ),
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        Colors.white,
                        Color.lerp(color, Colors.white, .2)!,
                        color,
                      ],
                      stops: const [0, .42, .85],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: color.withValues(alpha: selected ? .65 : .30),
                        blurRadius: selected ? 9 : 5,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _menu<T extends Object>(
    String name,
    T value,
    Map<T, String> labels,
    ValueChanged<T> change, {
    String? label,
    IconData? icon,
  }) {
    final face = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 19), const SizedBox(width: 4)],
          Text(
            label ?? labels[value] ?? name,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
          const Icon(Icons.arrow_drop_down, size: 18),
        ],
      ),
    );
    if (labels.length > 6) {
      return Builder(
        builder: (context) => Tooltip(
          message: name,
          child: InkWell(
            child: face,
            onTap: () async {
              final choice = await showDialog<T>(
                context: context,
                builder: (ctx) => AlertDialog(
                  insetPadding: const EdgeInsets.all(8),
                  scrollable: true,
                  title: Text(name),
                  content: SizedBox(
                    width: 460,
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final e in labels.entries)
                          ChoiceChip(
                            showCheckmark: false,
                            selected: e.key == value,
                            label: Text(
                              e.value,
                              style: const TextStyle(fontSize: 17),
                            ),
                            onSelected: (_) => Navigator.pop(ctx, e.key),
                          ),
                      ],
                    ),
                  ),
                ),
              );
              if (choice != null && context.mounted) change(choice);
            },
          ),
        ),
      );
    }
    return PopupMenuButton<T>(
      tooltip: name,
      position: PopupMenuPosition.under,
      onSelected: change,
      itemBuilder: (_) => [
        for (final e in labels.entries)
          CheckedPopupMenuItem<T>(
            value: e.key,
            checked: e.key == value,
            child: Text(e.value, style: const TextStyle(fontSize: 17)),
          ),
      ],
      child: face,
    );
  }

  Widget _typeOptions(BuildContext context, double w) {
    final selected = vm.activeTool == ActiveTool.table
        ? vm.selectedTable != null
        : vm.selectedBox != null;
    final tight = w < 500;
    final ink = vm.currentPage.ink;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Tooltip(
          message: 'Text color',
          child: InkWell(
            onTap: () async {
              final color = await showColorPickerDialog(
                context,
                initialColor: vm.typeColor,
                title: 'Text color',
                vm: vm,
                ink: ink,
              );
              if (color != null && context.mounted) {
                vm.setTypeStyle(color: color);
              }
            },
            child: Row(
              children: [
                CircleAvatar(
                  backgroundColor: ink.color(vm.typeColor),
                  radius: 15,
                  child: Icon(
                    Icons.format_color_text,
                    size: 19,
                    color: PaperInk.dark(ink.color(vm.typeColor))
                        ? Colors.white
                        : Colors.black,
                  ),
                ),
                if (!tight)
                  const Text('  Text color', style: TextStyle(fontSize: 15)),
              ],
            ),
          ),
        ),
        IconButton(
          tooltip: 'Use stroke color',
          onPressed: () => vm.setTypeStyle(useInk: true),
          icon: Icon(
            Icons.colorize,
            color: PaperInk.dark(vm.inkColor) == vm.darkMode
                ? null
                : vm.inkColor,
          ),
        ),
        _menu(
          'Text size',
          vm.typeSize,
          {
            for (final n in [14, 18, 22, 24, 26, 28, 32, 36, 40, 48, 56, 64])
              n.toDouble(): '$n pt',
          },
          (v) => vm.setTypeStyle(size: v),
          label: '${vm.typeSize.round()} pt',
        ),
        if (w >= 395)
          for (final (i, e) in typeAlignments.entries.indexed)
            IconButton(
              tooltip: e.value,
              isSelected: vm.typeAlign == e.key,
              style: IconButton.styleFrom(
                backgroundColor: vm.typeAlign == e.key
                    ? const Color(0x332563eb)
                    : null,
              ),
              onPressed: () => vm.setTypeStyle(align: e.key),
              icon: Icon(
                const [
                  Icons.format_align_left,
                  Icons.format_align_center,
                  Icons.format_align_right,
                ][i],
              ),
            ),
        if (w < 395)
          _menu(
            'Alignment',
            vm.typeAlign,
            typeAlignments,
            (a) => vm.setTypeStyle(align: a),
          ),
        if (selected) ...[
          const SizedBox(width: 4),
          IconButton(
            tooltip: 'Done',
            onPressed: vm.clearSelection,
            icon: const Icon(Icons.check_circle_outline),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final tool = vm.activeTool;
    final shape = vm.shapeTool;
    final isShape = vm.usingShapes;
    return SizedBox(
      width: double.infinity,
      child: Material(
        color: vm.darkMode ? const Color(0xff1c2534) : const Color(0xfff8fafc),
        child: SizedBox(
          height: 48,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: LayoutBuilder(
              builder: (context, box) {
                final w = box.maxWidth;
                if (tool == ActiveTool.table || tool == ActiveTool.text) {
                  return FittedBox(
                    alignment: Alignment.centerLeft,
                    fit: BoxFit.scaleDown,
                    child: _typeOptions(context, w),
                  );
                }
                final tight = w < 620;
                final eraser = tool == ActiveTool.eraser;
                final image = tool == ActiveTool.image;
                final pen = tool == ActiveTool.pen;
                final line =
                    tool == ActiveTool.line || tool == ActiveTool.curve;
                final marker = tool == ActiveTool.highlighter;
                if (tool == ActiveTool.laser) {
                  return _laserOptions(w);
                }
                final axes = tool == ActiveTool.axes;
                final darkStrip =
                    vm.useDarkPalette &&
                    !marker &&
                    !image &&
                    !eraser &&
                    tool != ActiveTool.pan &&
                    tool != ActiveTool.move &&
                    tool != ActiveTool.lasso &&
                    w >= 595;
                List<(double, Widget)> options(
                  BuildContext context,
                ) => <(double, Widget)>[
                  if (darkStrip)
                    (342, DarkInkStrip(vm))
                  else if (!eraser &&
                      !image &&
                      tool != ActiveTool.pan &&
                      tool != ActiveTool.move)
                    (tight ? 45 : 112, CustomColorButton(vm, compact: tight)),
                  if (tool == ActiveTool.move) ...[
                    (
                      112,
                      TextButton.icon(
                        onPressed: vm.hasLassoSelection
                            ? () => vm.setActiveTool(ActiveTool.lasso)
                            : null,
                        icon: const Icon(Icons.aspect_ratio),
                        label: const Text('Resize'),
                      ),
                    ),
                    (
                      125,
                      TextButton.icon(
                        onPressed: vm.hasLassoSelection
                            ? vm.duplicateLassoSelection
                            : null,
                        icon: const Icon(Icons.copy),
                        label: const Text('Duplicate'),
                      ),
                    ),
                    (
                      44,
                      IconButton(
                        tooltip: 'Alignment guides',
                        isSelected: vm.alignObjects,
                        onPressed: vm.toggleGuides,
                        icon: const Icon(Icons.align_horizontal_center),
                        selectedIcon: const Icon(
                          Icons.align_horizontal_center,
                          color: Color(0xff38e4e4),
                        ),
                      ),
                    ),
                    (
                      44,
                      IconButton(
                        tooltip: 'Delete selection',
                        onPressed: vm.hasLassoSelection
                            ? vm.deleteActiveSelection
                            : null,
                        icon: const Icon(Icons.delete_outline),
                      ),
                    ),
                  ],
                  if (isShape) ...[
                    (
                      tight ? 95 : 166,
                      InkWell(
                        onTap: () => showShapePalette(context, vm),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              shape.label,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const Icon(Icons.arrow_drop_down, size: 18),
                          ],
                        ),
                      ),
                    ),
                    if (shape == DrawingShape.spline) ...[
                      (
                        42,
                        IconButton(
                          tooltip: 'Remove point',
                          onPressed: vm.splineCount == 0
                              ? null
                              : vm.removeSplinePoint,
                          icon: const Icon(Icons.backspace_outlined, size: 19),
                        ),
                      ),
                      (
                        85,
                        FilledButton(
                          onPressed: vm.splineCount < 2
                              ? null
                              : vm.finishSpline,
                          child: const Text('Done'),
                        ),
                      ),
                      (
                        42,
                        IconButton(
                          tooltip: 'Cancel spline',
                          onPressed: vm.clearSelection,
                          icon: const Icon(Icons.close),
                        ),
                      ),
                    ],
                    if (shape == DrawingShape.edit) ...[
                      (
                        42,
                        IconButton(
                          tooltip: 'Done editing shape',
                          onPressed: vm.editedShape == null
                              ? null
                              : vm.clearSelection,
                          icon: const Icon(Icons.check),
                        ),
                      ),
                      (
                        42,
                        IconButton(
                          tooltip: 'Delete shape',
                          onPressed: vm.editedShape == null
                              ? null
                              : vm.deleteShape,
                          icon: const Icon(Icons.delete_outline),
                        ),
                      ),
                    ],
                    if (shape == DrawingShape.polygon)
                      (
                        105,
                        _menu('Polygon sides', vm.polygonSides, {
                          for (int n = 3; n <= 24; n++) n: '$n sides',
                        }, vm.setPolygonSides),
                      ),
                    if (shape == DrawingShape.sector ||
                        shape == DrawingShape.arc)
                      (
                        92,
                        _menu('Sweep', vm.sweepDegrees, {
                          for (int i = 15; i < 360; i += 15) i: '$i°',
                        }, vm.setSweepDegrees),
                      ),
                  ],
                  if (pen ||
                      line ||
                      isShape ||
                      marker ||
                      axes ||
                      tool == ActiveTool.autoShape)
                    (
                      110,
                      _menu('Thickness', vm.strokeWeight, {
                        for (final s in StrokeWeightPreset.values) s: s.label,
                      }, vm.setStrokeWeight),
                    ),
                  if (pen || line || isShape || tool == ActiveTool.autoShape)
                    (
                      95,
                      _menu('Line pattern', vm.linePatternStyle, {
                        for (final s in LinePatternStyle.values) s: s.label,
                      }, vm.setLinePatternStyle),
                    ),
                  if (line)
                    (
                      115,
                      _menu('Arrowheads', vm.lineArrowStyle, {
                        for (final s in LineArrowStyle.values) s: s.label,
                      }, vm.setLineArrowStyle),
                    ),
                  if ((isShape && vm.canFillShape) ||
                      pen ||
                      tool == ActiveTool.autoShape)
                    (
                      90,
                      FilterChip(
                        label: const Text('Fill'),
                        selected: vm.shapeFillEnabled,
                        onSelected: vm.setShapeFillEnabled,
                      ),
                    ),
                  if (pen) ...[
                    (
                      180,
                      _menu('Pen tip', vm.penTipStyle, {
                        for (final s in PenTipStyle.values) s: s.label,
                      }, vm.setPenTipStyle),
                    ),
                    (
                      162,
                      FilterChip(
                        label: const Text('Hold-to-Shape'),
                        selected: vm.drawAndHoldEnabled,
                        onSelected: vm.setDrawAndHoldEnabled,
                      ),
                    ),
                  ],
                  if (axes) ...[
                    (
                      233,
                      _menu('Axes', vm.axesPreset, {
                        for (final s in CoordinateAxesPreset.values) s: s.label,
                      }, vm.setAxesPreset),
                    ),
                    (
                      150,
                      TextButton.icon(
                        onPressed: () => showFunctionPlotterDialog(context, vm),
                        icon: const Icon(Icons.functions),
                        label: const Text('Plot y = f(x)'),
                      ),
                    ),
                  ],
                  if (eraser) ...[
                    (
                      160,
                      _menu('Eraser mode', vm.eraserMode, {
                        for (final s in EraserMode.values) s: s.label,
                      }, vm.setEraserMode),
                    ),
                    (
                      160,
                      SizedBox(
                        width: 160,
                        child: Slider(
                          value: vm.eraserRadius,
                          min: 6,
                          max: 48,
                          onChanged: vm.setEraserRadius,
                        ),
                      ),
                    ),
                    (
                      180,
                      FilterChip(
                        label: const Text('Highlighter Only'),
                        selected: vm.eraserHighlighterOnly,
                        onSelected: vm.setEraserHighlighterOnly,
                      ),
                    ),
                  ],
                  if (marker)
                    (
                      166,
                      _menu(
                        'Highlighter mode',
                        vm.highlighterMode,
                        {for (final s in HighlighterMode.values) s: s.label},
                        vm.setHighlighterMode,
                      ),
                    ),
                  if (image) ...[
                    (
                      170,
                      TextButton.icon(
                        onPressed: () => vm.pickAndInsertImage(),
                        icon: const Icon(Icons.upload_file),
                        label: const Text('Insert image'),
                      ),
                    ),
                    (
                      170,
                      TextButton.icon(
                        onPressed: vm.pasteFromClipboardOrSystem,
                        icon: const Icon(Icons.content_paste),
                        label: const Text('Paste image'),
                      ),
                    ),
                  ],
                  if (pen) (415, FavoritePensStrip(viewModel: vm)),
                ];
                final controls = options(context);
                final palette = marker
                    ? HighlighterPreset.presets.map((e) => e.colorValue)
                    : vm.writingColors;
                final current = marker
                    ? vm.highlighterColorValue
                    : vm.inkColorValue;
                final change = marker ? vm.setHighlighterColor : vm.setInkColor;
                final showColors =
                    !darkStrip &&
                    !image &&
                    !eraser &&
                    tool != ActiveTool.pan &&
                    tool != ActiveTool.move &&
                    tool != ActiveTool.lasso;
                final hint = tool == ActiveTool.move
                    ? 'Drag an object to move it • Tap blank paper to deselect'
                    : isShape
                    ? switch (shape) {
                        DrawingShape.cubic =>
                          'Drag between endpoints  •  y = x^3',
                        DrawingShape.parabola =>
                          'Drag down to open up or up to open down',
                        DrawingShape.edit =>
                          'Corners keep proportions • Sides stretch • Blue dot rotates',
                        DrawingShape.spline =>
                          'Tap for a corner • Drag a point or handle to bend',
                        DrawingShape.polygon ||
                        DrawingShape.arc ||
                        DrawingShape.sector => 'Drag from the centre',
                        DrawingShape.rectangle ||
                        DrawingShape.ellipse => 'Hold Shift for equal sides',
                        _ => '',
                      }
                    : '';
                final visible = <Widget>[];
                final hidden = <int>[];
                double left = w;
                for (final (i, pair) in controls.indexed) {
                  final (width, button) = pair;
                  if (left >=
                      width +
                          (i == controls.length - 1 && hidden.isEmpty
                              ? 0
                              : 44)) {
                    visible.add(
                      SizedBox(
                        width: width,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: button,
                        ),
                      ),
                    );
                    left -= width;
                  } else {
                    hidden.add(i);
                  }
                }
                if (hidden.isNotEmpty) left -= 44;
                return Row(
                  children: [
                    ...visible,
                    if (showColors && left >= palette.length * 31 + 4)
                      for (final c in palette)
                        InkWell(
                          onTap: () => change(c),
                          child: Container(
                            margin: const EdgeInsets.symmetric(horizontal: 3),
                            width: 25,
                            height: 25,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: vm.currentPage.ink.color(c),
                              border: Border.all(
                                color: current == c
                                    ? const Color(0xff38bdf8)
                                    : Colors.black26,
                                width: current == c ? 3 : 1,
                              ),
                            ),
                          ),
                        ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: Text(
                          hint,
                          style: const TextStyle(fontSize: 14),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    if (hidden.isNotEmpty)
                      SizedBox(
                        width: 44,
                        child: IconButton(
                          tooltip: 'More options',
                          icon: const Icon(Icons.tune),
                          onPressed: () => showDialog<void>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              insetPadding: const EdgeInsets.all(10),
                              title: Text(tool.label),
                              scrollable: true,
                              content: SizedBox(
                                width: 440,
                                child: ListenableBuilder(
                                  listenable: vm,
                                  builder: (ctx, _) {
                                    final current = options(ctx);
                                    return Wrap(
                                      runSpacing: 10,
                                      spacing: 10,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        for (final i in hidden)
                                          if (i < current.length) current[i].$2,
                                      ],
                                    );
                                  },
                                ),
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(ctx),
                                  child: const Text('Done'),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Keep Flutter's regular tap and menu actions, including keyboard access.
/// Mouse drags normally start after just one pixel, stealing light clicks
/// from the button. Begin reordering only after leaving the tap tolerance.
class _ToolDraggable extends Draggable<ToolbarTool> {
  const _ToolDraggable({
    required super.data,
    required super.maxSimultaneousDrags,
    required super.dragAnchorStrategy,
    required super.onDragEnd,
    required super.feedback,
    required super.child,
  });

  @override
  MultiDragGestureRecognizer createRecognizer(
    GestureMultiDragStartCallback onStart,
  ) => _ToolDragRecognizer()..onStart = onStart;
}

class _ToolDragRecognizer extends ImmediateMultiDragGestureRecognizer {
  @override
  MultiDragPointerState createNewPointerState(PointerDownEvent event) =>
      _ToolPointer(event.position, event.kind, gestureSettings);
}

class _ToolPointer extends MultiDragPointerState {
  _ToolPointer(super.initialPosition, super.kind, super.gestureSettings);

  @override
  void checkForResolutionAfterMove() {
    if (pendingDelta!.distance > (gestureSettings?.touchSlop ?? kTouchSlop)) {
      resolve(GestureDisposition.accepted);
    }
  }

  @override
  void accepted(GestureMultiDragStartCallback starter) =>
      starter(initialPosition);
}

/// Show contact immediately without changing tools during a reorder.
class _PressFeedback extends StatefulWidget {
  const _PressFeedback({required this.child});
  final Widget child;

  @override
  State<_PressFeedback> createState() => _PressFeedbackState();
}

class _PressFeedbackState extends State<_PressFeedback> {
  int? pointer;

  void release(PointerEvent event) {
    if (event.pointer == pointer) setState(() => pointer = null);
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.opaque,
    onPointerDown: (e) {
      if (pointer == null && e.buttons == kPrimaryButton) {
        setState(() => pointer = e.pointer);
      }
    },
    onPointerUp: release,
    onPointerCancel: release,
    child: DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        color: pointer == null ? Colors.transparent : Colors.white24,
        borderRadius: BorderRadius.circular(8),
      ),
      child: widget.child,
    ),
  );
}

/// Only a toolbar drag can change the slots. Pen events, tool selection and
/// autosave never participate in the layout animation.
class _ToolStrip extends StatefulWidget {
  const _ToolStrip({
    required this.vm,
    required this.visible,
    required this.span,
    required this.buildTool,
    required this.more,
    required this.moreWidth,
  });
  final NotebookViewModel vm;
  final List<ToolbarTool> visible;
  final double Function(ToolbarTool) span;
  final Widget Function(ToolbarTool) buildTool;
  final Widget more;
  final double moreWidth;

  @override
  State<_ToolStrip> createState() => _ToolStripState();
}

class _ToolStripState extends State<_ToolStrip> {
  int? target;
  ToolbarTool? source;
  bool toMore = false;

  void clear() {
    if (!mounted || source == null) return;
    setState(() {
      target = null;
      source = null;
      toMore = false;
    });
  }

  List<ToolbarTool> reordered(
    List<ToolbarTool> input,
    ToolbarTool moving,
    int index,
  ) {
    final result = [...input]..remove(moving);
    result.insert(index, moving);
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final visible = widget.visible;
    final moving = source;
    return LayoutBuilder(
      builder: (context, box) {
        final limit = box.maxWidth - widget.moreWidth;
        Map<ToolbarTool, double> positions(List<ToolbarTool> items) {
          double left = 0;
          final result = <ToolbarTool, double>{};
          for (final t in items) {
            if (t == ToolbarTool.geometry && t == items.last) {
              left = limit - widget.span(t);
            }
            result[t] = left;
            left += widget.span(t);
          }
          return result;
        }

        // Hit test against the starting positions, even as neighbours slide.
        // This prevents different button widths causing oscillation.
        final slots = positions(visible);
        final index = target;
        final order =
            moving != null &&
                index != null &&
                index < visible.length &&
                visible.contains(moving)
            ? reordered(visible, moving, index)
            : visible;
        final offsets = positions(order);
        void preview(DragTargetDetails<ToolbarTool> details) {
          if (!visible.contains(details.data)) return;
          final render = context.findRenderObject()! as RenderBox;
          final x = render.globalToLocal(details.offset).dx;
          final overMore = x >= limit;
          final i = visible.indexWhere((t) => x < slots[t]! + widget.span(t));
          final slot = i < 0 ? visible.length - 1 : i;
          if (target == slot && toMore == overMore && source == details.data) {
            return;
          }
          setState(() {
            source = details.data;
            target = slot;
            toMore = overMore;
          });
        }

        return DragTarget<ToolbarTool>(
          onWillAcceptWithDetails: (d) =>
              visible.contains(d.data) && !widget.vm.isDrawing,
          onMove: preview,
          onLeave: (_) => clear(),
          onAcceptWithDetails: (d) {
            preview(d);
            final pins = widget.vm.toolbarTools;
            if (toMore) {
              widget.vm.setToolbarTools(pins.where((t) => t != d.data));
            } else if (target != null && target! < visible.length) {
              final next = pins.indexOf(visible[target!]);
              if (next >= 0 && next != pins.indexOf(d.data)) {
                widget.vm.setToolbarTools(reordered(pins, d.data, next));
              }
            }
            clear();
          },
          builder: (context, _, _) => SizedBox(
            width: box.maxWidth,
            height: 46,
            child: Stack(
              children: [
                for (final item in visible)
                  AnimatedPositioned(
                    key: ValueKey('slot-${item.name}'),
                    duration: moving == null
                        ? Duration.zero
                        : const Duration(milliseconds: 115),
                    curve: Curves.easeOut,
                    left: offsets[item],
                    top: 0,
                    child: _ToolDraggable(
                      data: item,
                      maxSimultaneousDrags: widget.vm.isDrawing ? 0 : 1,
                      dragAnchorStrategy: pointerDragAnchorStrategy,
                      onDragEnd: (_) => clear(),
                      feedback: FractionalTranslation(
                        translation: const Offset(-.5, -.5),
                        child: Material(
                          color: const Color(0xff2563eb),
                          elevation: 6,
                          borderRadius: BorderRadius.circular(8),
                          child: SizedBox(
                            width: widget.span(item),
                            height: 36,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Row(
                                children: [
                                  Icon(
                                    item.icon,
                                    color: Colors.white,
                                    size: 19,
                                  ),
                                  if (widget.span(item) > 55) ...[
                                    const SizedBox(width: 6),
                                    Text(
                                      item.label,
                                      style: const TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      child: Opacity(
                        opacity: moving == item ? .35 : 1,
                        child: widget.buildTool(item),
                      ),
                    ),
                  ),
                Positioned(
                  right: 0,
                  top: 0,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      color: toMore
                          ? const Color(0xff2563eb)
                          : Colors.transparent,
                    ),
                    child: widget.more,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
