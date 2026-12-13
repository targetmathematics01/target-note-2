import 'dart:convert';
import 'package:flutter/services.dart' show MethodChannel;
import 'dart:math' as math;
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import '../../domain/models/note_models.dart';

@immutable
class OcrResult {
  const OcrResult({
    required this.text,
    required this.isLatexMath,
    required this.engineLabel,
  });

  final String text;
  final bool isLatexMath;
  final String engineLabel;
}

class OcrLatexFormatter {
  const OcrLatexFormatter._();

  /// Enforces user math rules: 100% `\displaystyle`, `\overrightarrow{AB}` (never `\vec`).
  static String normalizeLatex(String raw) {
    String s = raw.trim();
    s = s
        .replaceAll(
          RegExp(r'^```(?:latex|tex|math)?\s*', caseSensitive: false),
          '',
        )
        .replaceAll(RegExp(r'\s*```$'), '')
        .trim();
    if (s.startsWith(r'$$') && s.endsWith(r'$$') && s.length > 4) {
      s = s.substring(2, s.length - 2).trim();
    } else if (s.startsWith(r'\[') && s.endsWith(r'\]') && s.length > 4) {
      s = s.substring(2, s.length - 2).trim();
    } else if (s.startsWith(r'\(') && s.endsWith(r'\)') && s.length > 4) {
      s = s.substring(2, s.length - 2).trim();
    } else if (s.startsWith(r'$') && s.endsWith(r'$') && s.length > 2) {
      s = s.substring(1, s.length - 1).trim();
    }
    // Replace \vec{...} and \vec x with \overrightarrow{...}
    s = s.replaceAllMapped(
      RegExp(r'\\vec\s*\{([^}]+)\}'),
      (Match m) => '\\overrightarrow{${m.group(1)}}',
    );
    s = s.replaceAllMapped(
      RegExp(r'\\vec\s+([A-Za-z0-9]{1,3})\b'),
      (Match m) => '\\overrightarrow{${m.group(1)}}',
    );
    if (s.isNotEmpty && !s.startsWith(r'\displaystyle')) {
      s = '\\displaystyle $s';
    }
    return s;
  }

  /// Converts Page OCR HTML (`<p>`, `<math>...</math>`) into clean text / `\displaystyle` math.
  static String htmlToText(String html, {required bool keepMathDelimiters}) {
    String out = html;
    out = out.replaceAllMapped(
      RegExp(r'<math[^>]*>([\s\S]*?)</math>', caseSensitive: false),
      (Match m) {
        final String tex = normalizeLatex(m.group(1) ?? '');
        return keepMathDelimiters ? '\$$tex\$' : tex;
      },
    );
    out = out
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(
          RegExp(r'</(p|div|li|tr|h[1-6])>', caseSensitive: false),
          '\n',
        )
        .replaceAll(RegExp(r'<[^>]+>'), '');
    out = _unescapeHtml(out);
    return out
        .split('\n')
        .map((String line) => line.trim())
        .where((String line) => line.isNotEmpty)
        .join('\n');
  }

  static String _unescapeHtml(String s) => s
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&nbsp;', ' ');
}

@immutable
class OfflineOcrRuntime {
  const OfflineOcrRuntime({
    required this.pythonBin,
    required this.resourcesDir,
    required this.handwrittenMathDir,
    this.suryaDir,
    this.ocrWorkerPy,
    this.formulaTool,
    this.formulaModelDir,
    this.englishTool,
  });

  final String pythonBin;
  final String resourcesDir;
  final String handwrittenMathDir;
  final String? suryaDir;
  final String? ocrWorkerPy;
  final String? formulaTool;
  final String? formulaModelDir;
  final String? englishTool;
}

class OcrService {
  OcrService();

  String pairingCode = '';
  bool _processing = false;
  HttpServer? _lanServer;
  int? get activeLanPort => _lanServer?.port;

