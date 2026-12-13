part of 'update_service.dart';

/// A previous release is an explicit user action, never selected by the
/// forward-only update feed. Keep trusted digests independent of that feed.
class UpdateRollback {
  static const _base =
      'https://github.com/targetmathematics01/target-note-2-downloads/releases/download/v2.1.11';
  static ReleaseInfo previous(String platform) {
    final (asset, digest) = switch (platform) {
      'macos' => (
        'arm64.dmg',
        '4f960af388360b97e63f614307e7744297a757ea245e9633c8aa0e02b699d850',
      ),
      'windows' => (
        'Windows-x64.zip',
        'cb901188226e4bdb63c7a9a129172d2b0b50d2de020dd33541b3a9a18a2df52e',
      ),
      _ => throw UnsupportedError('Use a signed recovery APK on Android.'),
    };
    return ReleaseInfo(
      '2.1.11',
      16,
      Uri.parse('$_base/Target-Note-2.1.11-16-$asset'),
      digest,
      'Previous release',
    );
  }

  static const recoveryDigest = String.fromEnvironment(
    'TARGET_NOTE_RECOVERY_SHA256',
    defaultValue:
        'b0c0c270afe2beb83a0e63b9985a60bde480dc99ef992019fd925731730ba447',
  );

  static Future<File> stageAndroid(PickedFile apk, Directory library) async {
    if (apk.extension != 'apk' ||
        sha256.convert(apk.bytes).toString() != recoveryDigest) {
      throw const FormatException(
        'Choose the verified Target Note 2.1.11 recovery APK (build 24).',
      );
    }
    final updates = await Directory(
      p.join(library.path, 'Updates'),
    ).create(recursive: true);
    final file = File(p.join(updates.path, 'Recovery-24.apk'));
    final tmp = await File(
      '${file.path}.part',
    ).writeAsBytes(apk.bytes, flush: true);
    return tmp.rename(file.path);
  }

  static Future<String> _digest(File file) async =>
      (await sha256.bind(file.openRead()).first).toString();

  // Keep the installer and the preserved app in separate locations. Even if
  // the upgraded process will not launch, the user can extract this archive.
  static Future<Directory> checkpoint(
    Directory library, {
    String? executable,
    String? platform,
    int build = UpdateService.build,
  }) async {
    final os = platform ?? Platform.operatingSystem;
    final root = await Directory(
      p.join(library.path, 'Updates', 'Rollback'),
    ).create(recursive: true);
    final staging = await root.createTemp('.saving-');
    try {
      final docs = await Directory(p.join(staging.path, 'Notebooks')).create();
      await for (final entry in library.list(followLinks: false)) {
        final name = p.basename(entry.path);
        if (entry is! File ||
            !(name.endsWith('.tmnotes') ||
                name.endsWith('.tmnotes.bak') ||
                name.endsWith('.tmnotes.review') ||
                name.endsWith('.tmnotes.journal') ||
                name.endsWith('.tmnotes.tmp') ||
                name == 'preferences.json')) {
          continue;
        }
        final copy = await entry.copy(p.join(docs.path, name));
        if (await _digest(copy) != await _digest(entry)) {
          throw StateError('Notebook changed. Retry after saving.');
        }
      }
      if (os == 'macos' || os == 'windows') {
        final program = File(executable ?? Platform.resolvedExecutable);
        final app = program.parent.parent.parent;
        final archive = File(p.join(staging.path, 'Target-Note-$build.zip'));
        if (os == 'macos' && !app.path.endsWith('.app')) {
          throw StateError('App bundle not found.');
        }
        if (os == 'windows' &&
            !await File(
              p.join(program.parent.path, 'data', 'app.so'),
            ).exists()) {
          throw StateError('Incomplete Windows installation.');
        }
        final result = os == 'macos'
            ? await Process.run('/usr/bin/ditto', [
                '-c',
                '-k',
                '--keepParent',
                app.path,
                archive.path,
              ])
            : await Process.run(
                p.join(
                  Platform.environment['SystemRoot'] ?? r'C:\Windows',
                  'System32',
                  'tar.exe',
                ),
                [
                  '-a',
                  '-cf',
                  archive.path,
                  '-C',
                  program.parent.path,
                  p.basename(program.path),
                  'flutter_windows.dll',
                  'data',
                  if (await Directory(
                    p.join(program.parent.path, 'PageOCRRuntime'),
                  ).exists())
                    'PageOCRRuntime',
                  for (final item in [
                    'licenses',
                    'LICENSE',
                    'GUIDE-MM.md',
                    'THIRD_PARTY_NOTICES.md',
                    'MODEL-TERMS.md',
                  ])
                    if (FileSystemEntity.typeSync(
                          p.join(program.parent.path, item),
                        ) !=
                        FileSystemEntityType.notFound)
                      item,
                ],
              );
        if (result.exitCode != 0 ||
            !await archive.exists() ||
            await archive.length() == 0) {
          throw StateError(
            'Could not back up the app. Check free space before updating.',
          );
        }
        await File(
          '${archive.path}.sha256',
        ).writeAsString(await _digest(archive), flush: true);
      }
      return await staging.rename(
        p.join(root.path, '$build-${DateTime.now().microsecondsSinceEpoch}'),
      );
    } catch (_) {
      if (await staging.exists()) await staging.delete(recursive: true);
      rethrow;
    }
  }

  static Future<File?> latest(
    Directory library, {
    int before = UpdateService.build,
  }) async {
    final root = Directory(p.join(library.path, 'Updates', 'Rollback'));
    if (!await root.exists()) return null;
    final entries = await root
        .list(followLinks: false)
        .where((f) => f is Directory)
        .toList();
    entries.sort(
      (a, b) => p
          .basename(b.path)
          .split('-')
          .last
          .compareTo(p.basename(a.path).split('-').last),
    );
    for (final entry in entries) {
      final name = p.basename(entry.path);
      if (!RegExp(r'^\d+-\d+$').hasMatch(name)) continue;
      final build = int.tryParse(name.split('-').first);
      if (build == null || build >= before) continue;
      final file = File(p.join(entry.path, 'Target-Note-$build.zip'));
      final checksum = File('${file.path}.sha256');
      if (!await file.exists() || !await checksum.exists()) continue;
      if (await _digest(file) != await checksum.readAsString()) {
        throw const FormatException('Backup has changed. Rollback stopped.');
      }
      return file;
    }
    return null;
  }
}
