import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

@immutable
class PickedFile {
  const PickedFile({required this.name, required this.bytes, this.path});
  final String name;
  final Uint8List bytes;
  final String? path;

  String get extension => p.extension(name).toLowerCase().replaceFirst('.', '');
  bool get isPdf => extension == 'pdf';
  bool get isImage =>
      const <String>['png', 'jpg', 'jpeg', 'webp', 'bmp'].contains(extension);
}

/// Native file open/save + PDF page rasterisation without third-party plugins.
///
/// - Android: Kotlin channel (ACTION_OPEN_DOCUMENT / CREATE_DOCUMENT + `PdfRenderer`)
/// - macOS: Swift channel (NSOpenPanel / NSSavePanel + PDFKit)
/// - Windows: PowerShell WinForms dialogs + bundled Page OCR Python `pypdfium2`
class PlatformFileService {
  PlatformFileService();

  static const MethodChannel _channel = MethodChannel(
    'target_note/platform_files',
  );

  static Future<Directory> resolveDocumentsDirectory() async {
    if (!kIsWeb && (Platform.isAndroid || Platform.isMacOS)) {
      try {
        final String? nativePath = await _channel.invokeMethod<String>(
          'getDocumentsPath',
        );
        if (nativePath != null && nativePath.isNotEmpty) {
          return Directory(nativePath);
        }
      } on Object catch (_) {}
    }
    final String? home = Platform.isWindows
        ? Platform.environment['USERPROFILE']
        : Platform.environment['HOME'];
    if (home != null && home.isNotEmpty) {
      final Directory docs = Directory(p.join(home, 'Documents'));
      if (docs.existsSync()) return docs;
      return Directory(home);
    }
    return Directory.systemTemp;
  }

  static Future<String> ocrKey([String? value]) async {
    if (Platform.isWindows) {
      const code = r"""
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Security
$p=Join-Path $env:LOCALAPPDATA 'TargetNoteV2'
[IO.Directory]::CreateDirectory($p)|Out-Null
$f=Join-Path $p 'ocr.dat'
$s=[Console]::In.ReadToEnd()
if($s.Length -gt 0){
  $v=$s.Substring(1)
  if(!$v){Remove-Item -LiteralPath $f -ErrorAction SilentlyContinue; exit 0}
  $b=[Security.Cryptography.ProtectedData]::Protect([Text.Encoding]::UTF8.GetBytes($v),$null,'CurrentUser')
  [IO.File]::WriteAllBytes($f,$b)
} elseif(Test-Path -LiteralPath $f) {
  $b=[Security.Cryptography.ProtectedData]::Unprotect([IO.File]::ReadAllBytes($f),$null,'CurrentUser')
  [Console]::Write([Text.Encoding]::UTF8.GetString($b))
}
""";
      final proc = await Process.start('powershell', [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        code,
      ]);
      final out = proc.stdout.transform(utf8.decoder).join();
      unawaited(proc.stderr.drain<void>());
      if (value != null) proc.stdin.write('!$value');
      await proc.stdin.close();
      if (await proc.exitCode != 0) {
        throw StateError('Windows credential storage unavailable.');
      }
      return out;
    }
    if (value == null) {
      return await _channel.invokeMethod<String>('getOcrKey') ?? '';
    }
    await _channel.invokeMethod<bool>('setOcrKey', {'value': value});
    return '';
  }

  static Future<void> installUpdate(String path) =>
      _channel.invokeMethod<void>('installUpdate', {'path': path});
  bool get _useChannel => !kIsWeb && (Platform.isAndroid || Platform.isMacOS);

  /// Reads an image (PNG bytes) from the OS system clipboard if available
  /// (macOS NSPasteboard, Android ClipboardManager, Windows WinForms Clipboard).
  Future<Uint8List?> getClipboardImageBytes() async {
    if (_useChannel) {
      try {
        return await _channel.invokeMethod<Uint8List>('getClipboardImage');
      } on Object catch (_) {
        return null;
      }
    }
    if (!kIsWeb && Platform.isWindows) {
      final File tmp = File(
        p.join(
          Directory.systemTemp.path,
          'tnote_clip_${DateTime.now().millisecondsSinceEpoch}.png',
        ),
      );
      final String escaped = tmp.path.replaceAll("'", "''");
      final String script =
          '''
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
if ([System.Windows.Forms.Clipboard]::ContainsImage()) {
  \$img = [System.Windows.Forms.Clipboard]::GetImage()
  \$img.Save('$escaped', [System.Drawing.Imaging.ImageFormat]::Png)
  Write-Output 'OK'
}
''';
      try {
        final ProcessResult r = await Process.run('powershell', <String>[
          '-NoProfile',
          '-STA',
          '-Command',
          script,
        ]);
        if ((r.stdout as String).trim() == 'OK' && tmp.existsSync()) {
          final Uint8List bytes = await tmp.readAsBytes();
          await tmp.delete().catchError((Object _) => tmp);
          return bytes;
        }
      } on Object catch (_) {}
    }
    return null;
  }

