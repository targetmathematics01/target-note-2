import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../domain/models/note_models.dart';
import '../view_models/notebook_view_model.dart';
import 'update_dialog.dart';
import 'customize_toolbar.dart';
import 'shape_palette.dart';
import 'notebook_dialogs.dart';
import 'notebook_library_dialog.dart';
import 'notebook_ocr_dialog.dart';
import 'page_overview_and_plot_dialogs.dart';
import 'stamps_and_pens_widgets.dart';

/// Bridges native desktop Menu Bar commands (`Target Note`, `File`, `Edit`,
/// `Insert`, `Tools`, `View`, `Help`) into [NotebookViewModel] & active dialogs.
class NativeMenuBridge {
  const NativeMenuBridge._();

  static const MethodChannel _channel = MethodChannel('target_note/app_menu');

  static EditableTextState? _focusedEditableText() {
    final BuildContext? ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx == null) return null;
    if (ctx is StatefulElement && ctx.state is EditableTextState) {
      return ctx.state as EditableTextState;
    }
    return ctx.findAncestorStateOfType<EditableTextState>();
  }

  static void attach({
    required BuildContext Function() contextGetter,
    required NotebookViewModel viewModel,
    required VoidCallback onToggleSidebar,
  }) {
    // Check if app was cold-launched by double-clicking a .tmnotes / .pdf file in Finder
    unawaited(
      _channel
          .invokeListMethod<String>('consumeInitialOpenFiles')
          .then((List<String>? files) {
            if (files != null && files.isNotEmpty) {
              viewModel.handleExternalFilePaths(files);
            }
          })
          .catchError((Object _) {}),
    );

    _channel.setMethodCallHandler((MethodCall call) async {
      if (call.method == 'prepareClose') {
        if (viewModel.recording != null) await viewModel.stopRecording();
        if (viewModel.isAutoSaving ||
            viewModel.saveFailed ||
            viewModel.splineCount >= 2) {
          await viewModel.saveNow();
        }
        await viewModel.saveView();
        await viewModel.protection?.flush();
        await viewModel.autoSync.flush().timeout(
          const Duration(seconds: 4),
          onTimeout: () {},
        );
        return !viewModel.saveFailed && !viewModel.isAutoSaving;
      }
      if (call.method == 'onFilesDropped') {
        final List<dynamic> raw =
            (call.arguments as List<dynamic>?) ?? const <dynamic>[];
        final List<String> paths = raw.whereType<String>().toList();
        if (paths.isNotEmpty) {
          await viewModel.handleExternalFilePaths(paths);
        }
        return null;
      }
      if (call.method == 'onImageBytesDropped') {
        final Uint8List? bytes = call.arguments as Uint8List?;
        if (bytes != null && bytes.isNotEmpty) {
          await viewModel.insertImageBytes(bytes);
        }
        return null;
      }
      if (call.method != 'onMenuAction') return null;
      final String action = call.arguments as String? ?? '';
      final BuildContext? ctx = contextGetter().mounted
          ? contextGetter()
          : null;
      final EditableTextState? editable = _focusedEditableText();

      switch (action) {
        // Smart Edit Clipboard (routes to focused TextField OR Note Canvas!)
        case 'smart_cut':
          if (editable != null) {
            editable.cutSelection(SelectionChangedCause.keyboard);
          } else {
            viewModel.cutSelection();
          }
        case 'smart_copy':
          if (editable != null) {
            editable.copySelection(SelectionChangedCause.keyboard);
          } else {
            viewModel.copySelection();
          }
        case 'smart_paste':
          if (editable != null) {
            await editable.pasteText(SelectionChangedCause.keyboard);
          } else {
            await viewModel.pasteFromClipboardOrSystem();
          }

        // File Menu
        case 'file_new_notebook':
          await viewModel.createNewNotebook();
        case 'file_new_page':
          viewModel.addPage();
        case 'file_open_notebook':
          await viewModel.openNotebookFile();
        case 'file_import_pdf':
          await viewModel.importAnnotationFile();
        case 'file_manage_notebooks':
          if (ctx != null) await showNotebookLibraryDialog(ctx, viewModel);
        case 'file_save_now':
          await viewModel.saveNow();
        case 'file_export_tmnotes':
          await viewModel.exportNotebookFile();
        case 'file_export_pdf':
          await viewModel.exportFullNotebookPdf();
        case 'file_export_png':
          await viewModel.exportCurrentPagePng();
        case 'file_print':
          await viewModel.printCurrentNotebook();

        // Edit Menu
        case 'edit_undo':
          viewModel.undo();
        case 'edit_redo':
          viewModel.redo();
        case 'edit_duplicate_page':
          viewModel.duplicateCurrentPage();
        case 'edit_delete_selection':
          viewModel.deleteActiveSelection();
        case 'edit_clear_bg':
          viewModel.clearCurrentPageBackgroundImage();
        case 'edit_clear_page':
          viewModel.clearCurrentPageInk();

        // Insert Menu
        case 'insert_textbox':
          viewModel.setActiveTool(ActiveTool.text);
          viewModel.insertTextBoxAt(
            Offset(
              viewModel.currentPage.pageSize.width * 0.3,
              viewModel.currentPage.pageSize.height * 0.25,
            ),
          );
        case 'insert_table':
          viewModel.setActiveTool(ActiveTool.table);
          viewModel.insertTableAt(
            Offset(
              viewModel.currentPage.pageSize.width * 0.25,
              viewModel.currentPage.pageSize.height * 0.28,
            ),
          );
        case 'insert_image':
          await viewModel.pickAndInsertImage();
        case 'insert_stamps':
          if (ctx != null) await showStampsDrawerDialog(ctx, viewModel);
        case 'insert_axes_4q':
          viewModel.setAxesPreset(CoordinateAxesPreset.fourQuadrant);
          viewModel.insertAxesAt(
            Offset(
              viewModel.currentPage.pageSize.width * 0.5,
              viewModel.currentPage.pageSize.height * 0.45,
            ),
          );
        case 'insert_axes_1q':
          viewModel.setAxesPreset(CoordinateAxesPreset.firstQuadrant);
          viewModel.insertAxesAt(
            Offset(
              viewModel.currentPage.pageSize.width * 0.5,
              viewModel.currentPage.pageSize.height * 0.45,
            ),
          );
        case 'insert_axes_num':
          viewModel.setAxesPreset(CoordinateAxesPreset.numberLine);
          viewModel.insertAxesAt(
            Offset(
              viewModel.currentPage.pageSize.width * 0.5,
              viewModel.currentPage.pageSize.height * 0.45,
            ),
          );
        case 'insert_plot_fx':
          if (ctx != null) await showFunctionPlotterDialog(ctx, viewModel);
        case 'updates':
          if (ctx != null) await showUpdates(ctx, viewModel);
        case 'ocr_dialog':
          if (ctx != null) await showOcrChoiceDialog(ctx, viewModel);

        // Tools Menu
        case 'tool_pen':
          viewModel.setActiveTool(ActiveTool.pen);
        case 'tool_highlighter':
          viewModel.setActiveTool(ActiveTool.highlighter);
        case 'tool_curve':
          viewModel.setActiveTool(ActiveTool.curve);
        case 'tool_line':
          viewModel.setActiveTool(ActiveTool.line);
        case 'tool_shapes':
          if (ctx != null) await showShapePalette(ctx, viewModel);
        case 'customize_toolbar':
          if (ctx != null) await showCustomizeToolbar(ctx, viewModel);
        case 'tool_autoshape':
          viewModel.setActiveTool(ActiveTool.autoShape);
        case 'tool_eraser':
          viewModel.setActiveTool(ActiveTool.eraser);
        case 'tool_lasso':
          viewModel.setActiveTool(ActiveTool.lasso);
        case 'tool_laser':
          viewModel.setActiveTool(ActiveTool.laser);
        case 'tool_pan':
          viewModel.setActiveTool(ActiveTool.pan);
        case 'geo_ruler':
          viewModel.toggleStraightRuler();
        case 'geo_protractor':
          viewModel.toggleProtractor();
        case 'geo_sq45':
          viewModel.toggleSetSquare45();
        case 'geo_sq3060':
          viewModel.toggleSetSquare3060();
        case 'geo_compass':
          viewModel.toggleCompass();
        case 'toggle_palm':
          viewModel.togglePalmRejection();

        // View Menu
        case 'view_zoom_in':
          viewModel.zoomIn();
        case 'view_zoom_out':
          viewModel.zoomOut();
        case 'view_zoom_100':
          viewModel.resetZoom100();
        case 'view_fit_page':
          viewModel.requestFitPage();
        case 'view_fill_frame':
          viewModel.fillFrame();
        case 'view_fit_width':
          viewModel.requestFitWidth();
        case 'view_template_dialog':
          if (ctx != null) await showTemplateAndBgDialog(ctx, viewModel);
        case 'view_toggle_orientation':
          viewModel.toggleCurrentPageOrientation();
        case 'view_toggle_scroll':
          viewModel.togglePageViewMode();
        case 'view_pages_grid':
          if (ctx != null) await showPageGridOverviewDialog(ctx, viewModel);
        case 'view_toggle_sidebar':
          onToggleSidebar();
        case 'view_compact_mode':
          viewModel.toggleCompactTeachingMode();

        // Help Menu
        case 'help_shortcuts':
          if (ctx != null) await showHelpAndFormatsDialog(ctx);
      }
    });
  }
}

