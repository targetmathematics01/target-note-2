import 'package:flutter/material.dart';
import 'package:flutter_math_fork/flutter_math.dart';

import '../../../../data/services/ocr_service.dart';
import '../../../../domain/models/note_models.dart';
import '../view_models/notebook_view_model.dart';
import 'notebook_dialogs.dart';

/// Rich Text & `\displaystyle` LaTeX Math editor with 1-click Math Symbol Bar
/// and Theorem/Formula Box Background + Border color styling.
Future<NoteTextBox?> showRichTextBoxEditorDialog(
  BuildContext context,
  NoteTextBox box, {
  NotePage? page,
}) {
  final TextEditingController ctrl = TextEditingController(text: box.text);
  bool isLatex = box.isLatexMath;
  double fontSize = box.fontSize.clamp(10.0, 64.0);
  var align = box.textAlign;
  int textColor = box.colorValue;
  int bgColor = box.backgroundColorValue;
  int borderColor = box.borderColorValue;

  const List<(String, String)> mathSnippets = <(String, String)>[
    ('a/b', r'\frac{a}{b}'),
    ('2×2', r'\begin{pmatrix}a&b\\c&d\end{pmatrix}'),
    ('sin', r'\sin(x)'),
    ('cos', r'\cos(x)'),
    ('tan', r'\tan(x)'),
    ('log', r'\log_{a}(x)'),
    ('∂', r'\partial '),
    ('Δ', r'\Delta '),
    ('λ', r'\lambda '),
    ('φ', r'\phi '),
    ('γ', r'\gamma '),
    ('σ', r'\sigma '),
    ('∠', r'\angle '),
    ('∴', r'\therefore '),
    ('∈', r'\in '),
    ('√x', r'\sqrt{x}'),
    ('x²', r'^{2}'),
    ('dy/dx', r'\frac{\mathrm{d}y}{\mathrm{d}x}'),
    ('∫', r'\int_{a}^{b} '),
    ('∑', r'\sum_{i=1}^{n} '),
    ('lim', r'\lim_{x \to 0} '),
    ('AB⃗', r'\overrightarrow{AB}'),
    ('θ', r'\theta'),
    ('π', r'\pi'),
    ('α', r'\alpha'),
    ('β', r'\beta'),
    ('∞', r'\infty'),
    ('≤', r'\le '),
    ('≥', r'\ge '),
    ('≠', r'\neq '),
    ('±', r'\pm '),
  ];

  const List<int> boxFills = <int>[
    0x00000000, // Transparent
    0xEFFFFFFF, // Crisp White
    0xE6FEF9C3, // Soft Yellow Theorem
    0xE6DBEAFE, // Soft Blue Formula
    0xE6D1FAE5, // Soft Mint
    0xE6FFE4E6, // Soft Rose
  ];

  const List<int> boxBorders = <int>[
    0x00000000, // None
    0xFF1A3FA0, // Royal Blue
    0xFF0F172A, // Slate
    0xFFDC2626, // Red
    0xFF059669, // Emerald
    0xFFD97706, // Gold
  ];

  void insertSnippet(String snippet, StateSetter setModal) {
    final String wrapped = isLatex ? snippet : '\$\\displaystyle $snippet\$';
    final TextSelection sel = ctrl.selection;
    final String text = ctrl.text;
    if (sel.isValid && sel.start >= 0 && sel.end <= text.length) {
      final String next = text.replaceRange(sel.start, sel.end, wrapped);
      ctrl.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: sel.start + wrapped.length),
      );
    } else {
      ctrl.text = '$text$wrapped';
      ctrl.selection = TextSelection.collapsed(offset: ctrl.text.length);
    }
    setModal(() {});
  }

  return showDialog<NoteTextBox>(
    context: context,
    builder: (BuildContext ctx) {
      return StatefulBuilder(
        builder: (BuildContext ctx, StateSetter setModal) {
          final ink = page?.textInk(bgColor) ?? PaperInk.original;
          final String previewTex = OcrLatexFormatter.normalizeLatex(ctrl.text);
          return AlertDialog(
            title: const Text('Edit Text / LaTeX Math & Callout Box'),
            content: SizedBox(
              width: 510,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    SwitchListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: const Text(r'Pure LaTeX Math (\displaystyle)'),
                      subtitle: const Text(
                        r'When off, mix Myanmar/English prose with inline $...$ math',
                      ),
                      value: isLatex,
                      onChanged: (bool v) => setModal(() => isLatex = v),
                    ),
                    const Text(
                      'Quick Math Symbols:',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: mathSnippets.map(((String, String) item) {
                        return InkWell(
                          onTap: () => insertSnippet(item.$2, setModal),
                          borderRadius: BorderRadius.circular(6),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFE2E8F0),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              item.$1,
                              style: const TextStyle(
                                fontSize: 16,
                                color: Color(0xff0f172a),
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: ctrl,
                      textAlign: align,
                      style: const TextStyle(fontSize: 20),
                      maxLines: 4,
                      onChanged: (_) => setModal(() {}),
                      decoration: InputDecoration(
                        border: const OutlineInputBorder(),
                        hintText: isLatex
                            ? r'\frac{\mathrm{d}y}{\mathrm{d}x} + \overrightarrow{AB}'
                            : r'မြန်မာစာ / English / $\displaystyle \int_0^1 x^2\,\mathrm{d}x$',
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      children: [
                        for (final e in typeAlignments.entries)
                          ChoiceChip(
                            label: Text(e.value),
                            selected: align == e.key,
                            onSelected: (_) => setModal(() => align = e.key),
                          ),
                      ],
                    ),
                    Row(
                      children: <Widget>[
                        Text('Size: ${fontSize.round()} pt'),
                        Expanded(
                          child: Slider(
                            value: fontSize,
                            min: 10,
                            max: 64,
                            onChanged: (double v) =>
                                setModal(() => fontSize = v),
                          ),
                        ),
                      ],
                    ),
                    // Text Color, Box Fill & Box Border
                    Row(
                      children: <Widget>[
                        const SizedBox(
                          width: 86,
                          child: Text(
                            'Text Color',
                            style: TextStyle(fontSize: 15),
                          ),
                        ),
                        Expanded(
                          child: Wrap(
                            spacing: 6,
                            children: <Widget>[
                              ...(ink == PaperInk.bright ||
                                          Theme.of(ctx).brightness ==
                                              Brightness.dark
                                      ? PaperInk.darkPresets
                                      : NotebookViewModel.inkPalette)
                                  .map((int c) {
                                    return _swatchDot(
                                      ink.resolve(c),
                                      textColor == c,
                                      () => setModal(() => textColor = c),
                                    );
                                  }),
                              InkWell(
                                onTap: () async {
                                  final int? p = await showColorPickerDialog(
                                    ctx,
                                    initialColor: textColor,
                                    ink: ink,
                                    background: page?.backgroundColor,
                                    title: 'Text Color',
                                  );
                                  if (p != null) setModal(() => textColor = p);
                                },
                                child: const Icon(Icons.colorize, size: 19),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: <Widget>[
                        const SizedBox(
                          width: 86,
                          child: Text(
                            'Box Fill',
                            style: TextStyle(fontSize: 15),
                          ),
                        ),
                        Expanded(
                          child: Wrap(
                            spacing: 6,
                            children: boxFills.map((int c) {
                              return _swatchDot(
                                c,
                                bgColor == c,
                                () => setModal(() => bgColor = c),
                                showSlashIfZero: true,
                              );
                            }).toList(),
                          ),
                        ),
                      ],
                    ),
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        const Text('Border ', style: TextStyle(fontSize: 15)),
                        Wrap(
                          spacing: 6,
                          children: boxBorders.map((int c) {
                            return _swatchDot(
                              c,
                              borderColor == c,
                              () => setModal(() => borderColor = c),
                              showSlashIfZero: true,
                            );
                          }).toList(),
                        ),
                      ],
                    ),
                    if (isLatex && previewTex.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: bgColor == 0
                              ? page?.backgroundColor ?? const Color(0xFFF8FAFC)
                              : Color(bgColor),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: borderColor == 0
                                ? Colors.black12
                                : Color(borderColor),
                            width: borderColor == 0 ? 1.0 : 1.8,
                          ),
                        ),
                        alignment: textAlignment(align),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Math.tex(
                            previewTex,
                            mathStyle: MathStyle.display,
                            textStyle: TextStyle(
                              fontSize: fontSize,
                              color: ink.color(textColor),
                            ),
                            onErrorFallback: (FlutterMathException e) => Text(
                              e.message,
                              style: const TextStyle(color: Colors.redAccent),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  final String savedText = isLatex
                      ? OcrLatexFormatter.normalizeLatex(ctrl.text)
                      : ctrl.text;
                  Navigator.pop(
                    ctx,
                    box.copyWith(
                      text: savedText,
                      textAlign: align,
                      isLatexMath: isLatex,
                      fontSize: fontSize,
                      colorValue: textColor,
                      backgroundColorValue: bgColor,
                      borderColorValue: borderColor,
                    ),
                  );
                },
                child: const Text('Save'),
              ),
            ],
          );
        },
      );
    },
  );
}

Widget _swatchDot(
  int colorValue,
  bool selected,
  VoidCallback onTap, {
  bool showSlashIfZero = false,
}) {
  final bool isClear = colorValue == 0;
  return InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(12),
    child: Container(
      width: 22,
      height: 22,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: isClear ? Colors.white : Color(colorValue),
        shape: BoxShape.circle,
        border: Border.all(
          color: selected ? const Color(0xFF2563EB) : Colors.black38,
          width: selected ? 2.4 : 1.0,
        ),
      ),
      child: (isClear && showSlashIfZero)
          ? const Icon(Icons.block, size: 13, color: Colors.black45)
          : null,
    ),
  );
}
