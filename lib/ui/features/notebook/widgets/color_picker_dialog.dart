import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../../domain/models/note_models.dart';
import '../../../../domain/use_cases/highlighter_engine.dart';
import '../view_models/notebook_view_model.dart';
import '../view_models/laser_controller.dart';

String _hex(int value) =>
    '#${(value & 0xffffff).toRadixString(16).padLeft(6, '0').toUpperCase()}';

Future<int?> showColorPickerDialog(
  BuildContext context, {
  required int initialColor,
  required String title,
  List<int>? presets,
  PaperInk ink = PaperInk.original,
  Color? background,
  NotebookViewModel? vm,
  bool isPaper = false,
}) {
  final model = vm ?? Provider.of<NotebookViewModel?>(context, listen: false);
  return showDialog<int>(
    context: context,
    builder: (_) => _Picker(
      initial: initialColor,
      title: title,
      presets: presets ?? model?.writingColors ?? PaperInk.presets,
      ink: ink,
      vm: model,
      background:
          background ?? model?.currentPage.backgroundColor ?? Colors.white,
      isPaper: isPaper,
    ),
  );
}

/// Compact windows keep the color picker visible beside the active tool.
class CustomColorButton extends StatelessWidget {
  const CustomColorButton(
    this.vm, {
    super.key,
    this.compact = false,
    this.square = false,
  });
  final bool square;
  final NotebookViewModel vm;
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final tool = vm.activeTool;
    final marker = tool == ActiveTool.highlighter,
        laser = tool == ActiveTool.laser;
    final raw = marker
        ? vm.highlighterColorValue
        : laser
        ? vm.laserColorValue
        : vm.inkColorValue;
    final ink = laser ? PaperInk.original : vm.currentPage.ink;
    final color = ink.color(raw);
    final light = PaperInk.dark(color) ? Colors.white : const Color(0xff101828);
    Future<void> open() async {
      final picked = await showColorPickerDialog(
        context,
        vm: vm,
        initialColor: raw,
        title: marker
            ? 'Highlighter color'
            : laser
            ? 'Laser color'
            : 'Ink color',
        presets: marker
            ? HighlighterPreset.presets.map((e) => e.colorValue).toList()
            : laser
            ? LaserController.colors.values.toList()
            : vm.writingColors,
        ink: ink,
      );
      if (picked == null || !context.mounted) return;
      if (marker) {
        vm.setHighlighterColor(picked);
      } else if (laser) {
        vm.setLaserColor(picked);
      } else if (tool == ActiveTool.lasso && vm.hasLassoSelection) {
        vm.recolorLassoSelectionWith(picked);
      } else {
        vm.setInkColor(picked);
      }
    }

