part of 'notebook_sync.dart';

String pageFingerprint(NotePage page) {
  final data = page.toJson();
  if (page.edgeToEdge) data.remove('pageSize');
  return sha256.convert(utf8.encode(jsonEncode(data))).toString();
}

/// Only fingerprints and ordering are persisted, never a second notebook.
class _PageIndex {
  _PageIndex(this.title, this.folder, this.pages);
  final String title, folder;
  final Map<String, String> pages;

  factory _PageIndex.of(NotebookDocument doc) {
    return _PageIndex(doc.title, doc.folderTag, {
      for (final page in doc.pages) page.id: pageFingerprint(page),
    });
  }

  Map<String, Object> toJson() => {
    'title': title,
    'folder': folder,
    'pages': pages,
  };
  factory _PageIndex.fromJson(Map<String, dynamic> json) => _PageIndex(
    json['title'] as String,
    json['folder'] as String,
    (json['pages'] as Map).cast<String, String>(),
  );
}

class SyncConflict {
  const SyncConflict._(
    this.local,
    this._remote,
    this.pageIds,
    this.localHash,
    this.remoteHash, {
    this.recovery = false,
  });
  final bool recovery;
  final NotebookDocument local;
  final NotebookDocument? _remote;
  bool get missingRemote => _remote == null;
  NotebookDocument get remote => _remote!;
  final List<String> pageIds;
  final String localHash, remoteHash;
}

/// Page identifiers are stable across reordering. A null side represents
/// a deletion. Concurrent additions with distinct IDs both survive.
({NotebookDocument? result, List<String> pending}) _merge(
  NotebookDocument local,
  NotebookDocument remote,
  _PageIndex? base,
  Map<String, bool> useRemote,
) {
  final here = _PageIndex.of(local), there = _PageIndex.of(remote);
  final a = {for (final p in local.pages) p.id: p};
  final b = {for (final p in remote.pages) p.id: p};
  final preferred = newerNotebook(remote, local);
  String field(String x, String y, String? old) => x == old
      ? y
      : y == old
      ? x
      : preferred
      ? y
      : x;
  final pending = <String>[];
  final merged = <String, NotePage>{};
  for (final id in {...a.keys, ...b.keys}) {
    final x = here.pages[id], y = there.pages[id], old = base?.pages[id];
    NotePage? chosen;
    if (useRemote.containsKey(id)) {
      chosen = useRemote[id]! ? b[id] : a[id];
    } else if (x == y) {
      chosen = a[id];
    } else if (base != null && x == old) {
      chosen = b[id];
    } else if (base != null && y == old) {
      chosen = a[id];
    } else {
      pending.add(id);
    }
    if (chosen != null) merged[id] = chosen;
  }
  if (pending.isNotEmpty) return (result: null, pending: pending);
  if (merged.isEmpty) {
    // Independent deletions can otherwise produce an invalid empty document.
    if (useRemote.isNotEmpty) throw StateError('Keep at least one page.');
    return (result: null, pending: [...a.keys, ...b.keys]);
  }
  final shared =
      base?.pages.keys
          .where((id) => a.containsKey(id) && b.containsKey(id))
          .toList() ??
      [];
  final sharedIds = shared.toSet();
  bool reordered(Map<String, NotePage> pages) =>
      !listEquals(shared, pages.keys.where(sharedIds.contains).toList());
  final favorRemote = reordered(a) == reordered(b) ? preferred : reordered(b);
  final order = (favorRemote ? b : a).keys.where(merged.containsKey).toList();
  String? last;
  for (final id in (favorRemote ? a : b).keys) {
    if (!merged.containsKey(id)) continue;
    if (!order.contains(id)) {
      order.insert(last == null ? 0 : order.indexOf(last) + 1, id);
    }
    last = id;
  }
  final doc = (preferred ? remote : local).copyWith(
    title: field(local.title, remote.title, base?.title),
    folderTag: field(local.folderTag, remote.folderTag, base?.folder),
    pages: [for (final id in order) merged[id]!],
  );
  return (result: doc, pending: <String>[]);
}
