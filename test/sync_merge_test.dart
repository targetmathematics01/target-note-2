import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:target_note_app/data/services/note_storage_service.dart';
import 'package:target_note_app/data/services/notebook_sync.dart';
import 'package:target_note_app/data/services/sync_location.dart';
import 'package:target_note_app/domain/models/note_models.dart';

class _CountingDrive extends SyncLocation {
  _CountingDrive(String path) : super(path, 'drive', folder: true);
  final reads = <String>[];
  @override
  Future<Uint8List?> read(String key) {
    reads.add(key);
    return super.read(key);
  }
}

void main() {
  late Directory tmp;
  late _CountingDrive cloud;
  late NoteStorageService storage;
  late NotebookSync sync;
  const a = NotePage(id: 'a', title: 'Algebra');
  const b = NotePage(id: 'b', title: 'Vectors');
  const start = NotebookDocument(
    id: 'one',
    title: 'Lesson',
    updatedAtIso: '2026-01-01T00:00:00Z',
    pages: [a, b],
  );
  File file([String id = 'one']) => File('${cloud.path}/$id.tmnotes');
  Future<NotebookDocument> read() async =>
      NoteStorageService.decode(await file().readAsBytes());
  NotebookSync service() =>
      NotebookSync(storage, ready: () => true, onReceived: (_) async {});
  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('tn_merge_');
    cloud = _CountingDrive((Directory('${tmp.path}/sync')..createSync()).path);
    storage = NoteStorageService(overrideRoot: tmp);
    await storage.save(start);
    sync = service();
    await sync.connect(cloud, SyncPick.folder, start.id);
    expect(sync.failed, isFalse, reason: sync.status);
  });
  tearDown(() async {
    sync.dispose();
    await tmp.delete(recursive: true);
  });

  test(
    'Restored baseline merges different pages, additions, order and title into one ID',
    () async {
      sync.dispose();
      sync = service();
      await sync.initialize();
      final local = start.copyWith(
        title: 'Class',
        pages: [
          b,
          a.copyWith(title: 'Edited here'),
          const NotePage(id: 'c', title: 'New'),
        ],
      );
      final remote = start.copyWith(
        updatedAtIso: '2026-01-02T00:00:00Z',
        pages: [
          a,
          b.copyWith(title: 'Edited there'),
        ],
      );
      await storage.save(local);
      await file().writeAsBytes(NoteStorageService.encode(remote));
      await sync.check();
      expect(sync.failed, isFalse, reason: sync.status);
      final doc = await read();
      expect(doc.title, 'Class');
      expect(doc.pages.map((p) => p.title), [
        'Edited there',
        'Edited here',
        'New',
      ]);
      expect(syncDigest(doc), syncDigest(await storage.load(start.id)));
      expect(await storage.listNotebooks(), hasLength(1));
      expect(Directory(cloud.path).listSync(), hasLength(1));
      await sync.check();
      expect(sync.status, 'Up to date');
    },
  );
  test(
    'Two conflicts stay untouched, reject stale review, accept mixed choices',
    () async {
      final local = start.copyWith(
        pages: [
          a.copyWith(title: 'Local A'),
          b.copyWith(title: 'Local B'),
        ],
      );
      final remote = start.copyWith(
        pages: [
          a.copyWith(title: 'Cloud A'),
          b.copyWith(title: 'Cloud B'),
        ],
      );
      await storage.save(local);
      await file().writeAsBytes(NoteStorageService.encode(remote));
      await sync.check();
      expect(sync.conflicts.single.pageIds, ['a', 'b']);
      expect(syncDigest(await read()), syncDigest(remote));
      expect(syncDigest(await storage.load(start.id)), syncDigest(local));
      final old = sync.conflicts.single;
      final fresh = remote.copyWith(
        pages: [
          a.copyWith(title: 'Cloud A changed'),
          remote.pages.last,
        ],
      );
      await file().writeAsBytes(NoteStorageService.encode(fresh));
      await sync.resolve(old, {'a': true, 'b': false});
      expect(sync.failed, isTrue);
      expect(syncDigest(await read()), syncDigest(fresh));
      expect(syncDigest(await storage.load(start.id)), syncDigest(local));
      await expectLater(
        sync.resolve(old, {'a': true, 'b': false}),
        throwsStateError,
      );
      await sync.resolve(sync.conflicts.single, {'a': true, 'b': false});
      expect(sync.conflicts, isEmpty);
      expect(sync.failed, isFalse, reason: sync.status);
      expect((await read()).pages.map((p) => p.title), [
        'Cloud A changed',
        'Local B',
      ]);
      expect(
        syncDigest(await read()),
        syncDigest(await storage.load(start.id)),
      );
    },
  );
  test('A deleted page with a concurrent edit requires a choice', () async {
    await storage.save(start.copyWith(pages: [a]));
    await file().writeAsBytes(
      NoteStorageService.encode(
        start.copyWith(
          pages: [
            a,
            b.copyWith(title: 'Proof'),
          ],
        ),
      ),
    );
    await sync.check();
    expect(sync.conflicts.single.pageIds, ['b']);
    await sync.resolve(sync.conflicts.single, {'b': true});
    expect((await storage.load(start.id)).pages.last.title, 'Proof');
  });
  test(
    'Stable folder scans skip file reads, changed files and forced check do not',
    () async {
      await storage.save(start.copyWith(id: 'two'));
      await sync.check();
      await sync.check();
      cloud.reads.clear();
      await sync.check();
      expect(cloud.reads, isEmpty);
      await file().writeAsBytes(
        NoteStorageService.encode(start.copyWith(title: 'Longer title')),
      );
      await sync.check();
      expect(cloud.reads, equals(['one.tmnotes']));
      expect((await storage.load('one')).title, 'Longer title');
      cloud.reads.clear();
      await sync.check(force: true);
      expect(cloud.reads.toSet(), {'one.tmnotes', 'two.tmnotes'});
      cloud.reads.clear();
      await storage.save(start.copyWith(id: 'two', title: 'Edited here'));
      await sync.check();
      expect(cloud.reads.toSet(), {'two.tmnotes'});
      expect(
        NoteStorageService.decode(await file('two').readAsBytes()).title,
        'Edited here',
      );
    },
  );
}
