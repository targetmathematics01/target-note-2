import 'package:flutter/material.dart';

import '../../../../domain/models/note_models.dart';
import '../view_models/notebook_view_model.dart';
import 'page_thumbnail.dart';

/// Interactive `y = f(x)` vector curve plotter dialog.
Future<void> showFunctionPlotterDialog(
  BuildContext context,
  NotebookViewModel vm,
) {
  final TextEditingController exprCtrl = TextEditingController(text: 'x^2 - 4');
  final TextEditingController xMinCtrl = TextEditingController(text: '-5');
  final TextEditingController xMaxCtrl = TextEditingController(text: '5');
  final TextEditingController yMinCtrl = TextEditingController(text: '-5');
  final TextEditingController yMaxCtrl = TextEditingController(text: '5');
  bool includeAxes = true;
  String? errorMsg;

  const List<String> presets = <String>[
    'x^2 - 4',
    'x^3 - 3x',
    '2sin(x)',
    'cos(x)',
    '1/x',
    'sqrt(x)',
    'exp(0.5x)',
    'ln(x)',
  ];

  return showDialog<void>(
    context: context,
    builder: (BuildContext ctx) {
      return StatefulBuilder(
        builder: (BuildContext ctx, StateSetter setModal) {
          return AlertDialog(
            title: const Row(
              children: <Widget>[
                Icon(Icons.functions, color: Color(0xFF1A3FA0)),
                SizedBox(width: 8),
                Text('Plot Function Curve y = f(x)'),
              ],
            ),
            content: SizedBox(
              width: 440,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Text(
                    'Presets:',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: presets.map((String p) {
                      return ActionChip(
                        visualDensity: VisualDensity.compact,
                        label: Text(
                          'y = $p',
                          style: const TextStyle(fontSize: 12),
                        ),
                        onPressed: () => setModal(() {
                          exprCtrl.text = p;
                          errorMsg = null;
                        }),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: exprCtrl,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      labelText: 'f(x) expression',
                      prefixText: 'y = ',
                      hintText: 'e.g. x^2 - 4, 2sin(x), 1/(x-1)',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: TextField(
                          controller: xMinCtrl,
                          decoration: const InputDecoration(
                            isDense: true,
                            border: OutlineInputBorder(),
                            labelText: 'x min',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: xMaxCtrl,
                          decoration: const InputDecoration(
                            isDense: true,
                            border: OutlineInputBorder(),
                            labelText: 'x max',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: yMinCtrl,
                          decoration: const InputDecoration(
                            isDense: true,
                            border: OutlineInputBorder(),
                            labelText: 'y min',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: yMaxCtrl,
                          decoration: const InputDecoration(
                            isDense: true,
                            border: OutlineInputBorder(),
                            labelText: 'y max',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Include x-y Coordinate Axes'),
                    value: includeAxes,
                    onChanged: (bool v) => setModal(() => includeAxes = v),
                  ),
                  if (errorMsg != null)
                    Text(
                      errorMsg!,
                      style: const TextStyle(
                        color: Colors.redAccent,
                        fontSize: 12.5,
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
              FilledButton.icon(
                onPressed: () {
                  try {
                    final double xMin = double.tryParse(xMinCtrl.text) ?? -5.0;
                    final double xMax = double.tryParse(xMaxCtrl.text) ?? 5.0;
                    final double yMin = double.tryParse(yMinCtrl.text) ?? -5.0;
                    final double yMax = double.tryParse(yMaxCtrl.text) ?? 5.0;
                    vm.plotFunctionOnCurrentPage(
                      expression: exprCtrl.text,
                      xMin: xMin,
                      xMax: xMax,
                      yMin: yMin,
                      yMax: yMax,
                      includeAxes: includeAxes,
                    );
                    Navigator.pop(ctx);
                  } on Object catch (e) {
                    setModal(() => errorMsg = e.toString());
                  }
                },
                icon: const Icon(Icons.show_chart, size: 18),
                label: const Text('Plot Vector Curve'),
              ),
            ],
          );
        },
      );
    },
  );
}

/// Multi-column Page Grid Overview modal for quick navigation, reordering,
/// duplicating, clearing PDF background, and deleting pages.
Future<void> showPageGridOverviewDialog(
  BuildContext context,
  NotebookViewModel vm,
) {
  return showDialog<void>(
    context: context,
    builder: (BuildContext ctx) {
      return ListenableBuilder(
        listenable: vm,
        builder: (BuildContext ctx, _) {
          final List<NotePage> pages = vm.document.pages;
          return AlertDialog(
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 24,
            ),
            title: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Text(
                  'Pages Overview (${pages.length})',
                  style: const TextStyle(fontSize: 19),
                ),
                FilledButton.tonalIcon(
                  onPressed: vm.addPage,
                  icon: const Icon(Icons.add, size: 17),
                  label: const Text('Add Page'),
                ),
              ],
            ),
            content: SizedBox(
              width: 680,
              height: 440,
              child: GridView.builder(
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 195,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  mainAxisExtent: 258,
                ),
                itemCount: pages.length,
                itemBuilder: (BuildContext context, int i) {
                  final NotePage p = pages[i];
                  final bool active = i == vm.currentPageIndex;
                  final bool hasBg = p.annotationImageBase64 != null;
                  return InkWell(
                    onTap: () {
                      vm.selectPage(i);
                      Navigator.pop(ctx);
                    },
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: vm.darkMode
                            ? const Color(0xff343434)
                            : const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: active
                              ? const Color(0xFF2563EB)
                              : const Color(0xFFCBD5E1),
                          width: active ? 2.2 : 1.0,
                        ),
                      ),
                      child: Column(
                        children: <Widget>[
                          Expanded(
                            child: Center(
                              child: AspectRatio(
                                aspectRatio:
                                    p.pageSize.width / p.pageSize.height,
                                child: Container(
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: p.backgroundColor,
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(color: Colors.black26),
                                  ),
                                  child: ClipRect(
                                    child: SizedBox.expand(
                                      child: PageThumbnail(
                                        key: ValueKey(p.id),
                                        page: p,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '${i + 1}  ·  ${p.title}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 12.5,
                            ),
                          ),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: <Widget>[
                                IconButton(
                                  tooltip: 'Move Earlier',
                                  visualDensity: VisualDensity.compact,
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(
                                    minWidth: 26,
                                  ),
                                  onPressed: i > 0
                                      ? () => vm.movePage(i, -1)
                                      : null,
                                  icon: const Icon(Icons.arrow_back, size: 15),
                                ),
                                IconButton(
                                  tooltip: 'Move Later',
                                  visualDensity: VisualDensity.compact,
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(
                                    minWidth: 26,
                                  ),
                                  onPressed: i < pages.length - 1
                                      ? () => vm.movePage(i, 1)
                                      : null,
                                  icon: const Icon(
                                    Icons.arrow_forward,
                                    size: 15,
                                  ),
                                ),
                                if (hasBg)
                                  IconButton(
                                    tooltip: 'Clear Background PDF/Image',
                                    visualDensity: VisualDensity.compact,
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(
                                      minWidth: 26,
                                    ),
                                    onPressed: () =>
                                        vm.clearPageBackgroundImageAt(i),
                                    icon: const Icon(
                                      Icons.layers_clear_outlined,
                                      size: 15,
                                      color: Colors.orange,
                                    ),
                                  ),
                                IconButton(
                                  tooltip: 'Delete Page',
                                  visualDensity: VisualDensity.compact,
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(
                                    minWidth: 26,
                                  ),
                                  onPressed: () => vm.deletePage(i),
                                  icon: const Icon(
                                    Icons.delete_outline,
                                    size: 15,
                                    color: Colors.redAccent,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            actions: <Widget>[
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
