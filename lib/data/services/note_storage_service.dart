import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data' show BytesBuilder;
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import '../../domain/models/note_models.dart';
import 'platform_file_service.dart';

part 'notebook_journal.dart';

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
  void Function(String id)? onCommitted;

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

  // Keep JSON traversal and UTF-8 allocation off the drawing isolate.
  static Future<Uint8List> encodeAsync(NotebookDocument doc) =>
      Isolate.run(() => encode(doc));

  static Future<NotebookDocument> decodeAsync(Uint8List bytes) =>
      bytes.length < 131072
      ? Future.value(decode(bytes))
      : Isolate.run(() => decode(bytes));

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
      _validate(doc);
      return doc;
    } on TypeError {
      throw const FormatException('Invalid notebook fields.');
    } on RangeError {
      throw const FormatException('Invalid notebook coordinates.');
    }
  }

  static void _validate(NotebookDocument doc) {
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
  }

  Future<bool> exists(String id) async {
    final path = await _pathFor(id);
    return File(path).existsSync() ||
        File('$path.bak').existsSync() ||
        await _candidate(File('$path.tmp'), id) != null;
  }

  // A full volume can still be read. Keep the sync guard in memory until
  // it can be persisted, always before repairing the primary file.
  final _pendingReview = <String>{};
  final _recoveredFrom = <String, String>{};
  String? recoverySource(String id) => _recoveredFrom[id];
  bool recoveryBlocked(String id) => _pendingReview.contains(id);

  Future<bool> needsReview(String id) async =>
      _pendingReview.contains(id) ||
      await File('${await _pathFor(id)}.review').exists();

  Future<void> _persistReview(String path, String id) async {
    final marker = File('$path.review');
    if (!await marker.exists()) await marker.writeAsString(id, flush: true);
    _pendingReview.remove(id);
  }

  Future<void> reviewed(String id) async {
    if (_recoveredFrom.containsKey(id) || _pendingReview.contains(id)) {
      throw StateError('Save the recovered notebook before resuming sync.');
    }
    final marker = File('${await _pathFor(id)}.review');
    if (await marker.exists()) await marker.delete();
  }

  final _liveEdits = <String, String>{};
  final _writing = <String>{};

  void recordEdit(NotebookDocument before, NotebookDocument next) {
    final root = _root;
    if (root == null || before.id != next.id) return;
    _checkId(next.id);
    final file = File(p.join(root.path, '${next.id}.tmnotes.journal'));
    _liveEdits[next.id] = next.updatedAtIso;
    _NotebookJournal.append(file, before, next);
  }

  void endEditing(String id) {
    // Disposal can run between a queued snapshot and its rename. Keep the
    // newer journal head visible to those writers until the queue drains.
    final tip = _liveEdits[id];
    if (tip == null) return;
    unawaited(
      _serial(() async {
        if (_liveEdits[id] == tip) _liveEdits.remove(id);
      }),
    );
  }

  void _commitJournal(String path, NotebookDocument doc) {
    final live = _liveEdits[doc.id];
    if (live != null && live != doc.updatedAtIso) return;
    _liveEdits.remove(doc.id);
    // Synchronous check + unlink so a new pointer-up cannot land in between.
    final file = File('$path.journal');
    try {
      if (file.existsSync()) file.deleteSync();
    } on FileSystemException {
      // Replay skips records already included in the committed revision.
    }
  }

  Future<void> archiveVersion(NotebookDocument doc) async {
    _checkId(doc.id);
    final dir = Directory(
      p.join((await rootDirectory()).path, 'History', doc.id),
    );
    await dir.create(recursive: true);
    await File(
      p.join(dir.path, '${DateTime.now().microsecondsSinceEpoch}.tmnotes'),
    ).writeAsBytes(await encodeAsync(doc), flush: true);
  }

  final _damaged = <String>{};
  Future<String> save(NotebookDocument doc) => _serial(() => _write(doc));

  /// Check again inside the local write queue before applying a remote edit.
  Future<void> receive(
    NotebookDocument doc,
    bool Function(NotebookDocument?) accept, {
    bool reviewedBackup = false,
  }) => _serial(() async {
    final current = await exists(doc.id) ? await load(doc.id) : null;
    if (!reviewedBackup && await needsReview(doc.id)) {
      throw StateError('Review the recovered notebook before syncing.');
    }
    if (!accept(current)) throw const LocalEditDuringReceive();
    // Encoding, flushing, and backing up may take several frames. Recheck
    // inside the same serialized write immediately before installing the file.
    await _write(doc, canCommit: () => accept(current));
  });

  Future<String> _write(
    NotebookDocument doc, {
    bool Function()? canCommit,
  }) async {
    final incoming = canCommit != null;
    final path = await _pathFor(doc.id);
    final target = File(path);
    final backup = File('$path.bak');
    final bytes = await encodeAsync(doc);
    if (_pendingReview.contains(doc.id)) await _persistReview(path, doc.id);
    // A surviving staging file may be the only complete copy. A failed
    // retry must never truncate it, even when the disk fills mid-write.
    final staged = File('$path.tmp');
    final retry = staged.existsSync();
    final tmp = retry ? File('$path.retry') : staged;
    _writing.add(path);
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
      if (canCommit == null) {
        await tmp.rename(path);
      } else {
        // No event-loop gap between authorization and the atomic local rename.
        // All bulk operations, including the flush, have already completed.
        if (!canCommit()) throw const LocalEditDuringReceive();
        tmp.renameSync(path);
      }
      _damaged.remove(path);
      _recoveredFrom.remove(doc.id);
      _commitJournal(path, doc);
      onCommitted?.call(doc.id);
      if (retry && staged.existsSync()) await staged.delete();
      return path;
    } finally {
      _writing.remove(path);
      if (tmp.existsSync()) await tmp.delete();
    }
  }

  Future<NotebookDocument> load(String id) async =>
      loadFromFile(await _pathFor(id));
  static Future<NotebookDocument?> _candidate(File file, String id) async {
    if (FileSystemEntity.typeSync(file.path, followLinks: false) !=
        FileSystemEntityType.file) {
      return null;
    }
    try {
      final doc = await decodeAsync(await file.readAsBytes());
      return doc.id == id ? doc : null;
    } on Object {
      // A torn, unreadable or unsupported copy must not hide other versions.
      return null;
    }
  }

  Future<NotebookDocument> loadFromFile(String path) async {
    if (_root == null && _overrideRoot != null) await rootDirectory();
    if (_root == null || p.dirname(path) != _root!.path) {
      // Explicit imports and History previews are independent of local recovery.
      try {
        return await decodeAsync(await File(path).readAsBytes());
      } catch (_) {
        final backup = File('$path.bak');
        if (!backup.existsSync()) rethrow;
        return decodeAsync(await backup.readAsBytes());
      }
    }
    final id = p.basenameWithoutExtension(path);
    _checkId(id);
    final primary = await _candidate(File(path), id);
    var best = primary;
    String? source;
    if (best == null) {
      best = await _candidate(File('$path.bak'), id);
      if (best != null) source = 'backup';
    }

    // An active save (including a sync receive awaiting its final authorization)
    // owns its staging file. Only consider orphaned files after an interruption.
    final staged = File('$path.tmp');
    final temp = _writing.contains(path) ? null : await _candidate(staged, id);
    if (temp != null && !_writing.contains(path)) {
      final stagedAt = DateTime.tryParse(temp.updatedAtIso);
      final savedAt = best == null
          ? null
          : DateTime.tryParse(best.updatedAtIso);
      if (best == null ||
          (stagedAt != null &&
              (savedAt == null || stagedAt.isAfter(savedAt)))) {
        best = temp;
        source = 'interrupted save';
      }
    }
    if (best == null) {
      for (final entry in await archives(id: id)) {
        if (!entry.path.endsWith('.tmnotes')) continue;
        best = await _candidate(entry, id);
        if (best != null) {
          source = 'History';
          break;
        }
      }
    }
    if (best == null) {
      throw const FormatException(
        'No readable notebook, backup or History entry.',
      );
    }

    final journal = File('$path.journal');
    if (!_liveEdits.containsKey(id) && journal.existsSync()) {
      final bytes = await journal.readAsBytes();
      final replayed = await _NotebookJournal.replay(best, bytes);
      if (replayed.updatedAtIso != best.updatedAtIso) {
        best = replayed;
        source = 'recent edits';
      } else if (primary != null && identical(best, temp)) {
        // A rejected cloud receive can leave a newer timestamp in staging.
        // Local ink was based on the old primary, never on the cloud version.
        final local = await _NotebookJournal.replay(primary, bytes);
        if (local.updatedAtIso != primary.updatedAtIso) {
          best = local;
          source = 'recent edits';
        }
      }
    }
    if (primary == null) {
      _damaged.add(path);
    } else {
      _damaged.remove(path);
    }
    if (source != null) {
      _recoveredFrom[id] = source;
      _pendingReview.add(id);
      try {
        await _persistReview(path, id);
      } on FileSystemException {
        // Keep the recovered pages visible. Retry persists the guard first.
      }
    }
    return best;
  }

  Future<File> notebookFile(String id) async => File(await _pathFor(id));

  Future<List<NotebookSummary>> listNotebooks() => listExcept(const {});

  Future<List<NotebookSummary>> listExcept(
    Set<String> exclude, {
    List<String>? unreadable,
  }) async {
    final dir = await rootDirectory();
    final paths = <String>{};
    await for (final f in dir.list(followLinks: false)) {
      if (f is! File) continue;
      if (f.path.endsWith('.tmnotes')) paths.add(f.path);
      if (f.path.endsWith('.tmnotes.bak') || f.path.endsWith('.tmnotes.tmp')) {
        paths.add(f.path.substring(0, f.path.length - 4));
      }
    }
    final out = <NotebookSummary>[];
    for (final path in paths) {
      if (exclude.contains(p.basenameWithoutExtension(path))) continue;
      try {
        final doc = await loadFromFile(path);
        if (doc.id != p.basenameWithoutExtension(path)) {
          throw const FormatException('Unexpected notebook identity.');
        }
        out.add(
          NotebookSummary(
            id: doc.id,
            title: doc.title,
            updatedAtIso: doc.updatedAtIso,
            pageCount: doc.pages.length,
            filePath: path,
            folderTag: doc.folderTag,
            recovered: await needsReview(doc.id),
          ),
        );
      } catch (e) {
        unreadable?.add(p.basename(path));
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
      final path = await _pathFor(id);
      final staged = File('$path.tmp');
      if (!_writing.contains(path) && await _candidate(staged, id) != null) {
        files.add(staged);
      }
    }
    // Multiple saves can land in one filesystem timestamp tick. History
    // names include microseconds so recovery still prefers the last version.
    files.sort((a, b) {
      final byTime = b.lastModifiedSync().compareTo(a.lastModifiedSync());
      return byTime != 0 ? byTime : b.path.compareTo(a.path);
    });
    return files;
  }

  /// A restore cannot overwrite an existing document, even if sync
  /// recreated it between displaying the bin and accepting the restore.
  Future<NotebookDocument> restoreDeleted(File entry, String copyId) => _serial(
    () async {
      final trash = Directory(p.join((await rootDirectory()).path, 'Trash'));
      if (!p.equals(entry.parent.absolute.path, trash.absolute.path) ||
          !entry.path.endsWith('.tmnotes') ||
          await FileSystemEntity.type(entry.path, followLinks: false) !=
              FileSystemEntityType.file) {
        throw const FormatException('Invalid Recycle Bin item.');
      }
      final original = await decodeAsync(await entry.readAsBytes());
      final duplicate = await exists(original.id);
      if (duplicate && await exists(copyId)) {
        throw StateError('Notebook already exists.');
      }
      final doc = duplicate
          ? original.copyWith(id: copyId, title: '${original.title} (Restored)')
          : original;
      // Reusing a deleted ID may reconnect an old archive to a newer
      // notebook, even after disconnecting and linking again on this device.
      if (!duplicate) {
        await File(
          '${await _pathFor(doc.id)}.review',
        ).writeAsString(doc.id, flush: true);
      }
      final expected = await encodeAsync(doc);
      final written = await _write(doc);
      if (!listEquals(expected, await File(written).readAsBytes())) {
        throw StateError(
          'Restore could not be verified. Recycle Bin item retained.',
        );
      }
      await entry.delete();
      final marker = File('${entry.path}.review');
      if (await marker.exists()) await marker.delete();
      return doc;
    },
  );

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
    ).writeAsBytes(await encodeAsync(await loadFromFile(path)), flush: true);
    if (await needsReview(id)) {
      await File('$dest.review').writeAsString(id, flush: true);
    }
    _liveEdits.remove(id);
    _pendingReview.remove(id);
    _recoveredFrom.remove(id);
    _damaged.remove(path);
    for (final name in [
      '$path.journal',
      '$path.tmp',
      '$path.retry',
      path,
      '$path.bak',
      '$path.review',
    ]) {
      if (File(name).existsSync()) await File(name).delete();
    }
  });
}

class LocalEditDuringReceive implements Exception {
  const LocalEditDuringReceive();
  @override
  String toString() => 'Local edits pending. Sync will retry.';
}
