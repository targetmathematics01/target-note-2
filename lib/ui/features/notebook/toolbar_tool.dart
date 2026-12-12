import 'package:flutter/material.dart';
import '../../../domain/models/note_models.dart';

/// Device preferences store stable IDs, independent of button text and width.
enum ToolbarTool {
  pen(Icons.edit_outlined, ActiveTool.pen),
  autoShape(Icons.auto_fix_high, ActiveTool.autoShape),
  curve(Icons.gesture, ActiveTool.curve, 'Curve'),
  spline(Icons.timeline_rounded, null, 'Spline'),
  line(Icons.horizontal_rule, ActiveTool.line),
  arrows(Icons.north_east_rounded, null, 'Arrows'),
  text(Icons.text_fields, ActiveTool.text),
  move(Icons.open_with_rounded, ActiveTool.move),
  lasso(Icons.select_all_outlined, ActiveTool.lasso),
  compass(Icons.compass_calibration_outlined, null, 'Compass'),
  eraser(Icons.cleaning_services_outlined, ActiveTool.eraser),
  highlighter(Icons.border_color_outlined, ActiveTool.highlighter),
  table(Icons.table_chart_outlined, ActiveTool.table),
  image(Icons.add_photo_alternate_outlined, ActiveTool.image),
  axes(Icons.border_inner_rounded, ActiveTool.axes),
  laser(Icons.flare_rounded, ActiveTool.laser),
  pan(Icons.pan_tool_outlined, ActiveTool.pan),
  geometry(Icons.architecture, null, 'Geometry'),
  shapes(Icons.category_outlined, ActiveTool.shapes);

  const ToolbarTool(this.icon, this.active, [this._label]);
  final IconData icon;
  final ActiveTool? active;
  final String? _label;
  String get label => _label ?? active!.label;

  static final defaults = List<ToolbarTool>.unmodifiable(
    values.where((item) => item != shapes),
  );

  static List<ToolbarTool> restore(Object? stored) {
    if (stored is! List) return defaults;
    final byId = {for (final item in values) item.name: item};
    final ordered = stored
        .map((id) => byId[id])
        .whereType<ToolbarTool>()
        .toSet();
    // An intentionally empty toolbar still provides More and Customize.
    if (ordered.isEmpty && stored.isNotEmpty) return defaults;
    return List.unmodifiable(ordered);
  }
}
