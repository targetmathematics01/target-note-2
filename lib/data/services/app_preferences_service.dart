import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'platform_file_service.dart';

/// Persists non-secret settings, LAN URL, and pen preferences locally across restarts,
/// and discovers local Wi-Fi IPv4 addresses for the Desktop LAN OCR Bridge.
class AppPreferencesService {
  AppPreferencesService({Directory? overrideDir}) : _overrideDir = overrideDir;

  final Directory? _overrideDir;

  Future<File> _prefsFile() async {
    final Directory base =
        _overrideDir ?? await PlatformFileService.resolveDocumentsDirectory();
    final Directory dir = Directory(p.join(base.path, 'TargetNoteV2'));
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    return File(p.join(dir.path, 'preferences.json'));
  }

  Future<Map<String, dynamic>> load() async {
    try {
      final File f = await _prefsFile();
      if (!f.existsSync()) return const <String, dynamic>{};
      final Object? decoded = jsonDecode(await f.readAsString());
      if (decoded is Map<String, dynamic>) return decoded;
    } on Object catch (_) {}
    return const <String, dynamic>{};
  }

  Future<void> _pending = Future<void>.value();
  Future<void> save(Map<String, dynamic> prefs) {
    final write = _pending.then((_) async {
      final file = await _prefsFile();
      final temp = File('${file.path}.tmp');
      await temp.writeAsString(
        const JsonEncoder.withIndent('  ').convert(prefs),
        flush: true,
      );
      await temp.rename(file.path);
    });
    // Report this write's error, but do not poison subsequent queued saves.
    _pending = write.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return write;
  }

  static Future<List<String>> localLanIpv4Addresses() async {
    final List<String> ips = <String>[];
    try {
      final List<NetworkInterface> interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final NetworkInterface iface in interfaces) {
        for (final InternetAddress addr in iface.addresses) {
          if (!addr.isLoopback && !addr.address.startsWith('169.254.')) {
            ips.add(addr.address);
          }
        }
      }
    } on Object catch (_) {}
    return ips;
  }
}
