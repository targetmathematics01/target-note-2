import 'dart:async';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'note_storage_service.dart';

/// Rotates two verified snapshots outside the app's private directory.
/// Never reads the editor while a stroke is in progress.
class LocalProtection extends ChangeNotifier {
  LocalProtection(this.storage, this.library);
  final NoteStorageService storage;
  final Directory library;
  static const _channel = MethodChannel('target_note/platform_files');
  Directory get destination =>
      Directory(p.join(library.parent.path, 'Target Note Backups'));
  String get displayPath =>
      Platform.isAndroid ? 'Downloads/Target Note Backups' : destination.path;
  File get _off => File(p.join(library.path, 'backups-disabled'));
  bool get enabled => !_off.existsSync();
  final _pending = <String>{};
  final _failures = <String>{};
  Timer? _timer;
  Future<void>? _active;
  bool get busy => _active != null;
  bool _disposed = false;
  DateTime? lastSuccess;
  String? error;
  void _changed() {
    if (!_disposed) notifyListeners();
  }

  Future<void> setEnabled(bool value) async {
    if (value) {
      if (await _off.exists()) await _off.delete();
      await all();
    } else {
      await _off.writeAsString('off', flush: true);
      _timer?.cancel();
      _pending.clear();
      await _active;
    }
    _changed();
  }

  void schedule(String id) {
    if (_disposed || !enabled) return;
    _pending.add(id);
    _timer ??= Timer(const Duration(seconds: 8), () {
      _timer = null;
      unawaited(flush());
    });
  }

  Future<void> all() async {
    if (!enabled) return;
    try {
      final bad = <String>[];
      final books = await storage.listExcept({}, unreadable: bad);
      _failures.clear();
      _failures.addAll(bad);
      for (final book in books) {
        if (!book.recovered) _pending.add(book.id);
      }
      await flush();
    } catch (e) {
      error = 'Unable to scan notebooks. Check storage.';
      _changed();
    }
  }

  Future<void> flush() async {
    _timer?.cancel();
    _timer = null;
    while (_active != null) {
      await _active;
    }
    if (!enabled || _disposed) return;
    final ids = _pending.toList();
    _pending.clear();
    _active = _copyAll(ids);
    _changed();
    try {
      await _active;
    } finally {
      _active = null;
      _changed();
    }
  }

  Future<void> _copyAll(List<String> ids) async {
    for (final id in ids) {
      if (!enabled || _disposed) break;
      try {
        if (await storage.needsReview(id)) continue;
        final file = await storage.notebookFile(id);
        if (!await file.exists()) continue;
        // Verify the source first. Never rotate corrupt data into a good slot.
        final data = await file.readAsBytes();
        if ((await NoteStorageService.decodeAsync(data)).id != id) {
          throw const FormatException();
        }
        final hash = await compute(_digest, data);
        if (Platform.isAndroid) {
          await _channel.invokeMethod<void>('backupNotebook', {
            'id': id,
            'hash': hash,
          });
        } else {
          await _desktop(id, data, hash);
        }
        lastSuccess = DateTime.now();
        _failures.remove(id);
      } catch (_) {
        _failures.add(id);
      }
    }
    error = _failures.isEmpty
        ? null
        : 'Backup incomplete for ${_failures.length} notebook(s). Check available storage, then retry.';
  }

  static String _digest(Uint8List data) => sha256.convert(data).toString();
  Future<void> _desktop(String id, Uint8List data, String hash) async {
    await destination.create(recursive: true);
    final files = [
      for (final slot in ['A', 'B'])
        File(p.join(destination.path, '$id-$slot.tmnotes')),
    ];
    if (files.any((f) => FileSystemEntity.isLinkSync(f.path))) {
      throw const FileSystemException('Invalid backup destination');
    }
    files.sort(
      (a, b) => b.statSync().modified.compareTo(a.statSync().modified),
    );
    if (await files.first.exists() &&
        (await sha256.bind(files.first.openRead()).first).toString() == hash) {
      return;
    }
    final tmp = await destination.createTemp('.saving-');
    try {
      final file = await File(
        p.join(tmp.path, 'backup'),
      ).writeAsBytes(data, flush: true);
      if ((await sha256.bind(file.openRead()).first).toString() != hash) {
        throw const FileSystemException('Verification failed');
      }
      await file.rename(files.last.path);
    } finally {
      if (await tmp.exists()) await tmp.delete(recursive: true);
    }
  }

  Future<Map<String, int>> usage() async {
    final sizes = <String, int>{
      'Notebooks': 0,
      'History & recovery': 0,
      'Lessons': 0,
      'Recycle Bin': 0,
      'Updates': 0,
      'Other': 0,
    };
    await for (final e in library.list(recursive: true, followLinks: false)) {
      if (e is! File) continue;
      final first = p.split(p.relative(e.path, from: library.path)).first;
      final cat = switch (first) {
        'Trash' => 'Recycle Bin',
        'History' => 'History & recovery',
        'Lessons' => 'Lessons',
        'Updates' => 'Updates',
        _ =>
          first.endsWith('.tmnotes')
              ? 'Notebooks'
              : first.endsWith('.bak') || first.endsWith('.journal')
              ? 'History & recovery'
              : 'Other',
      };
      try {
        sizes[cat] = sizes[cat]! + await e.length();
      } on FileSystemException {
        continue;
      }
    }
    if (Platform.isAndroid) {
      sizes['Device backups'] =
          await _channel.invokeMethod<int>('backupUsage') ?? 0;
    } else {
      int size = 0;
      if (await destination.exists()) {
        await for (final f in destination.list(followLinks: false)) {
          if (f is File && f.path.endsWith('.tmnotes')) {
            size += await f.length();
          }
        }
      }
      sizes['Device backups'] = size;
    }
    return sizes;
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}

/// Keep local diagnostics free of notebook bodies, paths and exception messages.
class CrashReports {
  static Directory? root;
  static void install(Directory directory) {
    root = directory;
    final show = FlutterError.onError;
    FlutterError.onError = (details) {
      record(details.exception, details.stack);
      show?.call(details);
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      record(error, stack);
      return true;
    };
  }

  static void record(Object error, StackTrace? stack) {
    try {
      if (root == null) return;
      final file = File(p.join(root!.path, 'events.log'));
      final frames = stack
          .toString()
          .split('\n')
          .where((l) => l.contains('package:target_note_app/'))
          .take(8)
          .map(
            (l) =>
                RegExp(
                  r'package:target_note_app/[A-Za-z0-9_./:-]+',
                ).firstMatch(l)?.group(0) ??
                '',
          )
          .join(' ');
      final row =
          '${DateTime.now().toUtc().toIso8601String()} ${error.runtimeType} $frames\n';
      file.writeAsStringSync(
        row,
        mode: file.existsSync() && file.lengthSync() > 65536
            ? FileMode.write
            : FileMode.append,
        flush: true,
      );
    } catch (_) {}
  }

  static Future<String> read(Directory dir) async {
    final text = StringBuffer();
    for (final name in ['events.log', 'android-events.log']) {
      final file = File(p.join(dir.path, name));
      if (await file.exists()) text.writeln(await file.readAsString());
    }
    return text.toString().trim();
  }
}
