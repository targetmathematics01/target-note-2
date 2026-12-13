part of 'notebook_view_model.dart';

typedef PageMatch = ({
  String notebook,
  String folder,
  String id,
  int page,
  String title,
  bool marked,
});

extension NotebookStudio on NotebookViewModel {
  void changeStudio(VoidCallback f) {
    f();
    _notify();
  }

  void bookmark() {
    _replaceCurrentPage(
      currentPage.copyWith(bookmarked: !currentPage.bookmarked),
      recordUndo: true,
    );
  }

  bool allowLayer(String key) {
    if (currentPage.editable(key)) return true;
    setStatus('Unlock and show the $key layer first.');
    return false;
  }

  void toggleLayer(String key, {bool lock = false}) {
    final names = Set<String>.of(
      lock ? currentPage.locked : currentPage.hidden,
    );
    if (!names.remove(key)) names.add(key);
    clearSelection(notify: false);
    _replaceCurrentPage(
      currentPage.copyWith(
        hidden: lock ? null : names,
        locked: lock ? names : null,
      ),
      recordUndo: true,
    );
  }

  Future<List<PageMatch>> findPages(
    String query, {
    bool bookmarks = false,
    String folder = '',
  }) async {
    final term = query.trim().toLowerCase();
    final results = <PageMatch>[];
    final src = _document;
    for (final id in {src.id, ..._savedNotebooks.map((n) => n.id)}) {
      try {
        final doc = id == src.id ? src : await _storage.load(id);
        if (folder.isNotEmpty &&
            doc.folderTag != folder &&
            !doc.folderTag.startsWith('$folder/')) {
          continue;
        }
        for (final (i, pg) in doc.pages.indexed) {
          if (bookmarks && !pg.bookmarked) continue;
          if (term.isNotEmpty &&
              ![
                doc.title,
                doc.folderTag,
                pg.title,
                await _inkText(doc.id, pg),
                ...pg.images.map(
                  (im) => im.graph?['expression']?.toString() ?? '',
                ),
                ...pg.textBoxes.map((b) => b.text),
                ...pg.tables.expand((t) => t.cells.expand((r) => r)),
              ].any((s) => s.toLowerCase().contains(term))) {
            continue;
          }
          results.add((
            notebook: doc.title,
            folder: doc.folderTag,
            id: id,
            page: i,
            title: pg.title,
            marked: pg.bookmarked,
          ));
        }
      } on Object catch (e) {
        setStatus('Skipped a notebook during search. $e');
      }
    }
    return results;
  }

  Future<Directory> libraryDir(String name) async => Directory(
    p.join((await _storage.rootDirectory()).path, name),
  ).create(recursive: true);
  Future<void> saveTemplate(String name) async {
    final dir = await libraryDir('Templates');
    final doc = _document.copyWith(
      id: _uuid.v4(),
      title: name,
      pages: [currentPage.copyWith(title: name, bookmarked: false)],
    );
    await File(
      p.join(dir.path, '${doc.id}.tmnotes'),
    ).writeAsBytes(NoteStorageService.encode(doc), flush: true);
    setStatus('Saved template “$name”');
  }

  Future<void> addTemplate(File file) async {
    final src = NoteStorageService.decode(await file.readAsBytes()).pages.first;
    _rememberDocument();
    final pages = List.of(_document.pages)
      ..insert(currentPageIndex + 1, src.copyWith(id: _uuid.v4()));
    _document = _document.copyWith(
      pages: pages,
      updatedAtIso: DateTime.now().toIso8601String(),
    );
    _scheduleAutoSave();
    selectPage(currentPageIndex + 1);
    requestFitPage();
  }

  // Versioned copies in an explicitly selected folder. No destructive remote writes.
  Future<void> backupTo(Directory dest) async {
    if (!await _flush()) return;
    final src = _document;
    if (!await dest.exists()) {
      throw const FileSystemException('Select an existing folder.');
    }
    final folder = await Directory(
      p.join(dest.path, 'Target Note backups'),
    ).create(recursive: true);
    final output = p.join(
      folder.path,
      '${src.id}-${DateTime.now().microsecondsSinceEpoch}.tmnotes',
    );
    await (await File(
      '$output.tmp',
    ).writeAsBytes(NoteStorageService.encode(src), flush: true)).rename(output);
    setStatus('Backup saved in ${folder.path}');
  }

