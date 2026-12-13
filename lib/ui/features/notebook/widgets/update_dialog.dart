import 'dart:io';
import 'package:flutter/material.dart';
import '../../../../data/services/update_service.dart';
import '../../../../data/services/platform_file_service.dart';
import '../view_models/notebook_view_model.dart';

Future<void> showUpdates(BuildContext context, NotebookViewModel vm) async {
  vm.dismissUpdateNotice();
  final input = TextEditingController(text: vm.updateFeed);
  bool auto = vm.checkAtLaunch, busy = false;
  String status = '';
  ReleaseInfo? info = vm.availableUpdate;
  File? file;
  double? progress;
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, update) {
        Future<void> run(Future<void> Function() action) async {
          update(() {
            status = '';
            busy = true;
            progress = null;
          });
          try {
            await action();
          } catch (e) {
            status = '$e';
          } finally {
            if (ctx.mounted) update(() => busy = false);
          }
        }

        return PopScope(
          canPop: !busy,
          child: AlertDialog(
            title: const Text('Software updates'),
            content: SizedBox(
              width: 450,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Target Note 2   •   ${UpdateService.version}   (build ${UpdateService.build})',
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      enabled: !busy,
                      controller: input,
                      decoration: const InputDecoration(
                        labelText: 'Publisher’s HTTPS feed',
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (_) => update(() {
                        info = null;
                        file = null;
                      }),
                    ),
                    if (input.text.trim().isEmpty)
                      const Text(
                        'No server configured. Enter your update.json URL to enable checks.',
                      ),
                    const Text(
                      'Only use a feed you trust. The same publisher supplies the file and its checksum.',
                      style: TextStyle(fontSize: 12),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: auto,
                      onChanged: busy ? null : (v) => update(() => auto = v),
                      title: const Text('Check at launch'),
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.restore),
                      label: const Text('Roll back to previous version'),
                      onPressed: busy
                          ? null
                          : () => run(() async {
                              final ok = await showDialog<bool>(
                                context: ctx,
                                builder: (dialog) => AlertDialog(
                                  title: const Text('Roll back Target Note?'),
                                  scrollable: true,
                                  content: Text(
                                    Platform.isAndroid
                                        ? 'Select the signed 2.1.11 recovery APK (build 26). Android will ask you to install it. Auto Sync stays paused in recovery mode. Do not uninstall the app.'
                                        : 'Use a verified local backup or download version 2.1.11. Disconnect Auto Sync before running 2.1.11 because it does not recognize recovered files. Quit the app and replace it using the opened package.',
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: () => Navigator.pop(dialog),
                                      child: const Text('Cancel'),
                                    ),
                                    FilledButton(
                                      onPressed: () =>
                                          Navigator.pop(dialog, true),
                                      child: const Text('Continue'),
                                    ),
                                  ],
                                ),
                              );
                              if (ok != true) return;
                              final library = await vm.localLibrary;
                              if (Platform.isAndroid) {
                                final chosen = await PlatformFileService()
                                    .pickFile(extensions: const ['apk']);
                                if (chosen == null) return;
                                final apk = await UpdateRollback.stageAndroid(
                                  chosen,
                                  library,
                                );
                                await vm.prepareUpdate();
                                await PlatformFileService.installUpdate(
                                  apk.path,
                                );
                                status = 'Recovery package passed to Android.';
                              } else {
                                if (vm.autoSync.enabled) {
                                  status =
                                      'Disconnect Auto Sync before running the previous release.';
                                  return;
                                }
                                final local = await UpdateRollback.latest(
                                  library,
                                );
                                final previous = UpdateRollback.previous(
                                  Platform.operatingSystem,
                                );
                                final package =
                                    local ??
                                    await UpdateService.download(previous, (v) {
                                      if (ctx.mounted) {
                                        update(() => progress = v);
                                      }
                                    });
                                await vm.prepareUpdate();
                                if (local != null) {
                                  await Process.run(
                                    Platform.isMacOS ? 'open' : 'explorer.exe',
                                    [local.parent.path],
                                  );
                                } else {
                                  await UpdateService.openInstaller(
                                    package,
                                    previous,
                                  );
                                }
                                status =
                                    'Quit Target Note and restore from ${package.path}';
                              }
                            }),
                    ),
                    if (busy) LinearProgressIndicator(value: progress),
                    if (info != null) ...[
                      Text(
                        'Version ${info!.version} • ${info!.url.host}',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      Text(info!.notes),
                    ],
                    if (status.isNotEmpty) SelectableText(status),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: busy ? null : () => Navigator.pop(ctx),
                child: const Text('Close'),
              ),
              TextButton(
                onPressed: busy
                    ? null
                    : () => run(() async {
                        if (input.text.trim().isNotEmpty) {
                          UpdateService.validateUrl(input.text);
                        }
                        vm.setUpdateFeed(input.text, auto);
                        file = null;
                        info = null;
                        if (vm.updateFeed.isEmpty) {
                          status = 'Update checks disabled.';
                          return;
                        }
                        await vm.checkUpdates();
                        info = vm.availableUpdate;
                        status = info == null
                            ? 'You are up to date.'
                            : 'Update available.';
                      }),
                child: const Text('Save & check'),
              ),
              if (info != null)
                FilledButton(
                  onPressed: busy
                      ? null
                      : () => run(() async {
                          if (file == null) {
                            file = await UpdateService.download(info!, (v) {
                              if (ctx.mounted) update(() => progress = v);
                            });
                            status = 'SHA-256 verified. ${file!.path}';
                          } else {
                            final snapshot = await vm.prepareUpdate();
                            status = 'Backup saved • ${snapshot.path}';
                            await UpdateService.openInstaller(file!, info!);
                          }
                        }),
                  child: Text(file == null ? 'Download' : 'Open installer'),
                ),
            ],
          ),
        );
      },
    ),
  );
  WidgetsBinding.instance.addPostFrameCallback((_) {
    input.dispose();
  });
}

/// A launch notification that never takes focus or resizes the writing surface.
class UpdateNotice extends StatelessWidget {
  const UpdateNotice({super.key, required this.vm});
  final NotebookViewModel vm;

  @override
  Widget build(BuildContext context) {
    final info = vm.availableUpdate;
    if (info == null) return const SizedBox.shrink();
    return TapRegion(
      onTapOutside: (_) => vm.dismissUpdateNotice(),
      child: Material(
        color: const Color(0xff14243a),
        borderRadius: BorderRadius.circular(16),
        elevation: 6,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 346),
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.system_update_alt_rounded,
                    color: Color(0xff7bdace),
                    size: 22,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Target Note ${info.version}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Semantics(
                liveRegion: true,
                child: const Text(
                  'ဗားရှင်းအသစ် ရပါပြီ',
                  style: TextStyle(color: Color(0xffd6e5f4), fontSize: 15),
                ),
              ),
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: vm.dismissUpdateNotice,
                    style: TextButton.styleFrom(foregroundColor: Colors.white),
                    child: const Text('Later'),
                  ),
                  const SizedBox(width: 6),
                  FilledButton(
                    onPressed: () => showUpdates(context, vm),
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xff1e61da),
                      foregroundColor: Colors.white,
                    ),
                    child: const Text('Update'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
