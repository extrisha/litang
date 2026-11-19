import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/cache_store.dart';
import 'package:project_usst/data/jwc/pdf_trim_service.dart';
import 'package:project_usst/data/jwc/training_plan_repository.dart';

class _Adapter implements HttpClientAdapter {
  final bodies = <String, List<int>>{};
  final calls = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancelFuture,
  ) async {
    calls.add(options.uri.path);
    final body = bodies[options.uri.path];
    return ResponseBody.fromBytes(
      body ?? utf8.encode('not found'),
      body == null ? 404 : 200,
      headers: {
        Headers.contentLengthHeader: ['${body?.length ?? 9}'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _FakePdfTrimPlatform implements PdfTrimPlatform {
  final Map<String, PdfInspection> inspections = <String, PdfInspection>{};
  final Map<String, List<PdfPageHeading>> headingsByKey =
      <String, List<PdfPageHeading>>{};
  final List<({List<PdfExtractSource> inputs, String outputPath})> extracts =
      [];

  @override
  Future<PdfInspection?> inspect(String path) async {
    for (final entry in inspections.entries) {
      if (path.contains(entry.key) ||
          File(path).readAsStringSync().contains(entry.key)) {
        return entry.value;
      }
    }
    return null;
  }

  @override
  Future<List<PdfPageHeading>?> scanPageHeadings(String path) async {
    for (final entry in headingsByKey.entries) {
      if (path.contains(entry.key) ||
          File(path).readAsStringSync().contains(entry.key)) {
        return entry.value;
      }
    }
    return null;
  }

  @override
  Future<int?> extractPages({
    required List<PdfExtractSource> inputs,
    required String outputPath,
  }) async {
    extracts.add((inputs: inputs, outputPath: outputPath));
    var total = 0;
    for (final input in inputs) {
      for (final r in input.ranges) {
        total += r.length;
      }
    }
    final out = File(outputPath);
    await out.parent.create(recursive: true);
    await out.writeAsString('%PDF-1.7\ntrimmed-$total');
    return total;
  }
}

void main() {
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('litang-trim-test-');
    CacheStore.directoryOverride = () async => directory;
    CacheStore.clearMemory();
  });

  tearDown(() async {
    CacheStore.directoryOverride = null;
    CacheStore.clearMemory();
    await directory.delete(recursive: true);
  });

  test('招生大类识别与学号推算年级', () {
    for (final category in <String>[
      '工科试验班(智能化制造类)',
      '工科试验班（电子与信息类）',
      '2025级工科试验班(电子与信息类)培养方案',
      '电子与信息类',
      '理科试验班',
      '经济管理试验班',
      '新闻传播学类',
      '设计学类',
    ]) {
      expect(
        PdfTrimService.isBroadCategory(category),
        isTrue,
        reason: category,
      );
    }
    expect(PdfTrimService.isBroadCategory('计算机科学与技术'), isFalse);
    expect(PdfTrimService.isBroadCategory('医学信息工程'), isFalse);

    expect(PdfTrimService.cohortFromStudentId('2512345678'), 2025);
    expect(PdfTrimService.cohortFromStudentId('2400112233'), 2024);
    expect(PdfTrimService.cohortFromStudentId('abc'), isNull);
    expect(PdfTrimService.cohortFromStudentId('9912345678'), isNull);
  });

  test('书签区间匹配：精确专业、带方向消歧、二级书签跳过与多方向合并', () {
    const inspection = PdfInspection(
      pageCount: 515,
      outlines: <PdfOutlineEntry>[
        PdfOutlineEntry(title: '2025级本科专业大类与对应专业一览表', page: 3),
        PdfOutlineEntry(title: '学科基础课程(大类阶段)', page: 8),
        PdfOutlineEntry(title: '医学信息工程(2905)', page: 100),
        PdfOutlineEntry(title: '一、培养目标', page: 100, level: 1),
        PdfOutlineEntry(title: '七、课程设置及学分分布', page: 105, level: 1),
        PdfOutlineEntry(title: '生物医学工程(2901)', page: 115),
        PdfOutlineEntry(title: '生物医学工程(卓越班)(2908)', page: 130),
        PdfOutlineEntry(title: '机械设计制造及其自动化(中德合作)(2302)', page: 200),
        PdfOutlineEntry(title: '机械设计制造及其自动化(中英合作)(2402)', page: 215),
        PdfOutlineEntry(title: '附表1：', page: 500),
      ],
    );

    final medInfo = PdfTrimService.matchMajorRanges(inspection, '医学信息工程');
    expect(medInfo.ranges, const <PdfPageRange>[PdfPageRange(100, 114)]);

    final rehab = PdfTrimService.matchMajorRanges(
      const PdfInspection(
        pageCount: 515,
        outlines: <PdfOutlineEntry>[
          PdfOutlineEntry(title: '生物医学工程(卓越班)(2908)', page: 140),
          PdfOutlineEntry(title: '康复工程(2910)', page: 156),
          PdfOutlineEntry(title: '智能医学工程(2911)', page: 168),
        ],
      ),
      '康复工程',
    );
    expect(rehab.ranges, const <PdfPageRange>[PdfPageRange(156, 167)]);

    final bmeNormal = PdfTrimService.matchMajorRanges(inspection, '生物医学工程');
    expect(bmeNormal.ranges, const <PdfPageRange>[PdfPageRange(115, 129)]);

    final bmeEx = PdfTrimService.matchMajorRanges(inspection, '生物医学工程（卓越班）');
    expect(bmeEx.ranges, const <PdfPageRange>[PdfPageRange(130, 199)]);

    final mechBoth = PdfTrimService.matchMajorRanges(inspection, '机械设计制造及其自动化');
    expect(mechBoth.ranges, const <PdfPageRange>[PdfPageRange(200, 499)]);
    expect(mechBoth.titles, hasLength(2));

    final mechDe = PdfTrimService.matchMajorRanges(
      inspection,
      '机械设计制造及其自动化(中德合作)',
    );
    expect(mechDe.ranges, const <PdfPageRange>[PdfPageRange(200, 214)]);

    final broad = PdfTrimService.matchBroadCategoryRanges(inspection);
    expect(broad.ranges, const <PdfPageRange>[PdfPageRange(3, 99)]);
  });

  test('具体专业按上册命中即停、未中再下册，裁切后删除完整临时文件并复用缓存', () async {
    final adapter = _Adapter()
      ..bodies['/v1.pdf'] = utf8.encode('%PDF-1.7\nvol1')
      ..bodies['/v2.pdf'] = utf8.encode('%PDF-1.7\nvol2');
    final platform = _FakePdfTrimPlatform()
      ..inspections['vol1'] = const PdfInspection(
        pageCount: 300,
        outlines: <PdfOutlineEntry>[
          PdfOutlineEntry(title: '土木工程(1701)', page: 10),
          PdfOutlineEntry(title: '环境工程(1703)', page: 25),
        ],
      )
      ..inspections['vol2'] = const PdfInspection(
        pageCount: 300,
        outlines: <PdfOutlineEntry>[
          PdfOutlineEntry(title: '医学信息工程(2905)', page: 40),
          PdfOutlineEntry(title: '生物医学工程(2901)', page: 55),
        ],
      );

    final repo = TrainingPlanRepository(
      client: Dio()..httpClientAdapter = adapter,
      directory: directory,
      trimService: PdfTrimService(platform: platform),
    );
    final catalog = <TrainingPlan>[
      TrainingPlan(
        title: '2025级本科培养计划-上册.pdf',
        url: Uri.parse('https://jwc.usst.edu.cn/v1.pdf'),
      ),
      TrainingPlan(
        title: '2025级本科培养计划-下册.pdf',
        url: Uri.parse('https://jwc.usst.edu.cn/v2.pdf'),
      ),
    ];

    // 上册命中「土木工程」-> 不应请求 /v2.pdf
    final hitVol1 = await repo.resolveForMajor(
      catalog: catalog,
      major: '土木工程',
      cohort: 2025,
    );
    expect(hitVol1.meta?.trimmed, isTrue);
    expect(hitVol1.meta?.pageCount, 15);
    expect(adapter.calls, <String>['/v1.pdf']);

    // 再次打开同一专业直接走本地裁切缓存，不再发起 HTTP 请求
    final cachedHit = await repo.resolveForMajor(
      catalog: catalog,
      major: '土木工程',
      cohort: 2025,
    );
    expect(cachedHit.path, hitVol1.path);
    expect(adapter.calls, <String>['/v1.pdf']);

    // 上册未命中的「医学信息工程」-> 利用上册已缓存书签直接跳过重下，转到下册裁切
    final hitVol2 = await repo.resolveForMajor(
      catalog: catalog,
      major: '医学信息工程',
      cohort: 2025,
    );
    expect(hitVol2.meta?.trimmed, isTrue);
    expect(hitVol2.meta?.pageCount, 15);
    expect(adapter.calls, <String>['/v1.pdf', '/v2.pdf']);

    // 完整临时大文件（tmp_*.full.pdf）已清理，不占空间
    final files = await Directory('${directory.path}/training-plans')
        .list()
        .map((e) => e.uri.pathSegments.last)
        .toList();
    expect(files.any((name) => name.startsWith('tmp_')), isFalse);
  });

  test('招生大类合并一览表与学科基础课程(大类阶段)为单一精简 PDF', () async {
    final adapter = _Adapter()
      ..bodies['/overview.pdf'] = utf8.encode('%PDF-1.7\noverview')
      ..bodies['/basic.pdf'] = utf8.encode('%PDF-1.7\nbasic');
    final platform = _FakePdfTrimPlatform()
      ..inspections['overview'] = const PdfInspection(
        pageCount: 2,
        outlines: <PdfOutlineEntry>[],
      )
      ..inspections['basic'] = const PdfInspection(
        pageCount: 4,
        outlines: <PdfOutlineEntry>[
          PdfOutlineEntry(title: '学科基础课程(大类阶段)', page: 1),
        ],
      );

    final repo = TrainingPlanRepository(
      client: Dio()..httpClientAdapter = adapter,
      directory: directory,
      trimService: PdfTrimService(platform: platform),
    );
    final catalog = <TrainingPlan>[
      TrainingPlan(
        title: '2025级本科专业大类与对应专业一览表.pdf',
        url: Uri.parse('https://jwc.usst.edu.cn/overview.pdf'),
      ),
      TrainingPlan(
        title: '学科基础课程(大类阶段).pdf',
        url: Uri.parse('https://jwc.usst.edu.cn/basic.pdf'),
      ),
    ];

    final res = await repo.resolveForMajor(
      catalog: catalog,
      major: '工科试验班(电子与信息类)',
      cohort: 2025,
    );
    expect(res.meta?.trimmed, isTrue);
    expect(res.meta?.pageCount, 6);
    expect(platform.extracts.single.inputs, hasLength(2));
  });

  test('2026级无专业书签时自动降级扫描页首标题定位并裁切，支持大类合并上下册', () async {
    final adapter = _Adapter()
      ..bodies['/2026_up.pdf'] = utf8.encode('%PDF-1.7\nvol26_up')
      ..bodies['/2026_down.pdf'] = utf8.encode('%PDF-1.7\nvol26_down');
    final platform = _FakePdfTrimPlatform()
      ..inspections['vol26_up'] = const PdfInspection(
        pageCount: 440,
        // 模拟 2026 级仅保留碎节书签、没有专业名书签
        outlines: <PdfOutlineEntry>[
          PdfOutlineEntry(title: '(一)通识教育课程', page: 244),
          PdfOutlineEntry(title: '八、课程体系与毕业要求关系矩阵', page: 247),
        ],
      )
      ..inspections['vol26_down'] = const PdfInspection(
        pageCount: 400,
        outlines: <PdfOutlineEntry>[],
      )
      ..headingsByKey['vol26_up'] = const <PdfPageHeading>[
        PdfPageHeading(page: 1, lines: <String>['2026', '本科培养计划', '（上册）']),
        PdfPageHeading(page: 2, lines: <String>['目 录', '管理科学(1306)……221']),
        PdfPageHeading(
          page: 221,
          lines: <String>['221', '管理科学(1306)', '制定：房志明', '一、培养目标'],
        ),
        PdfPageHeading(
          page: 235,
          lines: <String>['235', '工商管理(1312)', '一、培养目标'],
        ),
      ];

    final repo = TrainingPlanRepository(
      client: Dio()..httpClientAdapter = adapter,
      directory: directory,
      trimService: PdfTrimService(platform: platform),
    );
    final catalog = <TrainingPlan>[
      TrainingPlan(
        title: '2026本科培养计划（上册）.pdf',
        url: Uri.parse('https://jwc.usst.edu.cn/2026_up.pdf'),
      ),
      TrainingPlan(
        title: '2026本科培养计划（下册）.pdf',
        url: Uri.parse('https://jwc.usst.edu.cn/2026_down.pdf'),
      ),
    ];

    final trimmed = await repo.resolveForMajor(
      catalog: catalog,
      major: '管理科学(1306)',
      cohort: 2026,
    );
    expect(trimmed.meta?.trimmed, isTrue);
    expect(trimmed.meta?.ranges, const <PdfPageRange>[PdfPageRange(221, 234)]);
    expect(trimmed.meta?.pageCount, 14);
    expect(adapter.calls, <String>['/2026_up.pdf']);

    // 合并上下册
    final merged = await repo.mergeCohortVolumes(
      catalog: catalog,
      cohort: 2026,
    );
    expect(File(merged.path).existsSync(), isTrue);
    expect(platform.extracts.last.inputs, hasLength(2));
  });

  test('裁切失败或未命中后重试：缓存书签索引并保留临时分册，避免反复下载', () async {
    final adapter = _Adapter()
      ..bodies['/v1.pdf'] = utf8.encode('%PDF-1.7\nvol1')
      ..bodies['/v2.pdf'] = utf8.encode('%PDF-1.7\nvol2');
    final basePlatform = _FakePdfTrimPlatform()
      ..inspections['vol1'] = const PdfInspection(
        pageCount: 300,
        outlines: <PdfOutlineEntry>[
          PdfOutlineEntry(title: '土木工程(1701)', page: 10),
        ],
      )
      ..inspections['vol2'] = const PdfInspection(
        pageCount: 300,
        outlines: <PdfOutlineEntry>[
          PdfOutlineEntry(title: '康复工程(2910)', page: 156),
          PdfOutlineEntry(title: '智能医学工程(2911)', page: 168),
        ],
      );

    var failExtract = true;
    final platform = _ToggleExtractPlatform(basePlatform, () => failExtract);

    final repo = TrainingPlanRepository(
      client: Dio()..httpClientAdapter = adapter,
      directory: directory,
      trimService: PdfTrimService(platform: platform),
    );
    final catalog = <TrainingPlan>[
      TrainingPlan(
        title: '2025级本科培养计划-上册.pdf',
        url: Uri.parse('https://jwc.usst.edu.cn/v1.pdf'),
      ),
      TrainingPlan(
        title: '2025级本科培养计划-下册.pdf',
        url: Uri.parse('https://jwc.usst.edu.cn/v2.pdf'),
      ),
    ];

    await expectLater(
      repo.resolveForMajor(catalog: catalog, major: '康复工程', cohort: 2025),
      throwsA(isA<TrainingPlanException>()),
    );
    expect(adapter.calls, <String>['/v1.pdf', '/v2.pdf']);

    // 第二次重试：上册已缓存书签确认不含康复工程直接跳过，下册复用已下载临时文件，零网络请求！
    failExtract = false;
    final ok = await repo.resolveForMajor(
      catalog: catalog,
      major: '康复工程',
      cohort: 2025,
    );
    expect(ok.meta?.trimmed, isTrue);
    expect(ok.meta?.pageCount, 12);
    expect(adapter.calls, <String>['/v1.pdf', '/v2.pdf']);
  });
}

class _ToggleExtractPlatform implements PdfTrimPlatform {
  _ToggleExtractPlatform(this._inner, this._shouldFail);

  final _FakePdfTrimPlatform _inner;
  final bool Function() _shouldFail;

  @override
  Future<PdfInspection?> inspect(String path) => _inner.inspect(path);

  @override
  Future<List<PdfPageHeading>?> scanPageHeadings(String path) =>
      _inner.scanPageHeadings(path);

  @override
  Future<int?> extractPages({
    required List<PdfExtractSource> inputs,
    required String outputPath,
  }) async {
    if (_shouldFail()) {
      throw const TrainingPlanException('PDF 裁切导出失败：模拟异常');
    }
    return _inner.extractPages(inputs: inputs, outputPath: outputPath);
  }
}