  /// Manual two-way synchronization through a folder managed by the user's provider.
  /// The latest edit wins when the two devices have both changed a notebook.
  Future<void> syncFolder(Directory dest) async {
    if (!await _flush()) return;
    if (!await dest.exists()) {
      throw const FileSystemException('Choose an existing sync folder.');
    }
    final src = _document;
    if (await _storage.needsReview(src.id)) {
      throw StateError(
        'Recovered notebook. Review the cloud file in Auto Sync first.',
      );
    }
    final dir = await Directory(
      p.join(dest.path, 'Target Note sync'),
    ).create(recursive: true);
    final file = File(p.join(dir.path, '${src.id}.tmnotes'));
    final token = sha256.convert(utf8.encode(file.absolute.path)).toString();
    final state = File(p.join((await libraryDir('Sync state')).path, token));
    final prior = await state.exists() ? await state.readAsString() : null;
    final localBytes = NoteStorageService.encode(src);
    final local = sha256.convert(localBytes).toString();
    final incoming = await file.exists() ? await file.readAsBytes() : null;
    final remote = incoming == null
        ? null
        : sha256.convert(incoming).toString();
    if (local == remote) {
      await state.writeAsString(local, flush: true);
      setStatus('Folder is already up to date.');
      return;
    }
    if (incoming != null && remote != prior) {
      final doc = NoteStorageService.decode(incoming);
      if (doc.id != src.id) {
        throw const FormatException('Different notebook in sync folder.');
      }
      if (_document != src || isDrawing) {
        throw StateError('Local edits pending. Please retry sync.');
      }
      if (prior == local || newerNotebook(doc, src)) {
        await _storage.receive(
          doc,
          (current) =>
              current != null &&
              _document == src &&
              !isDrawing &&
              syncDigest(current) == syncDigest(src),
        );
        await _receivedNotebook(doc);
        await state.writeAsString(remote!, flush: true);
        setStatus(
          'Received the newer notebook. Previous version is in history.',
        );
        return;
      }
    }
    final tmp = File('${file.path}.${_uuid.v4()}.tmp');
    try {
      await tmp.writeAsBytes(localBytes, flush: true);
      final current = await file.exists()
          ? (await sha256.bind(file.openRead()).first).toString()
          : null;
      if (remote != current) {
        throw StateError('The folder changed during sync. Please try again.');
      }
      await tmp.rename(file.path);
      await state.writeAsString(local, flush: true);
      setStatus('Saved to ${file.path}');
    } finally {
      if (await tmp.exists()) await tmp.delete();
    }
  }

  Future<void> present() async {
    presenting = !presenting;
    if (!presenting) {
      curtain = false;
      spotlight = false;
    }
    requestFitPage();
    if (Platform.isMacOS) {
      await NotebookViewModel.studioChannel.invokeMethod<void>(
        'presentation',
        presenting,
      );
    } else if (Platform.isAndroid) {
      await SystemChrome.setEnabledSystemUIMode(
        presenting ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
      );
    }
  }

  Future<void> toggleExternal() async {
    if (external) {
      external = false;
      await NotebookViewModel.studioChannel.invokeMethod<void>('stopSlides');
    } else {
      external =
          await NotebookViewModel.studioChannel.invokeMethod<bool>(
            'startSlides',
          ) ??
          false;
      if (!external) {
        setStatus('Connect a second display first.');
        return;
      }
      _captureFrame();
    }
    _notify();
  }

  Future<void> startRecording({bool audio = false}) async {
    if (recording != null) return;
    final dir = await Directory(
      p.join(
        (await libraryDir('Lessons')).path,
        DateTime.now().toIso8601String().split('.').first.replaceAll(':', '-'),
      ),
    ).create();
    try {
      if (audio) {
        await NotebookViewModel.studioChannel.invokeMethod<void>(
          'recordAudio',
          p.join(dir.path, 'lesson.m4a'),
        );
      }
    } catch (_) {
      if (await dir.list().isEmpty) await dir.delete();
      rethrow;
    }
    recording = dir;
    microphone = audio;
    _clock = Stopwatch()..start();
    _lastFrame = currentPage;
    _captureFrame();
    _notify();
  }

  void _captureFrame() {
    final dir = recording;
    if (dir == null && !external) return;
    final ms = _clock?.elapsedMilliseconds ?? 0;
    final pg = currentPage.filtered();
    final covered = curtain;
    _frameQueue = _frameQueue.then((_) async {
      if (_closed) return;
      try {
        final png = await PageRasterizer.renderPagePng(
          covered
              ? NotePage(
                  id: 'blank',
                  title: '',
                  template: PageTemplateType.blank,
                  backgroundColorValue: 0xff0f172a,
                  pageSize: pg.pageSize,
                )
              : pg,
          pixelRatio: math.min(1.5, 1440 / pg.pageSize.longestSide),
        );
        if (dir != null) {
          await File(
            p.join(dir.path, '${ms.toString().padLeft(10, '0')}.png'),
          ).writeAsBytes(png);
        }
        if (external) {
          await NotebookViewModel.studioChannel.invokeMethod<void>(
            'showSlide',
            png,
          );
        }
      } catch (e) {
        setStatus('Could not save lesson frame. $e');
      }
    });
  }

  void cover() {
    curtain = !curtain;
    _captureFrame();
    _notify();
  }

  Future<void> stopRecording() async {
    final dir = recording;
    if (dir == null) return;
    _frameTimer?.cancel();
    _frameTimer = null;
    _captureFrame();
    _clock?.stop();
    recording = null;
    _notify();
    if (microphone) {
      microphone = false;
      await NotebookViewModel.studioChannel.invokeMethod<void>('stopAudio');
    }
    await _frameQueue;
    setStatus('Saved lesson to ${dir.path}');
  }
}
