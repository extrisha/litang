import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/data/cache_store.dart';
import 'package:project_usst/data/calendar/schedule_export.dart';
import 'package:project_usst/data/ext/ext_models.dart';
import 'package:project_usst/pages/today/widgets/schedule_export_sheet.dart';
import 'package:project_usst/pages/today/widgets/today_header_bar.dart';
import 'package:project_usst/services/schedule_export_service.dart';

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('schedule_export_sheet_');
    CacheStore.directoryOverride = () async => tempDir;
    ScheduleExportService.instance.debugReset();
  });

  tearDown(() {
    ScheduleExportService.instance.debugReset();
    CacheStore.directoryOverride = null;
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  Widget wrap(Widget child) {
    return MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(body: child),
    );
  }

  testWidgets('TodayHeaderBar 渲染导出日程入口并响应点击', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    var tapped = false;
    await tester.pumpWidget(
      wrap(
        TodayHeaderBar(
          selectedWeek: 5,
          currentWeek: 5,
          termLabel: '2026-2027 第1学期',
          weekMenuOpen: false,
          weekAnchorKey: GlobalKey(),
          onOpenWeekMenu: () {},
          onBackToCurrentWeek: () {},
          onExportSchedule: () => tapped = true,
        ),
      ),
    );

    final exportBtn = find.byTooltip('导出日程');
    expect(exportBtn, findsOneWidget);
    await tester.tap(exportBtn);
    await tester.pump();
    expect(tapped, isTrue);
  });

  testWidgets('showScheduleExportSheet 展示当前学期统计、系统日历同步与扩展入口', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final service = ScheduleExportService.instance;
    service.useMemoryPrefsForTest = true;
    service.accountOverride = () async => '20260001';
    service.systemCalendarSupportedOverride = true;
    service.checkPermissionOverride = () async =>
        (granted: true, permanentlyDenied: false);
    var syncCount = 0;
    service.syncChannelOverride = (bundle, calendarId) async {
      syncCount++;
      return const CalendarSyncResult(inserted: 3, updated: 0, deleted: 0);
    };
    service.collectOverride = ({bool syncIfMissing = false}) async {
      final bundle = ScheduleExportBundle(
        termId: '2026-2027-1',
        termLabel: '2026-2027 第1学期',
        generatedAt: DateTime(2026, 10, 10, 9, 0),
        courseCount: 8,
        examCount: 2,
        deadlineCount: 3,
        events: <ScheduleExportEvent>[
          ScheduleExportEvent(
            uid: 'litang-u1@litang.local',
            kind: ExportEventKind.course,
            title: '高等数学',
            start: DateTime(2026, 9, 7, 8, 0),
            end: DateTime(2026, 9, 7, 9, 25),
          ),
        ],
      );
      return ScheduleCollectionSnapshot(
        loggedIn: true,
        bundle: bundle,
        term: null,
        enrolled: null,
        exams: const [],
        tronTodos: const [],
        submittedTronTodoIds: const <int>{},
        chaoxingWorks: const [],
      );
    };

    await service.selectTargetCalendar(
      const DeviceCalendarAccount(
        id: 9,
        displayName: 'Google 主日历',
        accountName: 'test@gmail.com',
        accountType: 'com.google',
        isPrimary: true,
      ),
    );

    final extRecord = ExtRecord(
      package: ExtPackage(
        schemaVersion: kExtSchemaVersion,
        id: 'com.example.calendar-sync',
        name: 'Google 日历同步',
        version: '1.0.0',
        minHostApi: kExtHostApiVersion,
        description: '通过 Google Calendar API 静默同步日程',
        permissions: const <ExtPermission>{ExtPermission.dataSchedule},
        uiMode: ExtUiMode.native,
        workerHtml: '<html></html>',
        uiHtml: null,
        rawEnvelopeJson: '{}',
        sha256Fingerprint: 'e' * 64,
      ),
      enabled: true,
      installedAt: DateTime(2026, 10, 1),
    );

    await tester.pumpWidget(
      wrap(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showScheduleExportSheet(
              context,
              isViewingHistoryTerm: true,
              service: service,
              syncExtensions: <ExtRecord>[extRecord],
            ),
            child: const Text('打开导出'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开导出'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.text('导出日程'), findsOneWidget);
    expect(find.textContaining('8 门课程 · 2 场考试 · 3 项待办'), findsOneWidget);
    expect(find.textContaining('正在浏览历史学期'), findsOneWidget);
    expect(find.text('导出到系统日历'), findsOneWidget);
    expect(find.text('数据更新时静默同步'), findsOneWidget);
    expect(find.text('导出 .ics 日历文件'), findsOneWidget);
    expect(find.text('Google 日历同步'), findsOneWidget);

    await tester.tap(find.text('导出到系统日历'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(syncCount, 1);
    // 让 AppToast 的 1.8s 计时器走完，避免遗留 pending timer
    await tester.pump(const Duration(seconds: 3));
  });
}
