import 'dart:ui' show AppExitResponse;
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../domain/models/note_models.dart';
import '../widgets/studio.dart';
import '../widgets/update_dialog.dart';
import '../widgets/page_strip.dart';
import '../view_models/notebook_view_model.dart';
import '../widgets/desktop_in_app_menu_bar.dart';
import '../widgets/native_menu_bridge.dart';
import '../widgets/notebook_toolbar.dart';
import '../widgets/page_overview_and_plot_dialogs.dart';

class NotebookWorkspaceView extends StatefulWidget {
  const NotebookWorkspaceView({super.key, required this.viewModel});

  final NotebookViewModel viewModel;

  @override
  State<NotebookWorkspaceView> createState() => _NotebookWorkspaceViewState();
}

class _NotebookWorkspaceViewState extends State<NotebookWorkspaceView>
    with WidgetsBindingObserver {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final FocusNode _workspaceFocusNode = FocusNode(debugLabel: 'WorkspaceFocus');
  bool _sidebarExpanded = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final vm = widget.viewModel;
    Future<String?> prompt(String title, Map<String, String> options) async {
      if (!mounted) return null;
      return showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            for (final op in options.entries)
              TextButton(
                onPressed: () => Navigator.pop(ctx, op.key),
                child: Text(op.value),
              ),
          ],
        ),
      );
    }

    vm.resolveConflict = (title) => prompt(
      '“$title” is already in your library',
      {'copy': 'Open as copy', 'replace': 'Replace local copy'},
    );
    vm.confirmDelete = (title) async =>
        await prompt(title, {'delete': 'Delete'}) == 'delete';
    vm.chooseOrientation = () => prompt('Change paper orientation', {
      'fit': 'Fit existing content',
      'keep': 'Keep original size',
      'rotate': 'Rotate content',
      'all': 'Fit all pages',
    });
    vm.chooseRange = (title, count) async {
      if (!mounted) return null;
      int start = 1, end = count;
      return showDialog<(int, int)>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, update) => AlertDialog(
            title: Text(title),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Pages 1–$count'),
                  TextFormField(
                    initialValue: '1',
                    decoration: const InputDecoration(labelText: 'From'),
                    keyboardType: TextInputType.number,
                    onChanged: (s) =>
                        update(() => start = int.tryParse(s) ?? 0),
                  ),
                  TextFormField(
                    initialValue: '$count',
                    decoration: const InputDecoration(labelText: 'To'),
                    keyboardType: TextInputType.number,
                    onChanged: (s) => update(() => end = int.tryParse(s) ?? 0),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: start >= 1 && end <= count && end >= start
                    ? () => Navigator.pop(ctx, (start - 1, end))
                    : null,
                child: const Text('Continue'),
              ),
            ],
          ),
        ),
      );
    };
    NativeMenuBridge.attach(
      contextGetter: () => context,
      viewModel: widget.viewModel,
      onToggleSidebar: () {
        if (mounted) setState(() => _sidebarExpanded = !_sidebarExpanded);
      },
    );
  }

  @override
  Future<AppExitResponse> didRequestAppExit() async {
    final vm = widget.viewModel;
    if (vm.recording != null) await vm.stopRecording();
    if (vm.isAutoSaving || vm.saveFailed || vm.splineCount >= 2) {
      await vm.saveNow();
    }
    if (vm.saveFailed || vm.isAutoSaving) return AppExitResponse.cancel;
    await vm.saveView();
    await vm.protection?.flush();
    await vm.autoSync.flush().timeout(
      const Duration(seconds: 4),
      onTimeout: () {},
    );
    return AppExitResponse.exit;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      widget.viewModel.autoSync.schedule();
    }
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(widget.viewModel.saveView());
      unawaited(widget.viewModel.protection?.flush());
      if (widget.viewModel.isAutoSaving || widget.viewModel.saveFailed) {
        unawaited(
          widget.viewModel.saveNow().then((_) async {
            await widget.viewModel.protection?.flush();
            await widget.viewModel.autoSync.flush();
          }),
        );
      } else {
        unawaited(widget.viewModel.autoSync.flush());
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _workspaceFocusNode.dispose();
    super.dispose();
  }

  bool _isTextInputFocused() {
    final FocusNode? primary = FocusManager.instance.primaryFocus;
    final BuildContext? ctx = primary?.context;
    if (ctx == null) return false;
    if (ctx.widget is EditableText) return true;
    return ctx.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  KeyEventResult _handleWorkspaceKeyEvent(FocusNode node, KeyEvent event) {
    if (_isTextInputFocused()) {
      return KeyEventResult.ignored;
    }
    final NotebookViewModel vm = widget.viewModel;
    final LogicalKeyboardKey key = event.logicalKey;

    if (key == LogicalKeyboardKey.space) {
      if (event is KeyDownEvent || event is KeyRepeatEvent) {
        vm.setSpacePanPressed(true);
      } else if (event is KeyUpEvent) {
        vm.setSpacePanPressed(false);
      }
      return KeyEventResult.handled;
    }

    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }

    if (vm.splineCount >= 2 &&
        (key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter)) {
      vm.finishSpline();
      return KeyEventResult.handled;
    }
    if (vm.presenting) {
      if (key == LogicalKeyboardKey.escape) {
        vm.present();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowRight ||
          key == LogicalKeyboardKey.arrowLeft) {
        vm.selectPage(
          vm.currentPageIndex + (key == LogicalKeyboardKey.arrowRight ? 1 : -1),
        );
        vm.requestFitPage();
        return KeyEventResult.handled;
      }
    }
    final Set<LogicalKeyboardKey> pressed =
        HardwareKeyboard.instance.logicalKeysPressed;
    final bool cmdOrCtrl =
        pressed.contains(LogicalKeyboardKey.metaLeft) ||
        pressed.contains(LogicalKeyboardKey.metaRight) ||
        pressed.contains(LogicalKeyboardKey.controlLeft) ||
        pressed.contains(LogicalKeyboardKey.controlRight);
    final bool shift =
        pressed.contains(LogicalKeyboardKey.shiftLeft) ||
        pressed.contains(LogicalKeyboardKey.shiftRight);

    if (!cmdOrCtrl &&
        !shift &&
        !HardwareKeyboard.instance.isAltPressed &&
        key == LogicalKeyboardKey.keyV &&
        !vm.isDrawing) {
      vm.setActiveTool(ActiveTool.move);
      return KeyEventResult.handled;
    }
    if (cmdOrCtrl) {
      if (shift && key == LogicalKeyboardKey.keyK) {
        vm.toggleCompass();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyZ) {
        shift ? vm.redo() : vm.undo();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyY) {
        vm.redo();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.equal ||
          key == LogicalKeyboardKey.add ||
          key == LogicalKeyboardKey.numpadAdd) {
        vm.zoomIn();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.minus ||
          key == LogicalKeyboardKey.numpadSubtract) {
        vm.zoomOut();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.digit0 ||
          key == LogicalKeyboardKey.numpad0) {
        vm.requestFitPage();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyC) {
        vm.copySelection();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyX) {
        vm.cutSelection();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyV) {
        vm.pasteFromClipboardOrSystem();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyS) {
        vm.saveNow();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyP && !shift) {
        vm.printCurrentNotebook();
        return KeyEventResult.handled;
      }
    }

    if (key == LogicalKeyboardKey.delete ||
        key == LogicalKeyboardKey.backspace) {
      vm.deleteActiveSelection();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape) {
      vm.clearSelection();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final NotebookViewModel vm = widget.viewModel;
    return Focus(
      focusNode: _workspaceFocusNode,
      autofocus: true,
      onKeyEvent: _handleWorkspaceKeyEvent,
      child: ListenableBuilder(
        listenable: vm,
        builder: (BuildContext context, _) {
          return LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              final bool isWide = constraints.maxWidth >= 840;
              return Scaffold(
                key: _scaffoldKey,
                // Editors are dialogs with their own keyboard insets. Maintain
                // the paper's dimensions throughout keyboard transitions.
                resizeToAvoidBottomInset: false,
                drawer: isWide
                    ? null
                    : Drawer(
                        width: 260,
                        child: SafeArea(child: _buildPagesSidebar(context, vm)),
                      ),
                body: SafeArea(
                  maintainBottomViewPadding: true,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Column(
                        children: <Widget>[
                          if (!vm.presenting)
                            DesktopInAppMenuBar(
                              viewModel: vm,
                              onToggleSidebar: () {
                                if (isWide) {
                                  setState(
                                    () => _sidebarExpanded = !_sidebarExpanded,
                                  );
                                } else {
                                  _scaffoldKey.currentState?.openDrawer();
                                }
                              },
                            ),
                          if (!vm.presenting)
                            NotebookToolbar(
                              viewModel: vm,
                              onToggleSidebar: () {
                                if (isWide) {
                                  setState(
                                    () => _sidebarExpanded = !_sidebarExpanded,
                                  );
                                } else {
                                  _scaffoldKey.currentState?.openDrawer();
                                }
                              },
                            ),
                          Expanded(
                            child: Row(
                              children: <Widget>[
                                if (isWide &&
                                    _sidebarExpanded &&
                                    !vm.presenting &&
                                    !vm.compactTeachingMode)
                                  SizedBox(
                                    width: 224,
                                    child: _buildPagesSidebar(context, vm),
                                  ),
                                Expanded(
                                  key: const ValueKey('canvas'),
                                  child: StudioCanvas(vm: vm),
                                ),
                              ],
                            ),
                          ),
                          if (!vm.presenting)
                            _buildZoomAndStatusFooter(vm, isWide: isWide),
                        ],
                      ),
                      if (vm.showUpdateNotice &&
                          vm.availableUpdate != null &&
                          !vm.presenting &&
                          !vm.compactTeachingMode &&
                          vm.recording == null)
                        Positioned(
                          bottom: 48,
                          left: 12,
                          right: 12,
                          child: Align(
                            alignment: Alignment.bottomRight,
                            child: UpdateNotice(vm: vm),
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildPagesSidebar(BuildContext context, NotebookViewModel vm) {
    final int total = vm.document.pages.length;
    return Container(
      decoration: BoxDecoration(
        color: vm.darkMode ? const Color(0xff343434) : const Color(0xffe6e9ee),
        border: Border(
          right: BorderSide(
            color: vm.darkMode ? Colors.black38 : Colors.black12,
          ),
        ),
      ),
      child: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 6, 6),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    'Pages ($total)',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13.5,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Page Grid Overview',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 28,
                    minHeight: 28,
                  ),
                  onPressed: () => showPageGridOverviewDialog(context, vm),
                  icon: const Icon(Icons.grid_view_rounded, size: 17),
                ),
                IconButton(
                  tooltip: 'Duplicate Page',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 28,
                    minHeight: 28,
                  ),
                  onPressed: vm.duplicateCurrentPage,
                  icon: const Icon(Icons.copy_outlined, size: 17),
                ),
                IconButton(
                  tooltip: 'Add New Page',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 28,
                    minHeight: 28,
                  ),
                  onPressed: vm.addPage,
                  icon: const Icon(Icons.add_box_outlined, size: 19),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: PageStrip(
              pages: vm.document.pages,
              current: vm.currentPageIndex,
              dark: vm.darkMode,
              onSelect: (index) {
                vm.selectPage(index);
                if (_scaffoldKey.currentState?.isDrawerOpen == true) {
                  _scaffoldKey.currentState?.closeDrawer();
                }
              },
              onAction: (index, action) {
                switch (action) {
                  case 'up':
                    vm.movePage(index, -1);
                  case 'down':
                    vm.movePage(index, 1);
                  case 'rename':
                    _promptRenamePage(context, vm, index);
                  case 'clearbg':
                    vm.clearPageBackgroundImageAt(index);
                  case 'del':
                    vm.deletePage(index);
                }
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _promptRenamePage(
    BuildContext context,
    NotebookViewModel vm,
    int index,
  ) async {
    final TextEditingController ctrl = TextEditingController(
      text: vm.document.pages[index].title,
    );
    final String? name = await showDialog<String>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('Rename Page'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(border: OutlineInputBorder()),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (name != null) vm.renamePage(index, name);
  }

  Widget _buildZoomAndStatusFooter(
    NotebookViewModel vm, {
    required bool isWide,
  }) {
    final int zoomPct = (vm.zoomScale * 100).round();
    final locked = vm.zoomLocked;
    final zoomLock = SizedBox(
      width: isWide ? 34 : 40,
      height: 40,
      child: IconButton(
        key: const ValueKey('zoom-lock'),
        tooltip: locked ? 'Unlock zoom' : 'Lock zoom',
        padding: EdgeInsets.zero,
        onPressed: vm.toggleZoomLock,
        icon: Icon(
          locked ? Icons.lock_rounded : Icons.lock_open_rounded,
          size: 19,
          color: locked ? const Color(0xfffbbf24) : Colors.white70,
        ),
      ),
    );
    final bool isContinuous =
        vm.pageViewMode == PageViewMode.continuousVertical;

    if (!isWide) {
      return Material(
        color: const Color(0xFF0F172A),
        child: SizedBox(
          height: 40,
          child: Row(
            children: [
              IconButton(
                tooltip: 'Previous page',
                style: IconButton.styleFrom(
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  minimumSize: const Size.square(40),
                  padding: EdgeInsets.zero,
                ),
                onPressed: () => vm.selectPage(vm.currentPageIndex - 1),
                icon: const Icon(Icons.chevron_left, color: Colors.white),
              ),
              Flexible(
                child: Text(
                  '${vm.currentPageIndex + 1}/${vm.document.pages.length}',
                  style: const TextStyle(color: Colors.white),
                  maxLines: 1,
                ),
              ),
              IconButton(
                tooltip: 'Next page',
                style: IconButton.styleFrom(
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  minimumSize: const Size.square(40),
                  padding: EdgeInsets.zero,
                ),
                onPressed: () => vm.selectPage(vm.currentPageIndex + 1),
                icon: const Icon(Icons.chevron_right, color: Colors.white),
              ),
              if (MediaQuery.sizeOf(context).width > 330) const Spacer(),
              zoomLock,
              IconButton(
                tooltip: 'Zoom out',
                style: IconButton.styleFrom(
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  minimumSize: const Size.square(40),
                  padding: EdgeInsets.zero,
                ),
                onPressed: locked ? null : vm.zoomOut,
                icon: const Icon(Icons.remove, color: Colors.white),
              ),
              InkWell(
                onTap: locked ? null : vm.resetZoom100,
                child: SizedBox(
                  width: 42,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '$zoomPct%',
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Zoom in',
                style: IconButton.styleFrom(
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  minimumSize: const Size.square(40),
                  padding: EdgeInsets.zero,
                ),
                onPressed: locked ? null : vm.zoomIn,
                icon: const Icon(Icons.add, color: Colors.white),
              ),
              if (MediaQuery.sizeOf(context).width >= 385)
                IconButton(
                  tooltip: 'Fit page',
                  style: IconButton.styleFrom(
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    minimumSize: const Size.square(40),
                    padding: EdgeInsets.zero,
                  ),
                  onPressed: locked ? null : vm.requestFitPage,
                  icon: const Icon(Icons.fit_screen, color: Colors.white),
                ),
              PopupMenuButton<VoidCallback>(
                tooltip: 'View options',
                icon: const Icon(Icons.more_vert, color: Colors.white),
                onSelected: (action) => action(),
                itemBuilder: (_) => [
                  if (vm.statusMessage != null)
                    PopupMenuItem(
                      enabled: false,
                      child: Text(vm.statusMessage!),
                    ),
                  PopupMenuItem(
                    enabled: !locked,
                    value: vm.requestFitPage,
                    child: const Text('Fit page'),
                  ),
                  PopupMenuItem(
                    value: vm.fillFrame,
                    child: const Text('Fill Frame'),
                  ),
                  PopupMenuItem(
                    enabled: !locked,
                    value: vm.requestFitWidth,
                    child: const Text('Fit width'),
                  ),
                  CheckedPopupMenuItem(
                    value: vm.togglePalmRejection,
                    checked: vm.stylusOnlyPalmRejection,
                    child: const Text('Stylus only'),
                  ),
                  CheckedPopupMenuItem(
                    value: vm.togglePageViewMode,
                    checked: isContinuous,
                    child: const Text('Continuous view'),
                  ),
                  PopupMenuItem(
                    value: vm.toggleCurrentPageOrientation,
                    child: const Text('Rotate page'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }
    return Container(
      height: 38,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: const BoxDecoration(
        color: Color(0xFF0F172A),
        border: Border(top: BorderSide(color: Color(0xFF1E293B))),
      ),
      child: Row(
        children: <Widget>[
          if (!isWide) ...<Widget>[
            IconButton(
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 26),
              icon: const Icon(
                Icons.chevron_left,
                color: Colors.white,
                size: 19,
              ),
              onPressed: vm.currentPageIndex > 0
                  ? () => vm.selectPage(vm.currentPageIndex - 1)
                  : null,
            ),
            Text(
              '${vm.currentPageIndex + 1}/${vm.document.pages.length}',
              style: const TextStyle(color: Colors.white, fontSize: 11.5),
            ),
            IconButton(
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 26),
              icon: const Icon(
                Icons.chevron_right,
                color: Colors.white,
                size: 19,
              ),
              onPressed: vm.currentPageIndex < vm.document.pages.length - 1
                  ? () => vm.selectPage(vm.currentPageIndex + 1)
                  : null,
            ),
            const SizedBox(width: 4),
          ],

          // Zoom Controls (- / % menu / slider / + / Fit Width / Fit Page)
          IconButton(
            tooltip: 'Zoom Out (Cmd/Ctrl -)',
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            onPressed: locked ? null : vm.zoomOut,
            icon: const Icon(
              Icons.remove_circle_outline,
              color: Colors.white,
              size: 17,
            ),
          ),
          PopupMenuButton<String>(
            tooltip: 'Zoom Presets',
            enabled: !locked,
            onSelected: (String val) {
              if (val == 'fitPage') {
                vm.requestFitPage();
              } else if (val == 'fillFrame') {
                vm.fillFrame();
              } else if (val == 'fitWidth') {
                vm.requestFitWidth();
              } else {
                vm.setZoomScale(double.parse(val));
              }
            },
            itemBuilder: (_) => const <PopupMenuEntry<String>>[
              PopupMenuItem<String>(value: 'fitPage', child: Text('Fit Page')),
              PopupMenuItem<String>(
                value: 'fillFrame',
                child: Text('Fill Frame'),
              ),
              PopupMenuItem<String>(
                value: 'fitWidth',
                child: Text('Fit Width'),
              ),
              PopupMenuDivider(),
              PopupMenuItem<String>(value: '0.5', child: Text('50%')),
              PopupMenuItem<String>(value: '0.75', child: Text('75%')),
              PopupMenuItem<String>(value: '1.0', child: Text('100%')),
              PopupMenuItem<String>(value: '1.25', child: Text('125%')),
              PopupMenuItem<String>(value: '1.5', child: Text('150%')),
              PopupMenuItem<String>(value: '2.0', child: Text('200%')),
              PopupMenuItem<String>(value: '3.0', child: Text('300%')),
            ],
            child: Container(
              width: 55,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
              decoration: BoxDecoration(
                color: Colors.white12,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                '$zoomPct%',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          zoomLock,
          if (isWide)
            SizedBox(
              width: 76,
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 2.5,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 6,
                  ),
                ),
                child: Slider(
                  value: vm.zoomScale.clamp(0.01, 4.0),
                  min: 0.01,
                  max: 4.0,
                  onChanged: locked ? null : vm.setZoomScale,
                ),
              ),
            ),
          IconButton(
            tooltip: 'Zoom In (Cmd/Ctrl +)',
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            onPressed: locked ? null : vm.zoomIn,
            icon: const Icon(
              Icons.add_circle_outline,
              color: Colors.white,
              size: 17,
            ),
          ),
          IconButton(
            tooltip: 'Fit Page (Cmd/Ctrl+0)',
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            onPressed: locked ? null : vm.requestFitPage,
            icon: const Icon(
              Icons.fit_screen_outlined,
              color: Colors.white70,
              size: 17,
            ),
          ),
          IconButton(
            tooltip: 'Fit Width',
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            onPressed: locked ? null : vm.requestFitWidth,
            icon: const Icon(
              Icons.swap_horiz_rounded,
              color: Colors.white70,
              size: 17,
            ),
          ),
          const SizedBox(width: 6),

          if (!vm.currentPage.edgeToEdge &&
              vm.currentPage.annotationImageBase64 == null &&
              MediaQuery.sizeOf(context).width >= 980)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xffbae6fd),
                  backgroundColor: Colors.white10,
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: vm.fillFrame,
                icon: const Icon(Icons.open_in_full, size: 16),
                label: const Text(
                  'Fill Frame',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
              ),
            ),
          // 1-Click Portrait <-> Landscape Toggle
          InkWell(
            onTap: vm.toggleCurrentPageOrientation,
            borderRadius: BorderRadius.circular(6),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: vm.isCurrentPageLandscape
                    ? const Color(0xFF7C3AED)
                    : Colors.white10,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    vm.isCurrentPageLandscape
                        ? Icons.crop_landscape_outlined
                        : Icons.crop_portrait_outlined,
                    size: 14,
                    color: Colors.white,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    vm.isCurrentPageLandscape ? 'Landscape' : 'Portrait',
                    style: const TextStyle(color: Colors.white, fontSize: 11.5),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),

          // Continuous Vertical Scroll vs Single Page Toggle
          InkWell(
            onTap: vm.togglePageViewMode,
            borderRadius: BorderRadius.circular(6),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: isContinuous ? const Color(0xFF1D4ED8) : Colors.white10,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    isContinuous
                        ? Icons.view_stream_outlined
                        : Icons.crop_portrait_outlined,
                    size: 14,
                    color: Colors.white,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    isContinuous ? 'Scroll' : 'Single',
                    style: const TextStyle(color: Colors.white, fontSize: 11.5),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),

          // Palm Rejection Toggle (Stylus Draws / Finger Pans)
          InkWell(
            onTap: vm.togglePalmRejection,
            borderRadius: BorderRadius.circular(6),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: vm.stylusOnlyPalmRejection
                    ? const Color(0xFF0D9488)
                    : Colors.white10,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    vm.stylusOnlyPalmRejection
                        ? Icons.do_not_touch_outlined
                        : Icons.touch_app_outlined,
                    size: 14,
                    color: Colors.white,
                  ),
                  if (isWide) ...<Widget>[
                    const SizedBox(width: 4),
                    Text(
                      vm.stylusOnlyPalmRejection ? 'Stylus Only' : 'Touch Draw',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),

          const Spacer(),
          if (vm.statusMessage != null)
            Flexible(
              child: Text(
                vm.statusMessage!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Color(0xFF93C5FD), fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }
}
