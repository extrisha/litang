import 'package:flutter/services.dart';

import 'pdf_trim_ffi.dart';
import 'training_plan_repository.dart';

/// PDF 书签条目（1-based 页码）。
class PdfOutlineEntry {
  const PdfOutlineEntry({
    required this.title,
    required this.page,
    this.level = 0,
  });

  final String title;
  final int page;
  final int level;
}

/// PDF 页面顶部文本行（无专业书签时的兜底识别输入）。
class PdfPageHeading {
  const PdfPageHeading({required this.page, required this.lines});

  final int page;
  final List<String> lines;
}

/// PDF 结构检查结果。
class PdfInspection {
  const PdfInspection({required this.pageCount, required this.outlines});

  final int pageCount;
  final List<PdfOutlineEntry> outlines;
}

/// 1-based 闭区间页码范围 `[start, end]`。
class PdfPageRange {
  const PdfPageRange(this.start, this.end);

  final int start;
  final int end;

  int get length => end >= start ? end - start + 1 : 0;

  @override
  bool operator ==(Object other) =>
      other is PdfPageRange && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);

  @override
  String toString() => start == end ? 'p.$start' : 'p.$start-$end';
}

/// 裁切/合并输入源。
class PdfExtractSource {
  const PdfExtractSource({required this.path, required this.ranges});

  final String path;
  final List<PdfPageRange> ranges;
}

/// 裁切结果元信息（用于界面提示已裁范围）。
class PdfTrimMeta {
  const PdfTrimMeta({
    required this.trimmed,
    required this.pageCount,
    required this.sourcePageCount,
    required this.matchedTitles,
    required this.ranges,
  });

  final bool trimmed;
  final int pageCount;
  final int sourcePageCount;
  final List<String> matchedTitles;
  final List<PdfPageRange> ranges;
}

/// 原生 PDF 通道抽象（单测可注入假实现）。
abstract class PdfTrimPlatform {
  Future<PdfInspection?> inspect(String path);

  Future<List<PdfPageHeading>?> scanPageHeadings(String path) async => null;

  Future<int?> extractPages({
    required List<PdfExtractSource> inputs,
    required String outputPath,
  });
}

class MethodChannelPdfTrimPlatform implements PdfTrimPlatform {
  const MethodChannelPdfTrimPlatform([
    this.channel = const MethodChannel('litang/pdf_trim'),
  ]);

  final MethodChannel channel;

  @override
  Future<PdfInspection?> inspect(String path) async {
    try {
      final raw = await channel.invokeMapMethod<String, dynamic>(
        'inspect',
        <String, dynamic>{'path': path},
      );
      if (raw == null) return null;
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
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e) {
      throw TrainingPlanException('PDF 结构解析失败：${e.message ?? e.code}');
    }
  }

  @override
  Future<List<PdfPageHeading>?> scanPageHeadings(String path) async {
    try {
      final raw = await channel.invokeListMethod<dynamic>(
        'scanPageHeadings',
        <String, dynamic>{'path': path},
      );
      if (raw == null) return null;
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
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e) {
      throw TrainingPlanException('PDF 文本扫描失败：${e.message ?? e.code}');
    }
  }

  @override
  Future<int?> extractPages({
    required List<PdfExtractSource> inputs,
    required String outputPath,
  }) async {
    try {
      final raw = await channel.invokeMapMethod<String, dynamic>(
        'extractPages',
        <String, dynamic>{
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
        },
      );
      return (raw?['pageCount'] as num?)?.toInt();
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e) {
      throw TrainingPlanException('PDF 裁切导出失败：${e.message ?? e.code}');
    }
  }
}

/// 自动选择 PDF 原生实现：优先使用跨平台 Rust FFI，未打包动态库时回退到 MethodChannel。
class AutoPdfTrimPlatform implements PdfTrimPlatform {
  const AutoPdfTrimPlatform({
    this.ffi = const FfiPdfTrimPlatform(),
    this.channel = const MethodChannelPdfTrimPlatform(),
  });

  final FfiPdfTrimPlatform ffi;
  final PdfTrimPlatform channel;

  bool get _ffiReady => FfiPdfTrimPlatform.isAvailable(
    libraryPathOverride: ffi.libraryPathOverride,
  );

  @override
  Future<PdfInspection?> inspect(String path) async {
    if (_ffiReady) {
      final res = await ffi.inspect(path);
      if (res != null) return res;
    }
    return channel.inspect(path);
  }

  @override
  Future<List<PdfPageHeading>?> scanPageHeadings(String path) async {
    if (_ffiReady) {
      final res = await ffi.scanPageHeadings(path);
      if (res != null) return res;
    }
    return channel.scanPageHeadings(path);
  }