  Future<PickedFile?> pickFile({
    List<String> extensions = const <String>['png', 'jpg', 'jpeg', 'pdf'],
  }) async {
    if (_useChannel) {
      final Map<Object?, Object?>? res = await _channel
          .invokeMapMethod<Object?, Object?>('pickFile', <String, Object>{
            'extensions': extensions,
          });
      if (res == null) {
        return null;
      }
      return PickedFile(
        name: res['name'] as String? ?? 'file',
        bytes: res['bytes'] as Uint8List,
        path: res['path'] as String?,
      );
    }
    if (!kIsWeb && Platform.isWindows) {
      final String filter = extensions.map((String e) => '*.$e').join(';');
      final String script =
          '''
Add-Type -AssemblyName System.Windows.Forms
\$d = New-Object System.Windows.Forms.OpenFileDialog
\$d.Filter = "Supported ($filter)|$filter|All files (*.*)|*.*"
if (\$d.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { Write-Output \$d.FileName }
''';
      final ProcessResult r = await Process.run('powershell', <String>[
        '-NoProfile',
        '-STA',
        '-Command',
        script,
      ]);
      final String path = (r.stdout as String).trim();
      if (path.isEmpty) {
        return null;
      }
      final File f = File(path);
      return PickedFile(
        name: p.basename(path),
        bytes: await f.readAsBytes(),
        path: path,
      );
    }
    return null;
  }

