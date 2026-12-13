import 'package:flutter/material.dart';

import '../../../../data/services/note_storage_service.dart';
import 'stamps_and_pens_widgets.dart';
import 'drawing_toolbar.dart';
import 'file_shortcuts.dart';
import '../view_models/notebook_view_model.dart';
import 'auto_sync_dialog.dart';
import 'native_menu_bridge.dart';
import 'notebook_dialogs.dart';
import 'notebook_library_dialog.dart';
import 'notebook_ocr_dialog.dart';
import 'page_overview_and_plot_dialogs.dart';
import 'update_dialog.dart';
import 'studio.dart';

class NotebookToolbar extends StatelessWidget {
  const NotebookToolbar({
    super.key,
    required this.viewModel,
    this.onToggleSidebar,
  });

  final NotebookViewModel viewModel;
  final VoidCallback? onToggleSidebar;

  @override
  Widget build(BuildContext context) {
    final NotebookViewModel vm = viewModel;

    return Material(
      elevation: 2,
      color: const Color(0xFF0F172A),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          // Row 1: App Bar / Document Actions (hidden in Compact Teaching Mode)
          if (!vm.compactTeachingMode)
            LayoutBuilder(
              builder: (context, box) {
                if (box.maxWidth < 1110) {
                  final showStatus = box.maxWidth >= 620;
                  final retryInTitle = !showStatus && vm.saveFailed;
                  final recoverInTitle = !showStatus && vm.recoveryPending;
                  return Row(
                    children: [
                      _leading(vm, compact: true),
                      FileShortcuts(vm, compact: true),
                      const SizedBox(width: 4),
                      Expanded(
                        child: InkWell(
                          onTap: retryInTitle || recoverInTitle
                              ? vm.saveNow
                              : () => _promptRename(context, vm),
                          child: Text(
                            retryInTitle
                                ? 'Retry save'
                                : recoverInTitle
                                ? 'Save recovered'
                                : vm.document.title,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: retryInTitle
                                  ? Colors.redAccent
                                  : Colors.white,
                            ),
                          ),
                        ),
                      ),
                      if (showStatus) _SaveStatus(vm),
                      if (box.maxWidth >= 335)
                        IconButton(
                          onPressed: vm.undo,
                          tooltip: 'Undo',
                          icon: const Icon(Icons.undo, color: Colors.white),
                        ),
                      if (box.maxWidth >= 480)
                        IconButton(
                          onPressed: vm.redo,
                          tooltip: 'Redo',
                          icon: const Icon(Icons.redo, color: Colors.white),
                        ),
                      if (box.maxWidth >= 540)
                        IconButton(
                          onPressed: vm.importAnnotationFile,
                          tooltip: 'Import PDF',
                          icon: const Icon(
                            Icons.picture_as_pdf_outlined,
                            color: Colors.white,
                          ),
                        ),
                      if (box.maxWidth >= 436)
                        IconButton(
                          onPressed: () => showOcrChoiceDialog(context, vm),
                          tooltip: 'OCR',
                          icon: const Icon(
                            Icons.document_scanner_outlined,
                            color: Colors.white,
                          ),
                        ),
                      if (box.maxWidth >= 360) StudioButton(vm),
                      _buildFileMenu(context, vm),
                    ],
                  );
                }
                return Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  child: Row(
                    children: <Widget>[
                      _leading(vm),
                      const SizedBox(width: 4),
                      FileShortcuts(vm),
                      const SizedBox(
                        height: 22,
                        child: VerticalDivider(
                          color: Colors.white24,
                          width: 14,
                        ),
                      ),
                      Flexible(
                        child: InkWell(
                          onTap: () => _promptRename(context, vm),
                          borderRadius: BorderRadius.circular(6),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 4,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Flexible(
                                  child: Text(
                                    vm.document.title,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 15,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                const Icon(
                                  Icons.edit,
                                  size: 14,
                                  color: Colors.white54,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      _SaveStatus(vm),
                      IconButton(
                        tooltip: 'Undo',
                        onPressed: vm.canUndo ? vm.undo : null,
                        icon: Icon(
                          Icons.undo,
                          color: vm.canUndo ? Colors.white : Colors.white30,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Redo (Cmd/Ctrl+Shift+Z)',
                        onPressed: vm.canRedo ? vm.redo : null,
                        icon: Icon(
                          Icons.redo,
                          color: vm.canRedo ? Colors.white : Colors.white30,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Paste Screenshot or Selection (Cmd/Ctrl+V)',
                        onPressed: vm.pasteFromClipboardOrSystem,
                        icon: Icon(
                          Icons.content_paste_rounded,
                          color: vm.canPaste
                              ? const Color(0xFF38BDF8)
                              : Colors.white,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Math Stamps & Saved Stickers',
                        onPressed: () => showStampsDrawerDialog(context, vm),
                        icon: const Icon(
                          Icons.auto_awesome_mosaic_outlined,
                          color: Colors.white,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Pages Grid Overview',
                        onPressed: () =>
                            showPageGridOverviewDialog(context, vm),
                        icon: const Icon(
                          Icons.grid_view_rounded,
                          color: Colors.white,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Import PDF / Image Background',
                        onPressed: vm.isBusy ? null : vm.importAnnotationFile,
                        icon: const Icon(
                          Icons.picture_as_pdf_outlined,
                          color: Colors.white,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Export Full Notebook as PDF',
                        onPressed: vm.isBusy ? null : vm.exportFullNotebookPdf,
                        icon: const Icon(
                          Icons.ios_share_outlined,
                          color: Color(0xFF34D399),
                        ),
                      ),
                      IconButton(
                        tooltip: vm.isCurrentPageLandscape
                            ? 'Switch to Portrait Paper'
                            : 'Switch to Landscape Paper',
                        onPressed: vm.toggleCurrentPageOrientation,
                        icon: Icon(
                          vm.isCurrentPageLandscape
                              ? Icons.crop_landscape_outlined
                              : Icons.crop_portrait_outlined,
                          color: Colors.white,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Page Size, Template & Background Color',
                        onPressed: () => showTemplateAndBgDialog(context, vm),
                        icon: const Icon(
                          Icons.grid_on_outlined,
                          color: Colors.white,
                        ),
                      ),
                      FilledButton.tonalIcon(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF1D4ED8),
                          foregroundColor: Colors.white,
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: () => showOcrChoiceDialog(context, vm),
                        icon: const Icon(
                          Icons.document_scanner_outlined,
                          size: 17,
                        ),
                        label: const Text('OCR'),
                      ),
                      const SizedBox(width: 4),
                      StudioButton(vm),
                      _buildFileMenu(context, vm),
                    ],
                  ),
                );
              },
            ),

          DrawingToolbar(vm),
          DrawingOptions(vm),
        ],
      ),
    );
  }

  Widget _leading(NotebookViewModel vm, {bool compact = false}) {
    final iconSize = compact ? 22.0 : 28.0;
    Widget button(
      String key,
      String tip,
      IconData icon,
      VoidCallback? action,
    ) => SizedBox(
      width: compact ? 34 : 44,
      height: 44,
      child: IconButton(
        key: ValueKey(key),
        tooltip: tip,
        padding: EdgeInsets.zero,
        icon: Icon(icon, color: Colors.white, size: compact ? 21 : 24),
        onPressed: action,
      ),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (compact) const SizedBox(width: 5),
        ClipRRect(
          key: const ValueKey('app-logo'),
          borderRadius: BorderRadius.circular(6),
          child: Image.asset(
            'assets/logo.png',
            width: iconSize,
            height: iconSize,
            errorBuilder: (_, _, _) =>
                Icon(Icons.edit_note, color: Colors.amber, size: iconSize),
          ),
        ),
        const SizedBox(width: 4),
        if (onToggleSidebar != null)
          button(
            'sidebar-toggle',
            compact ? 'Pages' : 'Pages Sidebar',
            Icons.view_sidebar_outlined,
            onToggleSidebar,
          ),
        button(
          'full-screen',
          'Full Screen • Compact Teaching Mode',
          Icons.fullscreen_rounded,
          vm.toggleCompactTeachingMode,
        ),
      ],
    );
  }

  Widget _buildFileMenu(BuildContext context, NotebookViewModel vm) {
    return PopupMenuButton<String>(
      tooltip: 'File & settings',
      icon: Badge(
        isLabelVisible: vm.availableUpdate != null,
        child: const Icon(Icons.more_vert, color: Colors.white),
      ),
      onSelected: (String action) async {
        switch (action) {
          case 'stamps':
            await showStampsDrawerDialog(context, vm);
          case 'studio':
            await showStudio(context, vm);
          case 'autosync':
            await showAutoSync(context, vm);
          case 'updates':
            await showUpdates(context, vm);
          case 'theme':
            vm.toggleDark();
          case 'import':
            await vm.importAnnotationFile();
          case 'ocr':
            await showOcrChoiceDialog(context, vm);
          case 'style':
            await showTemplateAndBgDialog(context, vm);
          case 'savenow':
            await vm.saveNow();
          case 'manage':
            if (context.mounted) await showNotebookLibraryDialog(context, vm);
          case 'print':
            await vm.printCurrentNotebook();
          case 'new':
            await vm.createNewNotebook();
          case 'open':
            await vm.openNotebookFile();
          case 'save':
            await vm.exportNotebookFile();
          case 'pdf':
            await vm.exportFullNotebookPdf();
          case 'png':
            await vm.exportCurrentPagePng();
          case 'plot':
            if (context.mounted) await showFunctionPlotterDialog(context, vm);
          case 'clearbg':
            vm.clearCurrentPageBackgroundImage();
          case 'clear':
            vm.clearCurrentPageInk();
          case 'help':
            if (context.mounted) await showHelpAndFormatsDialog(context);
          default:
            if (action.startsWith('nb:')) {
              await vm.switchNotebook(action.substring(3));
            }
        }
      },
      itemBuilder: (BuildContext ctx) => <PopupMenuEntry<String>>[
        const PopupMenuItem(
          value: 'studio',
          child: Text('Teaching studio & library'),
        ),
        const PopupMenuItem<String>(
          value: 'stamps',
          child: Text('Math Stamps'),
        ),
        const PopupMenuItem<String>(
          value: 'autosync',
          child: Text('Auto Sync'),
        ),
        const PopupMenuItem<String>(
          value: 'updates',
          child: Text('Check for updates…'),
        ),
        PopupMenuItem(
          value: 'theme',
          child: Text(vm.darkMode ? 'Light mode' : 'Dark mode'),
        ),
        const PopupMenuItem<String>(
          value: 'import',
          child: Text('Import PDF / image'),
        ),
        const PopupMenuItem(value: 'ocr', child: Text('Math & Text OCR')),
        const PopupMenuItem(value: 'style', child: Text('Paper & templates')),
        const PopupMenuItem<String>(
          value: 'savenow',
          child: Text('Save Now (Cmd/Ctrl+S)'),
        ),
        const PopupMenuItem<String>(
          value: 'manage',
          child: Text('Notebook Library (Search & Tags)...'),
        ),
        const PopupMenuItem<String>(value: 'new', child: Text('New Notebook')),
        const PopupMenuDivider(),
        const PopupMenuItem<String>(
          value: 'pdf',
          child: Text('Export Full Notebook as PDF...'),
        ),
        const PopupMenuItem<String>(
          value: 'png',
          child: Text('Export Current Page as PNG...'),
        ),
        const PopupMenuItem<String>(
          value: 'print',
          child: Text('Print Notebook... (Cmd/Ctrl+P)'),
        ),
        const PopupMenuItem<String>(
          value: 'open',
          child: Text('Open .tmnotes File...'),
        ),
        const PopupMenuItem<String>(
          value: 'save',
          child: Text('Export .tmnotes File...'),
        ),
        const PopupMenuDivider(),
        const PopupMenuItem<String>(
          value: 'plot',
          child: Text('Plot Math Curve y = f(x)...'),
        ),
        if (vm.currentPage.annotationImageBase64 != null)
          const PopupMenuItem<String>(
            value: 'clearbg',
            child: Text('Clear Page Background PDF/Image'),
          ),
        const PopupMenuItem<String>(
          value: 'clear',
          child: Text('Clear Current Page'),
        ),
        const PopupMenuDivider(),
        const PopupMenuItem<String>(
          value: 'help',
          child: Text('File Formats & Shortcuts Guide...'),
        ),
        if (vm.savedNotebooks.isNotEmpty) const PopupMenuDivider(),
        ...vm.savedNotebooks
            .take(6)
            .map(
              (NotebookSummary nb) => PopupMenuItem<String>(
                value: 'nb:${nb.id}',
                child: Text('${nb.title} (${nb.pageCount}p)'),
              ),
            ),
      ],
    );
  }

  Future<void> _promptRename(BuildContext context, NotebookViewModel vm) async {
    final TextEditingController c = TextEditingController(
      text: vm.document.title,
    );
    final String? name = await showDialog<String>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('Rename Notebook'),
        content: TextField(
          controller: c,
          autofocus: true,
          decoration: const InputDecoration(border: OutlineInputBorder()),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, c.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (name != null) vm.renameNotebook(name);
  }
}

/// Reserve the same space throughout an autosave, including a retry.
class _SaveStatus extends StatelessWidget {
  const _SaveStatus(this.vm);

  final NotebookViewModel vm;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: vm.autoSync,
    builder: (context, _) => _body(context),
  );
  Widget _body(BuildContext context) {
    final linked = vm.autoSync.linkedId;
    final localOnly =
        vm.autoSync.enabled && linked != null && linked != vm.document.id;
    final attention = !localOnly && vm.autoSync.enabled && vm.autoSync.failed;
    final saving = vm.isAutoSaving;
    final failed = !saving && vm.saveFailed;
    final label = saving
        ? 'Saving...'
        : failed
        ? 'Retry save'
        : vm.recoveryPending
        ? 'Save recovered'
        : vm.splineCount > 0
        ? 'Draft'
        : localOnly
        ? 'Saved locally'
        : vm.autoSync.enabled
        ? vm.autoSync.stateLabel
        : 'Saved';
    final color = saving || (!failed && vm.recoveryPending)
        ? const Color(0xFFFBBF24)
        : failed || attention
        ? const Color(0xFFFF818B)
        : const Color(0xFF34D399);
    return SizedBox(
      key: const ValueKey('save-status'),
      width: 80,
      height: 26,
      child: Material(
        color: Colors.white10,
        borderRadius: BorderRadius.circular(13),
        child: InkWell(
          onTap: failed || vm.recoveryPending
              ? vm.saveNow
              : vm.autoSync.enabled
              ? () => showAutoSync(context, vm)
              : null,
          borderRadius: BorderRadius.circular(13),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                semanticsLabel: failed ? 'Save failed. Retry save' : null,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