  OfflineOcrRuntime? locateOfflineRuntime() {
    if (kIsWeb || Platform.isAndroid || Platform.isIOS) {
      return null;
    }
    if (Platform.isMacOS) {
      final String exeDir = p.dirname(Platform.resolvedExecutable);
      final String bundleContents = p.normalize(p.join(exeDir, '..'));
      final String home = Platform.environment['HOME'] ?? '';
      final List<String> roots = <String>[
        p.join(bundleContents, 'Resources', 'PageOCRRuntime'),
        bundleContents,
        '/Applications/Page OCR.app/Contents',
        if (home.isNotEmpty) '$home/Applications/Page OCR.app/Contents',
        if (Platform.environment['PAGE_OCR_CONTENTS'] != null)
          Platform.environment['PAGE_OCR_CONTENTS']!,
      ];
      for (final String contents in roots) {
        final String res = Directory(p.join(contents, 'Resources')).existsSync()
            ? p.join(contents, 'Resources')
            : contents;
        final String py = p.join(res, 'Python', 'bin', 'python3.12');
        final String hwMath = p.join(res, 'HandwrittenMath');
        if (File(py).existsSync() && Directory(hwMath).existsSync()) {
          final String helpers = p.join(contents, 'Helpers');
          return OfflineOcrRuntime(
            pythonBin: py,
            resourcesDir: res,
            handwrittenMathDir: hwMath,
            suryaDir: Directory(p.join(res, 'Surya')).existsSync()
                ? p.join(res, 'Surya')
                : null,
            ocrWorkerPy: File(p.join(res, 'ocr_worker.py')).existsSync()
                ? p.join(res, 'ocr_worker.py')
                : null,
            formulaTool: File(p.join(helpers, 'FormulaOCR')).existsSync()
                ? p.join(helpers, 'FormulaOCR')
                : null,
            formulaModelDir: Directory(p.join(res, 'Formula')).existsSync()
                ? p.join(res, 'Formula')
                : null,
            englishTool: File(p.join(helpers, 'EnglishOCR')).existsSync()
                ? p.join(helpers, 'EnglishOCR')
                : null,
          );
        }
      }
    } else if (Platform.isWindows) {
      final String exeDir = p.dirname(Platform.resolvedExecutable);
      final String? localApp = Platform.environment['LOCALAPPDATA'];
      final String? progFiles = Platform.environment['ProgramFiles'];
      final List<String> payloads = <String>[
        p.join(exeDir, 'PageOCRRuntime'),
        p.join(exeDir, 'data', 'PageOCRRuntime'),
        if (localApp != null)
          p.join(localApp, 'Programs', 'Page OCR', 'resources', 'payload'),
        if (progFiles != null)
          p.join(progFiles, 'Page OCR', 'resources', 'payload'),
      ];
      for (final String root in payloads) {
        final String py = p.join(root, 'python', 'python.exe');
        final String hwMath = p.join(root, 'models', 'HandwrittenMath');
        final String backend = p.join(root, 'backend');
        if (File(py).existsSync() && Directory(hwMath).existsSync()) {
          return OfflineOcrRuntime(
            pythonBin: py,
            resourcesDir: Directory(backend).existsSync() ? backend : root,
            handwrittenMathDir: hwMath,
            suryaDir: Directory(p.join(root, 'models', 'Surya')).existsSync()
                ? p.join(root, 'models', 'Surya')
                : null,
          );
        }
      }
    }
    return null;
  }

  Future<OcrResult> recognize({
    required Uint8List pngBytes,
    required OcrRecognitionChoice choice,
    required OcrEngineChoice engine,
    String geminiApiKey = '',
    String lanBridgeUrl = 'http://192.168.1.10:8787',
  }) async {
    switch (engine) {
      case OcrEngineChoice.bundledOffline:
        return _recognizeOffline(pngBytes, choice);
      case OcrEngineChoice.geminiCloud:
        return _recognizeGemini(pngBytes, choice, geminiApiKey.trim());
      case OcrEngineChoice.lanDesktopBridge:
        return _recognizeLanBridge(pngBytes, choice, lanBridgeUrl.trim());
    }
  }

