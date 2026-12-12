import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'ui/features/notebook/view_models/notebook_view_model.dart';
import 'ui/features/notebook/views/notebook_workspace_view.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final NotebookViewModel viewModel = NotebookViewModel();
  await viewModel.initialize();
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
