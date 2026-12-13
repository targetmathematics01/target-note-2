import 'package:flutter/material.dart';
import '../../../../data/services/local_protection.dart';
import '../view_models/notebook_view_model.dart';

String _size(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1048576) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  if (bytes < 1073741824) return '${(bytes / 1048576).toStringAsFixed(1)} MB';
  return '${(bytes / 1073741824).toStringAsFixed(2)} GB';
}

Future<void> showStorageDialog(
  BuildContext context,
  NotebookViewModel vm,
) async {
  final manager = vm.protection;
  if (manager == null) {
    vm.setStatus('Local backup storage unavailable.');
    return;
  }
  var usage = manager.usage();
  String? issue;
  bool working = false;
  final open = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) {
        Future<void> perform(Future<void> Function() action) async {
          if (working) return;
          set(() {
            working = true;
            issue = null;
          });
          try {
            await action();
          } catch (_) {
            issue = 'Could not complete this action. Check device storage.';
          } finally {
            if (ctx.mounted) {
              set(() {
                working = false;
                usage = manager.usage();
              });
            }
          }
        }

        return ListenableBuilder(
          listenable: manager,
          builder: (ctx, _) {
            final busy = working || manager.busy;
            return AlertDialog(
              scrollable: true,
              insetPadding: const EdgeInsets.all(14),
              title: const Text('Storage & backup'),
              content: SizedBox(
                width: 460,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Auto Backup'),
                      subtitle: Text(manager.displayPath),
                      value: manager.enabled,
                      onChanged: busy
                          ? null
                          : (value) => perform(() => manager.setEnabled(value)),
                    ),
                    const Text(
                      'Keeps the latest two local versions per notebook. These editable files include hidden answers. Anyone with access to this folder can open them.',
                    ),
                    const SizedBox(height: 10),
                    if (busy)
                      const LinearProgressIndicator()
                    else if (issue != null || manager.error != null)
                      Text(
                        issue ?? manager.error!,
                        style: TextStyle(
                          color: Theme.of(ctx).colorScheme.error,
                        ),
                      )
                    else if (manager.lastSuccess != null)
                      Text(
                        'Verified • ${manager.lastSuccess.toString().split(".").first}',
                      ),
                    Wrap(
                      spacing: 8,
                      children: [
                        FilledButton.tonalIcon(
                          onPressed: busy || !manager.enabled
                              ? null
                              : () => perform(() async {
                                  await vm.saveNow();
                                  if (vm.saveFailed ||
                                      vm.isAutoSaving ||
                                      vm.splineCount > 0) {
                                    throw StateError('Save required');
                                  }
                                  await manager.all();
                                }),
                          icon: const Icon(Icons.backup_outlined),
                          label: const Text('Back up now'),
                        ),
                        TextButton(
                          onPressed: busy
                              ? null
                              : () => Navigator.pop(ctx, true),
                          child: const Text('Open backup'),
                        ),
                      ],
                    ),
                    const Divider(),
                    FutureBuilder<Map<String, int>>(
                      future: usage,
                      builder: (ctx, s) {
                        if (s.hasError) {
                          return const Text('Unable to measure storage.');
                        }
                        if (!s.hasData) return const LinearProgressIndicator();
                        final entries = s.requireData.entries;
                        final total = entries.fold<int>(
                          0,
                          (t, e) => t + e.value,
                        );
                        return Column(
                          children: [
                            for (final e in entries)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 5,
                                ),
                                child: Column(
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(child: Text(e.key)),
                                        Text(_size(e.value)),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    LinearProgressIndicator(
                                      value: total == 0 ? 0 : e.value / total,
                                      borderRadius: BorderRadius.circular(3),
                                    ),
                                  ],
                                ),
                              ),
                            Align(
                              alignment: Alignment.centerRight,
                              child: Text(
                                'Total  ${_size(total)}',
                                style: Theme.of(ctx).textTheme.titleMedium,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                    const Divider(),
                    TextButton.icon(
                      icon: const Icon(Icons.bug_report_outlined),
                      label: const Text('Crash reports • on this device'),
                      onPressed: () async {
                        final log = await CrashReports.read(manager.library);
                        if (!ctx.mounted) return;
                        await showDialog<void>(
                          context: ctx,
                          builder: (c) => AlertDialog(
                            title: const Text('Local diagnostics'),
                            scrollable: true,
                            content: SelectableText(
                              log.isEmpty ? 'No errors recorded.' : log,
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(c),
                                child: const Text('Done'),
                              ),
                            ],
                          ),
                        );
                      },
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
        );
      },
    ),
  );
  if (open == true && context.mounted) await vm.openNotebookFile();
}