  Future<OcrResult> _recognizeOffline(
    Uint8List pngBytes,
    OcrRecognitionChoice choice,
  ) async {
    if (Platform.isAndroid) {
      if (choice == OcrRecognitionChoice.mathOnly) {
        throw StateError(
          'For LaTeX choose LAN or Gemini. Offline mode reads text.',
        );
      }
      final text = await const MethodChannel(
        'target_note/platform_files',
      ).invokeMethod<String>('offlineText', {'bytes': pngBytes});
      if (text == null || text.trim().isEmpty) {
        throw StateError(
          'No readable text. Try a closer crop or clearer handwriting.',
        );
      }
      return OcrResult(
        text: text.trim(),
        isLatexMath: false,
        engineLabel: 'On-device text • MY / EN',
      );
    }
    final OfflineOcrRuntime? rt = locateOfflineRuntime();
    if (rt == null) {
      throw StateError(
        'Bundled Page OCR offline runtime was not found on this machine.',
      );
    }

    final Directory tmp = await Directory.systemTemp.createTemp('tnote_ocr_');
    try {
      final File imgFile = File(p.join(tmp.path, 'crop.png'));
      await imgFile.writeAsBytes(pngBytes, flush: true);

      if (choice == OcrRecognitionChoice.mathOnly) {
        final String latex = await _runOfflineMathModel(rt, imgFile.path);
        return OcrResult(
          text: OcrLatexFormatter.normalizeLatex(latex),
          isLatexMath: true,
          engineLabel: 'Offline Math Engine',
        );
      }

      // Text or Mixed Text + Math via full Page OCR worker (Surya + Burmese + Math)
      if (rt.ocrWorkerPy != null && rt.suryaDir != null) {
        final List<String> args = <String>[
          '-I',
          '-B',
          rt.ocrWorkerPy!,
          '--model',
          rt.suryaDir!,
          if (rt.formulaTool != null) ...<String>[
            '--formula-tool',
            rt.formulaTool!,
          ],
          if (rt.formulaModelDir != null) ...<String>[
            '--formula-model',
            rt.formulaModelDir!,
          ],
          '--handwriting-model',
          rt.handwrittenMathDir,
          if (rt.englishTool != null) ...<String>[
            '--english-tool',
            rt.englishTool!,
          ],
          '--source',
          imgFile.path,
          '--pages',
          '0',
          '--output',
          tmp.path,
          '--read-handwriting',
          '--read-burmese',
        ];
        final ProcessResult res = await Process.run(
          rt.pythonBin,
          args,
          workingDirectory: tmp.path,
          environment: <String, String>{
            'PATH': '/usr/bin:/bin',
            'HOME': Platform.environment['HOME'] ?? tmp.path,
            'HF_HOME': tmp.path,
            'HF_HUB_OFFLINE': '1',
            'TRANSFORMERS_OFFLINE': '1',
            'TOKENIZERS_PARALLELISM': 'false',
            'PAGE_OCR_ASSETS': rt.resourcesDir,
          },
        );
        final File outJson = File(p.join(tmp.path, 'page-0.json'));
        if (res.exitCode == 0 && outJson.existsSync()) {
          final Map<String, dynamic> data =
              jsonDecode(await outJson.readAsString()) as Map<String, dynamic>;
          final String html = data['html'] as String? ?? '';
          final String cleaned = OcrLatexFormatter.htmlToText(
            html,
            keepMathDelimiters: choice == OcrRecognitionChoice.mixedTextAndMath,
          );
          if (cleaned.isNotEmpty) {
            return OcrResult(
              text: cleaned,
              isLatexMath: false,
              engineLabel: 'Offline Surya + Burmese + Math',
            );
          }
        }
      }

      if (Platform.isWindows && rt.suryaDir != null) {
        return _windowsText(rt, pngBytes, choice);
      }
      throw StateError(
        'No text result. Check the local text model or choose a different engine.',
      );
    } finally {
      await tmp.delete(recursive: true).catchError((Object _) => tmp);
    }
  }

