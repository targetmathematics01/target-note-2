part of 'notebook_sync.dart';

// The same folder can be used for notebooks and settings. A single-file
// grant does not imply access to adjacent files, so ask for a folder then.
extension ToolSettingsSync on NotebookSync {
  static const filename = 'Target-Note-Tools.json';
  static const _fields = ['toolbarTools', 'favoritePens', 'savedColors'];

  Future<void> setToolSync(SyncLocation? folder) async {
    if (!enabled || busy || readTools == null || applyTools == null) {
      throw StateError('Connect Auto Sync and finish syncing first.');
    }
    if (folder != null) {
      if (!folder.folder) throw ArgumentError('Choose a folder.');
      await folder.verifyRoot(await storage.rootDirectory());
    }
    final previous = _toolFolder;
    _toolFolder = folder;
    _toolConflict = null;
    _toolBase.clear();
    await _saveState();
    if (previous != null &&
        previous.path != location?.path &&
        previous.path != folder?.path) {
      await previous.release();
    }
    await check(force: true);
  }

  Future<void> resolveToolConflict({required bool useCloud}) async {
    final pending = _toolConflict;
    if (pending == null || !enabled || busy || !ready()) {
      throw StateError('Check sync again.');
    }
    _toolDecision = (choice: useCloud, expected: pending);
    try {
      await check(force: true);
    } finally {
      _toolDecision = null;
    }
  }

  static String _hash(Object? item) =>
      sha256.convert(utf8.encode(jsonEncode(item))).toString();

  static Map<String, dynamic> _validated(Map<String, dynamic> raw) {
    final colors = raw['savedColors'],
        toolbar = raw['toolbarTools'],
        pens = raw['favoritePens'];
    bool color(Object? c) => c is int && c >= 0xff000000 && c <= 0xffffffff;
    if (colors is! List ||
        colors.length > 12 ||
        !colors.every(color) ||
        toolbar is! List ||
        toolbar.length > 64 ||
        !toolbar.every((v) => v is String && v.length <= 64) ||
        pens is! List ||
        pens.length < 4 ||
        pens.length > 12) {
      throw const FormatException('Invalid tool settings.');
    }
    final safePens = <Map<String, dynamic>>[];
    for (final p in pens) {
      if (p is! Map<String, dynamic> ||
          p['label'] is! String ||
          (p['label'] as String).length > 128 ||
          !color(p['color']) ||
          !StrokeWeightPreset.values.any((w) => w.name == p['weight']) ||
          !PenTipStyle.values.any((tip) => tip.name == p['tip'])) {
        throw const FormatException('Invalid pen preset.');
      }
      safePens.add(PenFavoritePreset.fromJson(p).toJson());
    }
    return {
      'toolbarTools': toolbar,
      'favoritePens': safePens,
      'savedColors': colors,
    };
  }

  Future<void> _syncToolSettings(
    SyncLocation target, {
    bool? choice,
    ({String local, String remote})? expected,
  }) async {
    final folder = _toolFolder!;
    await folder.verifyRoot(await storage.rootDirectory());
    final bytes = await folder.read(filename);
    final local = _validated(readTools!());
    final merged = Map<String, dynamic>.of(local);
    final old = bytes == null ? null : sha256.convert(bytes).toString();
    if (expected != null &&
        (old != expected.remote || _hash(local) != expected.local)) {
      _toolConflict = null;
      throw StateError('Settings changed. Sync again before choosing.');
    }
    if (bytes != null) {
      if (bytes.length > 65536) {
        throw const FormatException('Oversized settings file.');
      }
      final raw = jsonDecode(utf8.decode(bytes));
      if (raw is! Map<String, dynamic> ||
          raw['format'] != 'target-note-tools-v1') {
        throw const FormatException('Unknown tool settings file.');
      }
      final cloud = _validated(raw);
      for (final field in _fields) {
        final a = _hash(local[field]),
            b = _hash(cloud[field]),
            base = _toolBase[field];
        if (a == b || b == base) continue;
        if (base == null || a == base || choice == true) {
          merged[field] = cloud[field];
        } else if (choice == null) {
          _toolConflict = (local: _hash(local), remote: old!);
          return;
        }
      }
    } else if (_toolBase.isNotEmpty) {
      throw StateError(
        'Settings file unavailable. Reconnect tool sync to create it.',
      );
    }
    if (!_live(target) || !ready() || folder != _toolFolder) return;
    final data = utf8.encode(
      jsonEncode({'format': 'target-note-tools-v1', ...merged}),
    );
    final changed = _fields.any((key) => _hash(merged[key]) != _toolBase[key]);
    // Include retries where the in-memory settings already match the remote
    // copy, but local persistence failed on the preceding attempt.
    if (changed && _hash(merged) == _hash(local)) {
      await ensureToolsSaved?.call();
      if (!_live(target) ||
          !ready() ||
          folder != _toolFolder ||
          _hash(_validated(readTools!())) != _hash(local)) {
        _rerun = true;
        return;
      }
    }
    if (!listEquals(bytes, data)) {
      await folder.write(filename, data, old);
      if (!listEquals(await folder.read(filename), data)) {
        throw StateError('Settings save not confirmed.');
      }
    }
    if (!_live(target) ||
        !ready() ||
        folder != _toolFolder ||
        _hash(_validated(readTools!())) != _hash(local)) {
      _rerun = true;
      return;
    }
    if (_hash(merged) != _hash(local)) await applyTools!(merged);
    _toolBase.addAll({for (final key in _fields) key: _hash(merged[key])});
    _toolConflict = null;
  }
}
