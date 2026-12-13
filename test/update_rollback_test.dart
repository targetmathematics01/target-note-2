import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:target_note_app/data/services/platform_file_service.dart';
import 'package:target_note_app/data/services/update_service.dart';

void main() {
  late Directory library;
  setUp(() {
    library = Directory.systemTemp.createTempSync('rollback-check');
    addTearDown(() => library.delete(recursive: true));
  });
  test('Rollback targets are pinned to previous verified installers', () {
    for (final platform in ['macos', 'windows']) {
      final prior = UpdateRollback.previous(platform);
      expect(prior.build, lessThan(UpdateService.build));
      expect(prior.url.host, 'github.com');
      expect(prior.url.path, contains('/releases/download/v${prior.version}/'));
      expect(prior.digest, matches(RegExp(r'^[a-f0-9]{64}$')));
    }
    expect(() => UpdateRollback.previous('android'), throwsUnsupportedError);
  });
  test(
    'Android checkpoint protects notebooks and refuses a modified recovery APK',
    () async {
      final doc = File('${library.path}/book.tmnotes')
        ..writeAsStringSync('sample');
      File('${library.path}/book.tmnotes.review').writeAsStringSync('pending');
      File('${library.path}/preferences.json').writeAsStringSync('{}');
      File('${library.path}/auto-sync.json').writeAsStringSync('private');
      final snapshot = await UpdateRollback.checkpoint(
        library,
        platform: 'android',
      );
      final files = Directory('${snapshot.path}/Notebooks');
      expect(files.listSync(), hasLength(3));
      doc.writeAsStringSync('changed');
      expect(File('${files.path}/book.tmnotes').readAsStringSync(), 'sample');
      await expectLater(
        UpdateRollback.stageAndroid(
          PickedFile(name: 'changed.apk', bytes: Uint8List(20)),
          library,
        ),
        throwsFormatException,
      );
      expect(
        File('${library.path}/Updates/Recovery-24.apk').existsSync(),
        false,
      );
    },
  );
  test(
    'A failed backup leaves the installed files untouched and no incomplete archive',
    () async {
      final fake = '${library.path}/unsupported/app';
      await expectLater(
        UpdateRollback.checkpoint(library, platform: 'macos', executable: fake),
        throwsStateError,
      );
      expect(Directory('${library.path}/Updates/Rollback').listSync(), isEmpty);
      expect(await UpdateRollback.latest(library), isNull);
    },
  );
  test(
    'Local macOS rollback survives an update and rejects a damaged archive',
    () async {
      final program =
          File('${library.path}/Sample.app/Contents/MacOS/TargetNote')
            ..createSync(recursive: true)
            ..writeAsStringSync('original');
      final saved = await UpdateRollback.checkpoint(
        library,
        platform: 'macos',
        executable: program.path,
      );
      expect(await UpdateRollback.latest(library), isNull);
      program.writeAsStringSync('upgraded');
      final next = UpdateService.build + 1;
      final zip = (await UpdateRollback.latest(library, before: next))!;
      expect(zip.parent.path, saved.path);
      final check = await Process.run('/usr/bin/unzip', [
        '-p',
        zip.path,
        'Sample.app/Contents/MacOS/TargetNote',
      ]);
      expect(check.stdout, 'original');
      await zip.writeAsString('corrupted');
      await expectLater(
        UpdateRollback.latest(library, before: next),
        throwsFormatException,
      );
    },
    skip: !Platform.isMacOS,
  );
}
