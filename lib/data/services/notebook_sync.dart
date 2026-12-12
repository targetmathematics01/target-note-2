import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../../domain/models/note_models.dart';
import 'note_storage_service.dart';
import 'sync_location.dart';

part 'notebook_merge.dart';

/// Frame dimensions are derived from the window. Two devices can show identical
/// content at different sizes without having authored competing edits.
String syncDigest(NotebookDocument doc) {
  final data = doc.toJson();
  for (final page in (data['pages'] as List).cast<Map<String, dynamic>>()) {
    if (page['edgeToEdge'] == true) page.remove('pageSize');
  }
  return sha256.convert(utf8.encode(jsonEncode(data))).toString();
}

bool newerNotebook(NotebookDocument a, NotebookDocument b) {
  final newer = DateTime.parse(
    a.updatedAtIso,
  ).compareTo(DateTime.parse(b.updatedAtIso));
  if (newer != 0) return newer > 0;
  // Ties must converge regardless of which device runs first.
  return syncDigest(a).compareTo(syncDigest(b)) > 0;
}

class NotebookSync extends ChangeNotifier {
  NotebookSync(this.storage, {required this.ready, required this.onReceived});
  final NoteStorageService storage;
  final bool Function() ready;
  final Future<void> Function(NotebookDocument doc) onReceived;
  final _baseline = <String, String>{};
  final _indices = <String, _PageIndex>{};
  final _cache = <String, ({String id, String remote, String local})>{};
  final _conflicts = <String, SyncConflict>{};
  Iterable<SyncConflict> get conflicts => _conflicts.values;
  ({SyncConflict conflict, Map<String, bool> choices})? _decision;
  DateTime? _verified;

  void _resetIndex() {
    _baseline.clear();
    _indices.clear();
    _cache.clear();
    _conflicts.clear();
    _decision = null;
    _verified = null;
  }

  void _remember(NotebookDocument doc, String hash) {
    if (_baseline[doc.id] != hash || !_indices.containsKey(doc.id)) {
      _indices[doc.id] = _PageIndex.of(doc);
    }
    _baseline[doc.id] = hash;
    _conflicts.remove(doc.id);
  }

  Future<void> resolve(SyncConflict review, Map<String, bool> choices) async {
    if (!enabled ||
        busy ||
        !ready() ||
        !review.pageIds.every(choices.containsKey)) {
      throw StateError('Finish edits and choose a version for every page.');
    }
    final current = _conflicts[review.local.id];
    if (current == null ||
        current.localHash != review.localHash ||
        current.remoteHash != review.remoteHash) {
      throw StateError('The notebook changed. Review the current pages.');
    }
    _decision = (conflict: review, choices: Map.of(choices));
    try {
      await check(force: true);
    } finally {
      _decision = null;
    }
  }

  SyncLocation? _location;
  SyncLocation? get location => _location;
  String? _single;
  String? get linkedId => _single;
  bool get enabled => _location != null;
  Timer? _debounce, _poll;
  bool _closed = false, _rerun = false;
  Future<void>? _flight;
  bool get busy => _flight != null;
  bool failed = false;
  String status = 'Off';
  DateTime? lastChecked;

  Future<File> get _state async {
    final root = await storage.rootDirectory();
    return File(p.join(root.path, 'auto-sync.json'));
  }

  Future<void> initialize() async {
    try {
      final f = await _state;
      if (!await f.exists()) return;
      final data = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      final location = SyncLocation.fromJson(
        data['location'] as Map<String, dynamic>,
      );
      _single = data['id'] as String?;
      if (!location.folder && _single == null) {
        throw const FormatException('Missing notebook.');
      }
      _baseline.addAll((data['baseline'] as Map).cast<String, String>());
      for (final e in (data['pages'] as Map<String, dynamic>? ?? {}).entries) {
        _indices[e.key] = _PageIndex.fromJson(e.value as Map<String, dynamic>);
      }
      if (_closed) return;
      _location = location;
      _start();
      schedule();
    } catch (_) {
      failed = true;
      status = 'Cannot read Auto Sync settings. Choose a location again.';
    }
  }

