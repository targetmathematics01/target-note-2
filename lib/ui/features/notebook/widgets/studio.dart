import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import '../../../../data/services/note_storage_service.dart';
import '../../../../domain/models/note_models.dart';
import '../../canvas/widgets/note_page_canvas.dart';
import '../view_models/notebook_view_model.dart';
import 'auto_sync_dialog.dart';
import 'math_lab.dart';
import 'storage_dialog.dart';
import 'ink_search.dart';
import 'page_thumbnail.dart';
import 'color_picker_dialog.dart';

class StudioButton extends StatelessWidget {
  const StudioButton(this.vm, {super.key});
  final NotebookViewModel vm;
  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: vm.recording == null
        ? 'Teaching studio & library'
        : 'Stop lesson recording',
    onPressed: () =>
        vm.recording == null ? showStudio(context, vm) : vm.stopRecording(),
    icon: Icon(
      vm.recording == null
          ? Icons.dashboard_customize_outlined
          : Icons.stop_circle,
      color: vm.recording == null ? Colors.white : Colors.redAccent,
    ),
  );
}

class StudioCanvas extends StatefulWidget {
  const StudioCanvas({super.key, required this.vm});
  final NotebookViewModel vm;
  @override
  State<StudioCanvas> createState() => _CanvasState();
}