    if (square) {
      return Tooltip(
        message: 'Custom Color',
        child: InkWell(
          key: const ValueKey('custom-color'),
          onTap: open,
          child: SizedBox.square(
            dimension: 32,
            child: Center(
              child: Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(2),
                  border: Border.all(
                    color: const Color(0xff151515),
                    width: 1.5,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }
    return Tooltip(
      message: 'Custom Color',
      child: Material(
        color: color,
        shape: StadiumBorder(
          side: BorderSide(color: light.withValues(alpha: .3)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const ValueKey('custom-color'),
          onTap: open,
          child: Padding(
            padding: EdgeInsets.symmetric(
              vertical: 6,
              horizontal: compact ? 9 : 11,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.palette_outlined, color: light, size: 19),
                if (!compact) ...[
                  const SizedBox(width: 6),
                  Text(
                    'Color',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                      color: light,
                    ),
                  ),
                  Icon(Icons.expand_more, size: 16, color: light),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Keep the selection backing and current colour tile in fixed slots.
class DarkInkStrip extends StatelessWidget {
  const DarkInkStrip(this.vm, {super.key});
  final NotebookViewModel vm;

  @override
  Widget build(BuildContext context) {
    final active = vm.inkColor.toARGB32();
    return Material(
      color: const Color(0xff353535),
      borderRadius: BorderRadius.circular(7),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final c in PaperInk.darkPresets)
              Semantics(
                button: true,
                selected: c == active,
                child: Tooltip(
                  message: _hex(c),
                  child: InkWell(
                    key: ValueKey('ink-${_hex(c)}'),
                    onTap: () => vm.setInkColor(c),
                    borderRadius: BorderRadius.circular(5),
                    child: Container(
                      width: 26,
                      height: 32,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(5),
                        color: c == active ? const Color(0xff2a2a2a) : null,
                        border: Border.all(
                          color: c == active
                              ? const Color(0xff202020)
                              : Colors.transparent,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Container(
                        width: 16,
                        height: 16,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Color(c),
                          border: Border.all(
                            color: const Color(0xff141414),
                            width: 1.4,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            CustomColorButton(vm, square: true),
          ],
        ),
      ),
    );
  }
}

class _Picker extends StatefulWidget {
  const _Picker({
    required this.initial,
    required this.title,
    required this.presets,
    required this.ink,
    required this.vm,
    required this.background,
    required this.isPaper,
  });
  final int initial;
  final String title;
  final List<int> presets;
  final PaperInk ink;
  final NotebookViewModel? vm;
  final Color background;
  final bool isPaper;
  @override
  State<_Picker> createState() => _PickerState();
}

class _PickerState extends State<_Picker> {
  late int raw = widget.initial;
  int get value => widget.ink.resolve(raw);
  late HSVColor hsv = HSVColor.fromColor(Color(value));
  late final hex = TextEditingController(text: _hex(value));
  bool invalid = false;
  @override
  void dispose() {
    hex.dispose();
    super.dispose();
  }

  void select(int c, {bool typing = false, HSVColor? model}) {
    setState(() {
      invalid = false;
      raw = c;
      hsv = model ?? HSVColor.fromColor(Color(value));
      if (!typing) {
        hex.value = TextEditingValue(
          text: _hex(value),
          selection: const TextSelection.collapsed(offset: 7),
        );
      }
    });
  }

  void change(HSVColor next) => select(next.toColor().toARGB32(), model: next);
  void enter(String input) {
    final text = input.trim().replaceFirst(RegExp(r'^#'), '');
    if (!RegExp(r'^[a-fA-F0-9]{6}$').hasMatch(text)) {
      setState(() => invalid = true);
      return;
    }
    select(0xff000000 | int.parse(text, radix: 16), typing: true);
  }

  Widget dot(int c) {
    final chosen = widget.ink.resolve(c) == value;
    final color = widget.ink.color(c);
    return Tooltip(
      message: _hex(color.toARGB32()),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: () => select(c),
        child: Container(
          width: 29,
          height: 29,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: color,
            border: Border.all(
              color: chosen
                  ? const Color(0xff3182ff)
                  : Colors.grey.withValues(alpha: .6),
              width: chosen ? 2.5 : 1,
            ),
          ),
          child: chosen
              ? Icon(
                  Icons.check,
                  size: 17,
                  color: PaperInk.dark(color) ? Colors.white : Colors.black,
                )
              : null,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.vm;
    final saved = vm?.savedColors ?? const <int>[];
    final color = Color(value);
    final bg = widget.isPaper ? color : widget.background;
    final fg = widget.isPaper
        ? PaperInk.forPaper(
            bg,
            enabled: vm?.currentPage.brightInkOnDark ?? true,
          ).color(vm?.inkColorValue ?? PaperInk.presets.first)
        : color;
    final selected = saved.contains(value);
    final adjusted = widget.ink.resolve(raw) != raw;
    final light = PaperInk.dark(color) ? Colors.white : Colors.black;
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
      title: Text(widget.title),
      contentPadding: const EdgeInsets.fromLTRB(22, 12, 22, 0),
      content: SizedBox(
        width: 386,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.grey.withValues(alpha: .4)),
                ),
                child: Row(
                  children: [
                    Text(
                      'Aa   x² + y²',
                      style: TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w700,
                        color: fg,
                      ),
                    ),
                    const SizedBox(width: 18),
                    Expanded(
                      child: Container(
                        height: 4,
                        decoration: BoxDecoration(
                          color: fg,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 9,
                runSpacing: 8,
                children: widget.presets.map(dot).toList(),
              ),
              const SizedBox(height: 14),
              LayoutBuilder(
                builder: (ctx, box) {
                  final width = box.maxWidth;
                  const height = 138.0;
                  void choose(Offset pos) => change(
                    hsv
                        .withSaturation((pos.dx / width).clamp(0, 1))
                        .withValue((1 - pos.dy / height).clamp(0, 1)),
                  );
                  return Semantics(
                    label: 'Saturation and brightness',
                    child: GestureDetector(
                      key: const ValueKey('saturation-value'),
                      onTapDown: (e) => choose(e.localPosition),
                      onPanUpdate: (e) => choose(e.localPosition),
                      child: SizedBox(
                        height: height,
                        width: width,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Positioned.fill(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(9),
                                  gradient: LinearGradient(
                                    colors: [
                                      Colors.white,
                                      HSVColor.fromAHSV(
                                        1,
                                        hsv.hue,
                                        1,
                                        1,
                                      ).toColor(),
                                    ],
                                  ),
                                ),
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(9),
                                    gradient: const LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [Color(0x00000000), Colors.black],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            Positioned(
                              left: hsv.saturation * width - 8,
                              top: (1 - hsv.value) * height - 8,
                              child: IgnorePointer(
                                child: Container(
                                  width: 16,
                                  height: 16,
                                  decoration: BoxDecoration(
                                    color: color,
                                    shape: BoxShape.circle,
                                    border: Border.all(color: light, width: 2),
                                    boxShadow: const [
                                      BoxShadow(
                                        blurRadius: 4,
                                        color: Colors.black38,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
              SizedBox(
                height: 44,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Container(
                      height: 12,
                      margin: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        gradient: LinearGradient(
                          colors: List.generate(
                            7,
                            (i) => HSVColor.fromAHSV(1, i * 60, 1, 1).toColor(),
                          ),
                        ),
                      ),
                    ),
                    SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 0,
                        overlayShape: const RoundSliderOverlayShape(
                          overlayRadius: 10,
                        ),
                        thumbShape: const RoundSliderThumbShape(
                          enabledThumbRadius: 9,
                        ),
                        thumbColor: Colors.white,
                        activeTrackColor: Colors.transparent,
                        inactiveTrackColor: Colors.transparent,
                      ),
                      child: Slider(
                        value: hsv.hue,
                        max: 360,
                        onChanged: (v) => change(hsv.withHue(v)),
                        semanticFormatterCallback: (v) => 'Hue ${v.round()}',
                      ),
                    ),
                  ],
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('color-hex'),
                      controller: hex,
                      onChanged: enter,
                      autocorrect: false,
                      enableSuggestions: false,
                      textCapitalization: TextCapitalization.characters,
                      decoration: InputDecoration(
                        isDense: true,
                        labelText: 'HEX',
                        border: const OutlineInputBorder(),
                        errorText: invalid ? 'Use #RRGGBB' : null,
                      ),
                    ),
                  ),
                  if (vm != null) ...[
                    const SizedBox(width: 8),
                    TextButton.icon(
                      onPressed: invalid || (!selected && saved.length >= 12)
                          ? null
                          : () {
                              vm.setSavedColors(
                                selected
                                    ? saved.where((e) => e != value).toList()
                                    : [value, ...saved],
                              );
                              setState(() {});
                            },
                      icon: Icon(
                        selected
                            ? Icons.remove_circle_outline
                            : Icons.add_circle_outline,
                        size: 18,
                      ),
                      label: Text(selected ? 'Remove' : 'Save color'),
                    ),
                  ],
                ],
              ),
              if (adjusted &&
                  hex.text.toUpperCase().replaceFirst('#', '') !=
                      _hex(value).substring(1))
                Text('Bright ink preview  ${_hex(value)}'),
              if (saved.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  'My colors   ${saved.length}/12',
                  style: Theme.of(context).textTheme.labelMedium,
                ),
                const SizedBox(height: 5),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: saved.map(dot).toList(),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: invalid ? null : () => Navigator.pop(context, raw),
          child: const Text('Apply'),
        ),
      ],
    );
  }
}
