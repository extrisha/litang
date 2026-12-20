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
import 'package:project_usst/data/jwc/exam_schedule.dart';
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

  testWidgets('纯考试周自动切换为连续时间轴：等时长等高、比例正确、半点刻度与重叠分栏', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final week1Monday = DateTime(2026, 9, 7);
    final exams = mapExamsToSchedule(const <LmsExam>[
      LmsExam(
        courseName: '高等数学',
        examName: '期末',
        termLabel: '',
        timeText: '2027-01-11(09:00-11:00)',
        location: '一教101',
        teacher: '',
      ),
      LmsExam(
        courseName: '大学英语',
        examName: '期末',
        termLabel: '',
        timeText: '2027-01-12(15:30-17:30)',
        location: '二教202',
        teacher: '',
      ),
      LmsExam(
        courseName: '短考',
        examName: '期末',
        termLabel: '',
        timeText: '2027-01-13(09:00-10:30)',
        location: '三教301',
        teacher: '',
      ),
      LmsExam(
        courseName: '长考',
        examName: '期末',
        termLabel: '',
        timeText: '2027-01-13(13:30-16:30)',
        location: '三教302',
        teacher: '',
      ),
      LmsExam(
        courseName: '重叠甲',
        examName: '期末',
        termLabel: '',
        timeText: '2027-01-14(09:00-11:00)',
        location: '四教401',
        teacher: '',
      ),
      LmsExam(
        courseName: '重叠乙',
        examName: '期末',
        termLabel: '',
        timeText: '2027-01-14(09:30-11:30)',
        location: '四教402',
        teacher: '',
      ),
    ], week1Monday: week1Monday);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ScheduleGrid(
            weekCount: 20,
            pageOf: (_) => WeekPage(
              week: 19,
              courses: const <Course>[],
              exams: exams,
              themeMap: const {},
              isCurrentWeek: true,
            ),
            onPageChanged: (_) {},
            activePeriod: null,
            currentMinute: 10 * 60 + 15,
            displayedWeek: 19,
            currentWeek: 19,
            isToday: (d) => d == 0,
            dateForDay: (_, _) => null,
            onRefresh: () async {},
            onCourseTap: (_) {},
            onCourseLongPress: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 表头切到「时间」，且按需显示半点刻度
    expect(find.text('时间'), findsOneWidget);
    expect(find.text('节次'), findsNothing);
    expect(find.text('15:30'), findsOneWidget);
    expect(find.text('17:30'), findsOneWidget);
    expect(find.text('10:15'), findsOneWidget);

    // 09:00-11:00 与 15:30-17:30 同为 2 小时，卡片高度误差 < 1.0px
    Rect cardRectOf(String title) => tester.getRect(
      find
          .ancestor(of: find.text(title), matching: find.byType(Container))
          .first,
    );
    final mathRect = cardRectOf('考 · 高等数学');
    final engRect = cardRectOf('考 · 大学英语');
    expect((mathRect.height - engRect.height).abs(), lessThan(1.0));

    // 1.5h vs 3h 卡片高度比例近似 1:2（扣减固定 3px 间距后）
    final shortRect = cardRectOf('考 · 短考');
    final longRect = cardRectOf('考 · 长考');
    expect(
      (longRect.height + 3.0) / (shortRect.height + 3.0),
      closeTo(2.0, 0.05),
    );

    // 同日重叠两场水平分栏不遮挡
    final overlapA = cardRectOf('考 · 重叠甲');
    final overlapB = cardRectOf('考 · 重叠乙');
    expect(overlapA.right, lessThanOrEqualTo(overlapB.left + 1.0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('纯考试周在 2.0x 大字号下无布局溢出', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final exams = mapExamsToSchedule(const <LmsExam>[
      LmsExam(
        courseName: '高等数学',
        examName: '期末',
        termLabel: '',
        timeText: '2027-01-11(09:00-11:00)',
        location: '一教101',
        teacher: '',
      ),
      LmsExam(
        courseName: '大学英语',
        examName: '期末',
        termLabel: '',
        timeText: '2027-01-12(15:30-17:30)',
        location: '二教202',
        teacher: '',
      ),
    ], week1Monday: DateTime(2026, 9, 7));

    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(2.0)),
          child: child!,
        ),
        home: Scaffold(
          body: ScheduleGrid(
            weekCount: 20,
            pageOf: (_) => WeekPage(
              week: 19,
              courses: const <Course>[],
              exams: exams,
              themeMap: const {},
              isCurrentWeek: false,
            ),
            onPageChanged: (_) {},
            activePeriod: null,
            displayedWeek: 19,
            currentWeek: 1,
            isToday: (_) => false,
            dateForDay: (_, _) => null,
            onRefresh: () async {},
            onCourseTap: (_) {},
            onCourseLongPress: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('时间'), findsOneWidget);
  });

  testWidgets('混合周保持节次轴并同时展示课程与插值考试卡片', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final exams = mapExamsToSchedule(const <LmsExam>[
      LmsExam(
        courseName: '期中测试',
        examName: '期中',
        termLabel: '',
        timeText: '2026-09-08(09:00-11:00)',
        location: '二教205',
        teacher: '',
      ),
    ], week1Monday: DateTime(2026, 9, 7));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ScheduleGrid(
            weekCount: 20,
            pageOf: (_) => WeekPage(
              week: 1,
              courses: const <Course>[
                Course(name: '高等数学', day: 0, start: 0, span: 2, room: '一教101'),
              ],
              exams: exams,
              themeMap: const {},
              isCurrentWeek: true,
            ),
            onPageChanged: (_) {},
            activePeriod: null,
            displayedWeek: 1,
            currentWeek: 1,
            isToday: (_) => false,
            dateForDay: (_, _) => null,
            onRefresh: () async {},
            onCourseTap: (_) {},
            onCourseLongPress: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('节次'), findsOneWidget);
    expect(find.text('高等数学'), findsOneWidget);
    expect(find.text('考 · 期中测试'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
