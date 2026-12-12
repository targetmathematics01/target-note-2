import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../../../../domain/models/note_models.dart';
import '../view_models/notebook_view_model.dart';
import '../../../../domain/use_cases/spatial_stamps.dart';
import '../../canvas/painters/vector_ink_painter.dart';

/// One-tap Favorite Pen slots (tap to apply, long-press to overwrite with current pen).
class FavoritePensStrip extends StatelessWidget {
  const FavoritePensStrip({super.key, required this.viewModel});

  final NotebookViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final List<PenFavoritePreset> presets = viewModel.favoritePenPresets;
    return Wrap(
      runSpacing: 8,
      children: List<Widget>.generate(presets.length, (int i) {
        final PenFavoritePreset p = presets[i];
        final color = viewModel.currentPage.ink.color(p.colorValue);
        final dark = viewModel.currentPage.ink == PaperInk.bright;
        final bool active =
            viewModel.inkColorValue == p.colorValue &&
            viewModel.strokeWeight.name == p.weightName &&
            viewModel.penTipStyle == p.tipStyle;
        return Padding(
          padding: const EdgeInsets.only(right: 5),
          child: Tooltip(
            message:
                '${p.label} — Tap to use, Long-press to save current pen here',
            child: InkWell(
              onTap: () => viewModel.applyFavoritePenPreset(i),
              onLongPress: () => viewModel.saveCurrentToFavoritePenPreset(i),
              borderRadius: BorderRadius.circular(14),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: active
                      ? Color.alphaBlend(
                          color.withValues(alpha: 0.16),
                          dark ? const Color(0xff162137) : Colors.white,
                        )
                      : dark
                      ? const Color(0xff162137)
                      : Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: active ? color : Colors.black26,
                    width: active ? 2.0 : 1.0,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Container(
                      width: 11,
                      height: 11,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      'P${i + 1}',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                        color: dark ? Colors.white : const Color(0xFF0F172A),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }),
    );
  }
}

/// Built-in vector math teaching stamps + user-saved custom Lasso stamps.
class BuiltinMathStamps {
  const BuiltinMathStamps._();

  static List<NoteStampItem> defaults() {
    return [...flat(), for (final kind in SpatialStamp.values) kind.build()];
  }

  static List<NoteStampItem> flat() => [
    _rightTriangleStamp(),
    _vennDiagramStamp(),
  ];

  static NoteStampItem _rightTriangleStamp() {
    return const NoteStampItem(
      id: 'builtin_rtri',
      name: 'Right Triangle (90°)',
      strokes: <NoteStroke>[
        NoteStroke(
          id: 'rt1',
          shapeTag: 'polyline',
          points: <InkPoint>[
            InkPoint(x: 0, y: 120),
            InkPoint(x: 160, y: 120),
            InkPoint(x: 0, y: 0),
            InkPoint(x: 0, y: 120),
          ],
          colorValue: 0xFF0F172A,
          strokeWidth: 2.6,
        ),
        NoteStroke(
          id: 'rt2',
          shapeTag: 'polyline',
          points: <InkPoint>[
            InkPoint(x: 18, y: 120),
            InkPoint(x: 18, y: 102),
            InkPoint(x: 0, y: 102),
          ],
          colorValue: 0xFFDC2626,
          strokeWidth: 2.0,
        ),
      ],
    );
  }

  static NoteStampItem _vennDiagramStamp() {
    List<InkPoint> circle(double cx, double cy, double r) {
      return List<InkPoint>.generate(49, (int i) {
        final double a = (i / 48.0) * 2 * math.pi;
        return InkPoint(x: cx + r * math.cos(a), y: cy + r * math.sin(a));
      });
    }

    return NoteStampItem(
      id: 'builtin_venn',
      name: 'Venn Diagram (A ∩ B)',
      strokes: <NoteStroke>[
        NoteStroke(
          id: 'vn_box',
          shapeTag: 'polyline',
          points: const <InkPoint>[
            InkPoint(x: 0, y: 0),
            InkPoint(x: 260, y: 0),
            InkPoint(x: 260, y: 160),
            InkPoint(x: 0, y: 160),
            InkPoint(x: 0, y: 0),
          ],
          colorValue: 0xFF334155,
          strokeWidth: 2.0,
        ),
        NoteStroke(
          id: 'vn_a',
          points: circle(98, 84, 54),
          colorValue: 0xFF1A3FA0,
          fillColorValue: 0x221A3FA0,
          strokeWidth: 2.4,
        ),
        NoteStroke(
          id: 'vn_b',
          points: circle(162, 84, 54),
          colorValue: 0xFF059669,
          fillColorValue: 0x22059669,
          strokeWidth: 2.4,
        ),
      ],
      textBoxes: const <NoteTextBox>[
        NoteTextBox(
          id: 'vn_la',
          rect: Rect.fromLTWH(56, 48, 42, 38),
          text: r'\displaystyle A',
          isLatexMath: true,
          colorValue: 0xFF1A3FA0,
        ),
        NoteTextBox(
          id: 'vn_lb',
          rect: Rect.fromLTWH(172, 48, 42, 38),
          text: r'\displaystyle B',
          isLatexMath: true,
          colorValue: 0xFF059669,
        ),
      ],
    );
  }
}

Future<void> showStampsDrawerDialog(
  BuildContext context,
  NotebookViewModel vm,
) => showDialog<void>(context: context, builder: (_) => _StampLibrary(vm));

enum _Category {
  solids('3D Solids', Icons.view_in_ar_rounded),
  space('Axes & planes', Icons.layers_outlined),
  flat('2D', Icons.category_outlined),
  saved('Saved', Icons.bookmark_border_rounded);

  const _Category(this.title, this.icon);
  final String title;
  final IconData icon;
}

class _StampLibrary extends StatefulWidget {
  const _StampLibrary(this.vm);
  final NotebookViewModel vm;
  @override
  State<_StampLibrary> createState() => _StampLibraryState();
}

class _StampLibraryState extends State<_StampLibrary> {
  final name = TextEditingController(text: 'Custom Stamp');
  var category = _Category.solids;
  bool hidden = true, labels = true;
  String? error;
  int sheet = 0;

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  void insert(NoteStampItem stamp) {
    if (widget.vm.insertStampOntoPage(stamp)) {
      Navigator.pop(context);
    } else {
      setState(() => error = widget.vm.statusMessage);
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.vm;
    final colors = Theme.of(context).colorScheme;
    final page = vm.currentPage;
    final space = category == _Category.space;
    final items = switch (category) {
      _Category.flat => BuiltinMathStamps.flat(),
      _Category.saved => vm.customStamps,
      _ => [
        for (final kind in SpatialStamp.values)
          if (kind.space == space)
            kind.build(
              color: vm.inkColorValue,
              hiddenEdges: space || hidden,
              labels: labels,
            ),
      ],
    };
    final canSave =
        vm.selectedStrokeIds.isNotEmpty || vm.selectedLassoTextIds.isNotEmpty;
    return Dialog(
      insetPadding: const EdgeInsets.all(10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: 840,
        height: 642,
        child: LayoutBuilder(
          builder: (context, box) {
            final small = box.maxWidth < 580;
            final short = box.maxHeight < 360;
            final cols = box.maxWidth >= 710
                ? 4
                : box.maxWidth >= 505
                ? 3
                : 2;
            final gap = small ? 8.0 : 12.0;
            final pad = small ? 10.0 : 20.0;
            final room = math.max(
              1.0,
              box.maxHeight - (short ? 116 : 176) - (canSave ? 64 : 0),
            );
            final maxRows = math.max(
              1,
              ((room + gap) / (short ? 122 : 137)).floor(),
            );
            final rows = math.max(
              1,
              math.min((items.length / cols).ceil(), maxRows),
            );
            final height = ((room - gap * (rows - 1)) / rows).clamp(
              106.0,
              space ? 224.0 : 168.0,
            );
            final perSheet = cols * rows;
            final count = math.max(1, (items.length / perSheet).ceil());
            final shown = sheet.clamp(0, count - 1);
            final start = shown * perSheet;
            final toggle = category == _Category.solids || space;
            return Column(
              children: [
                if (!short)
                  Padding(
                    padding: EdgeInsets.fromLTRB(pad, 8, 8, 4),
                    child: Row(
                      children: [
                        Icon(
                          Icons.auto_awesome_mosaic_outlined,
                          color: colors.primary,
                          size: 25,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Math Stamps',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: small ? 20 : 23,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Close',
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                  ),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    pad,
                    short ? 6 : 0,
                    short ? 4 : pad,
                    8,
                  ),
                  child: Row(
                    children: [
                      for (final tab in _Category.values)
                        Expanded(
                          flex: tab == _Category.space
                              ? 14
                              : tab == _Category.flat
                              ? 7
                              : 11,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 1),
                            child: Semantics(
                              selected: tab == category,
                              button: true,
                              child: Material(
                                color: tab == category
                                    ? colors.primary
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(10),
                                child: InkWell(
                                  key: ValueKey('stamps-${tab.name}'),
                                  borderRadius: BorderRadius.circular(10),
                                  onTap: () => setState(() {
                                    sheet = 0;
                                    category = tab;
                                    error = null;
                                  }),
                                  child: SizedBox(
                                    height: 40,
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                      ),
                                      child: Center(
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              if (!small) ...[
                                                Icon(
                                                  tab.icon,
                                                  size: 20,
                                                  color: tab == category
                                                      ? colors.onPrimary
                                                      : colors.onSurfaceVariant,
                                                ),
                                                const SizedBox(width: 7),
                                              ],
                                              Text(
                                                tab.title,
                                                style: TextStyle(
                                                  fontWeight: FontWeight.w700,
                                                  fontSize: small ? 15 : 17,
                                                  color: tab == category
                                                      ? colors.onPrimary
                                                      : colors.onSurface,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (short)
                        IconButton(
                          tooltip: 'Close',
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(Icons.close),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    key: ValueKey((category, shown)),
                    padding: EdgeInsets.symmetric(horizontal: pad),
                    children: [
                      if (canSave)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: name,
                                  decoration: const InputDecoration(
                                    isDense: true,
                                    labelText: 'Selection name',
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              FilledButton.icon(
                                onPressed: () {
                                  vm.saveCurrentLassoAsStamp(name.text);
                                  name.text = 'Custom Stamp';
                                  FocusScope.of(context).unfocus();
                                  setState(() {
                                    sheet = 0;
                                    category = _Category.saved;
                                  });
                                },
                                icon: const Icon(
                                  Icons.bookmark_add_outlined,
                                  size: 18,
                                ),
                                label: const Text('Save'),
                              ),
                            ],
                          ),
                        ),
                      if (error != null)
                        Text(error!, style: TextStyle(color: colors.error)),
                      if (items.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                            'Select ink or text with Lasso, then open Math Stamps to save it here.',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 17),
                          ),
                        ),
                      GridView.builder(
                        shrinkWrap: true,
                        primary: false,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: math.min(perSheet, items.length - start),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: cols,
                          mainAxisExtent: height,
                          crossAxisSpacing: gap,
                          mainAxisSpacing: gap,
                        ),
                        itemBuilder: (context, i) {
                          final st = items[start + i];
                          final custom = category == _Category.saved;
                          final title = custom
                              ? st.name
                              : st.name.replaceFirst(RegExp(r'^3D '), '');
                          return Material(
                            color: colors.surfaceContainerLow,
                            shape: RoundedRectangleBorder(
                              side: BorderSide(color: colors.outlineVariant),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: Stack(
                              children: [
                                Positioned.fill(
                                  child: InkWell(
                                    key: ValueKey(st.id),
                                    onTap: () => insert(st),
                                    child: Column(
                                      children: [
                                        Expanded(
                                          child: Padding(
                                            padding: const EdgeInsets.fromLTRB(
                                              5,
                                              5,
                                              5,
                                              0,
                                            ),
                                            child: Ink(
                                              decoration: BoxDecoration(
                                                color: page.backgroundColor,
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                              ),
                                              child: Padding(
                                                padding: const EdgeInsets.all(
                                                  7,
                                                ),
                                                child: CustomPaint(
                                                  size: Size.infinite,
                                                  painter: _StampPreview(
                                                    st,
                                                    page.ink,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                        SizedBox(
                                          height: 44,
                                          child: Center(
                                            child: Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 4,
                                                  ),
                                              child: Text(
                                                title,
                                                textAlign: TextAlign.center,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: small ? 14.5 : 16,
                                                  height: 1.16,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                if (custom)
                                  Positioned(
                                    right: 5,
                                    top: 5,
                                    child: IconButton.filledTonal(
                                      tooltip: 'Delete ${st.name}',
                                      icon: const Icon(
                                        Icons.delete_outline,
                                        size: 18,
                                      ),
                                      onPressed: () => setState(
                                        () => vm.deleteCustomStamp(st.id),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 8),
                    ],
                  ),
                ),
                if (toggle || count > 1)
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: small ? 4 : pad,
                      vertical: 2,
                    ),
                    child: Row(
                      children: [
                        if (count > 1) ...[
                          IconButton(
                            tooltip: 'Previous stamps',
                            onPressed: shown > 0
                                ? () => setState(() => sheet = shown - 1)
                                : null,
                            icon: const Icon(Icons.chevron_left),
                          ),
                          Text(
                            '${shown + 1}/$count',
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Next stamps',
                            onPressed: shown + 1 < count
                                ? () => setState(() => sheet = shown + 1)
                                : null,
                            icon: const Icon(Icons.chevron_right),
                          ),
                        ],
                        if (!small && count == 1)
                          Expanded(
                            child: Text(
                              'Choose a diagram to place it on the page.',
                              style: TextStyle(
                                fontSize: 15,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          )
                        else
                          const Spacer(),
                        if (toggle) ...[
                          SizedBox(
                            width: space
                                ? 54
                                : small
                                ? 87
                                : 100,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                space ? 'Labels' : 'Hidden edges',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 15,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Switch(
                            value: space ? labels : hidden,
                            onChanged: (on) => setState(() {
                              if (space) {
                                labels = on;
                              } else {
                                hidden = on;
                              }
                            }),
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _StampPreview extends CustomPainter {
  const _StampPreview(this.stamp, this.ink);
  final NoteStampItem stamp;
  final PaperInk ink;

  @override
  void paint(Canvas canvas, Size size) {
    final b = stamp.bounds;
    if (b.isEmpty || size.isEmpty) return;
    final scale = math.min(size.width / b.width, size.height / b.height);
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(scale);
    canvas.translate(-b.center.dx, -b.center.dy);
    VectorInkPainter(strokes: stamp.strokes, ink: ink).paint(canvas, b.size);
    for (final t in stamp.textBoxes) {
      final p = TextPainter(
        text: TextSpan(
          text: t.text.replaceFirst(r'\displaystyle ', ''),
          style: TextStyle(
            color: ink.color(t.colorValue),
            fontFamily: 'Pyidaungsu',
            fontSize: t.fontSize,
            fontStyle: t.isLatexMath ? FontStyle.italic : FontStyle.normal,
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 2,
        ellipsis: '…',
      )..layout(maxWidth: t.rect.width);
      canvas.save();
      canvas.translate(t.rect.center.dx, t.rect.center.dy);
      canvas.rotate(t.rotation);
      p.paint(canvas, -p.size.center(Offset.zero));
      canvas.restore();
      p.dispose();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_StampPreview old) => old.stamp != stamp || old.ink != ink;
}
