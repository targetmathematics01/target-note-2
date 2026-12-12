import 'package:flutter/material.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import '../../../../domain/models/note_models.dart';
import '../../../../domain/use_cases/resize.dart';
import 'selection_controls.dart';
import '../../notebook/widgets/recolor_popup.dart';

/// Renders movable, resizable, rotatable Text & LaTeX (\displaystyle) boxes.
class NoteTextBoxLayer extends StatelessWidget {
  const NoteTextBoxLayer({
    super.key,
    this.unit = 1,
    this.page,
    required this.textBoxes,
    required this.selectedTextBoxId,
    required this.interactive,
    required this.onSelect,
    required this.onBeginTransform,
    required this.onUpdate,
    required this.onEditRequested,
    required this.onDelete,
  });

  final NotePage? page;
  final List<NoteTextBox> textBoxes;
  final String? selectedTextBoxId;
  final bool interactive;
  final double unit;
  final ValueChanged<String?> onSelect;
  final VoidCallback onBeginTransform;
  final ValueChanged<NoteTextBox> onUpdate;
  final ValueChanged<NoteTextBox> onEditRequested;
  final ValueChanged<String> onDelete;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        ...textBoxes.map((NoteTextBox box) {
          final ink =
              page?.textInk(box.backgroundColorValue) ?? PaperInk.original;
          final bool isSelected = box.id == selectedTextBoxId;
          return Positioned.fromRect(
            rect: box.rect,
            child: IgnorePointer(
              ignoring: !interactive,
              child: Transform.rotate(
                angle: box.rotation,
                child: GestureDetector(
                  onTap: () => onSelect(box.id),
                  onDoubleTap: () => onEditRequested(box),
                  onPanStart: isSelected ? (_) => onBeginTransform() : null,
                  onPanUpdate: isSelected
                      ? (DragUpdateDetails d) {
                          onUpdate(box.copyWith(rect: box.rect.shift(d.delta)));
                        }
                      : null,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: <Widget>[
                      Positioned.fill(
                        top: 0,
                        child: Container(
                          width: double.infinity,
                          height: double.infinity,
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: box.backgroundColor,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: isSelected
                                  ? const Color(0xFF2563EB)
                                  : (box.borderColorValue != 0
                                        ? ink.color(box.borderColorValue)
                                        : Colors.transparent),
                              width: isSelected
                                  ? 1.8
                                  : (box.borderColorValue != 0 ? 1.5 : 1.0),
                            ),
                          ),
                          child: RichMathTextRenderer(
                            text: box.text,
                            textAlign: box.textAlign,
                            isPureLatex: box.isLatexMath,
                            color: ink.color(box.colorValue),
                            fontSize: box.fontSize,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }),
        for (final box in textBoxes)
          if (box.id == selectedTextBoxId)
            Positioned.fill(
              child: IgnorePointer(
                ignoring: !interactive,
                child: _controls(box),
              ),
            ),
      ],
    );
  }

  Widget _controls(NoteTextBox box) {
    final ink = page?.textInk(box.backgroundColorValue) ?? PaperInk.original;
    return SelectionControls(
      key: ValueKey(box.id),
      label: 'text',
      bounds: box.rect,
      angle: box.rotation,
      unit: unit,
      onBegin: onBeginTransform,
      onEnd: (cancel) {
        if (cancel) onUpdate(box);
      },
      onRotate: (delta) =>
          onUpdate(box.copyWith(rotation: box.rotation + delta)),
      onResize: (handle, delta) {
        final next = handle.resize(
          box.rect,
          delta,
          box.rotation,
          ResizeLimits.forSize(
            box.rect.size,
            const Size(90, 42),
            const Size(1100, 900),
          ),
        );
        onUpdate(
          box.copyWith(
            rect: next,
            fontSize: handle.corner
                ? box.fontSize * next.width / box.rect.width
                : box.fontSize,
          ),
        );
      },
      actions: Material(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(14),
        elevation: 3,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            IconButton(
              tooltip: 'Edit Text / LaTeX',
              constraints: const BoxConstraints(minWidth: 28, minHeight: 26),
              padding: EdgeInsets.zero,
              icon: const Icon(
                Icons.edit_outlined,
                size: 15,
                color: Colors.white,
              ),
              onPressed: () => onEditRequested(box),
            ),
            Builder(
              builder: (BuildContext btnCtx) => IconButton(
                tooltip: 'Recolor Text...',
                constraints: const BoxConstraints(minWidth: 28, minHeight: 26),
                padding: EdgeInsets.zero,
                icon: const Icon(
                  Icons.palette_outlined,
                  size: 15,
                  color: Color(0xFFFBBF24),
                ),
                onPressed: () async {
                  final int? picked = await showRecolorPopup(
                    btnCtx,
                    initialColor: box.colorValue,
                    ink: ink,
                  );
                  if (picked != null) {
                    onBeginTransform();
                    onUpdate(box.copyWith(colorValue: picked));
                  }
                },
              ),
            ),
            IconButton(
              tooltip: 'Delete Box',
              constraints: const BoxConstraints(minWidth: 28, minHeight: 26),
              padding: EdgeInsets.zero,
              icon: const Icon(Icons.close, size: 15, color: Color(0xFFFB7185)),
              onPressed: () => onDelete(box.id),
            ),
          ],
        ),
      ),
    );
  }
}

/// Renders either pure LaTeX in 100% \displaystyle or mixed Myanmar/English text
/// with inline $...$ / $$...$$ equations automatically promoted to \displaystyle.
class RichMathTextRenderer extends StatelessWidget {
  const RichMathTextRenderer({
    super.key,
    required this.text,
    required this.isPureLatex,
    required this.color,
    required this.fontSize,
    this.textAlign = TextAlign.left,
  });

