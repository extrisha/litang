import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

import 'pdf_trim_service.dart';
import 'training_plan_repository.dart';

typedef _AllocNative = Pointer<Uint8> Function(Size size);
typedef _AllocDart = Pointer<Uint8> Function(int size);

typedef _FreeNative = Void Function(Pointer<Uint8> ptr, Size size);
typedef _FreeDart = void Function(Pointer<Uint8> ptr, int size);

typedef _FreeStringNative = Void Function(Pointer<Uint8> ptr);
typedef _FreeStringDart = void Function(Pointer<Uint8> ptr);

typedef _PdfCallNative = Pointer<Uint8> Function(Pointer<Uint8> input);
typedef _PdfCallDart = Pointer<Uint8> Function(Pointer<Uint8> input);

const List<String> _requiredSymbols = <String>[
  'litang_pdf_alloc',
  'litang_pdf_free',
  'litang_pdf_free_string',
  'litang_pdf_inspect',
  'litang_pdf_scan_headings',
  'litang_pdf_extract_pages',
];

/// 基于 Rust (`native/pdf_trim`) 的跨平台 PDF 结构解析与裁切实现。
///
/// 通过 `dart:ffi` + `Isolate.run` 在后台线程执行原生调用，Windows、Android、
/// iOS 共用同一套 C ABI，不阻塞 UI 线程。
class FfiPdfTrimPlatform implements PdfTrimPlatform {
  const FfiPdfTrimPlatform({this.libraryPathOverride});

  /// 单测或自定义加载路径时使用。
  final String? libraryPathOverride;

  static final Map<String, bool> _availabilityCache = <String, bool>{};

  @visibleForTesting
  static void resetAvailabilityCache() => _availabilityCache.clear();

  /// 检查当前平台是否已加载或可打开 `litang_pdf_trim` 动态库（按路径缓存结果）。
  static bool isAvailable({String? libraryPathOverride}) {
    if (kIsWeb) return false;
    final key = libraryPathOverride ?? '';
    final cached = _availabilityCache[key];
    if (cached != null) return cached;
    var available = false;
    try {
      final lib = _openLibrary(libraryPathOverride);
      available =
          lib != null && _requiredSymbols.every((s) => lib.providesSymbol(s));
    } catch (_) {
      available = false;
    }
    _availabilityCache[key] = available;
    return available;
  }

  @override
  Future<PdfInspection?> inspect(String path) async {
    final res = await _invoke('litang_pdf_inspect', path);
    if (res == null) return null;
    if (res['ok'] != true) {
      throw TrainingPlanException((res['error'] ?? 'PDF 结构解析失败').toString());
    }
    final raw = res['data'];
    if (raw is! Map<String, dynamic>) return null;
    final pageCount = (raw['pageCount'] as num?)?.toInt() ?? 0;
    final rawOutlines = raw['outlines'] as List<dynamic>? ?? const [];
    final outlines = <PdfOutlineEntry>[];
    for (final item in rawOutlines) {
      if (item is! Map) continue;
      final title = (item['title'] ?? '').toString().trim();
      final page = (item['page'] as num?)?.toInt() ?? 0;
      final level = (item['level'] as num?)?.toInt() ?? 0;
      if (title.isNotEmpty && page > 0) {
        outlines.add(PdfOutlineEntry(title: title, page: page, level: level));
      }
    }
    return PdfInspection(pageCount: pageCount, outlines: outlines);
  }

