import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/jwc/pdf_trim_ffi.dart';
import 'package:project_usst/data/jwc/pdf_trim_service.dart';

/// 构造带 UTF-16BE 中文书签和两页正文文本的最小合法 PDF（含准确 xref 偏移）。
Uint8List _buildMinimalPdf() {
  final out = BytesBuilder();
  void writeAscii(String s) => out.add(latin1.encode(s));

  writeAscii('%PDF-1.4\n');
  final offsets = <int>[0];

  int addObj(int id, void Function() body) {
    final offset = out.length;
    offsets.add(offset);
    writeAscii('$id 0 obj\n');
    body();
    writeAscii('\nendobj\n');
    return offset;
  }

  // 1: Catalog
  addObj(
    1,
    () => writeAscii('<< /Type /Catalog /Pages 2 0 R /Outlines 6 0 R >>'),
  );
  // 2: Pages
  addObj(
    2,
    () => writeAscii('<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 >>'),
  );
  // 3: Page 1
  addObj(
    3,
    () => writeAscii(
      '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] '
      '/Resources << /Font << /F1 5 0 R >> >> /Contents 8 0 R >>',
    ),
  );
  // 4: Page 2
  addObj(
    4,
    () => writeAscii(
      '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] '
      '/Resources << /Font << /F1 5 0 R >> >> /Contents 9 0 R >>',
    ),
  );
  // 5: Font
  addObj(
    5,
    () => writeAscii('<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>'),
  );
  // 6: Outlines root
  addObj(
    6,
    () => writeAscii('<< /Type /Outlines /First 7 0 R /Last 7 0 R /Count 1 >>'),
  );
  // 7: Outline item (UTF-16BE hex string for "软件工程")
  addObj(
    7,
    () => writeAscii(
      '<< /Title <FEFF8F6F4EF65DE57A0B> /Parent 6 0 R /Dest [4 0 R /Fit] >>',
    ),
  );

  const stream1 = 'BT /F1 12 Tf 50 750 Td (Page One Heading) Tj ET';
  addObj(
    8,
    () => writeAscii(
      '<< /Length ${stream1.length} >>\nstream\n$stream1\nendstream',
    ),
  );

  const stream2 = 'BT /F1 12 Tf 50 750 Td (Software Engineering) Tj ET';
  addObj(
    9,
    () => writeAscii(
      '<< /Length ${stream2.length} >>\nstream\n$stream2\nendstream',
    ),
  );

  final xrefOffset = out.length;
  writeAscii('xref\n0 ${offsets.length}\n');
  writeAscii('0000000000 65535 f \n');
  for (var i = 1; i < offsets.length; i++) {
    writeAscii('${offsets[i].toString().padLeft(10, '0')} 00000 n \n');
  }
  writeAscii(
    'trailer\n<< /Size ${offsets.length} /Root 1 0 R >>\n'
    'startxref\n$xrefOffset\n%%EOF\n',
  );
  return out.toBytes();
}

void main() {
  final dllPath =
      '${Directory.current.path}${Platform.pathSeparator}native'
      '${Platform.pathSeparator}pdf_trim${Platform.pathSeparator}target'
      '${Platform.pathSeparator}release${Platform.pathSeparator}litang_pdf_trim.dll';
  final hasDll = Platform.isWindows && File(dllPath).existsSync();

  test('Rust FFI inspect / scanPageHeadings / extractPages 端到端可用', () async {
    final temp = await Directory.systemTemp.createTemp('litang-ffi-pdf-');
    try {
      final srcPath = '${temp.path}${Platform.pathSeparator}plan.pdf';
      final outPath = '${temp.path}${Platform.pathSeparator}trimmed.pdf';
      await File(srcPath).writeAsBytes(_buildMinimalPdf());

      final platform = FfiPdfTrimPlatform(libraryPathOverride: dllPath);
      expect(
        FfiPdfTrimPlatform.isAvailable(libraryPathOverride: dllPath),
        isTrue,
      );

      final inspection = await platform.inspect(srcPath);
      expect(inspection, isNotNull);
      expect(inspection!.pageCount, 2);
      expect(inspection.outlines.length, 1);
      expect(inspection.outlines.first.title, '软件工程');
      expect(inspection.outlines.first.page, 2);

      final headings = await platform.scanPageHeadings(srcPath);
      expect(headings, isNotNull);
      expect(headings!.length, 2);
      expect(headings[0].lines, contains('Page One Heading'));
      expect(headings[1].lines, contains('Software Engineering'));

      final extractedCount = await platform.extractPages(
        inputs: <PdfExtractSource>[
          PdfExtractSource(
            path: srcPath,
            ranges: const <PdfPageRange>[PdfPageRange(2, 2)],
          ),
        ],
        outputPath: outPath,
      );
      expect(extractedCount, 1);
      expect(File(outPath).existsSync(), isTrue);

      final verify = await platform.inspect(outPath);
      expect(verify?.pageCount, 1);
      final verifyHeadings = await platform.scanPageHeadings(outPath);
      expect(verifyHeadings?.single.lines, contains('Software Engineering'));
    } finally {
      await temp.delete(recursive: true);
    }
  }, skip: !hasDll);
}
