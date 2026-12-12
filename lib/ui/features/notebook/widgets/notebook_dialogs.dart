import 'package:flutter/material.dart';
import 'package:flutter_math_fork/flutter_math.dart';

import '../../../../data/services/note_storage_service.dart';
import '../../../../data/services/ocr_service.dart';
import '../../../../domain/models/note_models.dart';
import '../view_models/notebook_view_model.dart';

import 'color_picker_dialog.dart';
export 'color_picker_dialog.dart';

Future<void> showTemplateAndBgDialog(
  BuildContext context,
  NotebookViewModel vm,
) {
  return showDialog<void>(
    context: context,
    builder: (BuildContext ctx) {
      return ListenableBuilder(
        listenable: vm,
        builder: (BuildContext ctx, _) {
          final NotePage page = vm.currentPage;
          return AlertDialog(
            title: const Text('Page Template & Background Color'),
            content: SizedBox(
              width: 380,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Text(
                      'Page Size & Orientation',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: PageSizePreset.values.map((PageSizePreset p) {
                        final bool selected =
                            !page.edgeToEdge &&
                            (page.pageSize.width - p.size.width).abs() < 2 &&
                            (page.pageSize.height - p.size.height).abs() < 2;
                        return ChoiceChip(
                          label: Text(
                            p.label,
                            style: const TextStyle(fontSize: 12),
                          ),
                          selected: selected,
                          onSelected: (_) {
                            vm.setPageSize(p.size);
                            vm.requestFitPage();
                          },
                        );
                      }).toList(),
                    ),
                    if (page.annotationImageBase64 == null)
                      ChoiceChip(
                        selected: page.edgeToEdge,
                        onSelected: (_) => vm.fillFrame(),
                        label: const Text('Fill Frame (default)'),
                      ),
                    const SizedBox(height: 14),
                    const Text(
                      'Template Style',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: PageTemplateType.values.map((
                        PageTemplateType t,
                      ) {
                        return ChoiceChip(
                          label: Text(t.label),
                          selected: page.template == t,
                          onSelected: (_) => vm.setPageTemplate(t),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Line / Grid Spacing (${page.gridSpacing.round()} px)',
                    ),
                    Slider(
                      value: page.gridSpacing,
                      min: 18,
                      max: 64,
                      divisions: 23,
                      onChanged: vm.setPageGridSpacing,
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: <Widget>[
                        const Text(
                          'Paper color',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                        TextButton.icon(
                          onPressed: () async {
                            final int? picked = await showColorPickerDialog(
                              ctx,
                              initialColor: page.backgroundColorValue,
                              title: 'Custom Paper Background',
                              presets: NotebookViewModel.paperPalette,
                              vm: vm,
                              isPaper: true,
                            );
                            if (picked != null) {
                              vm.setPageBackgroundColor(picked);
                            }
                          },
                          icon: const Icon(Icons.colorize, size: 18),
                          label: const Text('Custom'),
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: NotebookViewModel.paperPalette.map((int c) {
                        final bool sel = page.backgroundColorValue == c;
                        return InkWell(
                          onTap: () => vm.setPageBackgroundColor(c),
                          borderRadius: BorderRadius.circular(18),
                          child: Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: Color(c),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: sel
                                    ? const Color(0xFF2563EB)
                                    : Colors.black26,
                                width: sel ? 3 : 1,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    if (PaperInk.dark(page.backgroundColor))
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Bright ink on dark paper'),
                        subtitle: const Text(
                          'Lighten preset ink, text and markers on this page.',
                        ),
                        value: page.brightInkOnDark,
                        onChanged: vm.setBrightInkOnDark,
                      ),
                  ],
                ),
              ),
            ),
            actions: <Widget>[
              TextButton.icon(
                onPressed: vm.applyCurrentStyleToAllPages,
                icon: const Icon(Icons.copy_all_outlined, size: 18),
                label: const Text('Apply to All Pages'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Done'),
              ),
            ],
          );
        },
      );
    },
  );
}

Future<NoteTextBox?> showTextBoxEditorDialog(
  BuildContext context,
  NoteTextBox box,
) {
  final TextEditingController ctrl = TextEditingController(text: box.text);
  bool isLatex = box.isLatexMath;
  double fontSize = box.fontSize;
  return showDialog<NoteTextBox>(
    context: context,
    builder: (BuildContext ctx) {
      return StatefulBuilder(
        builder: (BuildContext ctx, StateSetter setModalState) {
          final String previewTex = OcrLatexFormatter.normalizeLatex(ctrl.text);
          return AlertDialog(
            title: const Text('Edit Text / LaTeX Math'),
            content: SizedBox(
              width: 440,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(r'Pure LaTeX Math (\displaystyle)'),
                    subtitle: const Text(
                      r'Inline math in Text mode also works via $...$',
                    ),
                    value: isLatex,
                    onChanged: (bool v) => setModalState(() => isLatex = v),
                  ),
                  TextField(
                    controller: ctrl,
                    maxLines: 4,
                    onChanged: (_) => setModalState(() {}),
                    decoration: InputDecoration(
                      border: const OutlineInputBorder(),
                      hintText: isLatex
                          ? r'\frac{\mathrm{d}y}{\mathrm{d}x} + \overrightarrow{AB}'
                          : r'မြန်မာစာ / English / $\displaystyle \int_0^1 x^2\,\mathrm{d}x$',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text('Font Size: ${fontSize.round()} pt'),
                  Slider(
                    value: fontSize,
                    min: 12,
                    max: 42,
                    onChanged: (double v) => setModalState(() => fontSize = v),
                  ),
                  if (isLatex && previewTex.isNotEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.black12),
                      ),
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Math.tex(
                          previewTex,
                          mathStyle: MathStyle.display,
                          textStyle: TextStyle(fontSize: fontSize),
                          onErrorFallback: (FlutterMathException e) => Text(
                            e.message,
                            style: const TextStyle(color: Colors.redAccent),
                          ),
                        ),
                      ),
                    ),
                ],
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
                      isLatexMath: isLatex,
                      fontSize: fontSize,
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

Future<String?> showTableCellEditorDialog(
  BuildContext context,
  String initialText,
) {
  final TextEditingController ctrl = TextEditingController(text: initialText);
  return showDialog<String>(
    context: context,
    builder: (BuildContext ctx) {
      return AlertDialog(
        title: const Text('Edit Table Cell'),
        content: TextField(
          controller: ctrl,
          style: const TextStyle(fontSize: 21),
          autofocus: true,
          maxLines: 2,
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            hintText: r'Cell value or inline math e.g. $\frac{1}{x+1}$',
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: const Text('Update'),
          ),
        ],
      );
    },
  );
}

Future<void> showNotebookManagerDialog(
  BuildContext context,
  NotebookViewModel vm,
) {
  return showDialog<void>(
    context: context,
    builder: (BuildContext ctx) {
      return ListenableBuilder(
        listenable: vm,
        builder: (BuildContext ctx, _) {
          return AlertDialog(
            title: const Text('Saved Notebooks'),
            content: SizedBox(
              width: 420,
              height: 320,
              child: vm.savedNotebooks.isEmpty
                  ? const Center(child: Text('No saved notebooks yet.'))
                  : ListView.separated(
                      itemCount: vm.savedNotebooks.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (BuildContext context, int i) {
                        final NotebookSummary nb = vm.savedNotebooks[i];
                        final bool current = nb.id == vm.document.id;
                        return ListTile(
                          selected: current,
                          leading: Icon(
                            current ? Icons.book : Icons.book_outlined,
                            color: current ? const Color(0xFF2563EB) : null,
                          ),
                          title: Text(
                            nb.title,
                            style: TextStyle(
                              fontWeight: current
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                          subtitle: Text('${nb.pageCount} page(s)'),
                          onTap: () async {
                            await vm.switchNotebook(nb.id);
                            if (ctx.mounted) Navigator.pop(ctx);
                          },
                          trailing: IconButton(
                            tooltip: 'Delete Notebook',
                            icon: const Icon(
                              Icons.delete_outline,
                              color: Colors.redAccent,
                            ),
                            onPressed: () => vm.deleteSavedNotebook(nb.id),
                          ),
                        );
                      },
                    ),
            ),
            actions: <Widget>[
              TextButton.icon(
                onPressed: () async {
                  await vm.createNewNotebook();
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                icon: const Icon(Icons.add),
                label: const Text('New Notebook'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Close'),
              ),
            ],
          );
        },
      );
    },
  );
}
