import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../../domain/models/note_models.dart';
import '../view_models/notebook_view_model.dart';
import 'native_menu_bridge.dart';
import 'customize_toolbar.dart';
import 'shape_palette.dart';
import 'notebook_dialogs.dart';
import 'notebook_library_dialog.dart';
import 'notebook_ocr_dialog.dart';
import 'page_overview_and_plot_dialogs.dart';
import 'stamps_and_pens_widgets.dart';

/// Displays an in-app desktop MenuBar (`File | Edit | Insert | Tools | View | Help`)
/// on Windows & Linux (macOS uses the native system menu bar).
class DesktopInAppMenuBar extends StatelessWidget {
  const DesktopInAppMenuBar({
    super.key,
    required this.viewModel,
    required this.onToggleSidebar,
  });

  final NotebookViewModel viewModel;
  final VoidCallback onToggleSidebar;

  @override
  Widget build(BuildContext context) {
    if (kIsWeb || Platform.isMacOS || Platform.isAndroid || Platform.isIOS) {
      return const SizedBox.shrink();
    }
    if (viewModel.compactTeachingMode) {
      return const SizedBox.shrink();
    }
    final NotebookViewModel vm = viewModel;

    return Container(
      width: double.infinity,
      color: const Color(0xFF020617),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: MenuBar(
        style: const MenuStyle(
          backgroundColor: WidgetStatePropertyAll<Color>(Color(0xFF020617)),
          elevation: WidgetStatePropertyAll<double>(0),
          padding: WidgetStatePropertyAll<EdgeInsets>(EdgeInsets.zero),
        ),
        children: <Widget>[
          SubmenuButton(
            menuChildren: <Widget>[
              MenuItemButton(
                onPressed: vm.createNewNotebook,
                child: const Text('New Notebook (Ctrl+N)'),
              ),
              MenuItemButton(
                onPressed: vm.addPage,
                child: const Text('New Page (Ctrl+Shift+N)'),
              ),
              MenuItemButton(
                onPressed: vm.openNotebookFile,
                child: const Text('Open .tmnotes / PDF... (Ctrl+O)'),
              ),
              MenuItemButton(
                onPressed: vm.importAnnotationFile,
                child: const Text('Import PDF / Image Background...'),
              ),
              MenuItemButton(
                onPressed: () => showNotebookLibraryDialog(context, vm),
                child: const Text('Notebook Library...'),
              ),
              const Divider(height: 4),
              MenuItemButton(
                onPressed: vm.saveNow,
                child: const Text('Save (Ctrl+S)'),
              ),
              MenuItemButton(
                onPressed: vm.exportNotebookFile,
                child: const Text('Save As (.tmnotes)...'),
              ),
              MenuItemButton(
                onPressed: vm.exportFullNotebookPdf,
                child: const Text('Export Multi-Page PDF... (Ctrl+E)'),
              ),
              MenuItemButton(
                onPressed: vm.exportCurrentPagePng,
                child: const Text('Export Current Page PNG...'),
              ),
              MenuItemButton(
                onPressed: vm.printCurrentNotebook,
                child: const Text('Print Notebook... (Ctrl+P)'),
              ),
            ],
            child: _menuLabel('File'),
          ),
          SubmenuButton(
            menuChildren: <Widget>[
              MenuItemButton(
                onPressed: vm.canUndo ? vm.undo : null,
                child: const Text('Undo (Ctrl+Z)'),
              ),
              MenuItemButton(
                onPressed: vm.canRedo ? vm.redo : null,
                child: const Text('Redo (Ctrl+Y)'),
              ),
              const Divider(height: 4),
              MenuItemButton(
                onPressed: vm.cutSelection,
                child: const Text('Cut (Ctrl+X)'),
              ),
              MenuItemButton(
                onPressed: vm.copySelection,
                child: const Text('Copy (Ctrl+C)'),
              ),
              MenuItemButton(
                onPressed: vm.pasteFromClipboardOrSystem,
                child: const Text('Paste Selection / Screenshot (Ctrl+V)'),
              ),
              MenuItemButton(
                onPressed: vm.duplicateCurrentPage,
                child: const Text('Duplicate Page'),
              ),
              MenuItemButton(
                onPressed: vm.clearCurrentPageBackgroundImage,
                child: const Text('Clear Page PDF / Image Background'),
              ),
              MenuItemButton(
                onPressed: vm.clearCurrentPageInk,
                child: const Text('Clear Current Page'),
              ),
            ],
            child: _menuLabel('Edit'),
          ),
          SubmenuButton(
            menuChildren: <Widget>[
              MenuItemButton(
                onPressed: () => vm.insertTextBoxAt(const Offset(240, 240)),
                child: const Text('Text / LaTeX Math Box'),
              ),
              MenuItemButton(
                onPressed: () => vm.insertTableAt(const Offset(220, 260)),
                child: const Text('Table (3×3)'),
              ),
              MenuItemButton(
                onPressed: vm.pickAndInsertImage,
                child: const Text('Image / Diagram...'),
              ),
              MenuItemButton(
                onPressed: () => showStampsDrawerDialog(context, vm),
                child: const Text('Math Stamps & Stickers...'),
              ),
              MenuItemButton(
                onPressed: () => showFunctionPlotterDialog(context, vm),
                child: const Text('Plot Curve y = f(x)...'),
              ),
              MenuItemButton(
                onPressed: () => showOcrChoiceDialog(context, vm),
                child: const Text('Math & Text OCR...'),
              ),
            ],
            child: _menuLabel('Insert'),
          ),
          SubmenuButton(
            menuChildren: <Widget>[
              for (final ActiveTool t in ActiveTool.values)
                MenuItemButton(
                  onPressed: () => t == ActiveTool.shapes
                      ? showShapePalette(context, vm)
                      : vm.setActiveTool(t),
                  child: Text(t.label),
                ),
              const Divider(height: 4),
              MenuItemButton(
                onPressed: vm.toggleStraightRuler,
                child: const Text('Toggle 30cm Straight Ruler'),
              ),
              MenuItemButton(
                onPressed: vm.toggleProtractor,
                child: const Text('Toggle Protractor'),
              ),
              MenuItemButton(
                onPressed: vm.toggleSetSquare45,
                child: const Text('Toggle 45° Set Square'),
              ),
              MenuItemButton(
                onPressed: vm.toggleSetSquare3060,
                child: const Text('Toggle 30°-60° Set Square'),
              ),
              MenuItemButton(
                onPressed: vm.toggleCompass,
                child: const Text('Toggle Compass'),
              ),
              const Divider(height: 4),
              MenuItemButton(
                onPressed: () => showCustomizeToolbar(context, vm),
                child: const Text('Customize Toolbar…'),
              ),
            ],
            child: _menuLabel('Tools'),
          ),
          SubmenuButton(
            menuChildren: <Widget>[
              MenuItemButton(
                onPressed: vm.zoomIn,
                child: const Text('Zoom In (Ctrl+=)'),
              ),
              MenuItemButton(
                onPressed: vm.zoomOut,
                child: const Text('Zoom Out (Ctrl+-)'),
              ),
              MenuItemButton(
                onPressed: vm.requestFitPage,
                child: const Text('Fit Page (Ctrl+0)'),
              ),
              MenuItemButton(
                onPressed: vm.fillFrame,
                child: const Text('Fill Frame'),
              ),
              MenuItemButton(
                onPressed: vm.requestFitWidth,
                child: const Text('Fit Width'),
              ),
              MenuItemButton(
                onPressed: vm.toggleCurrentPageOrientation,
                child: const Text('Switch Portrait ⇄ Landscape'),
              ),
              MenuItemButton(
                onPressed: vm.togglePageViewMode,
                child: const Text('Toggle Single / Continuous Scroll'),
              ),
              MenuItemButton(
                onPressed: () => showTemplateAndBgDialog(context, vm),
                child: const Text('Page Size, Template & Color...'),
              ),
              MenuItemButton(
                onPressed: () => showPageGridOverviewDialog(context, vm),
                child: const Text('Pages Grid Overview...'),
              ),
              MenuItemButton(
                onPressed: onToggleSidebar,
                child: const Text('Toggle Sidebar'),
              ),
              MenuItemButton(
                onPressed: vm.toggleCompactTeachingMode,
                child: const Text('Compact Teaching Mode'),
              ),
            ],
            child: _menuLabel('View'),
          ),
          SubmenuButton(
            menuChildren: <Widget>[
              MenuItemButton(
                onPressed: () => showHelpAndFormatsDialog(context),
                child: const Text('File Formats & Shortcuts Guide...'),
              ),
            ],
            child: _menuLabel('Help'),
          ),
        ],
      ),
    );
  }

  Widget _menuLabel(String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 12.5,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}
