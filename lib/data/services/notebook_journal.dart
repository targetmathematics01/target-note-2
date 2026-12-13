part of 'note_storage_service.dart';

/// Local, append-only edits between full notebook commits. A completed pen
/// stroke reaches the OS before pointer-up returns. Only full saves fsync the
/// entire snapshot. Never send this file to a sync provider.
class _NotebookJournal {
  static void append(
    File file,
    NotebookDocument before,
    NotebookDocument next,
  ) {
    final old = {for (final page in before.pages) page.id: page};
    final changed = <Map<String, dynamic>>[];
    var reorder = old.length != next.pages.length;
    for (var i = 0; i < next.pages.length; i++) {
      final page = next.pages[i];
      final previous = old[page.id];
      if (!reorder && before.pages[i].id != page.id) reorder = true;
      if (identical(previous, page)) continue;

      // Most edits just append one stroke. Share the unchanged prefix and
      // large image payloads with the preceding revision, including on PDFs.
      final prior = previous?.strokes ?? const <NoteStroke>[];
      var prefix = 0;
      while (prefix < prior.length &&
          prefix < page.strokes.length &&
          identical(prior[prefix], page.strokes[prefix])) {
        prefix++;
      }
      final keepBackground =
          previous != null &&
          identical(previous.annotationImageBase64, page.annotationImageBase64);
      final keepImages =
          previous != null && identical(previous.images, page.images);
      changed.add({
        'prefix': prefix,
        'count': prior.length,
        if (prefix > 0) 'last': prior[prefix - 1].id,
        if (keepBackground) 'keepBackground': true,
        if (keepImages) 'keepImages': true,
        'page': page
            .copyWith(
              strokes: page.strokes.sublist(prefix),
              clearAnnotationImage: keepBackground,
              images: keepImages ? const [] : page.images,
            )
            .toJson(),
      });
    }
    final payload = utf8.encode(
      jsonEncode({
        'v': 1,
        'id': next.id,
        'from': before.updatedAtIso,
        'to': next.updatedAtIso,
        'title': next.title,
        'folder': next.folderTag,
        if (reorder) 'order': next.pages.map((page) => page.id).toList(),
        'changes': changed,
      }),
    );
    // A leading separator isolates a torn last record after a restart or
    // a short write. A checksum rejects partial and damaged records.
    final bytes = BytesBuilder(copy: false)
      ..add(ascii.encode('\n${sha256.convert(payload)} '))
      ..add(payload)
      ..addByte(10);
    file.writeAsBytesSync(bytes.takeBytes(), mode: FileMode.append);
  }

  static Future<NotebookDocument> replay(
    NotebookDocument base,
    Uint8List bytes,
  ) => Isolate.run(() => _replay(base, bytes));

  static NotebookDocument _replay(NotebookDocument base, Uint8List bytes) {
    var result = base;
    for (final line in const LineSplitter().convert(
      utf8.decode(bytes, allowMalformed: true),
    )) {
      if (line.length <= 65 || line[64] != ' ') continue;
      try {
        final payload = line.substring(65);
        if (sha256.convert(utf8.encode(payload)).toString() !=
            line.substring(0, 64)) {
          continue;
        }
        final data = jsonDecode(payload) as Map<String, dynamic>;
        // A full save may have committed any prefix just before termination.
        // Never replay that prefix or apply edits to an unrelated revision.
        if (data['v'] != 1 ||
            data['id'] != result.id ||
            data['from'] != result.updatedAtIso) {
          continue;
        }
        final pages = {for (final page in result.pages) page.id: page};
        for (final change in data['changes'] as List) {
          final page = NotePage.fromJson(
            change['page'] as Map<String, dynamic>,
          );
          final old = pages[page.id];
          final prior = old?.strokes ?? const <NoteStroke>[];
          final prefix = change['prefix'] as int;
          if (prior.length != change['count'] ||
              prefix < 0 ||
              prefix > prior.length ||
              (prefix > 0 && prior[prefix - 1].id != change['last'])) {
            throw const FormatException('Wrong stroke revision.');
          }
          pages[page.id] = page.copyWith(
            strokes: [...prior.take(prefix), ...page.strokes],
            images: change['keepImages'] == true ? old!.images : null,
            annotationImageBase64: change['keepBackground'] == true
                ? old!.annotationImageBase64
                : null,
          );
        }
        final order = (data['order'] as List?)?.cast<String>() ?? pages.keys;
        final next = result.copyWith(
          title: data['title'] as String,
          folderTag: data['folder'] as String,
          updatedAtIso: data['to'] as String,
          pages: [for (final id in order) pages[id]!],
        );
        NoteStorageService._validate(next);
        result = next;
      } on Object {
        // Keep the complete prefix. Dependent records cannot match its revision.
        continue;
      }
    }
    return result;
  }
}
