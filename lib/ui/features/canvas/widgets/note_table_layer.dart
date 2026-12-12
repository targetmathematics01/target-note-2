import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../../domain/models/note_models.dart';
import '../../../../domain/use_cases/resize.dart';
import 'selection_controls.dart';
import 'note_text_box_layer.dart';

/// Interactive movable, resizable Table Tool layer supporting row/column add/delete,
/// draggable column/row dividers, Myanmar/English & inline \displaystyle Math cells.
class NoteTableLayer extends StatelessWidget {
  const NoteTableLayer({
    super.key,
    required this.tables,
    this.ink = PaperInk.original,
    this.unit = 1,
    required this.selectedTableId,
    required this.interactive,
    required this.onSelect,
    required this.onBeginTransform,
    required this.onUpdate,
    required this.onEditCell,
    required this.onDelete,
  });

  final List<NoteTable> tables;
  final PaperInk ink;
  final double unit;
  final String? selectedTableId;
  final bool interactive;
  final ValueChanged<String?> onSelect;
  final VoidCallback onBeginTransform;
  final ValueChanged<NoteTable> onUpdate;
  final void Function(NoteTable table, int row, int col) onEditCell;
  final ValueChanged<String> onDelete;

  @override
  Widget build(BuildContext context) {
    Color grid(NoteTable table) =>
        ink == PaperInk.bright && table.borderColorValue == 0xff334155
        ? const Color(0xffcbd5e1)
        : ink.color(table.borderColorValue);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        ...tables.map((NoteTable table) {
          final bool isSelected = table.id == selectedTableId;
          final Rect bounds = table.bounds;
          return Positioned.fromRect(
            rect: bounds,
            child: IgnorePointer(
              ignoring: !interactive,
              child: Transform.rotate(
                angle: table.rotation,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: <Widget>[
                    // Table Grid Body
                    Positioned(
                      left: 0,
                      top: 0,
                      width: bounds.width,
                      height: bounds.height,
                      child: GestureDetector(
                        onTap: () => onSelect(table.id),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Colors.transparent,
                            border: Border.all(
                              color: isSelected
                                  ? const Color(0xFF2563EB)
                                  : grid(table),
                              width: isSelected ? 2.0 : 1.3,
                            ),
                          ),
                          child: Column(
                            children: List<Widget>.generate(table.rows, (
                              int r,
                            ) {
                              return SizedBox(
                                height: table.rowHeights[r],
                                child: Row(
                                  children: List<Widget>.generate(
                                    table.columns,
                                    (int c) {
                                      final String cellText =
                                          (r < table.cells.length &&
                                              c < table.cells[r].length)
                                          ? table.cells[r][c]
                                          : '';
                                      return GestureDetector(
                                        onTap: () {
                                          onSelect(table.id);
                                          onEditCell(table, r, c);
                                        },
                                        behavior: HitTestBehavior.opaque,
                                        child: Container(
                                          width: table.columnWidths[c],
                                          height: table.rowHeights[r],
                                          padding: EdgeInsets.symmetric(
                                            horizontal: math.min(
                                              6,
                                              table.columnWidths[c] * .05,
                                            ),
                                            vertical: math.min(
                                              3,
                                              table.rowHeights[r] * .05,
                                            ),
                                          ),
                                          decoration: BoxDecoration(
                                            color: r == 0
                                                ? Color(table.headerColorValue)
                                                : Colors.transparent,
                                            border: Border(
                                              right: c < table.columns - 1
                                                  ? BorderSide(
                                                      color: grid(table),
                                                      width: 1.0,
                                                    )
                                                  : BorderSide.none,
                                              bottom: r < table.rows - 1
                                                  ? BorderSide(
                                                      color: grid(table),
                                                      width: 1.0,
                                                    )
                                                  : BorderSide.none,
                                            ),
                                          ),
                                          alignment: textAlignment(
                                            table.textAlign,
                                          ),
                                          child: FittedBox(
                                            key: ValueKey(
                                              'cell-${table.id}-$r-$c',
                                            ),
                                            fit: BoxFit.scaleDown,
                                            alignment: textAlignment(
                                              table.textAlign,
                                            ),
                                            child: cellText.contains(r'$')
                                                ? RichMathTextRenderer(
                                                    text: cellText,
                                                    textAlign: table.textAlign,
                                                    isPureLatex: false,
                                                    color: ink.color(
                                                      table.textColorValue,
                                                    ),
                                                    fontSize: table.contentSize,
                                                  )
                                                : Text(
                                                    cellText,
                                                    textAlign: table.textAlign,
                                                    softWrap: false,
                                                    style: TextStyle(
                                                      fontFamily: 'Pyidaungsu',
                                                      fontSize:
                                                          table.contentSize,
                                                      height: 1.36,
                                                      fontWeight: r == 0
                                                          ? FontWeight.w700
                                                          : FontWeight.w400,
                                                      color: ink.color(
                                                        table.textColorValue,
                                                      ),
                                                    ),
                                                  ),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              );
                            }),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }),
        for (final table in tables)
          if (table.id == selectedTableId)
            Positioned.fill(
              child: IgnorePointer(
                ignoring: !interactive,
                child: _controls(table),
              ),
            ),
      ],
    );
  }

  Widget _controls(NoteTable table) {
    final bounds = table.bounds;
    return SelectionControls(
      key: ValueKey(table.id),
      label: 'table',
      bounds: bounds,
      angle: table.rotation,
      unit: unit,
      onBegin: onBeginTransform,
      onEnd: (cancel) {
        if (cancel) onUpdate(table);
      },
      onRotate: (delta) =>
          onUpdate(table.copyWith(rotation: table.rotation + delta)),
      onResize: (handle, delta) {
        final next = handle.resize(
          bounds,
          delta,
          table.rotation,
          ResizeLimits.forSize(
            bounds.size,
            Size(
              bounds.width * 32 / table.columnWidths.reduce(math.min),
              bounds.height * 18 / table.rowHeights.reduce(math.min),
            ),
            Size(
              bounds.width * 2400 / table.columnWidths.reduce(math.max),
              bounds.height * 1600 / table.rowHeights.reduce(math.max),
            ),
          ),
        );
        onUpdate(
          table
              .resized(
                [
                  for (final w in table.columnWidths)
                    w * (next.width / bounds.width),
                ],
                [
                  for (final h in table.rowHeights)
                    h * (next.height / bounds.height),
                ],
              )
              .copyWith(origin: next.topLeft),
        );
      },
      actions: Material(
        color: const Color(0xff172336),
        borderRadius: BorderRadius.circular(8 * unit),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanStart: (_) => onBeginTransform(),
              onPanUpdate: (d) =>
                  onUpdate(table.copyWith(origin: table.origin + d.delta)),
              child: SizedBox.square(
                dimension: 40 * unit,
                child: Icon(
                  Icons.open_with,
                  size: 22 * unit,
                  color: Colors.white,
                ),
              ),
            ),
            PopupMenuButton<VoidCallback>(
              tooltip: 'Table options',
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                for (final option in <(String, VoidCallback)>[
                  ('Add row', () => _addRow(table)),
                  if (table.rows > 1)
                    ('Remove last row', () => _removeRow(table)),
                  ('Add column', () => _addCol(table)),
                  if (table.columns > 1)
                    ('Remove last column', () => _removeCol(table)),
                  ('Done', () => onSelect(null)),
                  ('Delete table', () => onDelete(table.id)),
                ])
                  PopupMenuItem(
                    value: option.$2,
                    child: Text(
                      option.$1,
                      style: const TextStyle(fontSize: 17),
                    ),
                  ),
              ],
              child: SizedBox(
                width: 48 * unit,
                height: 40 * unit,
                child: Icon(
                  Icons.more_horiz,
                  size: 26 * unit,
                  color: Colors.white,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _addRow(NoteTable table) {
    onBeginTransform();
    final List<double> heights = <double>[
      ...table.rowHeights,
      table.rowHeights.last,
    ];
    final List<List<String>> cells = <List<String>>[
      ...table.cells.map((List<String> r) => List<String>.from(r)),
      List<String>.filled(table.columns, ''),
    ];
    onUpdate(table.copyWith(rowHeights: heights, cells: cells));
  }

  void _removeRow(NoteTable table) {
    if (table.rows <= 1) return;
    onBeginTransform();
    onUpdate(
      table.copyWith(
        rowHeights: table.rowHeights.sublist(0, table.rows - 1),
        cells: table.cells.sublist(0, table.rows - 1),
      ),
    );
  }

  void _addCol(NoteTable table) {
    onBeginTransform();
    final List<double> widths = <double>[
      ...table.columnWidths,
      table.columnWidths.last,
    ];
    final List<List<String>> cells = table.cells
        .map((List<String> r) => <String>[...r, ''])
        .toList();
    onUpdate(table.copyWith(columnWidths: widths, cells: cells));
  }

  void _removeCol(NoteTable table) {
    if (table.columns <= 1) return;
    onBeginTransform();
    onUpdate(
      table.copyWith(
        columnWidths: table.columnWidths.sublist(0, table.columns - 1),
        cells: table.cells
            .map((List<String> r) => r.sublist(0, table.columns - 1))
            .toList(),
      ),
    );
  }
}
