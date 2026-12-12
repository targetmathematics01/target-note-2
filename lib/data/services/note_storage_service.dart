import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import '../../domain/models/note_models.dart';
import 'platform_file_service.dart';

@immutable
class NotebookSummary {
  const NotebookSummary({
    required this.id,
    required this.title,
    required this.updatedAtIso,
    required this.pageCount,
    required this.filePath,
    this.recovered = false,
    this.folderTag = 'General',
  });

  final String id;
  final String title;
  final String updatedAtIso;
  final int pageCount;
  final String filePath;
  final bool recovered;
  final String folderTag;
}

/// Persists notebooks as `.tmnotes` (UTF-8 JSON) in the app documents folder
/// (`Documents/TargetNoteV2/`), with atomic writes and a rolling `.bak` copy.
class NoteStorageService {
  NoteStorageService({Directory? overrideRoot}) : _overrideRoot = overrideRoot;

  static const String fileExtension = 'tmnotes';
  static const int formatVersion = 1;

  final Directory? _overrideRoot;
  Directory? _root;

  Future<Directory> rootDirectory() async {
    if (_root != null) {
      return _root!;
    }
    final Directory base =
        _overrideRoot ?? await PlatformFileService.resolveDocumentsDirectory();
    final Directory dir = Directory(p.join(base.path, 'TargetNoteV2'));
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    _root = dir;
    return dir;
  }

  static void _checkId(String id) {
    if (!RegExp(r'^[a-zA-Z0-9_-]{1,128}$').hasMatch(id)) {
      throw const FormatException('Invalid notebook identifier.');
    }
  }

  Future<String> _pathFor(String id) async {
    _checkId(id);
    return p.join((await rootDirectory()).path, '$id.$fileExtension');
  }

  Future<void> _queue = Future<void>.value();
  Future<T> _serial<T>(Future<T> Function() task) {
    final next = _queue.then((_) => task());
    _queue = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return next;
  }

  static Uint8List encode(NotebookDocument doc) {
    final Map<String, dynamic> wrapper = <String, dynamic>{
      'format': 'target-note',
      'version': formatVersion,
      'document': doc.toJson(),
    };
    return Uint8List.fromList(utf8.encode(jsonEncode(wrapper)));
  }

  static NotebookDocument decode(Uint8List bytes) {
    try {
      final raw = jsonDecode(utf8.decode(bytes));
      if (raw is! Map<String, dynamic> ||
          (raw.containsKey('format') && raw['format'] != 'target-note') ||
          (raw.containsKey('version') && raw['version'] != formatVersion)) {
        throw const FormatException('Unsupported notebook format or version.');
      }
      final doc = NotebookDocument.fromJson(
        (raw['document'] ?? raw) as Map<String, dynamic>,
      );
      _checkId(doc.id);
      final ids = <String>{};
      if (doc.pages.isEmpty) {
        throw const FormatException('Notebook has no pages.');
      }
      for (final pg in doc.pages) {
        final size = pg.pageSize;
        if (pg.id.isEmpty ||
            !ids.add(pg.id) ||
            !size.isFinite ||
            size.shortestSide < 100 ||
            size.longestSide > 100000 ||
            pg.tables.any(
              (t) =>
                  t.rows != t.cells.length ||
                  t.cells.any((r) => r.length != t.columns),
            )) {
          throw const FormatException('Invalid notebook page or table.');
        }
      }
      return doc;
    } on TypeError {
      throw const FormatException('Invalid notebook fields.');
    } on RangeError {
      throw const FormatException('Invalid notebook coordinates.');
    }
  }

  Future<bool> exists(String id) async {
    final path = await _pathFor(id);
    return File(path).existsSync() || File('$path.bak').existsSync();
  }

  final _damaged = <String>{};
  Future<String> save(NotebookDocument doc) => _serial(() => _write(doc));

  /// Check again inside the local write queue before applying a remote edit.
  Future<void> receive(
    NotebookDocument doc,
    bool Function(NotebookDocument?) accept,
  ) => _serial(() async {
    final current = await exists(doc.id) ? await load(doc.id) : null;
    if (!accept(current)) {
      throw StateError('Local edits pending. Sync will retry.');
    }
    await _write(doc, incoming: true);
  });

