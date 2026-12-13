part of 'notebook_view_model.dart';

extension InkSearch on NotebookViewModel {
  Future<List<PageMatch>> searchByInk(
    List<List<Offset>> query, {
    String folder = '',
    bool bookmarks = false,
  }) async {
    final ranked = <({double distance, PageMatch match})>[];
    final src = document;
    for (final id in {src.id, ..._savedNotebooks.map((n) => n.id)}) {
      final doc = id == src.id ? src : await _storage.load(id);
      if (folder.isNotEmpty &&
          doc.folderTag != folder &&
          !doc.folderTag.startsWith('$folder/')) {
        continue;
      }
      final pages = doc.pages;
      final hits = await Isolate.run(() => InkMatch.rank(query, pages));
      for (final hit in hits) {
        final page = pages[hit.page];
        if (bookmarks && !page.bookmarked) continue;
        ranked.add((
          distance: hit.distance,
          match: (
            notebook: doc.title,
            folder: doc.folderTag,
            id: id,
            page: hit.page,
            title: page.title,
            marked: page.bookmarked,
          ),
        ));
      }
    }
    ranked.sort((a, b) => a.distance.compareTo(b.distance));
    return [for (final h in ranked) h.match];
  }

  String _inkKey(String book, NotePage page) {
    final ink = page.filtered().strokes;
    return sha256
        .convert(
          utf8.encode(
            jsonEncode([book, page.id, for (final s in ink) s.toJson()]),
          ),
        )
        .toString();
  }

  Future<String> _inkText(String book, NotePage page) async {
    if (page.strokes.isEmpty) return '';
    final dir = await _storage.rootDirectory();
    final path = File(
      p.join(
        dir.path,
        'InkIndex',
        book,
        sha256.convert(utf8.encode(page.id)).toString(),
      ),
    );
    if (!await path.exists()) return '';
    try {
      final info =
          jsonDecode(await path.readAsString()) as Map<String, dynamic>;
      if (info['key'] == _inkKey(book, page)) return info['text'] as String;
    } catch (_) {}
    return '';
  }

  Future<int> indexInk(bool Function(int current, int total) progress) async {
    final src = document;
    final dir = await libraryDir(p.join('InkIndex', src.id));
    int done = 0;
    for (final (i, page) in src.pages.indexed) {
      if (!progress(i + 1, src.pages.length)) break;
      final visible = page.filtered();
      if (visible.strokes.isEmpty) continue;
      if ((await _inkText(src.id, page)).isNotEmpty) {
        done++;
        continue;
      }
      final png = await PageRasterizer.renderStrokesForOcr(
        visible.strokes,
        targetHeight: 1400,
      );
      if (png == null) continue;
      final result = await _ocr.recognize(
        pngBytes: png,
        choice: OcrRecognitionChoice.textOnly,
        engine: OcrEngineChoice.bundledOffline,
      );
      if (result.text.trim().isEmpty) continue;
      final path = p.join(
        dir.path,
        sha256.convert(utf8.encode(page.id)).toString(),
      );
      await (await File('$path.part').writeAsString(
        jsonEncode({'key': _inkKey(src.id, page), 'text': result.text}),
      )).rename(path);
      done++;
    }
    return done;
  }
}