  @override
  Future<int?> extractPages({
    required List<PdfExtractSource> inputs,
    required String outputPath,
  }) async {
    if (_ffiReady) {
      final res = await ffi.extractPages(
        inputs: inputs,
        outputPath: outputPath,
      );
      if (res != null) return res;
    }
    return channel.extractPages(inputs: inputs, outputPath: outputPath);
  }
}

/// 培养计划专业识别与 PDF 页码匹配服务。
class PdfTrimService {
  const PdfTrimService({this.platform = const AutoPdfTrimPlatform()});

  final PdfTrimPlatform platform;

  /// 上理本科招生大类（大一分流前在教务系统中的专业名）。
  static const List<String> broadCategories = <String>[
    '工科试验班(智能化制造类)',
    '工科试验班(电子与信息类)',
    '理科试验班',
    '经济管理试验班',
    '新闻传播学类',
    '设计学类',
  ];

  static const List<String> _broadShortAliases = <String>[
    '智能化制造类',
    '电子与信息类',
    '理科试验班',
    '经济管理试验班',
    '新闻传播学类',
    '设计学类',
  ];

  static String _normalizeForMatch(String value) {
    final cleaned = stripOutlineCode(value)
        .replaceAll('（', '(')
        .replaceAll('）', ')')
        .replaceAll(RegExp(r'\(总学分[^)]*\)'), '')
        .replaceAll(RegExp(r'\(\s*\)'), '');
    return TrainingPlan.normalizedMajor(cleaned)
        .replaceAll(RegExp(r'\(\s*\)'), '');
  }

  static bool isBroadCategory(String major) {
    final norm = _normalizeForMatch(major);
    if (norm.isEmpty) return false;
    if (broadCategories.any((c) => _normalizeForMatch(c) == norm)) {
      return true;
    }
    return _broadShortAliases.any((alias) => norm.contains(alias));
  }

  /// 从学号前两位推导入学年份（如 `2512345678` -> `2025`）。
  static int? cohortFromStudentId(String? studentId) {
    final id = (studentId ?? '').trim();
    final m = RegExp(r'^(\d{2})\d{6,}$').firstMatch(id);
    if (m == null) return null;
    final year = 2000 + int.parse(m.group(1)!);
    if (year < 2018 || year > 2035) return null;
    return year;
  }

  /// 剥离书签或教务专业名末尾的专业代码（如 `医学信息工程(2905)` -> `医学信息工程`）。
  static String stripOutlineCode(String title) =>
      title.replaceAll(RegExp(r'[（(]\d{3,6}[）)]\s*$'), '').trim();

  static String _stripAllParens(String value) => value
      .replaceAll('（', '(')
      .replaceAll('）', ')')
      .replaceAll(RegExp(r'\([^)]*\)'), '')
      .trim();

  static final RegExp _headingWithCodePattern = RegExp(
    r'^(.{2,40}?)[（(](\d{4})[）)]$',
  );

  /// 当 PDF 缺少专业级书签（如 2026 级仅保留碎节书签，或 2024 级无书签）时，
  /// 从每页顶部提取 `专业名(4位代码)` 或 `一、培养目标` 所在起始页构造等价大纲。
  static PdfInspection headingsToInspection(
    int pageCount,
    List<PdfPageHeading> headings,
  ) {
    final entries = <PdfOutlineEntry>[];
    for (final h in headings) {
      // 跳过纯目录页（含密集省略号或「目 录」）
      final joined = h.lines.join(' ');
      if (joined.contains('目录') ||
          joined.contains('目 录') ||
          joined.contains('……') ||
          joined.contains('....')) {
        continue;
      }

      String? detectedTitle;
      for (final line in h.lines.take(5)) {
        if (RegExp(r'^\d+$').hasMatch(line)) continue;
        final m = _headingWithCodePattern.firstMatch(line);
        if (m != null && !line.contains('：') && !line.contains('学分')) {
          detectedTitle = line;
          break;
        }
      }

      // 若本页有「一、培养目标」但标题没带 4 位代码，取其上方的短标题行
      if (detectedTitle == null) {
        final goalIdx = h.lines.indexWhere((l) => l.startsWith('一、培养目标'));
        if (goalIdx > 0) {
          for (var i = 0; i < goalIdx; i++) {
            final cand = h.lines[i];
            if (RegExp(r'^\d+$').hasMatch(cand)) continue;
            if (cand.startsWith('制定') ||
                cand.startsWith('审核') ||
                cand.startsWith('审批')) {
              continue;
            }
            if (cand.length >= 2 && cand.length <= 36) {
              detectedTitle = cand;
              break;
            }
          }
        }
      }

      if (detectedTitle != null) {
        entries.add(PdfOutlineEntry(title: detectedTitle, page: h.page));
      }
    }
    return PdfInspection(pageCount: pageCount, outlines: entries);
  }