  final String text;
  final bool isPureLatex;
  final Color color;
  final double fontSize;
  final TextAlign textAlign;

  static String ensureDisplayStyle(String rawLatex) {
    String cleaned = rawLatex.trim();
    if (cleaned.startsWith(r'$$') &&
        cleaned.endsWith(r'$$') &&
        cleaned.length > 4) {
      cleaned = cleaned.substring(2, cleaned.length - 2).trim();
    } else if (cleaned.startsWith(r'$') &&
        cleaned.endsWith(r'$') &&
        cleaned.length > 2) {
      cleaned = cleaned.substring(1, cleaned.length - 1).trim();
    }
    // Strictly enforce \overrightarrow over \vec per user math rules
    cleaned = cleaned.replaceAllMapped(
      RegExp(r'\\vec\{([^}]+)\}'),
      (Match m) => '\\overrightarrow{${m.group(1)}}',
    );
    if (!cleaned.startsWith(r'\displaystyle')) {
      cleaned = '\\displaystyle $cleaned';
    }
    return cleaned;
  }

  @override
  Widget build(BuildContext context) {
    if (text.trim().isEmpty) {
      return Text(
        isPureLatex ? 'Tap to enter LaTeX...' : 'စာရိုက်ရန် နှစ်ချက်နှိပ်ပါ...',
        textAlign: textAlign,
        style: TextStyle(
          fontFamily: 'Pyidaungsu',
          color: color.withValues(alpha: 0.45),
          fontSize: fontSize,
        ),
      );
    }

    if (isPureLatex) {
      final String latex = ensureDisplayStyle(text);
      return Align(
        alignment: textAlignment(textAlign),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Math.tex(
            latex,
            mathStyle: MathStyle.display,
            textStyle: TextStyle(color: color, fontSize: fontSize),
            onErrorFallback: (FlutterMathException err) => Text(
              text,
              style: TextStyle(
                fontFamily: 'Pyidaungsu',
                color: color,
                fontSize: fontSize,
              ),
            ),
          ),
        ),
      );
    }

    // Mixed Myanmar/English prose + inline $...$ math segments
    final RegExp mathPattern = RegExp(r'\$\$(.+?)\$\$|\$(.+?)\$', dotAll: true);
    final Iterable<RegExpMatch> matches = mathPattern.allMatches(text);
    if (matches.isEmpty) {
      return Text(
        text,
        textAlign: textAlign,
        style: TextStyle(
          fontFamily: 'Pyidaungsu',
          color: color,
          fontSize: fontSize,
          height: 1.45,
        ),
      );
    }

    final List<InlineSpan> spans = <InlineSpan>[];
    int cursor = 0;
    for (final RegExpMatch m in matches) {
      if (m.start > cursor) {
        spans.add(
          TextSpan(
            text: text.substring(cursor, m.start),
            style: TextStyle(
              fontFamily: 'Pyidaungsu',
              color: color,
              fontSize: fontSize,
              height: 1.45,
            ),
          ),
        );
      }
      final String rawFormula = (m.group(1) ?? m.group(2) ?? '').trim();
      final String dispFormula = ensureDisplayStyle(rawFormula);
      spans.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
            child: Math.tex(
              dispFormula,
              mathStyle: MathStyle.display,
              textStyle: TextStyle(color: color, fontSize: fontSize),
              onErrorFallback: (_) => Text(
                rawFormula,
                style: TextStyle(color: color, fontSize: fontSize),
              ),
            ),
          ),
        ),
      );
      cursor = m.end;
    }
    if (cursor < text.length) {
      spans.add(
        TextSpan(
          text: text.substring(cursor),
          style: TextStyle(
            fontFamily: 'Pyidaungsu',
            color: color,
            fontSize: fontSize,
            height: 1.45,
          ),
        ),
      );
    }

    return RichText(
      textAlign: textAlign,
      text: TextSpan(children: spans),
    );
  }
}
