import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'platform_file_service.dart';

part 'update_rollback.dart';

class ReleaseInfo {
  const ReleaseInfo(
    this.version,
    this.build,
    this.url,
    this.digest,
    this.notes,
  );
  final String version, digest, notes;
  final int build;
  final Uri url;
}

class UpdateService {
  static const version = '2.1.15';
  static const build = 25;
  static const defaultFeed = String.fromEnvironment(
    'TARGET_NOTE_UPDATE_URL',
    defaultValue:
        'https://raw.githubusercontent.com/targetmathematics01/target-note-2-downloads/main/update.json',
  );

  // Pre-release builds persisted the empty placeholder on unrelated edits.
  // Once a user clears the configured URL, keep that preference across upgrades.
  static String initialFeed(Map<String, dynamic> prefs) {
    final saved = prefs['updateFeed'];
    if (saved is String &&
        (saved.trim().isNotEmpty || prefs['updateFeedSet'] == true)) {
      return saved.trim();
    }
    return defaultFeed;
  }

  static bool initialAutoCheck(Map<String, dynamic> prefs) {
    final feed = initialFeed(prefs);
    if (feed.isEmpty) return false;
    final legacyPlaceholder =
        prefs['updateFeedSet'] != true &&
        (prefs['updateFeed'] == null || prefs['updateFeed'] == '');
    if (legacyPlaceholder) return true;
    return prefs['checkAtLaunch'] == true;
  }

  static String get platform => Platform.operatingSystem;
  static Uri validateUrl(String raw) {
    final uri = Uri.parse(raw.trim());
    if (uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasFragment) {
      throw const FormatException('Enter the publisher’s HTTPS update feed.');
    }
    return uri;
  }

  static ReleaseInfo? parse(String json, Uri source, String os) {
    validateUrl(source.toString());
    final manifest = jsonDecode(json);
    if (manifest is! Map<String, dynamic>) {
      throw const FormatException('Invalid update manifest.');
    }
    if (manifest['app'] != 'target-note-v2') {
      throw const FormatException('Wrong application ID.');
    }
    final entry = manifest[os];
    if (entry is! Map<String, dynamic>) {
      throw FormatException('No $os release in this feed.');
    }
    if (entry['build'] is! int ||
        entry['version'] is! String ||
        entry['url'] is! String ||
        entry['sha256'] is! String ||
        (entry['notes'] != null && entry['notes'] is! String)) {
      throw const FormatException('Release fields are missing or malformed.');
    }
    final number = entry['build'] as int;
    if (number <= build) return null;
    final url = validateUrl(source.resolve(entry['url'] as String).toString());
    final sha = entry['sha256'] as String;
    final ext = p.extension(url.path).toLowerCase();
    final allowed = {
      'android': ['.apk'],
      'macos': ['.dmg', '.pkg', '.zip'],
      'windows': ['.msi', '.exe', '.zip'],
    };
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(sha) ||
        !(allowed[os]?.contains(ext) ?? false)) {
      throw const FormatException('Invalid checksum or package type.');
    }
    return ReleaseInfo(
      entry['version'] as String,
      number,
      url,
      sha,
      entry['notes'] as String? ?? '',
    );
  }

  static Future<http.StreamedResponse> _get(http.Client client, Uri url) async {
    for (int i = 0; i < 6; i++) {
      final request = http.Request('GET', url)..followRedirects = false;
      final response = await client
          .send(request)
          .timeout(const Duration(seconds: 20));
      if (response.statusCode == 200) return response;
      final location = response.headers['location'];
      if (!response.isRedirect || location == null) {
        throw HttpException('Update server returned ${response.statusCode}');
      }
      await response.stream
          .timeout(const Duration(seconds: 20))
          .take(1)
          .drain<void>();
      url = validateUrl(url.resolve(location).toString());
    }
    throw const HttpException('Too many redirects.');
  }

  static Future<ReleaseInfo?> check(
    String feed, {
    http.Client? transport,
  }) async {
    final source = validateUrl(feed);
    final client = transport ?? http.Client();
    try {
      final r = await _get(client, source);
      final bytes = <int>[];
      await for (final chunk in r.stream.timeout(const Duration(seconds: 20))) {
        if (bytes.length + chunk.length > 131072) {
          throw const FormatException('Oversized release manifest.');
        }
        bytes.addAll(chunk);
      }
      return parse(utf8.decode(bytes), source, platform);
    } finally {
      client.close();
    }
  }

  static Future<File> download(
    ReleaseInfo info,
    void Function(double?) progress, {
    http.Client? transport,
    Directory? documents,
  }) async {
    final base =
        documents ?? await PlatformFileService.resolveDocumentsDirectory();
    final dir = await Directory(
      p.join(base.path, 'TargetNoteV2', 'Updates'),
    ).create(recursive: true);
    final target = File(
      p.join(
        dir.path,
        'Target-Note-${info.build}${p.extension(info.url.path).toLowerCase()}',
      ),
    );
    final temp = File(
      '${target.path}.${DateTime.now().microsecondsSinceEpoch}.part',
    );
    final client = transport ?? http.Client();
    try {
      final r = await _get(client, validateUrl(info.url.toString()));
      final sink = temp.openWrite();
      int size = 0;
      try {
        await for (final chunk in r.stream.timeout(
          const Duration(seconds: 60),
        )) {
          size += chunk.length;
          if (size > 8589934592) {
            throw const FormatException('Oversized installer.');
          }
          sink.add(chunk);
          if (size ~/ 4194304 != (size - chunk.length) ~/ 4194304) {
            await sink.flush();
          }
          if (r.contentLength != null && r.contentLength! > 0) {
            progress((size / r.contentLength!).clamp(0, 1));
          }
        }
      } finally {
        await sink.close();
      }
      final hash = await sha256.bind(temp.openRead()).first;
      if (hash.toString() != info.digest) {
        throw const FormatException('Checksum mismatch. Download discarded.');
      }
      return await temp.rename(target.path);
    } finally {
      client.close();
      if (temp.existsSync()) await temp.delete();
    }
  }

  static Future<void> openInstaller(File file, ReleaseInfo info) async {
    if ((await sha256.bind(file.openRead()).first).toString() != info.digest) {
      throw const FormatException('Installer has changed.');
    }
    if (Platform.isAndroid) {
      await PlatformFileService.installUpdate(file.path);
      return;
    }
    final r = Platform.isMacOS
        ? await Process.run('open', [file.path])
        : await Process.run('explorer.exe', [file.path]);
    if (Platform.isMacOS && r.exitCode != 0) {
      throw StateError('Open the verified package from ${file.path}');
    }
  }
}
