import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import '../../domain/models/note_models.dart';

/// Pure-Dart multi-page PDF 1.4 generator supporting Android, Windows, and macOS
/// without external native dependencies.
class PdfExportService {
  const PdfExportService._();

  static bool vectorEligible(NoteStroke s) =>
      !s.isHighlighter &&
      !s.pressureSensitive &&
      s.fillColorValue == null &&
      s.arrowStyle == LineArrowStyle.none &&
      s.color.a == 1 &&
      s.points.length > 1;
  static String _ink(
    List<NoteStroke> strokes,
    Size size,
    double width,
    double height,
  ) {
    final out = StringBuffer();
    String n(double x) => x.toStringAsFixed(5);
    String pt(Offset p) => '${n(p.dx)} ${n(p.dy)}';
    out.writeln(
      'q ${n(width / size.width)} 0 0 -${n(height / size.height)} 0 ${n(height)} cm 1 J 1 j',
    );
    for (final s in strokes) {
      final w = s.strokeWidth;
      final dash = s.lineStyle == LinePatternStyle.dashed
          ? '[${n(3 * w)} ${n(2 * w)}]'
          : s.lineStyle == LinePatternStyle.dotted
          ? '[0.01 ${n(2.5 * w)}]'
          : '[]';
      out.writeln(
        '${n(s.color.r)} ${n(s.color.g)} ${n(s.color.b)} RG ${n(w)} w $dash 0 d',
      );
      if (s.bezierSegments.isNotEmpty) {
        out.writeln('${pt(s.bezierSegments.first.p0)} m');
        for (final b in s.bezierSegments) {
          out.writeln('${pt(b.c1)} ${pt(b.c2)} ${pt(b.p3)} c');
        }
      } else {
        out.writeln('${pt(s.points.first.offset)} m');
        for (final p in s.points.skip(1)) {
          out.writeln('${pt(p.offset)} l');
        }
      }
      out.writeln('S');
    }
    out.writeln('Q');
    return out.toString();
  }

  static Uint8List buildMultiPagePdf(
    List<({Uint8List pngBytes, Size pageSize})> pages, {
    int jpegQuality = 95,
    List<List<NoteStroke>>? vectorInk,
  }) {
    if (pages.isEmpty) {
      throw ArgumentError('Cannot build PDF from empty page list.');
    }

    final BytesBuilder out = BytesBuilder(copy: false);
    final List<int> offsets = <int>[0]; // 1-indexed object byte offsets

    void writeAscii(String text) {
      out.add(ascii.encode(text));
    }

    int startObj(int id) {
      while (offsets.length <= id) {
        offsets.add(0);
      }
      offsets[id] = out.length;
      writeAscii('$id 0 obj\n');
      return id;
    }

    void endObj() {
      writeAscii('\nendobj\n');
    }

    // PDF Header + binary marker
    out.add(const <int>[0x25, 0x50, 0x44, 0x46, 0x2D, 0x31, 0x2E, 0x34, 0x0A]);
    out.add(const <int>[0x25, 0xE2, 0xE3, 0xCF, 0xD3, 0x0A]);

    // Object 1: Catalog, Object 2: Pages root
    final int pageCount = pages.length;
    final List<int> pageObjIds = <int>[];
    int nextObjId = 3;

    for (int i = 0; i < pageCount; i++) {
      final ({Uint8List pngBytes, Size pageSize}) item = pages[i];
      final img.Image? decoded = img.decodePng(item.pngBytes);
      if (decoded == null) {
        throw StateError('Failed to decode rendered PNG for page ${i + 1}.');
      }
      // Flatten onto white RGB background for PDF /DCTDecode DeviceRGB
      final img.Image rgb = img.Image(
        width: decoded.width,
        height: decoded.height,
        numChannels: 3,
      );
      img.fill(rgb, color: img.ColorRgb8(255, 255, 255));
      img.compositeImage(rgb, decoded);
      final Uint8List jpgBytes = Uint8List.fromList(
        img.encodeJpg(rgb, quality: jpegQuality),
      );

      // Scale canvas units cleanly to A4-like PDF points (72 pt/inch; 900 px -> 595.28 pt)
      final double scaleToPt = 595.28 / 900.0;
      final double wPt = (item.pageSize.width * scaleToPt).clamp(144.0, 2400.0);
      final double hPt = (item.pageSize.height * scaleToPt).clamp(
        144.0,
        2400.0,
      );

      final int imgObjId = nextObjId++;
      final int contentObjId = nextObjId++;
      final int pageObjId = nextObjId++;
      pageObjIds.add(pageObjId);

      // Image XObject
      startObj(imgObjId);
      writeAscii(
        '<< /Type /XObject /Subtype /Image '
        '/Width ${rgb.width} /Height ${rgb.height} '
        '/ColorSpace /DeviceRGB /BitsPerComponent 8 '
        '/Filter /DCTDecode /Length ${jpgBytes.length} >>\nstream\n',
      );
      out.add(jpgBytes);
      writeAscii('\nendstream');
      endObj();

      // Page Content Stream
      final String wStr = wPt.toStringAsFixed(2);
      final String hStr = hPt.toStringAsFixed(2);
      final Uint8List streamBytes = ascii.encode(
        'q $wStr 0 0 $hStr 0 0 cm /Im0 Do Q\n${_ink(vectorInk?[i] ?? [], item.pageSize, wPt, hPt)}',
      );
      startObj(contentObjId);
      writeAscii('<< /Length ${streamBytes.length} >>\nstream\n');
      out.add(streamBytes);
      writeAscii('endstream');
      endObj();

      // Page Object
      startObj(pageObjId);
      writeAscii(
        '<< /Type /Page /Parent 2 0 R '
        '/MediaBox [0 0 $wStr $hStr] '
        '/Resources << /XObject << /Im0 $imgObjId 0 R >> >> '
        '/Contents $contentObjId 0 R >>',
      );
      endObj();
    }

    // Object 1: Catalog
    startObj(1);
    writeAscii('<< /Type /Catalog /Pages 2 0 R >>');
    endObj();

    // Object 2: Pages Tree
    final String kids = pageObjIds.map((int id) => '$id 0 R').join(' ');
    startObj(2);
    writeAscii('<< /Type /Pages /Kids [$kids] /Count $pageCount >>');
    endObj();

    // Cross-reference table
    final int totalObjects = nextObjId;
    final int xrefOffset = out.length;
    writeAscii('xref\n0 $totalObjects\n');
    writeAscii('0000000000 65535 f \n');
    for (int id = 1; id < totalObjects; id++) {
      final String offStr = offsets[id].toString().padLeft(10, '0');
      writeAscii('$offStr 00000 n \n');
    }

    writeAscii(
      'trailer\n<< /Size $totalObjects /Root 1 0 R >>\n'
      'startxref\n$xrefOffset\n%%EOF\n',
    );
    return out.takeBytes();
  }
}