  Future<OcrResult> _windowsText(
    OfflineOcrRuntime rt,
    Uint8List bytes,
    OcrRecognitionChoice mode,
  ) async {
    final root = Directory(rt.suryaDir!).parent.parent.path;
    final bin = p.join(root, 'llama', 'llama-server.exe');
    if (!File(bin).existsSync()) {
      throw StateError('Install the Windows Page OCR llama runtime.');
    }
    final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = socket.port;
    await socket.close();
    final token = base64Url.encode(
      List.generate(24, (_) => math.Random.secure().nextInt(256)),
    );
    final server = await Process.start(bin, [
      '--host',
      '127.0.0.1',
      '--port',
      '$port',
      '--api-key',
      token,
      '--model',
      p.join(rt.suryaDir!, 'surya-ocr-burmese-Q8_0.gguf'),
      '--mmproj',
      p.join(rt.suryaDir!, 'surya-ocr-burmese-mmproj-F16.gguf'),
      '--ctx-size',
      '12288',
      '--parallel',
      '1',
      '--no-webui',
      '--jinja',
      '--no-warmup',
      '--n-gpu-layers',
      '0',
    ], workingDirectory: p.dirname(bin));
    server.stdout.listen((_) {});
    server.stderr.listen((_) {});
    final url = 'http://127.0.0.1:$port';
    final headers = {
      'Authorization': 'Bearer $token',
      'Content-Type': 'application/json',
    };
    try {
      for (int i = 0; i < 180; i++) {
        try {
          if ((await http
                      .get(Uri.parse('$url/health'), headers: headers)
                      .timeout(const Duration(seconds: 2)))
                  .statusCode ==
              200) {
            break;
          }
        } catch (_) {}
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      final reply = await http
          .post(
            Uri.parse('$url/v1/chat/completions'),
            headers: headers,
            body: jsonEncode({
              'messages': [
                {
                  'role': 'user',
                  'content': [
                    {
                      'type': 'image_url',
                      'image_url': {
                        'url': 'data:image/png;base64,${base64Encode(bytes)}',
                      },
                    },
                    {
                      'type': 'text',
                      'text':
                          'Transcribe Burmese and English in reading order as HTML. Wrap LaTeX formulas in <math> tags. Do not solve.',
                    },
                  ],
                },
              ],
              'temperature': 0,
              'max_tokens': 6500,
              'chat_template_kwargs': {'enable_thinking': false},
            }),
          )
          .timeout(const Duration(minutes: 5));
      if (reply.statusCode != 200) throw StateError('Windows OCR failed.');
      final html =
          jsonDecode(
                utf8.decode(reply.bodyBytes),
              )['choices'][0]['message']['content']
              as String;
      return OcrResult(
        text: OcrLatexFormatter.htmlToText(
          html,
          keepMathDelimiters: mode == OcrRecognitionChoice.mixedTextAndMath,
        ),
        isLatexMath: false,
        engineLabel: 'Windows Surya',
      );
    } finally {
      server.kill();
    }
  }

  Future<String> _runOfflineMathModel(
    OfflineOcrRuntime rt,
    String imagePath,
  ) async {
    const String pyCode = r'''
import sys, os, json
from pathlib import Path
res_dir, model_dir, img_path = sys.argv[1], sys.argv[2], sys.argv[3]
sys.path.insert(0, res_dir)
from PIL import Image
from math_recognition import HandwritingModel
if os.name == "nt":
    os.add_dll_directory(str(Path(sys.executable).resolve().parent))
with Image.open(img_path) as im:
    rgb = im.convert("RGBA")
    bg = Image.new("RGB", rgb.size, "white")
    bg.paste(rgb, mask=rgb.getchannel("A"))
    tex = HandwritingModel(Path(model_dir)).recognize(bg)
print(json.dumps({"latex": tex or ""}, ensure_ascii=False))
''';
    final ProcessResult r = await Process.run(rt.pythonBin, <String>[
      '-I',
      '-B',
      '-c',
      pyCode,
      rt.resourcesDir,
      rt.handwrittenMathDir,
      imagePath,
    ]);
    if (r.exitCode != 0) {
      throw StateError('Offline math OCR failed: ${r.stderr}');
    }
    final String lastLine = (r.stdout as String).trim().split('\n').last;
    final Map<String, dynamic> decoded =
        jsonDecode(lastLine) as Map<String, dynamic>;
    final String tex = (decoded['latex'] as String? ?? '').trim();
    if (tex.isEmpty) {
      throw StateError(
        'No handwriting formula detected. Please lasso closer to the strokes.',
      );
    }
    return tex;
  }

  Future<OcrResult> _recognizeGemini(
    Uint8List pngBytes,
    OcrRecognitionChoice choice,
    String apiKey,
  ) async {
    if (apiKey.isEmpty) {
      throw StateError('Please enter a Gemini API Key in OCR Settings.');
    }
    final String prompt = switch (choice) {
      OcrRecognitionChoice.mathOnly =>
        'Recognize this handwritten mathematics into pure LaTeX only (no markdown fences, no prose). '
            r'Use \displaystyle, use \overrightarrow{AB} for vectors (never \vec), and upright \mathrm{d}x.',
      OcrRecognitionChoice.textOnly =>
        'Transcribe the handwritten or printed Myanmar (Unicode) and English text verbatim. Output plain text only.',
      OcrRecognitionChoice.mixedTextAndMath =>
        r'Transcribe the Myanmar/English text and wrap mathematical expressions in $...$ using '
            r'\displaystyle and \overrightarrow{AB} for vectors.',
    };

    final Uri uri = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent',
    );
    final http.Response resp = await http.post(
      uri,
      headers: <String, String>{
        'Content-Type': 'application/json',
        'x-goog-api-key': apiKey,
      },
      body: jsonEncode(<String, dynamic>{
        'contents': <Map<String, dynamic>>[
          <String, dynamic>{
            'parts': <Map<String, dynamic>>[
              <String, dynamic>{'text': prompt},
              <String, dynamic>{
                'inline_data': <String, String>{
                  'mime_type': 'image/png',
                  'data': base64Encode(pngBytes),
                },
              },
            ],
          },
        ],
      }),
    );
    if (resp.statusCode != 200) {
      throw StateError('Gemini API error (${resp.statusCode}): ${resp.body}');
    }
    final Map<String, dynamic> body =
        jsonDecode(resp.body) as Map<String, dynamic>;
    final List<dynamic> candidates =
        body['candidates'] as List<dynamic>? ?? const <dynamic>[];
    if (candidates.isEmpty) {
      throw StateError('Gemini returned no text.');
    }
    final Map<String, dynamic> content =
        (candidates.first as Map<String, dynamic>)['content']
            as Map<String, dynamic>;
    final List<dynamic> parts = content['parts'] as List<dynamic>;
    final String raw = parts
        .map((dynamic e) => (e as Map<String, dynamic>)['text'] ?? '')
        .join();
    final bool isMath = choice == OcrRecognitionChoice.mathOnly;
    return OcrResult(
      text: isMath ? OcrLatexFormatter.normalizeLatex(raw) : raw.trim(),
      isLatexMath: isMath,
      engineLabel: 'Gemini 2.5 Flash',
    );
  }

