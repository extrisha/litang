import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/auth/cas_client.dart';
import 'package:project_usst/data/auth/jwgl_auth.dart';
import 'package:project_usst/data/auth/session_store.dart';
import 'package:project_usst/data/cache_store.dart';
import 'package:project_usst/data/calendar/academic_calendar.dart';
import 'package:project_usst/data/calendar/calendar_service.dart';
import 'package:project_usst/data/jwc/course_api.dart';
import 'package:project_usst/data/jwc/course_repository.dart';
import 'package:project_usst/data/life_cache.dart';
import 'package:project_usst/data/lms/todo_api.dart';
import 'package:project_usst/data/models.dart';
import 'package:project_usst/pages/today/widgets/schedule_grid.dart';
import 'package:project_usst/pages/today_page.dart';
import 'package:project_usst/services/reminder_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  final stored = <String, String>{};
  late Directory tempDir;

  setUp(() async {
    stored.clear();
    tempDir = await Directory.systemTemp.createTemp('today_exam_test_');
    CacheStore.directoryOverride = () async => tempDir;
    ReminderService.directoryOverride = () async => tempDir;
    ReminderService.instance.resetForTesting();
    ReminderService.directoryOverride = () async => tempDir;
    await ReminderService.instance.isReminderEnabled('exam:warmup');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          final arguments = (call.arguments as Map).cast<String, dynamic>();
          final key = arguments['key'] as String?;
          switch (call.method) {
            case 'read':
              return stored[key];
            case 'write':
              stored[key!] = arguments['value'] as String;
              return null;
            case 'delete':
              stored.remove(key);
              return null;
            default:
              return null;
          }
        });
    CacheStore.clearMemory();
    CalendarService.instance.notifier.value = AcademicCalendar(
      schemaVersion: 1,
      academicYear: '2026-2027',
      currentTermId: '2026-2027-1',
      terms: <AcademicTerm>[
        AcademicTerm(
          id: '2026-2027-1',
          label: '2026-2027学年第一学期',
          week1Monday: DateTime(2026, 9, 7),
          totalWeeks: 24,
          weekTypes: const <CalendarWeekType>[],
        ),
      ],
    );
    await CourseRepository.clear();
  });

  tearDown(() async {
    CacheStore.clearMemory();
    CacheStore.directoryOverride = null;
    ReminderService.instance.resetForTesting();
    CalendarService.instance.notifier.value = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  testWidgets('课表仅在对应考试周显示考试，含周末列展开、周次下拉标注与详情弹窗', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    const account = '2500010001';
    await tester.runAsync(() async {
      await SessionStore().save(CasClient(), username: account);
      await CourseRepository.save(
        CourseSnapshot(
          termLabel: '2026-2027 第1学期',
          xnm: '2026',
          xqm: '3',
          currentWeek: 1,
          updatedAt: DateTime.now(),
          courses: <Course>[
            Course(
              name: '高等数学',
              day: 0,
              start: 0,
              span: 2,
              room: '一教101',
              weeks: List<int>.generate(16, (i) => i + 1),
              weeksText: '1-16周',
            ),
          ],
        ),
        username: account,
      );

      await LifeCache.writeExams(
        const <LmsExam>[
          LmsExam(
            courseName: '高等数学',
            examName: '2026-2027-1学期期末考试',
            termLabel: '2026-2027 第1学期',
            timeText: '2027-01-11(08:30-10:30)',
            location: '一教101',
            teacher: '张老师',
            seatNumber: '18',
            campus: '军工路校区',
            examMode: '闭卷',
          ),
          LmsExam(
            courseName: '工程制图',
            examName: '2026-2027-1学期期末考试',
            termLabel: '2026-2027 第1学期',
            timeText: '2027-01-16(18:30-20:30)',
            location: '三教303',
            teacher: '王老师',
          ),
        ],
        username: account,
        termId: '2026-2027-1',
      );
    });

    final auth = JwglAuth.forTesting(SessionStore());
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      auth.dispose();
    });

    await tester.pumpWidget(MaterialApp(home: TodayPage(auth: auth)));
    await tester.pumpAndSettle();

    expect(find.byType(ScheduleGrid), findsOneWidget);
    // 第 1 周不显示考试块，也不展开周六列
    expect(find.text('考 · 高等数学'), findsNothing);
    expect(find.text('周六'), findsNothing);

    // 打开周次下拉菜单，定位到第 19 周（含 2 场考试标注）并跳转
    await tester.tap(find.byTooltip('选择周次'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('第19周 · 2场考试'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('第19周 · 2场考试'), findsOneWidget);
    await tester.tap(find.text('第19周 · 2场考试'));
    await tester.pumpAndSettle();

    // 第 19 周：显示考试卡片、精确时刻、考场与座位号，并自动展开周六列
    expect(find.text('考 · 高等数学'), findsOneWidget);
    expect(find.text('08:30-10:30'), findsOneWidget);
    expect(find.text('一教101 · 18号座'), findsOneWidget);
    expect(find.text('周六'), findsOneWidget);
    expect(find.text('考 · 工程制图'), findsOneWidget);

    // 点击考试卡片弹出详情弹窗
    await tester.tap(find.text('考 · 高等数学'));
    await tester.pumpAndSettle();
    expect(find.text('2026-2027-1学期期末考试'), findsOneWidget);
    expect(find.text('军工路校区 · 一教101 · 18号座'), findsOneWidget);
    expect(find.text('在地图中定位考场'), findsOneWidget);
  });
}