  Future<void> _saveState() async {
    final file = await _state;
    final next = File('${file.path}.tmp');
    await next.writeAsString(
      jsonEncode({
        'location': _location!.toJson(),
        'id': _single,
        'baseline': _baseline,
        'pages': _indices,
      }),
      flush: true,
    );
    await next.rename(file.path);
  }

  void _start() {
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 45), (_) {
      if (ready() && !busy && _debounce?.isActive != true) unawaited(check());
    });
  }

  Future<void> connect(
    SyncLocation target,
    SyncPick mode,
    String currentId,
  ) async {
    if (enabled || busy) {
      throw StateError('Disconnect the current location first.');
    }
    await target.verifyRoot(await storage.rootDirectory());
    String? id;
    if (!target.folder) {
      final data = await target.read(target.name);
      if (mode == SyncPick.open) {
        if (data == null || data.isEmpty) {
          throw const FormatException('Select a Target Note notebook.');
        }
        id = NoteStorageService.decode(data).id;
      } else {
        if (data != null && data.isNotEmpty) {
          throw StateError('Use Link existing for a file that already exists.');
        }
        id = currentId;
        final doc = await storage.load(id);
        await _publish(target, target.name, doc, data);
      }
    }
    _single = id;
    _resetIndex();
    _location = target;
    lastChecked = null;
    try {
      await _saveState();
    } catch (_) {
      _location = null;
      rethrow;
    }
    _start();
    await check();
  }

  Future<void> disconnect() async {
    final target = _location;
    if (target == null) return;
    _poll?.cancel();
    _debounce?.cancel();
    _location = null;
    _rerun = false;
    await _flight;
    final file = await _state;
    if (await file.exists()) await file.delete();
    _resetIndex();
    _single = null;
    lastChecked = null;
    status = 'Off';
    failed = false;
    try {
      await target.release();
    } catch (_) {
      status = 'Off. Check the remaining permission in Android settings.';
    }
    if (!_closed) notifyListeners();
  }

  void schedule([String? savedId]) {
    if (_closed ||
        !enabled ||
        (savedId != null && _single != null && savedId != _single)) {
      return;
    }
    if (savedId != null) _cache.removeWhere((_, entry) => entry.id == savedId);
    _debounce?.cancel();
    _debounce = Timer(
      const Duration(milliseconds: 1300),
      () => unawaited(check()),
    );
  }

  Future<void> flush() async {
    if (!enabled) return;
    if (_debounce?.isActive == true) await check();
    await _flight;
  }

  Future<void> check({bool force = false}) {
    if (!enabled || _closed) return Future.value();
    if (force ||
        _verified == null ||
        DateTime.now().difference(_verified!).inMinutes >= 10) {
      _cache.clear();
      _verified = DateTime.now();
    }
    if (busy) {
      _rerun = true;
      return _flight!;
    }
    _debounce?.cancel();
    final job = _run().whenComplete(() {
      _flight = null;
      if (_closed) return;
      if (_rerun) {
        _rerun = false;
        schedule();
      }
      notifyListeners();
    });
    _flight = job;
    notifyListeners();
    return job;
  }

  bool _live(SyncLocation target) => !_closed && _location == target;

  Future<void> _run() async {
    final target = _location!;
    try {
      if (!ready()) {
        status = 'Waiting for local edits to finish';
        _rerun = true;
        return;
      }
      await target.verifyRoot(await storage.rootDirectory());
      final files = await target.scan();
      final names = files.keys;
      _cache.removeWhere((key, _) => !files.containsKey(key));
      final seen = <String>{};
      final issues = <String>[];
      var sent = 0, received = 0;
      for (final name in names) {
        if (!_live(target)) return;
        try {
          final stamp = files[name];
          final last = _cache[name];
          if (last != null &&
              stamp == last.remote &&
              !_conflicts.containsKey(last.id) &&
              await SyncLocation.fileStamp(
                    await storage.notebookFile(last.id),
                  ) ==
                  last.local) {
            if (!seen.add(last.id)) {
              throw const FormatException('Duplicate notebook in folder.');
            }
            continue;
          }
          _cache.remove(name);
          final data = await target.read(name);
          if (data == null || data.isEmpty) {
            throw const FormatException('Notebook unavailable.');
          }
          final remote = NoteStorageService.decode(data);
          final id = remote.id;
          if (_single != null && id != _single) {
            throw const FormatException(
              'This link now points to a different notebook.',
            );
          }
          if (!seen.add(id)) {
            throw const FormatException(
              'Folder contains the same notebook twice.',
            );
          }
          final previous = _baseline[id];
          final localStamp = stamp == null
              ? null
              : await SyncLocation.fileStamp(await storage.notebookFile(id));
          final local = await storage.exists(id)
              ? await storage.load(id)
              : null;
          // A deliberately removed local notebook stays removed. Never mirror deletes.
          if (local == null && previous != null) {
            _conflicts.remove(id);
            continue;
          }
          final remoteHash = syncDigest(remote);
          final localHash = local == null ? null : syncDigest(local);
          if (localHash == remoteHash) {
            _remember(remote, remoteHash);
            if (stamp != null && localStamp != null) {
              _cache[name] = (id: id, remote: stamp, local: localStamp);
            }
            continue;
          }
          if (!_live(target)) return;
          if (!ready()) {
            _rerun = true;
            break;
          }
          NotebookDocument result;
          if (local == null || localHash == previous) {
            result = remote;
          } else if (remoteHash == previous) {
            result = local;
          } else {
            final decision = _decision;
            final matches =
                decision != null &&
                decision.conflict.local.id == id &&
                decision.conflict.localHash == localHash &&
                decision.conflict.remoteHash == remoteHash;
            final merged = _merge(
              local,
              remote,
              _indices[id],
              matches ? decision.choices : const {},
            );
            if (merged.result == null) {
              _conflicts[id] = SyncConflict._(
                local,
                remote,
                merged.pending,
                localHash!,
                remoteHash,
              );
              continue;
            }
            result = merged.result!;
          }
          final hash = identical(result, local)
              ? localHash!
              : identical(result, remote)
              ? remoteHash
              : syncDigest(result);
          if (hash != remoteHash) {
            // Compare against the exact bytes read above before publishing.
            await _publish(target, name, result, data);
            sent++;
          }
          if (hash != localHash) {
            await storage.receive(
              result,
              (current) =>
                  _live(target) &&
                  ready() &&
                  (current == null
                      ? local == null
                      : syncDigest(current) == localHash),
            );
            if (_live(target)) await onReceived(result);
            received++;
          }
          _remember(result, hash);
        } catch (e) {
          issues.add('$name • $e');
        }
      }
      // Do not create new files on an incomplete or unreadable listing.
      if (target.folder && issues.isEmpty && !_rerun && _live(target)) {
        for (final item in await storage.listExcept(seen)) {
          if (!_live(target)) return;
          if (seen.contains(item.id) || item.recovered) continue;
          if (_baseline.containsKey(item.id)) {
            issues.add('Missing in folder • ${item.title}');
            continue;
          }
          final local = await storage.load(item.id);
          await _publish(target, '${local.id}.tmnotes', local, null);
          _remember(local, syncDigest(local));
          sent++;
        }
      }
      if (!_live(target)) return;
      await _saveState();
      lastChecked = DateTime.now();
      failed = issues.isNotEmpty || _conflicts.isNotEmpty;
      status = _conflicts.isNotEmpty
          ? 'Review conflicting pages • ${_conflicts.length} notebook(s)'
          : failed
          ? 'Sync needs attention • ${issues.first}'
          : _rerun
          ? 'Waiting for local edits to finish'
          : sent + received == 0
          ? 'Up to date'
          : '$sent sent • $received received';
    } catch (e) {
      if (!_live(target)) return;
      failed = true;
      status = 'Auto Sync will retry • $e';
    }
  }

  Future<void> _publish(
    SyncLocation target,
    String name,
    NotebookDocument doc,
    Uint8List? old,
  ) async {
    final bytes = NoteStorageService.encode(doc);
    await target.write(
      name,
      bytes,
      old == null ? null : sha256.convert(old).toString(),
    );
    final saved = await target.read(name);
    if (saved == null || !listEquals(saved, bytes)) {
      throw StateError('Provider has not confirmed the save.');
    }
  }

  @override
  void dispose() {
    _closed = true;
    _poll?.cancel();
    _debounce?.cancel();
    super.dispose();
  }
}
