import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

enum SyncPick { create, open, folder }

/// A path selected by the desktop user, or an Android SAF document/tree grant.
/// For a single-file link the name passed to read/write cannot redirect it.
class SyncLocation {
  const SyncLocation(this.path, this.name, {required this.folder});
  final String path, name;
  final bool folder;
  static const _channel = MethodChannel('target_note/platform_files');
  static const providers = [
    'OneDrive',
    'iCloud Drive',
    'Google Drive',
    'Dropbox',
  ];

  static Future<String?> _startFolder(String choice) async {
    final env = Platform.environment;
    final home = env[Platform.isWindows ? 'USERPROFILE' : 'HOME'];
    if (home == null) return null;
    final candidates = <String>[
      if (choice == 'OneDrive') ...[
        if (env['OneDrive'] != null) env['OneDrive']!,
        if (env['OneDriveCommercial'] != null) env['OneDriveCommercial']!,
        p.join(home, 'OneDrive'),
      ],
      if (choice == 'iCloud Drive') ...[
        if (Platform.isMacOS)
          p.join(home, 'Library', 'Mobile Documents', 'com~apple~CloudDocs'),
        p.join(home, 'iCloudDrive'),
      ],
      if (choice == 'Dropbox') p.join(home, 'Dropbox'),
      if (choice == 'Google Drive') p.join(home, 'Google Drive'),
    ];
    if (Platform.isMacOS && providers.contains(choice)) {
      final cloud = Directory(p.join(home, 'Library', 'CloudStorage'));
      if (await cloud.exists()) {
        await for (final f in cloud.list(followLinks: false)) {
          if (p.basename(f.path).startsWith(choice.replaceAll(' ', ''))) {
            candidates.add(f.path);
          }
        }
      }
    }
    for (final path in candidates) {
      if (await Directory(path).exists()) return path;
    }
    return null;
  }

