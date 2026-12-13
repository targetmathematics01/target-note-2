import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import 'data/services/note_storage_service.dart';
import 'data/services/local_protection.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'ui/features/notebook/view_models/notebook_view_model.dart';
import 'ui/features/notebook/views/notebook_workspace_view.dart';

const _channel = MethodChannel('target_note/platform_files');

@pragma('vm:entry-point')
Future<void> syncWake() async {
  WidgetsFlutterBinding.ensureInitialized();
  bool retry = true;
  try {
    final storage = NoteStorageService();
    CrashReports.install(await storage.rootDirectory());
    final vm = NotebookViewModel(storageService: storage);
    await vm.startProtection(initial: false);
    await vm.initialize();
    await vm.autoSync.check(force: true);
    await vm.protection?.flush();
    retry = vm.autoSync.failed || vm.saveFailed;
    vm.dispose();
  } catch (e, s) {
    CrashReports.record(e, s);
  }
  await _channel.invokeMethod<void>('syncDone', {'retry': retry});
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isAndroid) await _channel.invokeMethod<void>('waitForSync');
  try {
    CrashReports.install(await NoteStorageService().rootDirectory());
  } catch (_) {}

  final NotebookViewModel viewModel = NotebookViewModel();
  await viewModel.initialize();
  if (Platform.isAndroid) {
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'syncWake') throw MissingPluginException();
      await viewModel.autoSync.check();
      await viewModel.protection?.flush();
      return !viewModel.autoSync.failed;
    });
    bool? scheduled;
    void refresh() {
      final enabled = viewModel.autoSync.enabled;
      if (scheduled == enabled) return;
      scheduled = enabled;
      unawaited(
        _channel
            .invokeMethod<void>('scheduleSync', {'enabled': enabled})
            .catchError((Object _) {
              scheduled = null;
              viewModel.setStatus(
                'Background sync unavailable. Open the app to sync.',
              );
            }),
      );
    }

    viewModel.autoSync.addListener(refresh);
    refresh();
  }
  try {
    await viewModel.startProtection();
  } catch (e, s) {
    CrashReports.record(e, s);
  }
  runApp(TargetNoteApp(viewModel: viewModel));
  if (viewModel.checkAtLaunch) {
    unawaited(viewModel.checkUpdates(silent: true));
  }
}

class TargetNoteApp extends StatelessWidget {
  const TargetNoteApp({super.key, this.viewModel});

  final NotebookViewModel? viewModel;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<NotebookViewModel>(
      create: (_) => viewModel ?? NotebookViewModel(),
      child: Selector<NotebookViewModel, bool>(
        selector: (_, vm) => vm.darkMode,
        builder: (context, darkMode, _) => MaterialApp(
          scrollBehavior: const MaterialScrollBehavior().copyWith(
            physics: const ClampingScrollPhysics(),
            overscroll: false,
          ),
          themeMode: darkMode ? ThemeMode.dark : ThemeMode.light,
          darkTheme: ThemeData(
            useMaterial3: true,
            fontFamily: 'Pyidaungsu',
            fontFamilyFallback: const ['NotoSansMyanmar'],
            brightness: Brightness.dark,
            colorSchemeSeed: const Color(0xFF1A3FA0),
          ),
          title: 'Target Note 2',
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            useMaterial3: true,
            fontFamily: 'Pyidaungsu',
            fontFamilyFallback: const <String>['NotoSansMyanmar'],
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF1A3FA0),
              brightness: Brightness.light,
            ),
          ),
          home: NotebookWorkspaceView(
            viewModel: context.read<NotebookViewModel>(),
          ),
        ),
      ),
    );
  }
}