  /// Saves [bytes] through a native "Save As" dialog. Returns saved path/URI.
  Future<String?> saveFile({
    required String suggestedName,
    required Uint8List bytes,
  }) async {
    suggestedName = suggestedName
        .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), '_')
        .trim();
    if (suggestedName.isEmpty ||
        suggestedName == '.' ||
        suggestedName == '..') {
      throw const FormatException('Invalid output filename.');
    }
    if (_useChannel) {
      return _channel.invokeMethod<String>('saveFile', <String, Object>{
        'name': suggestedName,
        'bytes': bytes,
      });
    }
    if (!kIsWeb && Platform.isWindows) {
      final String ext = p.extension(suggestedName).replaceFirst('.', '');
      final String script =
          '''
Add-Type -AssemblyName System.Windows.Forms
\$d = New-Object System.Windows.Forms.SaveFileDialog
\$d.FileName = \$env:TARGET_NOTE_EXPORT_NAME
\$d.Filter = "$ext files (*.$ext)|*.$ext"
if (\$d.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { Write-Output \$d.FileName }
''';
      final ProcessResult r = await Process.run(
        'powershell',
        <String>['-NoProfile', '-STA', '-Command', script],
        environment: {'TARGET_NOTE_EXPORT_NAME': suggestedName},
      );
      final String path = (r.stdout as String).trim();
      if (path.isEmpty) {
        return null;
      }
      await File(path).writeAsBytes(bytes, flush: true);
      return path;
    }
    final Directory dir = await resolveDocumentsDirectory();
    final File f = File(p.join(dir.path, suggestedName));
    await f.writeAsBytes(bytes, flush: true);
    return f.path;
  }

  /// Opens the native Print dialog for [pdfBytes] on macOS / Windows, or falls back to Save PDF.
  Future<void> printPdfBytes({
    required Uint8List pdfBytes,
    required String jobName,
  }) async {
    if (!kIsWeb && Platform.isMacOS) {
      await _channel.invokeMethod<Object?>('printPdf', <String, Object>{
        'bytes': pdfBytes,
        'name': jobName,
      });
      return;
    }
    if (!kIsWeb && Platform.isWindows) {
      final File tmp = File(
        p.join(
          (await Directory.systemTemp.createTemp('tnote-print-')).path,
          'notebook.pdf',
        ),
      );
      await tmp.writeAsBytes(pdfBytes, flush: true);
      await Process.run('powershell', <String>[
        '-NoProfile',
        '-Command',
        "Start-Process -FilePath '${tmp.path.replaceAll("'", "''")}' -Verb Print",
      ]);
      return;
    }
    await saveFile(suggestedName: '$jobName.pdf', bytes: pdfBytes);
  }

  Future<int> pdfPageCount(Uint8List bytes) async {
    if (_useChannel) {
      return (await _channel.invokeMethod<int>('pdfCount', {'bytes': bytes})) ??
          0;
    }
    if (Platform.isWindows) {
      final python = WindowsRuntimeLocator.findPython();
      if (python == null) {
        throw StateError('Install the Page OCR runtime for PDF support.');
      }
      final dir = await Directory.systemTemp.createTemp('tn_pdf_count');
      try {
        final input = await File(
          p.join(dir.path, 'input.pdf'),
        ).writeAsBytes(bytes);
        final r = await Process.run(python, [
          '-c',
          'import pypdfium2 as f,sys; print(len(f.PdfDocument(sys.argv[1])))',
          input.path,
        ]);
        return int.parse(r.stdout.toString().trim());
      } finally {
        await dir.delete(recursive: true);
      }
    }
    throw UnsupportedError('No PDF reader');
  }

  /// Rasterises PDF pages to PNG (for annotation backgrounds).
  Future<List<Uint8List>> renderPdfPages(
    Uint8List pdfBytes, {
    int startPage = 0,
    int maxPages = 300,
    double targetWidth = 1800,
  }) async {
    if (_useChannel) {
      final List<Object?>? pages = await _channel
          .invokeListMethod<Object?>('renderPdf', <String, Object>{
            'bytes': pdfBytes,
            'startPage': startPage,
            'maxPages': maxPages,
            'width': targetWidth,
          });
      return (pages ?? const <Object?>[]).whereType<Uint8List>().toList();
    }
    if (!kIsWeb && Platform.isWindows) {
      return _renderPdfWindows(
        pdfBytes,
        startPage: startPage,
        maxPages: maxPages,
        targetWidth: targetWidth,
      );
    }
    throw UnsupportedError('PDF import is not supported on this platform.');
  }

  Future<List<Uint8List>> _renderPdfWindows(
    Uint8List pdfBytes, {
    required int startPage,
    required int maxPages,
    required double targetWidth,
  }) async {
    final String? python = WindowsRuntimeLocator.findPython();
    if (python == null) {
      throw StateError(
        'Windows PDF import needs the bundled Page OCR runtime (pypdfium2).',
      );
    }
    final Directory tmp = await Directory.systemTemp.createTemp('tnote_pdf_');
    final File input = File(p.join(tmp.path, 'in.pdf'));
    await input.writeAsBytes(pdfBytes);
    const String code = r'''
import sys, json, pypdfium2 as pdfium
src, out, maxp, width = sys.argv[1], sys.argv[2], int(sys.argv[3]), float(sys.argv[4])
pdf = pdfium.PdfDocument(src)
paths = []
start=int(sys.argv[5])
for i in range(start,min(len(pdf), start+maxp)):
    page = pdf[i]
    scale = width / page.get_width()
    img = page.render(scale=scale).to_pil()
    path = f"{out}/page_{i:03d}.png"
    img.save(path)
    paths.append(path)
print(json.dumps(paths))
''';
    final ProcessResult r = await Process.run(python, <String>[
      '-c',
      code,
      input.path,
      tmp.path,
      '$maxPages',
      '$targetWidth',
      '$startPage',
    ]);
    if (r.exitCode != 0) {
      throw StateError('PDF render failed: ${r.stderr}');
    }
    final List<dynamic> paths =
        jsonDecode((r.stdout as String).trim().split('\n').last)
            as List<dynamic>;
    final List<Uint8List> out = <Uint8List>[];
    for (final dynamic path in paths) {
      out.add(await File(path as String).readAsBytes());
    }
    await tmp.delete(recursive: true);
    return out;
  }
}

/// Locates the bundled / installed Page OCR Windows Python runtime.
class WindowsRuntimeLocator {
  const WindowsRuntimeLocator._();

  static String? findPython() {
    final String exeDir = p.dirname(Platform.resolvedExecutable);
    final List<String> candidates = <String>[
      p.join(exeDir, 'PageOCRRuntime', 'python', 'python.exe'),
      p.join(exeDir, 'data', 'PageOCRRuntime', 'python', 'python.exe'),
      if (Platform.environment['LOCALAPPDATA'] != null)
        p.join(
          Platform.environment['LOCALAPPDATA']!,
          'Programs',
          'Page OCR',
          'resources',
          'payload',
          'python',
          'python.exe',
        ),
      if (Platform.environment['ProgramFiles'] != null)
        p.join(
          Platform.environment['ProgramFiles']!,
          'Page OCR',
          'resources',
          'payload',
          'python',
          'python.exe',
        ),
    ];
    for (final String c in candidates) {
      if (File(c).existsSync()) {
        return c;
      }
    }
    return null;
  }
}