  static List<({PdfOutlineEntry entry, PdfPageRange span})> _topLevelSpans(
    PdfInspection inspection,
  ) {
    if (inspection.pageCount <= 0 || inspection.outlines.isEmpty) {
      return const [];
    }
    var minLevel = inspection.outlines.first.level;
    for (final o in inspection.outlines) {
      if (o.level < minLevel) minLevel = o.level;
    }
    final top = inspection.outlines.where((o) => o.level == minLevel).toList()
      ..sort((a, b) => a.page.compareTo(b.page));
    final spans = <({PdfOutlineEntry entry, PdfPageRange span})>[];
    for (var i = 0; i < top.length; i++) {
      final start = top[i].page.clamp(1, inspection.pageCount);
      var end = inspection.pageCount;
      for (var j = i + 1; j < top.length; j++) {
        if (top[j].page > start) {
          end = top[j].page - 1;
          break;
        }
      }
      if (end < start) end = start;
      spans.add((entry: top[i], span: PdfPageRange(start, end)));
    }
    return spans;
  }

  /// 合并相邻或重叠的页码区间。
  static List<PdfPageRange> mergeRanges(List<PdfPageRange> ranges) {
    if (ranges.isEmpty) return const [];
    final sorted = List<PdfPageRange>.of(ranges)
      ..sort((a, b) => a.start.compareTo(b.start));
    final merged = <PdfPageRange>[sorted.first];
    for (var i = 1; i < sorted.length; i++) {
      final prev = merged.last;
      final cur = sorted[i];
      if (cur.start <= prev.end + 1) {
        merged[merged.length - 1] = PdfPageRange(
          prev.start,
          cur.end > prev.end ? cur.end : prev.end,
        );
      } else {
        merged.add(cur);
      }
    }
    return merged;
  }

  /// 在汇编 PDF 书签（或扫描出的页首标题）中匹配具体专业对应的页码区间。
  static ({List<PdfPageRange> ranges, List<String> titles}) matchMajorRanges(
    PdfInspection inspection,
    String major,
  ) {
    final targetNorm = _normalizeForMatch(major);
    if (targetNorm.isEmpty) {
      return (ranges: const [], titles: const []);
    }
    final spans = _topLevelSpans(inspection);
    if (spans.isEmpty) {
      return (ranges: const [], titles: const []);
    }

    final exactRanges = <PdfPageRange>[];
    final exactTitles = <String>[];
    for (final item in spans) {
      final entryNorm = _normalizeForMatch(item.entry.title);
      if (entryNorm == targetNorm) {
        exactRanges.add(item.span);
        exactTitles.add(item.entry.title);
      }
    }
    if (exactRanges.isNotEmpty) {
      return (ranges: mergeRanges(exactRanges), titles: exactTitles);
    }

    // 去括号基础名匹配（兼顾教务专业名与书签在方向括号上的差异）。
    final targetBase = _normalizeForMatch(_stripAllParens(major));
    if (targetBase.isNotEmpty) {
      final baseRanges = <PdfPageRange>[];
      final baseTitles = <String>[];
      for (final item in spans) {
        final entryBase = _normalizeForMatch(_stripAllParens(item.entry.title));
        if (entryBase == targetBase) {
          baseRanges.add(item.span);
          baseTitles.add(item.entry.title);
        }
      }
      if (baseRanges.isNotEmpty) {
        return (ranges: mergeRanges(baseRanges), titles: baseTitles);
      }
    }

    return (ranges: const [], titles: const []);
  }

  /// 在汇编 PDF 书签中匹配大类通用的「专业大类与对应专业一览表」与「学科基础课程(大类阶段)」。
  static ({List<PdfPageRange> ranges, List<String> titles})
  matchBroadCategoryRanges(PdfInspection inspection) {
    final spans = _topLevelSpans(inspection);
    if (spans.isEmpty) {
      return (ranges: const [], titles: const []);
    }
    final ranges = <PdfPageRange>[];
    final titles = <String>[];
    for (final item in spans) {
      final t = item.entry.title;
      if (t.contains('专业大类与对应专业一览表') || t.contains('学科基础课程')) {
        ranges.add(item.span);
        titles.add(t);
      }
    }
    return (ranges: mergeRanges(ranges), titles: titles);
  }
}