  Future<String> _write(NotebookDocument doc, {bool incoming = false}) async {
    final path = await _pathFor(doc.id);
    final target = File(path);
    final tmp = File('$path.tmp');
    final backup = File('$path.bak');
    final bytes = encode(doc);
    try {
      await tmp.writeAsBytes(bytes, flush: true);
      if (target.existsSync() && !_damaged.contains(path)) {
        final staging = await target.copy('$path.bak.next');
        await staging.rename(backup.path);
        final dir = Directory(p.join(target.parent.path, 'History', doc.id));
        await dir.create(recursive: true);
        final files = dir.listSync().whereType<File>().toList()
          ..sort((a, b) => b.path.compareTo(a.path));
        final now = DateTime.now();
        if (incoming ||
            files.isEmpty ||
            now.difference(files.first.statSync().modified).inMinutes >= 10) {
          final version = await backup.copy(
            p.join(dir.path, '${now.microsecondsSinceEpoch}.tmnotes'),
          );
          await version.setLastModified(now);
          for (final stale in files.skip(11)) {
            await stale.delete();
          }
        }
      }
      await tmp.rename(path);
      _damaged.remove(path);
      return path;
    } finally {
      if (tmp.existsSync()) await tmp.delete();
    }
  }

  Future<NotebookDocument> load(String id) async =>
      loadFromFile(await _pathFor(id));
  Future<NotebookDocument> loadFromFile(String path) async {
    try {
      final doc = decode(await File(path).readAsBytes());
      _damaged.remove(path);
      return doc;
    } catch (_) {
      final backup = File('$path.bak');
      if (!backup.existsSync()) rethrow;
      final doc = decode(await backup.readAsBytes());
      _damaged.add(path);
      return doc;
    }
  }

  Future<File> notebookFile(String id) async => File(await _pathFor(id));

  Future<List<NotebookSummary>> listNotebooks() => listExcept(const {});

  Future<List<NotebookSummary>> listExcept(Set<String> exclude) async {
    final dir = await rootDirectory();
    final paths = <String>{};
    await for (final f in dir.list(followLinks: false)) {
      if (f is! File) continue;
      if (f.path.endsWith('.tmnotes')) paths.add(f.path);
      if (f.path.endsWith('.tmnotes.bak')) {
        paths.add(f.path.substring(0, f.path.length - 4));
      }
    }
    final out = <NotebookSummary>[];
    for (final path in paths) {
      if (exclude.contains(p.basenameWithoutExtension(path))) continue;
      try {
        final doc = await loadFromFile(path);
        if (doc.id != p.basenameWithoutExtension(path)) continue;
        out.add(
          NotebookSummary(
            id: doc.id,
            title: doc.title,
            updatedAtIso: doc.updatedAtIso,
            pageCount: doc.pages.length,
            filePath: path,
            folderTag: doc.folderTag,
            recovered: _damaged.contains(path),
          ),
        );
      } catch (e) {
        debugPrint('Unreadable notebook: $e');
      }
    }
    out.sort((a, b) => b.updatedAtIso.compareTo(a.updatedAtIso));
    return out;
  }

  Future<List<File>> archives({String? id}) async {
    if (id != null) _checkId(id);
    final dir = Directory(
      p.join(
        (await rootDirectory()).path,
        id == null ? 'Trash' : 'History',
        id,
      ),
    );
    final files = dir.existsSync()
        ? dir
              .listSync(followLinks: false)
              .whereType<File>()
              .where((f) => f.path.endsWith('.tmnotes'))
              .toList()
        : <File>[];
    if (id != null) {
      final bak = File('${await _pathFor(id)}.bak');
      if (bak.existsSync()) files.add(bak);
    }
    files.sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
    return files;
  }

  Future<void> delete(String id) => _serial(() async {
    final path = await _pathFor(id);
    final dir = Directory(p.join((await rootDirectory()).path, 'Trash'));
    await dir.create(recursive: true);
    final dest = p.join(
      dir.path,
      '${DateTime.now().microsecondsSinceEpoch}_$id.tmnotes',
    );
    await File(
      dest,
    ).writeAsBytes(encode(await loadFromFile(path)), flush: true);
    for (final name in [path, '$path.bak']) {
      if (File(name).existsSync()) await File(name).delete();
    }
  });
}
