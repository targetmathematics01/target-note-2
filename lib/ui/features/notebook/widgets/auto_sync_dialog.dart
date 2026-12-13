import 'dart:io';
import 'package:flutter/material.dart';
import '../../../../data/services/sync_location.dart';
import '../../../../data/services/notebook_sync.dart';
import '../../../../domain/models/note_models.dart';
import 'page_thumbnail.dart';
import '../view_models/notebook_view_model.dart';

Future<void> showAutoSync(BuildContext context, NotebookViewModel vm) {
  return showDialog<void>(
    context: context,
    builder: (_) => _AutoSyncDialog(vm),
  );
}

class _AutoSyncDialog extends StatefulWidget {
  const _AutoSyncDialog(this.vm);
  final NotebookViewModel vm;
  @override
  State<_AutoSyncDialog> createState() => _AutoSyncDialogState();
}

class _AutoSyncDialogState extends State<_AutoSyncDialog> {
  bool working = false, folder = false;
  String provider = 'Browse';
  String? error;
  Future<void> _run(Future<void> Function() action) async {
    if (working) return;
    setState(() {
      working = true;
      error = null;
    });
    try {
      await action();
    } catch (e) {
      error = e.toString();
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> _review(SyncConflict conflict) async {
    if (conflict.missingRemote && !conflict.recovery) {
      final restore = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Restore to Cloud'),
          content: Text(
            'The linked file for “${conflict.local.title}” is missing. Check your drive first. Create a file from the ${conflict.local.pages.length} local pages? An existing file will never be overwritten.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Restore to Cloud'),
            ),
          ],
        ),
      );
      if (restore == true && mounted) {
        await _run(
          () => widget.vm.autoSync.resolve(conflict, {'notebook': false}),
        );
      }
      return;
    }
    if (conflict.recovery) {
      String details(NotebookDocument doc) =>
          '${doc.title} • ${doc.pages.length} pages\n${DateTime.parse(doc.updatedAtIso).toLocal().toString().split(".").first}';
      final creating = conflict.missingRemote;
      final choice = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(
            creating
                ? 'Create sync file from backup?'
                : 'Review recovered notebook',
          ),
          scrollable: true,
          content: Text(
            creating
                ? 'No matching cloud notebook was found. Check your drive for a newer version before continuing. Create a new file using this recovered notebook?\n\n${details(conflict.local)}'
                : 'Auto Sync is paused. Compare the whole notebook before resuming. The other version will be kept in History.\n\nThis device (recovered)\n${details(conflict.local)}\n\nCloud\n${details(conflict.remote)}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Decide later'),
            ),
            if (!creating)
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Replace cloud with recovered file'),
              ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, !creating),
              child: Text(
                creating ? 'Create new sync file' : 'Use cloud version',
              ),
            ),
          ],
        ),
      );
      if (choice == null || !mounted) return;
      await _run(
        () => widget.vm.autoSync.resolve(conflict, {'notebook': choice}),
      );
      return;
    }
    final choices = <String, bool>{};
    for (final id in conflict.pageIds) {
      if (!mounted) return;
      final result = await showDialog<bool>(
        context: context,
        builder: (ctx) {
          Widget option(NotebookDocument doc, bool remote) {
            final index = doc.pages.indexWhere((p) => p.id == id);
            final page = index < 0 ? null : doc.pages[index];
            final label = remote ? 'Use cloud' : 'Use this device';
            return Expanded(
              child: Material(
                color: Theme.of(ctx).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => Navigator.pop(ctx, remote),
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          page == null
                              ? 'Deleted'
                              : 'Page ${index + 1} • ${page.title}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        SizedBox(
                          height: 152,
                          child: page == null
                              ? const Center(child: Icon(Icons.delete_outline))
                              : PageThumbnail(page: page),
                        ),
                        Text(
                          DateTime.parse(
                            doc.updatedAtIso,
                          ).toLocal().toString().split('.').first,
                          textAlign: TextAlign.center,
                          style: Theme.of(ctx).textTheme.bodySmall,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          label,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Theme.of(ctx).colorScheme.primary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }

          return AlertDialog(
            scrollable: true,
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 16,
            ),
            title: Text(
              'Choose page version • ${choices.length + 1} of ${conflict.pageIds.length}',
            ),
            content: SizedBox(
              width: 520,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Choose the version to keep on both devices. Replaced versions stay in History on this device.',
                  ),
                  const SizedBox(height: 12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      option(conflict.local, false),
                      const SizedBox(width: 10),
                      option(conflict.remote, true),
                    ],
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Decide later'),
              ),
            ],
          );
        },
      );
      if (result == null) return;
      choices[id] = result;
    }
    if (!mounted) return;
    await _run(() async {
      final vm = widget.vm;
      if (vm.isAutoSaving) await vm.saveNow();
      await vm.autoSync.resolve(conflict, choices);
    });
  }

  Future<void> _pick(SyncPick mode) => _run(() async {
    final target = await SyncLocation.pick(
      mode,
      widget.vm.document.title,
      provider,
    );
    if (target == null) return;
    try {
      if (mounted) await widget.vm.connectSync(target, mode);
    } finally {
      if (widget.vm.autoSync.location != target) await target.release();
    }
  });

  @override
  Widget build(BuildContext context) {
    final sync = widget.vm.autoSync;
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: sync,
      builder: (context, _) {
        final target = sync.location;
        final busy = sync.busy || working;
        final checked = sync.lastChecked;
        return PopScope(
          canPop: !working,
          child: AlertDialog(
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 18,
            ),
            scrollable: true,
            title: Row(
              children: [
                Icon(
                  Icons.cloud_sync_outlined,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 10),
                const Expanded(child: Text('Auto Sync')),
              ],
            ),
            content: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (target == null) ...[
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        ChoiceChip(
                          label: const Text('One notebook'),
                          selected: !folder,
                          onSelected: busy
                              ? null
                              : (_) => setState(() => folder = false),
                        ),
                        ChoiceChip(
                          label: const Text('All notebooks'),
                          selected: folder,
                          onSelected: busy
                              ? null
                              : (_) => setState(() => folder = true),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(
                      folder
                          ? 'Choose a dedicated folder. All local notebooks will sync there. Existing .tmnotes files in that folder will appear in your library.'
                          : 'Create a sync file for “${widget.vm.document.title}” or link an existing .tmnotes file from your other device.',
                    ),
                    const SizedBox(height: 16),
                    if (!Platform.isAndroid) ...[
                      DropdownButtonFormField<String>(
                        initialValue: provider,
                        decoration: const InputDecoration(
                          labelText: 'Start browsing in',
                          border: OutlineInputBorder(),
                        ),
                        isExpanded: true,
                        items: [
                          for (final choice in [
                            'Browse',
                            ...SyncLocation.providers,
                          ])
                            DropdownMenuItem(
                              value: choice,
                              child: Text(
                                choice == 'Browse'
                                    ? 'Any synced folder'
                                    : choice,
                              ),
                            ),
                        ],
                        onChanged: busy
                            ? null
                            : (v) => setState(() => provider = v!),
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        'Choose the location in Finder or File Explorer. Your drive app handles cloud transfers.',
                        style: TextStyle(fontSize: 13),
                      ),
                    ] else
                      const Text(
                        'Use a writable location in Android Files, such as Google Drive or OneDrive when available. Some providers support individual files only. iCloud Drive requires a desktop sync folder.',
                        style: TextStyle(fontSize: 13),
                      ),
                  ] else ...[
                    Text(
                      target.folder ? 'All notebooks' : 'One notebook',
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 6),
                    SelectableText(
                      Platform.isAndroid ? target.name : target.path,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      sync.busy
                          ? 'Syncing…'
                          : '${sync.stateLabel} • ${sync.status}',
                      style: TextStyle(
                        color: sync.failed
                            ? theme.colorScheme.error
                            : theme.colorScheme.primary,
                      ),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Sync toolbar, pens and colors'),
                      subtitle: Text(
                        sync.syncTools
                            ? 'Settings folder • ${sync.toolFolderName}'
                            : 'On first connection, existing settings in the folder replace these tools on this device.',
                      ),
                      value: sync.syncTools,
                      onChanged: busy
                          ? null
                          : (value) => _run(() async {
                              if (!value) return sync.setToolSync(null);
                              final folder = target.folder
                                  ? target
                                  : await SyncLocation.pick(
                                      SyncPick.folder,
                                      'Tool settings',
                                      provider,
                                    );
                              if (folder != null) {
                                await sync.setToolSync(folder);
                              }
                            }),
                    ),
                    if (sync.toolConflict)
                      Wrap(
                        children: [
                          for (final cloud in [true, false])
                            TextButton(
                              onPressed: busy
                                  ? null
                                  : () => _run(
                                      () => sync.resolveToolConflict(
                                        useCloud: cloud,
                                      ),
                                    ),
                              child: Text(
                                cloud ? 'Use cloud tools' : 'Keep device tools',
                              ),
                            ),
                        ],
                      ),
                    for (final conflict in sync.conflicts)
                      FilledButton.tonalIcon(
                        icon: const Icon(Icons.compare_rounded),
                        label: Text(
                          conflict.recovery
                              ? 'Review backup • ${conflict.local.title}'
                              : conflict.missingRemote
                              ? 'Restore to Cloud • ${conflict.local.title}'
                              : 'Review pages • ${conflict.local.title}',
                          overflow: TextOverflow.ellipsis,
                        ),
                        onPressed: busy ? null : () => _review(conflict),
                      ),
                    if (checked != null)
                      Text(
                        'Last checked • ${TimeOfDay.fromDateTime(checked).format(context)}',
                      ),
                  ],
                  const Divider(height: 26),
                  const Text(
                    'Sync runs after saving and while the app is open. Edits to different pages merge automatically. Choose which version to keep if both devices change the same page. Removing a notebook only affects this device.',
                    style: TextStyle(fontSize: 13),
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      error!,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ],
                  const SizedBox(height: 16),
                  if (target == null) ...[
                    FilledButton.icon(
                      onPressed: busy
                          ? null
                          : () => _pick(
                              folder ? SyncPick.folder : SyncPick.create,
                            ),
                      icon: Icon(
                        folder ? Icons.folder_open : Icons.note_add_outlined,
                      ),
                      label: Text(
                        folder ? 'Choose sync folder' : 'Create sync file',
                      ),
                    ),
                    if (!folder)
                      OutlinedButton.icon(
                        onPressed: busy ? null : () => _pick(SyncPick.open),
                        icon: const Icon(Icons.link),
                        label: const Text('Link existing file'),
                      ),
                  ] else ...[
                    FilledButton.icon(
                      icon: const Icon(Icons.sync),
                      label: const Text('Sync now'),
                      onPressed: busy
                          ? null
                          : () => _run(() async {
                              await widget.vm.saveNow();
                              if (!widget.vm.saveFailed) {
                                await sync.check(force: true);
                              }
                            }),
                    ),
                    TextButton(
                      onPressed: busy ? null : () => _run(sync.disconnect),
                      child: const Text('Disconnect'),
                    ),
                  ],
                  if (busy) const LinearProgressIndicator(),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: working ? null : () => Navigator.pop(context),
                child: const Text('Close'),
              ),
            ],
          ),
        );
      },
    );
  }
}