  Future<OcrResult> _recognizeLanBridge(
    Uint8List pngBytes,
    OcrRecognitionChoice choice,
    String baseUrl,
  ) async {
    if (pairingCode.isEmpty) {
      throw StateError('Enter the desktop pairing code.');
    }
    final String cleanBase = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    final http.Response resp = await http.post(
      Uri.parse('$cleanBase/ocr'),
      headers: <String, String>{
        'Content-Type': 'application/json',
        'X-Pairing-Code': pairingCode,
      },
      body: jsonEncode(<String, String>{
        'choice': choice.name,
        'imageBase64': base64Encode(pngBytes),
      }),
    );
    if (resp.statusCode != 200) {
      throw StateError(
        'LAN Desktop OCR Bridge error (${resp.statusCode}): ${resp.body}',
      );
    }
    final Map<String, dynamic> data =
        jsonDecode(resp.body) as Map<String, dynamic>;
    return OcrResult(
      text: data['text'] as String? ?? '',
      isLatexMath:
          data['isLatexMath'] as bool? ??
          (choice == OcrRecognitionChoice.mathOnly),
      engineLabel: 'LAN Desktop Bridge',
    );
  }

  /// Hosts the desktop offline engine on Wi-Fi so Android devices can call `/ocr`.
  Future<int> startLanBridgeServer({int port = 8787}) async {
    if (_lanServer != null) {
      return _lanServer!.port;
    }
    final HttpServer server = await HttpServer.bind(
      InternetAddress.anyIPv4,
      port,
    );
    pairingCode = List.generate(
      10,
      (_) => math.Random.secure().nextInt(10),
    ).join();
    _lanServer = server;
    server.listen((HttpRequest req) async {
      if (req.headers['X-Pairing-Code']?.join() != pairingCode ||
          pairingCode.isEmpty) {
        req.response.statusCode = 403;
        await req.response.close();
        return;
      }
      if (_processing) {
        req.response.statusCode = 429;
        await req.response.close();
        return;
      }
      if (req.method == 'POST' && req.uri.path == '/ocr') {
        try {
          _processing = true;
          if (req.contentLength < 0 || req.contentLength > 33554432) {
            throw const FormatException();
          }
          final String body = await utf8.decoder
              .bind(req)
              .join()
              .timeout(const Duration(seconds: 30));
          final Map<String, dynamic> payload =
              jsonDecode(body) as Map<String, dynamic>;
          final String choiceName = payload['choice'] as String? ?? 'mathOnly';
          final OcrRecognitionChoice choice = OcrRecognitionChoice.values
              .firstWhere(
                (OcrRecognitionChoice e) => e.name == choiceName,
                orElse: () => OcrRecognitionChoice.mathOnly,
              );
          final Uint8List png = base64Decode(payload['imageBase64'] as String);
          final OcrResult res = await _recognizeOffline(png, choice);
          req.response
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType.json
            ..write(
              jsonEncode(<String, dynamic>{
                'text': res.text,
                'isLatexMath': res.isLatexMath,
                'engine': res.engineLabel,
              }),
            );
        } on Object catch (_) {
          req.response
            ..statusCode = HttpStatus.internalServerError
            ..write('OCR failed on desktop.');
        } finally {
          _processing = false;
        }
      } else {
        req.response
          ..statusCode = HttpStatus.ok
          ..write('Target Note Offline OCR LAN Bridge Ready');
      }
      await req.response.close();
    });
    return server.port;
  }

  Future<void> stopLanBridgeServer() async {
    await _lanServer?.close(force: true);
    _lanServer = null;
    pairingCode = '';
  }
}