  static Future<SyncLocation?> pick(
    SyncPick mode,
    String title,
    String provider,
  ) async {
    final safe = title.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), '_').trim();
    final name = '${safe.isEmpty ? "Notebook" : safe}.tmnotes';
    final folder = mode == SyncPick.folder;
    final start = Platform.isAndroid ? null : await _startFolder(provider);
    if (Platform.isWindows) {
      const script = r'''
Add-Type -AssemblyName System.Windows.Forms
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
if ($env:TN_MODE -eq 'folder') {
  $dialog=New-Object System.Windows.Forms.FolderBrowserDialog
  $dialog.Description='Choose a dedicated folder for all Target Note notebooks'
  if($env:TN_ROOT){$dialog.SelectedPath=$env:TN_ROOT}
  if($dialog.ShowDialog() -eq 'OK'){ Write-Output $dialog.SelectedPath }
} else {
  if ($env:TN_MODE -eq 'create') {
    $dialog=New-Object System.Windows.Forms.SaveFileDialog
    $dialog.FileName=$env:TN_TITLE
  } else {
    $dialog=New-Object System.Windows.Forms.OpenFileDialog
  }
  if($env:TN_ROOT){$dialog.InitialDirectory=$env:TN_ROOT}
  $dialog.Filter='Target Note (*.tmnotes)|*.tmnotes'
  if($dialog.ShowDialog() -eq 'OK'){ Write-Output $dialog.FileName }
}
''';
      final r = await Process.run(
        'powershell',
        ['-NoProfile', '-STA', '-Command', script],
        stdoutEncoding: utf8,
        environment: {
          'TN_MODE': mode.name,
          'TN_TITLE': name,
          'TN_ROOT': start ?? '',
        },
      );
      if (r.exitCode != 0) {
        throw StateError('Unable to open the folder or file picker.');
      }
      final path = (r.stdout as String).trim();
      return path.isEmpty
          ? null
          : SyncLocation(path, p.basename(path), folder: folder);
    }
    final result = await _channel.invokeMapMethod<String, String>(
      'pickSyncLocation',
      {'mode': mode.name, 'name': name, 'start': ?start},
    );
    return result == null
        ? null
        : SyncLocation(result['path']!, result['name']!, folder: folder);
  }

  Map<String, Object> get _args => {'path': path, 'folder': folder};
  Map<String, Object> toJson() => {..._args, 'name': name};
  factory SyncLocation.fromJson(Map<String, dynamic> data) => SyncLocation(
    data['path'] as String,
    data['name'] as String,
    folder: data['folder'] as bool,
  );

  Future<void> verifyRoot(Directory library) async {
    if (Platform.isAndroid) {
      if (Uri.parse(path).scheme != 'content') {
        throw const FormatException('Invalid Android location.');
      }
      return;
    }
    final root = Directory(folder ? path : p.dirname(path));
    if (!await root.exists()) {
      throw const FileSystemException('Sync folder unavailable.');
    }
    final real = await root.resolveSymbolicLinks(),
        own = await library.resolveSymbolicLinks();
    if (p.equals(real, own) || p.isWithin(own, real)) {
      throw const FileSystemException(
        'Choose a separate sync folder outside the local library.',
      );
    }
    if (!folder && !path.toLowerCase().endsWith('.tmnotes')) {
      throw const FormatException('Choose a .tmnotes file.');
    }
  }

  Future<List<String>> files() async {
    if (!folder) return [name];
    if (Platform.isAndroid) {
      return (await _channel.invokeListMethod<String>('listSyncFiles', _args))!;
    }
    return Directory(path)
        .list(followLinks: false)
        .where((f) => f is File && f.path.toLowerCase().endsWith('.tmnotes'))
        .map((f) => p.basename(f.path))
        .toList();
  }

  /// Unknown timestamps deliberately force a read. A single linked file is
  /// always checked in full, including providers with coarse modification times.
  Future<Map<String, String?>> scan() async {
    if (!folder) return {name: null};
    if (Platform.isAndroid) {
      return (await _channel.invokeMapMethod<String, String?>(
        'statSyncFolder',
        _args,
      ))!;
    }
    return {for (final key in await files()) key: await fileStamp(_file(key))};
  }

  static Future<String?> fileStamp(File file) async {
    final s = await file.stat();
    if (s.type != FileSystemEntityType.file || s.size <= 0) return null;
    return '${s.modified.microsecondsSinceEpoch}:${s.changed.microsecondsSinceEpoch}:${s.size}';
  }

  File _file(String key) {
    if (!folder) return File(path);
    if (p.basename(key) != key ||
        (key != 'Target-Note-Tools.json' &&
            !key.toLowerCase().endsWith('.tmnotes'))) {
      throw const FormatException('Invalid sync file name.');
    }
    return File(p.join(path, key));
  }

  Future<Uint8List?> read(String key) async {
    if (Platform.isAndroid) {
      return _channel.invokeMethod<Uint8List>('readSyncFile', {
        ..._args,
        'name': key,
      });
    }
    final file = _file(key);
    final type = await FileSystemEntity.type(file.path, followLinks: false);
    if (type == FileSystemEntityType.notFound) return null;
    if (type != FileSystemEntityType.file) {
      throw const FileSystemException('Choose a regular notebook file.');
    }
    return file.readAsBytes();
  }

  Future<void> write(String key, Uint8List bytes, String? expected) async {
    if (Platform.isAndroid) {
      await _channel.invokeMethod<void>('writeSyncFile', {
        ..._args,
        'name': key,
        'bytes': bytes,
        'expected': ?expected,
      });
      return;
    }
    final file = _file(key);
    final tmp = File('${file.path}.${const Uuid().v4()}.tmp');
    try {
      await tmp.writeAsBytes(bytes, flush: true);
      final previous = await read(key);
      if ((previous == null ? null : sha256.convert(previous).toString()) !=
          expected) {
        throw StateError('File changed during sync. Retrying later.');
      }
      await tmp.rename(file.path);
    } finally {
      if (await tmp.exists()) await tmp.delete();
    }
  }

  Future<void> release() async {
    if (Platform.isAndroid) {
      await _channel.invokeMethod<void>('releaseSyncLocation', _args);
    }
  }
}