Future<void> showHelpAndFormatsDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (BuildContext ctx) {
      return AlertDialog(
        title: const Row(
          children: <Widget>[
            Icon(Icons.help_outline_rounded, color: Color(0xFF1A3FA0)),
            SizedBox(width: 8),
            Text('Target Note — File Formats & Shortcuts'),
          ],
        ),
        content: const SizedBox(
          width: 500,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  'File Extensions & Import / Export',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
                ),
                SizedBox(height: 6),
                Text(
                  '• .tmnotes — Editable Target Note project file (preserves all vector ink, Bézier curves, LaTeX math boxes, tables & cropped diagrams for future editing).\n'
                  '• .pdf — Import multi-page PDFs to annotate on, or Export Full Notebook as a multi-page PDF.\n'
                  '• .png / .jpg — Import images/diagrams (or paste screenshots directly with Cmd/Ctrl+V), or Export current page as high-DPI PNG.',
                  style: TextStyle(fontSize: 13, height: 1.45),
                ),
                SizedBox(height: 14),
                Text(
                  'Essential Keyboard Shortcuts',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
                ),
                SizedBox(height: 6),
                Text(
                  '• Cmd/Ctrl + N / Shift+N — New Notebook / New Page\n'
                  '• Cmd/Ctrl + O / Cmd/Ctrl + I — Open .tmnotes / Import PDF\n'
                  '• Cmd/Ctrl + S / Shift+S — Save Now / Save As (.tmnotes)\n'
                  '• Cmd/Ctrl + E / Shift+E — Export Multi-Page PDF / Page PNG\n'
                  '• Cmd/Ctrl + Z / Shift+Z — Undo / Redo\n'
                  '• Cmd/Ctrl + C / X / V — Copy / Cut / Paste (Selection or Screenshot!)\n'
                  '• Cmd/Ctrl + = / - / 0 — Zoom In / Zoom Out / Fit Page\n'
                  '• Space + Drag — Temporary Hand Pan\n'
                  '• Cmd/Ctrl + 1..9 — Switch Tools (Pen, Highlighter, Curve, Line...)',
                  style: TextStyle(fontSize: 13, height: 1.45),
                ),
              ],
            ),
          ),
        ),
        actions: <Widget>[
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Got It'),
          ),
        ],
      );
    },
  );
}
