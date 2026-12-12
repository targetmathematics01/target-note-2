import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:target_note_app/data/services/update_service.dart';

void main() {
  final url = Uri.parse('https://publisher.example/stable/feed.json');
  final payload = utf8.encode('test payload');
  final digest = sha256.convert(payload).toString();
  ReleaseInfo? parse({
    int build = UpdateService.build + 1,
    String id = 'target-note-v2',
    String file = 'note.apk',
    String? hash,
  }) => UpdateService.parse(
    jsonEncode({
      'app': id,
      'android': {
        'build': build,
        'version': '2.1',
        'url': file,
        'sha256': hash ?? digest,
      },
    }),
    url,
    'android',
  );
  test(
    'Migrate only the empty placeholder and preserve an explicit opt-out',
    () {
      expect(UpdateService.initialFeed({}), UpdateService.defaultFeed);
      expect(
        UpdateService.initialFeed({'updateFeed': ''}),
        UpdateService.defaultFeed,
      );
      expect(
        UpdateService.initialFeed({'updateFeed': '', 'updateFeedSet': true}),
        '',
      );
      expect(
        UpdateService.initialFeed({'updateFeed': url.toString()}),
        url.toString(),
      );
    },
  );
  test('Release version matches pubspec', () {
    expect(
      File('pubspec.yaml').readAsStringSync(),
      contains('version: ${UpdateService.version}+${UpdateService.build}\n'),
    );
  });
  test('Update selection checks app, build, HTTPS and file type', () {
    expect(parse()!.url, url.resolve('note.apk'));
    expect(parse(build: UpdateService.build), isNull);
    expect(parse(build: 1), isNull);
    expect(() => parse(id: 'other'), throwsFormatException);
    expect(() => parse(hash: 'bad'), throwsFormatException);
    for (final file in [
      'http://example.org/a.apk',
      'https://u:p@ex.org/b.apk',
      'note.exe',
      'a.apk#f',
    ]) {
      expect(() => parse(file: file), throwsFormatException);
    }
  });
  test(
    'Update checks reject oversized responses and HTTP downgrade redirects',
    () async {
      final oversized = MockClient(
        (req) async => http.Response('a' * 131073, 200),
      );
      await expectLater(
        UpdateService.check(url.toString(), transport: oversized),
        throwsFormatException,
      );
      final redirect = MockClient(
        (req) async => http.Response(
          '',
          302,
          headers: {'location': 'http://publisher.example/manifest.json'},
          isRedirect: true,
        ),
      );
      await expectLater(
        UpdateService.check(url.toString(), transport: redirect),
        throwsFormatException,
      );
    },
  );
  test('The desktop manifest selects the matching package and notes', () async {
    final feed = {
      'app': 'target-note-v2',
      Platform.operatingSystem: {
        'build': UpdateService.build + 1,
        'version': '2.1',
        'url': 'desktop.zip',
        'sha256': digest,
        'notes': 'One fix',
      },
    };
    final next = await UpdateService.check(
      url.toString(),
      transport: MockClient(
        (req) async => http.Response(jsonEncode(feed), 200),
      ),
    );
    expect(next!.url, url.resolve('desktop.zip'));
    expect(next.notes, 'One fix');
  });
  test(
    'Download verifies bytes, deletes corrupt data and checks again before opening',
    () async {
      final dir = await Directory.systemTemp.createTemp('test-updates');
      addTearDown(() => dir.delete(recursive: true));
      final release = parse()!;
      Future<File> download(List<int> data) => UpdateService.download(
        release,
        (_) {},
        transport: MockClient((req) async => http.Response.bytes(data, 200)),
        documents: dir,
      );
      await expectLater(download([2]), throwsFormatException);
      expect(dir.listSync(recursive: true).whereType<File>(), isEmpty);
      final saved = await download(payload);
      expect(await saved.readAsBytes(), payload);
      await saved.writeAsString('changed');
      await expectLater(
        UpdateService.openInstaller(saved, release),
        throwsFormatException,
      );
    },
  );
}
