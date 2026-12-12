import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:target_note_app/main.dart';
import 'package:target_note_app/data/services/app_preferences_service.dart';
import 'package:target_note_app/data/services/update_service.dart';
import 'package:target_note_app/ui/features/notebook/view_models/notebook_view_model.dart';

class _Prefs extends AppPreferencesService {
  @override
  Future<void> save(Map<String, dynamic> prefs) async {}
}

void main() {
  final next = ReleaseInfo(
    '2.1.12',
    UpdateService.build + 1,
    Uri.parse('https://example.org/app.apk'),
    'a' * 64,
    'A classroom update',
  );
  test(
    'Launch checks are on for official defaults and respect disabled or custom preferences',
    () {
      final enabled = UpdateService.defaultFeed.isNotEmpty;
      expect(UpdateService.initialAutoCheck({}), enabled);
      expect(
        UpdateService.initialAutoCheck({
          'updateFeed': '',
          'checkAtLaunch': false,
        }),
        enabled,
      );
      expect(
        UpdateService.initialAutoCheck({
          'updateFeed': '',
          'updateFeedSet': true,
        }),
        isFalse,
      );
      expect(
        UpdateService.initialAutoCheck({
          'updateFeed': 'https://publisher.example/feed',
          'checkAtLaunch': false,
        }),
        isFalse,
      );
      expect(
        UpdateService.initialAutoCheck({
          'updateFeed': UpdateService.defaultFeed,
          'updateFeedSet': true,
          'checkAtLaunch': false,
        }),
        isFalse,
      );
    },
  );
  test(
    'Disabled checks stay offline, outdated responses and network failures stay quiet',
    () async {
      final vm = NotebookViewModel(preferencesService: _Prefs());
      addTearDown(vm.dispose);
      var called = false;
      vm.setUpdateFeed('https://example.org/feed', false);
      await vm.checkUpdates(
        silent: true,
        fetch: (_) async {
          called = true;
          return next;
        },
      );
      expect(called, isFalse);
      vm.setUpdateFeed('https://example.org/feed', true);
      final gate = Completer<ReleaseInfo?>();
      final done = vm.checkUpdates(silent: true, fetch: (_) => gate.future);
      vm.setUpdateFeed('https://example.org/feed', false);
      gate.complete(next);
      await done;
      expect(vm.availableUpdate, isNull);
      vm.setUpdateFeed('https://example.org/feed', true);
      await vm.checkUpdates(
        silent: true,
        fetch: (_) async => throw StateError('offline'),
      );
      expect(vm.showUpdateNotice, isFalse);
      await vm.checkUpdates(silent: true, fetch: (_) async => null);
      expect(vm.showUpdateNotice, isFalse);
    },
  );
  for (final size in const [Size(320, 600), Size(1120, 736), Size(1380, 840)]) {
    testWidgets(
      'Launch notice at $size keeps the paper still and defers or opens the download',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = size;
        addTearDown(t.view.resetDevicePixelRatio);
        addTearDown(t.view.resetPhysicalSize);
        final vm = NotebookViewModel(preferencesService: _Prefs());
        vm.setUpdateFeed('https://example.org/feed', true);
        await t.pumpWidget(TargetNoteApp(viewModel: vm));
        await t.pumpAndSettle();
        final board = find.byKey(vm.boundaryKeyForPage(vm.currentPage.id));
        final before = t.getRect(board);
        vm.setStatus('Recovered from backup. Save to restore.');
        await vm.checkUpdates(silent: true, fetch: (_) async => next);
        await t.pumpAndSettle();
        expect(vm.statusMessage, 'Recovered from backup. Save to restore.');
        expect(find.text('ဗားရှင်းအသစ် ရပါပြီ'), findsOneWidget);
        expect(t.getRect(board), before);
        await t.tap(find.text('Later'));
        await t.pumpAndSettle();
        expect(find.text('Later'), findsNothing);
        expect(vm.availableUpdate, next);
        expect(t.getRect(board), before);
        await vm.checkUpdates(silent: true, fetch: (_) async => next);
        await t.pumpAndSettle();
        await t.tap(find.text('Update'));
        await t.pumpAndSettle();
        expect(find.text('Download'), findsOneWidget);
        expect(find.text('Later'), findsNothing);
        await t.tap(find.text('Close'));
        await t.pumpAndSettle();
        expect(t.getRect(board), before);
        expect(t.takeException(), isNull);
      },
    );
  }
}
