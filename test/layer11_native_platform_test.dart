import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/jwc/jwgl_schedule.dart';
import 'package:project_usst/data/jwc/pdf_trim_ffi.dart';
import 'package:project_usst/data/jwc/pdf_trim_service.dart';
import 'package:project_usst/data/jwc/training_plan_repository.dart';
import 'package:project_usst/services/weather_service.dart';

class _FakeFallbackChannel implements PdfTrimPlatform {
  final List<String> calls = <String>[];

  @override
  Future<PdfInspection?> inspect(String path) async {
    calls.add('inspect:$path');
    return const PdfInspection(pageCount: 1, outlines: <PdfOutlineEntry>[]);
  }

  @override
  Future<List<PdfPageHeading>?> scanPageHeadings(String path) async {
    calls.add('scan:$path');
    return const <PdfPageHeading>[
      PdfPageHeading(page: 1, lines: <String>['Fallback']),
    ];
  }

  @override
  Future<int?> extractPages({
    required List<PdfExtractSource> inputs,
    required String outputPath,
  }) async {
    calls.add('extract:$outputPath');
    return 1;
  }
}

void main() {
  String readText(String path) => File(path).readAsStringSync();

  group('1. Dart ↔ Kotlin 小组件契约与健壮性', () {
    test('LEGACY_PERIODS 与 JwglSchedule.periodStrings 13 节作息完全一致', () {
      final provider = readText(
        'android/app/src/main/kotlin/com/example/project_usst/TodayScheduleWidgetProvider.kt',
      );
      final block = RegExp(
        r'private val LEGACY_PERIODS: List<Period> = listOf\(([\s\S]*?)\n\s*\)',
      ).firstMatch(provider)?.group(1);
      expect(block, isNotNull);

      final matches = RegExp(r'Period\(([^,]+),\s*([^)]+)\)')
          .allMatches(block!);
      int evalExpr(String expr) {
        final parts = expr.split('+').map((s) => s.trim()).toList();
        var sum = 0;
        for (final p in parts) {
          if (p.contains('*')) {
            final mul = p.split('*').map((s) => int.parse(s.trim())).toList();
            sum += mul[0] * mul[1];
          } else {
            sum += int.parse(p);
          }
        }
        return sum;
      }

      String fmtMin(int m) =>
          '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';

      final kotlinPeriods = <String>[
        for (final m in matches)
          '${fmtMin(evalExpr(m.group(1)!))}-${fmtMin(evalExpr(m.group(2)!))}',
      ];
      expect(kotlinPeriods, JwglSchedule.periodStrings);
    });

    test('WeatherFetcher.kt 与 WeatherService 降水/降雪码表一致且具备单飞保护', () {
      final kt = readText(
        'android/app/src/main/kotlin/com/example/project_usst/WeatherFetcher.kt',
      );
      final wetBlock = RegExp(
        r'private fun isCmaWet\(code: Int\): Boolean = code in setOf\(([\s\S]*?)\)',
      ).firstMatch(kt)?.group(1);
      final snowBlock = RegExp(
        r'private fun isCmaSnow\(code: Int\): Boolean = code in setOf\(([\s\S]*?)\)',
      ).firstMatch(kt)?.group(1);
      expect(wetBlock, isNotNull);
      expect(snowBlock, isNotNull);

      final ktWet = RegExp(r'\d+')
          .allMatches(wetBlock!)
          .map((m) => int.parse(m.group(0)!))
          .toSet();
      final ktSnow = RegExp(r'\d+')
          .allMatches(snowBlock!)
          .map((m) => int.parse(m.group(0)!))
          .toSet();

      for (var code = 0; code <= 35; code++) {
        expect(
          ktWet.contains(code),
          WeatherService.isCmaWet(code),
          reason: 'wet $code',
        );
        expect(
          ktSnow.contains(code),
          WeatherService.isCmaSnow(code),
          reason: 'snow $code',
        );
      }
      expect(kt, contains('refreshInFlight.compareAndSet(false, true)'));
    });

    test('WidgetData 未来日取首节课且避免 null 字符串污染；服务与 Provider 守卫完整', () {
      final dataKt = readText(
        'android/app/src/main/kotlin/com/example/project_usst/WidgetData.kt',
      );
      expect(dataKt, contains('fun optCleanString('));
      expect(dataKt, contains('if (future) all.firstOrNull()'));

      final serviceKt = readText(
        'android/app/src/main/kotlin/com/example/project_usst/TodayScheduleWidgetService.kt',
      );
      expect(serviceKt, contains('R.id.item_course_teacher'));
      expect(serviceKt, contains('setTextColor(R.id.item_course_teacher'));
      expect(serviceKt, contains('setTextViewText(R.id.item_course_name, "")'));
      expect(serviceKt, contains('parsed.scheme == "litang"'));

      final mainProviderKt = readText(
        'android/app/src/main/kotlin/com/example/project_usst/TodayScheduleWidgetProvider.kt',
      );
      expect(
        mainProviderKt,
        contains(
          'intent.getIntArrayExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS) == null',
        ),
      );
      expect(
        mainProviderKt,
        contains('WidgetScheduleAlarms.cancelIfOrphaned(context)'),
      );
      expect(mainProviderKt, contains('override fun onDisabled('));

      final compactProviderKt = readText(
        'android/app/src/main/kotlin/com/example/project_usst/TodayCompactWidgetProvider.kt',
      );
      expect(
        compactProviderKt,
        contains('WidgetScheduleAlarms.cancelIfOrphaned(context)'),
      );
      expect(compactProviderKt, contains('override fun onDisabled('));

      final alarmsKt = readText(
        'android/app/src/main/kotlin/com/example/project_usst/WidgetScheduleAlarms.kt',
      );
      expect(alarmsKt, contains('fun cancelIfOrphaned('));
      expect(alarmsKt, contains('if (hour !in 0..23 || minute !in 0..59)'));
    });

    test('DownloadExportHandler 与 PdfTrimHandler 具备路径净化与循环/临时文件守卫', () {
      final dlKt = readText(
        'android/app/src/main/kotlin/com/example/project_usst/DownloadExportHandler.kt',
      );
      expect(dlKt, contains('fun sanitizeFileName('));
      expect(dlKt, contains('fun sanitizeSubDir('));
      expect(dlKt, contains('canonicalFile'));

      final pdfKt = readText(
        'android/app/src/main/kotlin/com/example/project_usst/PdfTrimHandler.kt',
      );
      expect(pdfKt, contains('if (level >= 64) return'));
      expect(pdfKt, contains('IdentityHashMap<COSBase, Boolean>'));
      expect(pdfKt, contains('if (total <= 0) continue'));
      expect(pdfKt, contains('if (!committed && tempFile.exists())'));
    });
  });

  group('2. Android 深链与 PendingIntent 隔离', () {
    test('所有 PendingIntent.getActivity requestCode 互不冲突，MainActivity 双入口清重放', () {
      final mainProvider = readText(
        'android/app/src/main/kotlin/com/example/project_usst/TodayScheduleWidgetProvider.kt',
      );
      final compactProvider = readText(
        'android/app/src/main/kotlin/com/example/project_usst/TodayCompactWidgetProvider.kt',
      );
      final combined = '$mainProvider\n$compactProvider';
      final codes = RegExp(r'PendingIntent\.getActivity\(\s*context,\s*(\d+),')
          .allMatches(combined)
          .map((m) => m.group(1)!)
          .toList();
      expect(
        codes.toSet().length,
        codes.length,
        reason: '存在重复 requestCode: $codes',
      );
      expect(codes.toSet(), containsAll(<String>['1', '2', '3', '4']));

      final mainActivity = readText(
        'android/app/src/main/kotlin/com/example/project_usst/MainActivity.kt',
      );
      expect(
        mainActivity,
        contains(
          'isStaleWidgetLaunch(intent, isRecreated = savedInstanceState != null)',
        ),
      );
      expect(
        mainActivity,
        contains('isStaleWidgetLaunch(intent, isRecreated = false)'),
      );
    });
  });

  group('3. ProGuard / R8 混淆保护', () {
    test('proguard-rules.pro 保留关键插件、小组件、Gson 与 PDFBox 类', () {
      final pg = readText('android/app/proguard-rules.pro');
      for (final rule in <String>[
        'com.aaassseee.screen_brightness_android.**',
        'com.dexterous.flutterlocalnotifications.**',
        'com.google.gson.reflect.TypeToken',
        'com.example.project_usst.TodayScheduleWidgetProvider',
        'com.example.project_usst.TodayCompactWidgetProvider',
        'com.example.project_usst.TodayScheduleWidgetService',
        'com.example.project_usst.TodayScheduleRemoteViewsFactory',
        'es.antonborri.home_widget.**',
        'com.tom_roush.pdfbox.pdmodel.encryption.SecurityHandler',
        'com.tom_roush.pdfbox.pdmodel.encryption.ProtectionPolicy',
      ]) {
        expect(pg, contains(rule));
      }
    });
  });

  group('4. Windows 无边框窗口与编码规范', () {
    test('main.cpp / Runner.rc 保持 ASCII，标题与产物名符合规范', () {
      final mainCpp = readText('windows/runner/main.cpp');
      final runnerRc = readText('windows/runner/Runner.rc');
      final cmake = readText('windows/CMakeLists.txt');

      expect(mainCpp.codeUnits.every((c) => c <= 127), isTrue);
      expect(runnerRc.codeUnits.every((c) => c <= 127), isTrue);
      expect(mainCpp, contains(r'L"\u7406\u5802"'));
      expect(mainCpp, contains('(std::max)(600, logical_h - 32)'));
      expect(runnerRc, contains('"LiTang"'));
      expect(runnerRc, contains('"litang"'));
      expect(runnerRc, contains('"litang.exe"'));
      expect(cmake, contains('set(BINARY_NAME "litang")'));
    });

    test('win32_window.cpp 与 flutter_window.cpp 具备多屏 DPI、最小化保存与空句柄守卫', () {
      final win32 = readText('windows/runner/win32_window.cpp');
      expect(
        win32,
        contains('MonitorFromRect(&params->rgrc[0], MONITOR_DEFAULTTONEAREST)'),
      );
      expect(win32, contains('ABM_GETAUTOHIDEBAREX'));
      expect(win32, contains('::IsIconic(window_handle_)'));
      expect(win32, contains('WM_NCDESTROY'));
      expect(win32, contains('DefWindowProc(hwnd, message, wparam, lparam)'));

      final flutterWin = readText('windows/runner/flutter_window.cpp');
      expect(flutterWin, contains('if (hwnd == nullptr)'));
      expect(flutterWin, contains('if (wpath.empty())'));
    });
  });

  group('5. Rust FFI 内存/异常安全与 AutoPdfTrimPlatform 回退', () {
    final dllPath =
        '${Directory.current.path}${Platform.pathSeparator}native'
        '${Platform.pathSeparator}pdf_trim${Platform.pathSeparator}target'
        '${Platform.pathSeparator}release${Platform.pathSeparator}litang_pdf_trim.dll';
    final hasDll = Platform.isWindows && File(dllPath).existsSync();

    setUp(() => FfiPdfTrimPlatform.resetAvailabilityCache());
    tearDown(() => FfiPdfTrimPlatform.resetAvailabilityCache());

    test('动态库缺失时 AutoPdfTrimPlatform 平滑回退到 channel', () async {
      final missingPath =
          '${Directory.current.path}${Platform.pathSeparator}missing_litang_pdf_trim.dll';
      expect(
        FfiPdfTrimPlatform.isAvailable(libraryPathOverride: missingPath),
        isFalse,
      );

      final fakeChannel = _FakeFallbackChannel();
      final platform = AutoPdfTrimPlatform(
        ffi: FfiPdfTrimPlatform(libraryPathOverride: missingPath),
        channel: fakeChannel,
      );

      final inspected = await platform.inspect('a.pdf');
      final headings = await platform.scanPageHeadings('a.pdf');
      final count = await platform.extractPages(
        inputs: const <PdfExtractSource>[
          PdfExtractSource(
            path: 'a.pdf',
            ranges: <PdfPageRange>[PdfPageRange(1, 1)],
          ),
        ],
        outputPath: 'out.pdf',
      );

      expect(inspected?.pageCount, 1);
      expect(headings?.single.lines, <String>['Fallback']);
      expect(count, 1);
      expect(fakeChannel.calls, <String>[
        'inspect:a.pdf',
        'scan:a.pdf',
        'extract:out.pdf',
      ]);
    });

    test('真实 FFI 对损坏 PDF、空路径与非法空字符均抛出 TrainingPlanException 而不崩溃', () async {
      final temp = await Directory.systemTemp.createTemp('litang-l11-ffi-');
      try {
        final badPdf = File('${temp.path}${Platform.pathSeparator}bad.pdf');
        await badPdf.writeAsString('corrupted bytes');
        final outPdf = '${temp.path}${Platform.pathSeparator}out.pdf';
        final platform = FfiPdfTrimPlatform(libraryPathOverride: dllPath);

        await expectLater(
          platform.inspect(''),
          throwsA(isA<TrainingPlanException>()),
        );
        await expectLater(
          platform.inspect('a\u0000b.pdf'),
          throwsA(isA<TrainingPlanException>()),
        );
        await expectLater(
          platform.inspect(badPdf.path),
          throwsA(isA<TrainingPlanException>()),
        );
        await expectLater(
          platform.scanPageHeadings(badPdf.path),
          throwsA(isA<TrainingPlanException>()),
        );
        await expectLater(
          platform.extractPages(
            inputs: <PdfExtractSource>[
              PdfExtractSource(
                path: badPdf.path,
                ranges: const <PdfPageRange>[PdfPageRange(1, 1)],
              ),
            ],
            outputPath: outPdf,
          ),
          throwsA(isA<TrainingPlanException>()),
        );
        expect(File('$outPdf.part').existsSync(), isFalse);
      } finally {
        await temp.delete(recursive: true);
      }
    }, skip: !hasDll);
  });
}
