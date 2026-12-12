import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_math_fork/flutter_math.dart';

import '../../../../data/services/ocr_service.dart';
import '../../../../domain/models/note_models.dart';
import '../view_models/notebook_view_model.dart';

Future<void> showOcrChoiceDialog(BuildContext context, NotebookViewModel vm) {
  final TextEditingController apiCtrl = TextEditingController(
    text: vm.geminiApiKey,
  );
  final TextEditingController lanCtrl = TextEditingController(
    text: vm.lanBridgeUrl,
  );
  final TextEditingController resultCtrl = TextEditingController();
  OcrResult? latestResult;
  String? errorText;

  return showDialog<void>(
    context: context,
    builder: (BuildContext ctx) {
      return StatefulBuilder(
        builder: (BuildContext ctx, StateSetter setModalState) {
          return ListenableBuilder(
            listenable: vm,
            builder: (BuildContext ctx, _) {
              final bool isDesktop =
                  !kIsWeb && (Platform.isMacOS || Platform.isWindows);
              final bool hasSelection = vm.selectedStrokeIds.isNotEmpty;
              return AlertDialog(
                title: Row(
                  children: <Widget>[
                    const Icon(
                      Icons.document_scanner_outlined,
                      color: Color(0xFF1A3FA0),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        hasSelection
                            ? 'Math & Text OCR (Selected Strokes)'
                            : 'Math & Text OCR (Current Page)',
                      ),
                    ),
                  ],
                ),
                content: SizedBox(
                  width: 480,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        const Text(
                          '1. Recognition Mode (User Choice)',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: OcrRecognitionChoice.values.map((
                            OcrRecognitionChoice c,
                          ) {
                            return ChoiceChip(
                              label: Text(c.label),
                              selected: vm.ocrChoice == c,
                              onSelected: (_) => vm.setOcrChoice(c),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 14),
                        const Text(
                          '2. OCR Engine Choice',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: OcrEngineChoice.values.map((
                            OcrEngineChoice e,
                          ) {
                            return ChoiceChip(
                              label: Text(e.label),
                              selected: vm.ocrEngine == e,
                              onSelected: (_) => vm.setOcrEngine(e),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 10),
                        if (vm.ocrEngine == OcrEngineChoice.bundledOffline)
                          Text(
                            vm.hasLocalOfflineOcr
                                ? 'Offline Page OCR Runtime detected and ready.'
                                : (Platform.isAndroid
                                      ? 'Tip: On Android, connect to Desktop LAN Bridge or Gemini Cloud.'
                                      : 'Offline Page OCR Runtime not found in bundle yet.'),
                            style: TextStyle(
                              fontSize: 12.5,
                              color: vm.hasLocalOfflineOcr
                                  ? const Color(0xFF059669)
                                  : const Color(0xFFD97706),
                            ),
                          ),
                        if (vm.ocrEngine ==
                            OcrEngineChoice.geminiCloud) ...<Widget>[
                          const SizedBox(height: 8),
                          TextField(
                            controller: apiCtrl,
                            obscureText: true,
                            onChanged: vm.setGeminiApiKey,
                            onSubmitted: (_) => vm.rememberKey(),
                            decoration: const InputDecoration(
                              isDense: true,
                              border: OutlineInputBorder(),
                              labelText: 'Gemini API Key',
                            ),
                          ),
                          TextButton.icon(
                            onPressed: vm.rememberKey,
                            icon: const Icon(Icons.lock),
                            label: const Text(
                              'Save key securely • clear field to remove',
                            ),
                          ),
                        ],
                        if (vm.ocrEngine ==
                            OcrEngineChoice.lanDesktopBridge) ...<Widget>[
                          const SizedBox(height: 8),
                          TextField(
                            controller: lanCtrl,
                            onChanged: vm.setLanBridgeUrl,
                            decoration: const InputDecoration(
                              isDense: true,
                              border: OutlineInputBorder(),
                              labelText: 'Desktop LAN Bridge URL',
                              hintText: 'http://192.168.1.10:8787',
                            ),
                          ),
                        ],
                        if (vm.ocrEngine == OcrEngineChoice.lanDesktopBridge &&
                            !vm.isLanBridgeHosting)
                          TextFormField(
                            initialValue: vm.pairingCode,
                            decoration: const InputDecoration(
                              labelText: 'Desktop pairing code',
                            ),
                            onChanged: vm.setPairingCode,
                          ),
                        if (isDesktop) ...<Widget>[
                          const SizedBox(height: 8),
                          SwitchListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: const Text(
                              'Host Wi-Fi LAN OCR Bridge for Android Devices',
                            ),
                            subtitle: Text(
                              vm.isLanBridgeHosting
                                  ? 'Active: ${vm.lanBridgeDisplayUrl}'
                                  : 'Shares desktop offline engine over local Wi-Fi',
                            ),
                            value: vm.isLanBridgeHosting,
                            onChanged: (_) => vm.toggleLanBridgeServer(),
                          ),
                          if (vm.isLanBridgeHosting)
                            SelectableText(
                              'Pairing code  ${vm.pairingCode}  •  Trusted Wi-Fi only',
                            ),
                          if (vm.isLanBridgeHosting)
                            Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton.icon(
                                onPressed: () {
                                  Clipboard.setData(
                                    ClipboardData(text: vm.lanBridgeDisplayUrl),
                                  );
                                  vm.setStatus(
                                    'Copied LAN URL: ${vm.lanBridgeDisplayUrl}',
                                  );
                                },
                                icon: const Icon(Icons.copy, size: 15),
                                label: Text(
                                  'Copy ${vm.lanBridgeDisplayUrl}',
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                            ),
                        ],
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: vm.isBusy
                                ? null
                                : () async {
                                    setModalState(() => errorText = null);
                                    try {
                                      final OcrResult res = await vm
                                          .runOcrOnSelectionOrPage();
                                      if (!ctx.mounted) return;
                                      setModalState(() {
                                        latestResult = res;
                                        resultCtrl.text = res.text;
                                      });
                                    } on Object catch (err) {
                                      if (!ctx.mounted) return;
                                      setModalState(
                                        () => errorText = err.toString(),
                                      );
                                    }
                                  },
                            icon: vm.isBusy
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(Icons.auto_fix_high),
                            label: Text(
                              vm.isBusy ? 'Recognizing...' : 'Run OCR Now',
                            ),
                          ),
                        ),
                        if (errorText != null) ...<Widget>[
                          const SizedBox(height: 8),
                          Text(
                            errorText!,
                            style: const TextStyle(
                              color: Colors.redAccent,
                              fontSize: 12.5,
                            ),
                          ),
                        ],
                        if (latestResult != null) ...<Widget>[
                          const SizedBox(height: 14),
                          TextField(
                            controller: resultCtrl,
                            maxLines: 4,
                            onChanged: (_) => setModalState(() {}),
                            decoration: InputDecoration(
                              border: const OutlineInputBorder(),
                              labelText:
                                  'Recognized Output (${latestResult!.engineLabel})',
                            ),
                          ),
                          if (latestResult!.isLatexMath &&
                              resultCtrl.text.trim().isNotEmpty) ...<Widget>[
                            const SizedBox(height: 10),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: Colors.black12),
                              ),
                              child: SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: Math.tex(
                                  OcrLatexFormatter.normalizeLatex(
                                    resultCtrl.text,
                                  ),
                                  mathStyle: MathStyle.display,
                                  textStyle: const TextStyle(fontSize: 20),
                                  onErrorFallback: (FlutterMathException e) =>
                                      Text(e.message),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ],
                    ),
                  ),
                ),
                actions: <Widget>[
                  TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Close'),
                  ),
                  if (latestResult != null)
                    OutlinedButton.icon(
                      onPressed: () {
                        final String out = latestResult!.isLatexMath
                            ? OcrLatexFormatter.normalizeLatex(resultCtrl.text)
                            : resultCtrl.text;
                        Clipboard.setData(ClipboardData(text: out));
                        vm.setStatus('Copied OCR output to clipboard.');
                      },
                      icon: const Icon(Icons.copy, size: 16),
                      label: const Text('Copy'),
                    ),
                  if (latestResult != null && hasSelection)
                    OutlinedButton(
                      onPressed: () {
                        final OcrResult edited = OcrResult(
                          text: latestResult!.isLatexMath
                              ? OcrLatexFormatter.normalizeLatex(
                                  resultCtrl.text,
                                )
                              : resultCtrl.text,
                          isLatexMath: latestResult!.isLatexMath,
                          engineLabel: latestResult!.engineLabel,
                        );
                        vm.insertOcrResultAsTextBox(
                          edited,
                          replaceSelectedStrokes: true,
                        );
                        Navigator.pop(ctx);
                      },
                      child: const Text('Replace Ink'),
                    ),
                  if (latestResult != null)
                    FilledButton(
                      onPressed: () {
                        final OcrResult edited = OcrResult(
                          text: latestResult!.isLatexMath
                              ? OcrLatexFormatter.normalizeLatex(
                                  resultCtrl.text,
                                )
                              : resultCtrl.text,
                          isLatexMath: latestResult!.isLatexMath,
                          engineLabel: latestResult!.engineLabel,
                        );
                        vm.insertOcrResultAsTextBox(edited);
                        Navigator.pop(ctx);
                      },
                      child: const Text('Insert onto Page'),
                    ),
                ],
              );
            },
          );
        },
      );
    },
  );
}
