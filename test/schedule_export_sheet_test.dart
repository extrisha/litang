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

  testWidgets('showScheduleExportSheet 支持分段切换课表/DDL、独立同步与自定义提醒', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final service = ScheduleExportService.instance;
    service.useMemoryPrefsForTest = true;
    service.accountOverride = () async => '20260001';
    service.systemCalendarSupportedOverride = true;
    service.checkPermissionOverride = () async =>
        (granted: true, permanentlyDenied: false);
    final syncedGroups = <(ScheduleExportGroup, int)>[];
    service.syncChannelOverride =
        ({
          required bundle,
          required group,
          required calendarId,
          required previousSnapshots,
          required restoreMissing,
        }) async {
          syncedGroups.add((group, calendarId));
          return CalendarSyncResult(
            inserted: bundle.events.length,
            updated: 0,
            deleted: 0,
          );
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
            uid: 'litang-course-u1@litang.local',
            kind: ExportEventKind.course,
            title: '高等数学',
            start: DateTime(2026, 9, 7, 8, 0),
            end: DateTime(2026, 9, 7, 9, 25),
          ),
          ScheduleExportEvent(
            uid: 'litang-ddl-u2@litang.local',
            kind: ExportEventKind.deadline,
            title: '[DDL] 作业一',
            start: DateTime(2026, 10, 15, 23, 29),
            end: DateTime(2026, 10, 15, 23, 59),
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
      ScheduleExportGroup.academic,
      const DeviceCalendarAccount(
        id: 9,
        displayName: 'Google 课表日历',
        accountName: 'test@gmail.com',
        accountType: 'com.google',
        isPrimary: true,
      ),
    );
    await service.selectTargetCalendar(
      ScheduleExportGroup.deadline,
      const DeviceCalendarAccount(
        id: 10,
        displayName: 'Google DDL 日历',
        accountName: 'test@gmail.com',
        accountType: 'com.google',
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

    // 默认选中「课表与考试」分段
    expect(find.text('导出日程'), findsOneWidget);
    expect(find.text('课表与考试'), findsOneWidget);
    expect(find.text('作业 DDL'), findsOneWidget);
    expect(find.textContaining('8 门课程 · 2 场考试'), findsOneWidget);
    expect(find.textContaining('Google 课表日历'), findsWidgets);
    expect(find.text('课程默认提醒'), findsOneWidget);
    expect(find.text('考试默认提醒'), findsOneWidget);
    expect(find.text('导出课表与考试 .ics'), findsOneWidget);
    expect(find.text('导出全部日程 .ics'), findsOneWidget);
    expect(find.text('Google 日历同步'), findsOneWidget);

    // 同步当前分段（课表与考试 -> id 9）
    await tester.tap(find.text('导出到系统日历'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(syncedGroups, <(ScheduleExportGroup, int)>[
      (ScheduleExportGroup.academic, 9),
    ]);

    // 切换到「作业 DDL」分段
    await tester.tap(find.text('作业 DDL'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.textContaining('3 项待办'), findsOneWidget);
    expect(find.textContaining('Google DDL 日历'), findsWidgets);
    expect(find.text('作业 DDL 默认提醒'), findsOneWidget);
    expect(find.text('导出作业 DDL .ics'), findsOneWidget);

    // 同步作业 DDL 分段（deadline -> id 10）
    await tester.tap(find.text('导出到系统日历'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(syncedGroups.length, 2);
    expect(syncedGroups.last, (ScheduleExportGroup.deadline, 10));

    // 打开作业 DDL 默认提醒弹窗并切换为「跟随日历默认」
    await tester.ensureVisible(find.text('作业 DDL 默认提醒'));
    await tester.tap(find.text('作业 DDL 默认提醒'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('跟随日历默认'), findsOneWidget);
    await tester.tap(find.text('跟随日历默认'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(service.prefs.value.reminders.deadline.isCalendarDefault, isTrue);

    // 让 AppToast 计时器走完，避免遗留 pending timer
    await tester.pump(const Duration(seconds: 3));
  });
}