class _CanvasState extends State<StudioCanvas> {
  Offset bar = const Offset(14, 14), spot = const Offset(200, 240);
  double reveal = .2;
  @override
  Widget build(BuildContext context) {
    final vm = widget.vm;
    return LayoutBuilder(
      builder: (context, box) {
        final width = (box.maxWidth - 8).clamp(
          40.0,
          vm.presenting ? 500.0 : 330.0,
        );
        bar = Offset(
          bar.dx.clamp(0.0, (box.maxWidth - width).clamp(0.0, double.infinity)),
          bar.dy.clamp(0.0, (box.maxHeight - 50).clamp(0.0, double.infinity)),
        );
        final horizontal = box.maxWidth >= 580;
        Widget action(
          String name,
          IconData icon,
          VoidCallback call, {
          bool on = false,
        }) => IconButton(
          tooltip: name,
          onPressed: call,
          visualDensity: VisualDensity.compact,
          icon: Icon(
            icon,
            size: 20,
            color: on ? Colors.amberAccent : Colors.white,
          ),
        );
        return Stack(
          fit: StackFit.expand,
          children: [
            Flex(
              direction: horizontal ? Axis.horizontal : Axis.vertical,
              children: [
                if (vm.reference != null)
                  Expanded(
                    flex: 4,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        const ColoredBox(color: Color(0xff1e293b)),
                        InteractiveViewer(
                          maxScale: 7,
                          child: PageThumbnail(
                            page: vm.reference!,
                            large: true,
                          ),
                        ),
                        Positioned(
                          top: 4,
                          right: 4,
                          child: IconButton.filled(
                            onPressed: () {
                              vm.reference = null;
                              vm.requestFitPage();
                            },
                            icon: const Icon(Icons.close),
                            tooltip: 'Unpin reference',
                          ),
                        ),
                      ],
                    ),
                  ),
                Expanded(flex: 6, child: NotePageCanvas(viewModel: vm)),
              ],
            ),
            if (vm.spotlight)
              Listener(
                onPointerDown: (e) => setState(() => spot = e.localPosition),
                onPointerMove: (e) => setState(() => spot = e.localPosition),
                child: CustomPaint(painter: _Spot(spot)),
              ),
            if (vm.curtain)
              Positioned(
                top: box.maxHeight * reveal,
                left: 0,
                right: 0,
                bottom: 0,
                child: GestureDetector(
                  onVerticalDragUpdate: (e) => setState(
                    () => reveal = (reveal + e.delta.dy / box.maxHeight).clamp(
                      .0,
                      .93,
                    ),
                  ),
                  onDoubleTap: vm.cover,
                  child: const ColoredBox(
                    color: Color(0xff0f172a),
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: Icon(
                        Icons.drag_handle,
                        color: Colors.white,
                        size: 28,
                      ),
                    ),
                  ),
                ),
              ),
            if (vm.floating ||
                vm.presenting ||
                vm.curtain ||
                vm.spotlight ||
                vm.recording != null)
              Positioned(
                left: bar.dx,
                top: bar.dy,
                width: width,
                height: 46,
                child: Material(
                  elevation: 6,
                  color: const Color(0xff172844),
                  borderRadius: BorderRadius.circular(15),
                  child: Row(
                    children: [
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onPanUpdate: (e) => setState(() => bar += e.delta),
                        child: const SizedBox(
                          width: 26,
                          height: 45,
                          child: Icon(
                            Icons.drag_indicator,
                            color: Colors.white54,
                          ),
                        ),
                      ),
                      Expanded(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              if (vm.presenting)
                                action(
                                  'End presentation',
                                  Icons.fullscreen_exit,
                                  vm.present,
                                ),
                              if (vm.recording != null)
                                action(
                                  'Stop recording',
                                  Icons.stop_circle,
                                  vm.stopRecording,
                                  on: true,
                                ),
                              if (vm.presenting) ...[
                                action('Previous page', Icons.chevron_left, () {
                                  vm.selectPage(vm.currentPageIndex - 1);
                                  vm.requestFitPage();
                                }),
                                action('Next page', Icons.chevron_right, () {
                                  vm.selectPage(vm.currentPageIndex + 1);
                                  vm.requestFitPage();
                                }),
                              ],
                              action(
                                'Curtain',
                                Icons.blinds,
                                vm.cover,
                                on: vm.curtain,
                              ),
                              action(
                                'Spotlight',
                                Icons.light_mode_outlined,
                                () => vm.changeStudio(
                                  () => vm.spotlight = !vm.spotlight,
                                ),
                                on: vm.spotlight,
                              ),
                              action(
                                'Laser pointer',
                                Icons.flare,
                                () => vm.setActiveTool(ActiveTool.laser),
                                on: vm.activeTool == ActiveTool.laser,
                              ),
                              action(
                                'Pen',
                                Icons.edit_outlined,
                                () => vm.setActiveTool(ActiveTool.pen),
                                on: vm.activeTool == ActiveTool.pen,
                              ),
                              CustomColorButton(vm, compact: true),
                              action(
                                'Erase',
                                Icons.cleaning_services_outlined,
                                () => vm.setActiveTool(ActiveTool.eraser),
                                on: vm.activeTool == ActiveTool.eraser,
                              ),
                              action('Undo', Icons.undo, vm.undo),
                              action(
                                'Show / hide answers',
                                Icons.question_answer_outlined,
                                () => vm.toggleLayer('Answers'),
                                on: !vm.currentPage.hidden.contains('Answers'),
                              ),
                              action(
                                'Teaching studio',
                                Icons.dashboard_outlined,
                                () => showStudio(context, vm),
                              ),
                              for (final (i, pen)
                                  in vm.favoritePenPresets.indexed)
                                IconButton(
                                  tooltip: pen.label,
                                  onPressed: () => vm.applyFavoritePenPreset(i),
                                  icon: CircleAvatar(
                                    radius: 9,
                                    backgroundColor: vm.currentPage.ink.color(
                                      pen.colorValue,
                                    ),
                                  ),
                                ),
                              if (vm.floating)
                                action(
                                  'Hide pen bar',
                                  Icons.close,
                                  () => vm.changeStudio(
                                    () => vm.floating = false,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _Spot extends CustomPainter {
  const _Spot(this.center);
  final Offset center;
  @override
  void paint(Canvas c, Size size) {
    c.drawPath(
      Path.combine(
        PathOperation.difference,
        Path()..addRect(Offset.zero & size),
        Path()..addOval(
          Rect.fromCircle(center: center, radius: size.shortestSide * .19),
        ),
      ),
      Paint()..color = Colors.black.withValues(alpha: .76),
    );
  }

  @override
  bool shouldRepaint(_Spot old) => old.center != center;
}

Future<String?> _input(BuildContext ctx, String title, String initial) async {
  String value = initial;
  return showDialog<String>(
    context: ctx,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextFormField(
        autofocus: true,
        initialValue: initial,
        onChanged: (s) => value = s,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (value.trim().isNotEmpty) Navigator.pop(ctx, value.trim());
          },
          child: const Text('Save'),
        ),
      ],
    ),
  );
}

Future<void> showStudio(BuildContext context, NotebookViewModel vm) async {
  final pg = vm.currentPage;
  final op = await showDialog<String>(
    context: context,
    builder: (ctx) {
      Widget section(String label) => Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 6),
        child: Text(label, style: Theme.of(ctx).textTheme.titleSmall),
      );
      Widget item(
        String key,
        String name,
        IconData icon, {
        bool selected = false,
      }) => ActionChip(
        avatar: Icon(icon, size: 17),
        label: Text(name),
        backgroundColor: selected
            ? Theme.of(ctx).colorScheme.secondaryContainer
            : null,
        onPressed: () => Navigator.pop(ctx, key),
      );
      return AlertDialog(
        insetPadding: const EdgeInsets.all(12),
        title: const Text('Teaching studio'),
        content: SizedBox(
          width: 580,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                section('Mathematics'),
                Wrap(
                  spacing: 6,
                  children: [
                    item('graph', 'Graph lab', Icons.show_chart),
                    item('construct', 'Geometry', Icons.architecture),
                    item('3d', '3D solids', Icons.view_in_ar),
                  ],
                ),
                section('Teach'),
                Wrap(
                  spacing: 6,
                  children: [
                    item(
                      'present',
                      vm.presenting ? 'End presentation' : 'Present',
                      Icons.co_present,
                    ),
                    item(
                      'float',
                      'Floating pens',
                      Icons.draw_outlined,
                      selected: vm.floating,
                    ),
                    item('layer', 'Layers & answers', Icons.layers_outlined),
                    item(
                      'pin',
                      vm.reference == null
                          ? 'Pin reference'
                          : 'Unpin reference',
                      Icons.vertical_split,
                    ),
                    item(
                      'curtain',
                      'Curtain',
                      Icons.blinds,
                      selected: vm.curtain,
                    ),
                    item(
                      'spot',
                      'Spotlight',
                      Icons.light_mode_outlined,
                      selected: vm.spotlight,
                    ),
                    if (Platform.isMacOS)
                      item(
                        'display',
                        vm.external ? 'Stop projection' : 'Second display',
                        Icons.connected_tv,
                      ),
                    item(
                      'grow',
                      'Expand at edges',
                      Icons.open_in_full,
                      selected: vm.expandPaper,
                    ),
                    item(
                      'record',
                      vm.recording == null ? 'Record pages' : 'Stop lesson',
                      Icons.fiber_manual_record,
                      selected: vm.recording != null,
                    ),
                    if (Platform.isMacOS && vm.recording == null)
                      item('audio', 'Record with microphone', Icons.mic_none),
                    item(
                      'lessons',
                      'Replay lessons',
                      Icons.play_circle_outline,
                    ),
                  ],
                ),
                section('Library'),
                Wrap(
                  spacing: 6,
                  children: [
                    item(
                      'autosync',
                      'Auto Sync',
                      Icons.cloud_sync_outlined,
                      selected: vm.autoSync.enabled,
                    ),
                    item('storage', 'Storage & backup', Icons.storage_rounded),
                    item('search', 'Search all pages', Icons.manage_search),
                    item(
                      'mark',
                      pg.bookmarked ? 'Remove bookmark' : 'Bookmark page',
                      Icons.bookmark_border,
                    ),
                    item('folder', 'Set folder path', Icons.folder_outlined),
                    item('saveTemplate', 'Save template', Icons.post_add),
                    item('templates', 'My templates', Icons.copy),
                    item('versions', 'Version history', Icons.history),
                    item('trash', 'Recycle Bin', Icons.delete_outline),
                    item(
                      'backup',
                      'Back up to folder',
                      Icons.drive_folder_upload_outlined,
                    ),
                    if (!Platform.isAndroid)
                      item('sync', 'Sync current notebook', Icons.sync),
                    item('restore', 'Open backup', Icons.folder_open),
                  ],
                ),
                section('Quick tools'),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final tool in ActiveTool.values)
                      item(
                        'tool:${tool.name}',
                        tool.label,
                        Icons.edit_outlined,
                        selected: tool == vm.activeTool,
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Done'),
          ),
        ],
      );
    },
  );
  if (op == null || !context.mounted) return;
  try {
    switch (op) {
      case 'storage':
        await showStorageDialog(context, vm);
      case 'graph':
      case 'construct':
      case '3d':
        await showMathLab(context, vm, op);
      case 'present':
        await vm.present();
      case 'float':
        vm.changeStudio(() => vm.floating = !vm.floating);
      case 'pin':
        vm.reference = vm.reference == null ? pg : null;
        vm.requestFitPage();
      case 'display':
        await vm.toggleExternal();
      case 'curtain':
        vm.cover();
      case 'spot':
        vm.changeStudio(() => vm.spotlight = !vm.spotlight);
      case 'grow':
        if (pg.annotationImageBase64 != null) {
          vm.setStatus(
            'Expand at edges is available on blank or ruled paper only.',
          );
          return;
        }
        vm.changeStudio(() => vm.expandPaper = !vm.expandPaper);
        if (vm.expandPaper) {
          vm.setStatus(
            'Write within 50 units of the right or bottom edge to extend paper up to 20,000 units.',
          );
        }
      case 'record':
        if (vm.recording == null) {
          await vm.startRecording();
        } else {
          await vm.stopRecording();
        }
      case 'audio':
        await vm.startRecording(audio: true);
      case 'mark':
        vm.bookmark();
      case 'search':
        await _find(context, vm);
      case 'layer':
        await _layers(context, vm);
      case 'folder':
        final name = await _input(
          context,
          'Grade / Subject / Chapter / Lesson',
          vm.document.folderTag,
        );
        if (name != null) {
          final path = name
              .split('/')
              .map((s) => s.trim())
              .where((s) => s.isNotEmpty)
              .join('/');
          if (path.isNotEmpty) vm.setNotebookFolderTag(path);
        }
      case 'saveTemplate':
        final name = await _input(
          context,
          'Save this page and its contents as a template',
          pg.title,
        );
        if (name != null) await vm.saveTemplate(name);
      case 'autosync':
        await showAutoSync(context, vm);
      case 'sync':
      case 'backup':
        if (Platform.isAndroid) {
          await vm.exportNotebookFile();
          return;
        }
        if (!context.mounted) return;
        String? path;
        if (Platform.isMacOS) {
          path = await NotebookViewModel.studioChannel.invokeMethod<String>(
            'pickBackupFolder',
          );
        } else {
          path = await _input(context, 'Local or synced folder path', '');
        }
        if (path != null) {
          if (op == 'sync') {
            await vm.syncFolder(Directory(path));
          } else {
            await vm.backupTo(Directory(path));
          }
        }
      case 'restore':
        await vm.openNotebookFile();
      case 'versions':
      case 'trash':
      case 'templates':
      case 'lessons':
        await _library(context, vm, op);
      default:
        if (op.startsWith('tool:')) {
          vm.setActiveTool(ActiveTool.values.byName(op.substring(5)));
        }
    }
  } catch (e) {
    vm.setStatus('Teaching studio failed. $e');
  }
}

Future<void> _layers(
  BuildContext context,
  NotebookViewModel vm,
) => showDialog<void>(
  context: context,
  builder: (ctx) => ListenableBuilder(
    listenable: vm,
    builder: (ctx, _) {
      final pg = vm.currentPage;
      return AlertDialog(
        insetPadding: const EdgeInsets.all(12),
        title: const Text('Page layers'),
        content: SizedBox(
          width: 390,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Choose a writing layer. Hidden layers are omitted from pictures, PDF and projection. Editable notebooks keep every layer.',
                ),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final key in ['Ink', 'Teacher', 'Answers'])
                      ChoiceChip(
                        label: Text(key),
                        selected: vm.inkLayer == key,
                        onSelected: (_) => vm.changeStudio(() {
                          vm.inkLayer = key;
                          vm.setActiveTool(ActiveTool.pen);
                        }),
                      ),
                  ],
                ),
                for (final key in NotePage.layerNames)
                  Row(
                    children: [
                      Expanded(child: Text(key)),
                      IconButton(
                        tooltip: 'Toggle $key visibility',
                        onPressed: () => vm.toggleLayer(key),
                        icon: Icon(
                          pg.hidden.contains(key)
                              ? Icons.visibility_off
                              : Icons.visibility,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Lock $key',
                        onPressed: () => vm.toggleLayer(key, lock: true),
                        icon: Icon(
                          pg.locked.contains(key)
                              ? Icons.lock
                              : Icons.lock_open,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Done'),
          ),
        ],
      );
    },
  ),
);

Future<void> _find(BuildContext context, NotebookViewModel vm) async {
  bool marked = false;
  String term = '', folder = '';
  final paths = <String>{''};
  for (final tag in [
    vm.document.folderTag,
    ...vm.savedNotebooks.map((e) => e.folderTag),
  ]) {
    final parts = tag.split('/');
    for (int i = 1; i <= parts.length; i++) {
      paths.add(parts.take(i).join('/'));
    }
  }
  bool scanning = false, stop = false;
  String? scanStatus;
  List<List<Offset>>? ink;
  var results = vm.findPages('');
  Timer? debounce;
  final match = await showDialog<PageMatch>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) {
        void search() {
          debounce?.cancel();
          if (ctx.mounted) {
            set(
              () => results = ink != null
                  ? vm.searchByInk(ink!, folder: folder, bookmarks: marked)
                  : vm.findPages(term, bookmarks: marked, folder: folder),
            );
          }
        }

        return AlertDialog(
          insetPadding: const EdgeInsets.all(12),
          title: Row(
            children: [
              const Expanded(child: Text('Search all pages')),
              IconButton(
                tooltip: 'Find similar handwriting',
                icon: const Icon(Icons.draw_outlined),
                onPressed: () async {
                  final query = await drawInkQuery(ctx);
                  if (query == null || !ctx.mounted) return;
                  ink = query;
                  search();
                },
              ),
              IconButton(
                tooltip: scanning
                    ? 'Stop indexing'
                    : 'Index handwriting in this notebook offline',
                icon: Icon(
                  scanning
                      ? Icons.stop_circle_outlined
                      : Icons.document_scanner_outlined,
                ),
                onPressed: () async {
                  if (scanning) {
                    stop = true;
                    return;
                  }
                  stop = false;
                  set(() => scanning = true);
                  try {
                    final n = await vm.indexInk((i, total) {
                      if (!ctx.mounted || stop) return false;
                      set(
                        () => scanStatus = 'Reading handwriting • $i / $total',
                      );
                      return true;
                    });
                    scanStatus =
                        'Indexed $n page(s) on this device. Type to search.';
                  } catch (_) {
                    scanStatus =
                        'Offline recognition incomplete. Use the pen icon to draw your search.';
                  } finally {
                    if (ctx.mounted) {
                      set(() => scanning = false);
                      search();
                    }
                  }
                },
              ),
            ],
          ),
          content: SizedBox(
            width: 540,
            height: 440,
            child: Column(
              children: [
                if (scanStatus != null)
                  Text(
                    scanStatus!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                if (ink != null)
                  InputChip(
                    label: const Text('Handwriting matches'),
                    onDeleted: () {
                      ink = null;
                      search();
                    },
                  )
                else
                  TextField(
                    autofocus: true,
                    decoration: const InputDecoration(
                      hintText: 'Text, indexed ink, equations or cells',
                    ),
                    onChanged: (v) {
                      term = v;
                      debounce?.cancel();
                      debounce = Timer(
                        const Duration(milliseconds: 300),
                        search,
                      );
                    },
                    onSubmitted: (_) => search(),
                  ),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButton<String>(
                        isExpanded: true,
                        value: folder,
                        items: [
                          for (final f in paths)
                            DropdownMenuItem(
                              value: f,
                              child: Text(
                                f.isEmpty ? 'All folders' : f,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (v) {
                          folder = v ?? '';
                          search();
                        },
                      ),
                    ),
                    IconButton(
                      tooltip: 'Bookmarks only',
                      icon: Icon(
                        marked ? Icons.bookmark : Icons.bookmark_border,
                      ),
                      onPressed: () {
                        marked = !marked;
                        search();
                      },
                    ),
                  ],
                ),
                Expanded(
                  child: FutureBuilder<List<PageMatch>>(
                    future: results,
                    builder: (ctx, s) {
                      if (s.connectionState != ConnectionState.done) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      if (s.hasError) {
                        return const Center(
                          child: Text(
                            'Could not read all notebooks. Check storage.',
                          ),
                        );
                      }
                      if (!s.hasData || s.requireData.isEmpty) {
                        return const Center(child: Text('No matching pages'));
                      }
                      return ListView.builder(
                        itemCount: s.requireData.length,
                        itemBuilder: (ctx, i) {
                          final m = s.requireData[i];
                          return ListTile(
                            title: Text(
                              '${m.marked ? '★ ' : ''}${m.page + 1}. ${m.title}',
                            ),
                            subtitle: Text('${m.folder} • ${m.notebook}'),
                            onTap: () => Navigator.pop(ctx, m),
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Close'),
            ),
          ],
        );
      },
    ),
  );
  debounce?.cancel();
  if (match == null) return;
  if (vm.document.id != match.id) await vm.switchNotebook(match.id);
  if (vm.document.id == match.id) {
    vm.selectPage(match.page);
    vm.requestFitPage();
  }
}

Future<void> showRecycleBin(BuildContext context, NotebookViewModel vm) =>
    _library(context, vm, 'trash');

Future<void> _library(
  BuildContext context,
  NotebookViewModel vm,
  String kind,
) async {
  final lessons = kind == 'lessons', templates = kind == 'templates';
  final files = templates || lessons
      ? (await vm.libraryDir(lessons ? 'Lessons' : 'Templates'))
            .listSync(followLinks: false)
            .where(
              (f) => lessons
                  ? f is Directory && f.path != vm.recording?.path
                  : f is File && f.path.endsWith('.tmnotes'),
            )
            .toList()
      : List<FileSystemEntity>.of(await vm.listArchives(kind == 'trash'));
  files.sort((a, b) => b.statSync().modified.compareTo(a.statSync().modified));
  if (!context.mounted) return;
  final chosen = await showDialog<FileSystemEntity>(
    context: context,
    builder: (ctx) => AlertDialog(
      insetPadding: const EdgeInsets.all(14),
      title: Text(
        lessons
            ? 'Replay lessons'
            : templates
            ? 'Insert template'
            : kind == 'trash'
            ? 'Recycle Bin'
            : 'Version history',
      ),
      content: SizedBox(
        width: 440,
        height: 340,
        child: files.isEmpty
            ? const Center(child: Text('Nothing saved here yet.'))
            : ListView.builder(
                itemCount: files.length,
                itemBuilder: (ctx, i) {
                  final f = files[i];
                  if (f is! File) {
                    return ListTile(
                      title: Text(p.basename(f.path)),
                      leading: const Icon(Icons.play_circle_outline),
                      onTap: () => Navigator.pop(ctx, f),
                    );
                  }
                  return FutureBuilder<NotebookDocument>(
                    future: f.readAsBytes().then(
                      NoteStorageService.decodeAsync,
                    ),
                    builder: (ctx, s) {
                      final time = f
                          .lastModifiedSync()
                          .toLocal()
                          .toString()
                          .split('.')
                          .first;
                      return ListTile(
                        title: Text(
                          s.data?.title ??
                              (s.hasError ? 'Unreadable file' : 'Reading…'),
                        ),
                        trailing: kind == 'trash'
                            ? const Icon(Icons.restore_from_trash)
                            : null,
                        subtitle: Text(
                          kind == 'trash'
                              ? '$time • ${s.data?.pages.length ?? 0} pages\nRestore notebook (as a copy if already present)'
                              : '$time\n${templates ? 'Add to this notebook' : 'Restore as a separate copy'}',
                        ),
                        onTap: s.hasData ? () => Navigator.pop(ctx, f) : null,
                      );
                    },
                  );
                },
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Close'),
        ),
      ],
    ),
  );
  if (chosen is Directory && context.mounted) {
    await _replay(context, chosen);
  }
  if (chosen is File) {
    if (templates) {
      await vm.addTemplate(chosen);
    } else if (kind == 'trash') {
      await vm.restoreDeleted(chosen);
    } else {
      await vm.restoreCopy(chosen);
    }
  }
}

Future<void> _replay(BuildContext context, Directory dir) async {
  final files =
      dir
          .listSync(followLinks: false)
          .whereType<File>()
          .where(
            (f) =>
                f.path.endsWith('.png') &&
                int.tryParse(p.basenameWithoutExtension(f.path)) != null,
          )
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  if (files.isEmpty) throw const FormatException('Lesson has no saved frames.');
  final times = files
      .map((f) => int.parse(p.basenameWithoutExtension(f.path)))
      .toList();
  final audio = File(p.join(dir.path, 'lesson.m4a'));
  final withSound = Platform.isMacOS && audio.existsSync();
  int i = 0;
  if (withSound) {
    await NotebookViewModel.studioChannel.invokeMethod<void>(
      'playAudio',
      audio.path,
    );
  }
  try {
    if (!context.mounted) return;
    final clock = Stopwatch()..start();
    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        child: StreamBuilder<int>(
          stream: Stream.periodic(const Duration(milliseconds: 80), (i) => i),
          builder: (ctx, _) {
            while (i < files.length - 1 &&
                times[i + 1] <= clock.elapsedMilliseconds) {
              i++;
            }
            return Column(
              children: [
                Expanded(
                  child: Image.file(
                    files[i],
                    gaplessPlayback: true,
                    fit: BoxFit.contain,
                  ),
                ),
                LinearProgressIndicator(
                  value: (clock.elapsedMilliseconds / (times.last + 1)).clamp(
                    0,
                    1,
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text('${times[i] ~/ 1000}s / ${times.last ~/ 1000}s'),
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Close'),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  } finally {
    if (withSound) {
      await NotebookViewModel.studioChannel.invokeMethod<void>('stopAudio');
    }
  }
}