  @override
  Future<List<PdfPageHeading>?> scanPageHeadings(String path) async {
    final res = await _invoke('litang_pdf_scan_headings', path);
    if (res == null) return null;
    if (res['ok'] != true) {
      throw TrainingPlanException((res['error'] ?? 'PDF 文本扫描失败').toString());
    }
    final raw = res['data'];
    if (raw is! List<dynamic>) return null;
    final headings = <PdfPageHeading>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final page = (item['page'] as num?)?.toInt() ?? 0;
      final lines = (item['lines'] as List<dynamic>? ?? const [])
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .toList();
      if (page > 0 && lines.isNotEmpty) {
        headings.add(PdfPageHeading(page: page, lines: lines));
      }
    }
    return headings;
  }

  @override
  Future<int?> extractPages({
    required List<PdfExtractSource> inputs,
    required String outputPath,
  }) async {
    final payload = jsonEncode(<String, dynamic>{
      'inputs': <Map<String, dynamic>>[
        for (final input in inputs)
          <String, dynamic>{
            'path': input.path,
            'ranges': <List<int>>[
              for (final r in input.ranges) <int>[r.start, r.end],
            ],
          },
      ],
      'outputPath': outputPath,
    });
    final res = await _invoke('litang_pdf_extract_pages', payload);
    if (res == null) return null;
    if (res['ok'] != true) {
      throw TrainingPlanException((res['error'] ?? 'PDF 裁切导出失败').toString());
    }
    final data = res['data'];
    if (data is Map<String, dynamic>) {
      return (data['pageCount'] as num?)?.toInt();
    }
    return null;
  }

  Future<Map<String, dynamic>?> _invoke(String symbol, String argument) {
    final override = libraryPathOverride;
    return Isolate.run(() => _invokeSync(override, symbol, argument));
  }
}

DynamicLibrary? _openLibrary(String? override) {
  if (override != null && override.isNotEmpty) {
    return DynamicLibrary.open(override);
  }
  if (Platform.isWindows) {
    return DynamicLibrary.open('litang_pdf_trim.dll');
  }
  if (Platform.isAndroid || Platform.isLinux) {
    return DynamicLibrary.open('liblitang_pdf_trim.so');
  }
  if (Platform.isIOS || Platform.isMacOS) {
    return DynamicLibrary.process();
  }
  return null;
}

Map<String, dynamic>? _invokeSync(
  String? override,
  String symbol,
  String argument,
) {
  final DynamicLibrary? lib;
  try {
    lib = _openLibrary(override);
  } catch (_) {
    return null;
  }
  if (lib == null || !_requiredSymbols.every(lib.providesSymbol)) {
    return null;
  }

  final alloc = lib.lookupFunction<_AllocNative, _AllocDart>(
    'litang_pdf_alloc',
  );
  final free = lib.lookupFunction<_FreeNative, _FreeDart>('litang_pdf_free');
  final freeString = lib.lookupFunction<_FreeStringNative, _FreeStringDart>(
    'litang_pdf_free_string',
  );
  final call = lib.lookupFunction<_PdfCallNative, _PdfCallDart>(symbol);

  final encoded = utf8.encode(argument);
  if (encoded.contains(0)) {
    return <String, dynamic>{'ok': false, 'error': '参数包含非法空字符'};
  }
  final bufSize = encoded.length + 1;
  final inPtr = alloc(bufSize);
  if (inPtr == nullptr) {
    return <String, dynamic>{'ok': false, 'error': '原生内存分配失败'};
  }
  Pointer<Uint8> outPtr = nullptr;
  try {
    final view = inPtr.asTypedList(bufSize);
    view.setRange(0, encoded.length, encoded);
    view[encoded.length] = 0;

    outPtr = call(inPtr);
    if (outPtr == nullptr) {
      return <String, dynamic>{'ok': false, 'error': '原生调用返回空指针'};
    }
    var len = 0;
    while (outPtr[len] != 0) {
      len++;
    }
    final jsonText = utf8.decode(outPtr.asTypedList(len));
    final decoded = jsonDecode(jsonText);
    if (decoded is Map<String, dynamic>) {
      return decoded;
    }
    return <String, dynamic>{'ok': false, 'error': '原生返回格式异常'};
  } catch (e) {
    return <String, dynamic>{'ok': false, 'error': '原生返回解析失败：$e'};
  } finally {
    free(inPtr, bufSize);
    if (outPtr != nullptr) {
      freeString(outPtr);
    }
  }
}
