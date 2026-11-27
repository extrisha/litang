import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:project_usst/data/models.dart';
import 'package:project_usst/pages/today/models/course_theme.dart';
import 'package:project_usst/pages/today/widgets/schedule_grid.dart';

/// 真正上屏的课表组件（`today_page` 用的就是它）。
void main() {
  Future<void> pumpGrid(
    WidgetTester tester, {
    required List<Course> courses,
    int selectedWeek = 1,
    int? activePeriod,
    ValueChanged<int>? onPageChanged,
    void Function(Course)? onTap,
    void Function(Course)? onLongPress,
  }) async {
    // 课表网格按「可用高度 / 11」算行高，必须给它一个真实手机尺寸的画布，
    // 否则默认 800x600 会被压扁，行高偏小触发溢出。
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final controller = PageController(initialPage: selectedWeek - 1);
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ScheduleGrid(
            weekCount: 20,
            pageOf: (week) {
              final weekCourses = courses
                  .where((c) => c.activeInWeek(week))
                  .toList();
              return WeekPage(
                week: week,
                courses: weekCourses,
                themeMap: buildCourseThemeMap(weekCourses),
                isCurrentWeek: week == selectedWeek,
              );
            },
            pageController: controller,
            onPageChanged: onPageChanged ?? (_) {},
            activePeriod: activePeriod,
            displayedWeek: selectedWeek,
            currentWeek: selectedWeek,
            isToday: (_) => false,
            dateForDay: (_, _) => null,
            onRefresh: () async {},
            onCourseTap: onTap ?? (_) {},
            onCourseLongPress: onLongPress ?? (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('只渲染选中教学周的课程', (tester) async {
    await pumpGrid(
      tester,
      selectedWeek: 4,
      courses: const <Course>[
        Course(
          name: '本周课',
          day: 0,
          start: 0,
          span: 2,
          room: '1',
          weeks: <int>[3, 4],
        ),
        Course(
          name: '下周课',
          day: 1,
          start: 2,
          span: 2,
          room: '2',
          weeks: <int>[5, 6],
        ),
        Course(name: '全学期课', day: 2, start: 4, span: 2, room: '3'),
      ],
    );

    expect(find.text('本周课'), findsOneWidget);
    expect(find.text('全学期课'), findsOneWidget);
    expect(find.text('下周课'), findsNothing);
  });

  testWidgets('左栏渲染 13 节的起止时间', (tester) async {
    await pumpGrid(tester, courses: const <Course>[]);

    expect(find.text('08:00'), findsOneWidget); // 第 1 节开始
    expect(find.text('20:10'), findsOneWidget); // 第 13 节结束
    // 左栏节次序号 1..13 都在
    expect(find.text('1'), findsOneWidget);
    expect(find.text('13'), findsOneWidget);
  });

  testWidgets('长按课程触发定位回调，单击立刻触发详情且无 300ms 延迟', (tester) async {
    Course? tapped;
    Course? longPressed;
    await pumpGrid(
      tester,
      courses: const <Course>[
        Course(
          name: '高等数学',
          day: 0,
          start: 0,
          span: 2,
          room: '三教305',
          teacher: '王老师',
        ),
      ],
      onTap: (c) => tapped = c,
      onLongPress: (c) => longPressed = c,
    );

    await tester.tap(find.text('高等数学'));
    await tester.pump();
    expect(tapped?.name, '高等数学', reason: '去掉双击后单击应立即触发，不等待 300ms');
    expect(longPressed, isNull);

    await tester.longPress(find.text('高等数学'));
    await tester.pumpAndSettle();
    expect(longPressed?.name, '高等数学');
  });

  testWidgets('触控横向拖动实时跟手、未达阈值松手回弹，桌面鼠标横划不翻周', (tester) async {
    final pages = <int>[];
    await pumpGrid(
      tester,
      selectedWeek: 2,
      onPageChanged: pages.add,
      courses: const <Course>[
        Course(name: '高数', day: 0, start: 0, span: 2, room: '1'),
      ],
    );

    // 触控轻拖（跨过 kTouchSlop 后再移 -16px，总计 40px < 48px 阈值）：
    // 过程中应有实时 Transform 偏移，松手回弹且不翻周
    final touch = await tester.startGesture(
      tester.getCenter(find.byType(ScheduleGrid)),
    );
    await touch.moveBy(const Offset(-24, 0));
    await tester.pump();
    await touch.moveBy(const Offset(-16, 0));
    await tester.pump();
    expect(
      find.descendant(
        of: find.byType(ScheduleGrid),
        matching: find.byWidgetPredicate(
          (w) => w is Transform && w.transform.getTranslation().x < 0,
        ),
      ),
      findsOneWidget,
    );
    await touch.up();
    await tester.pumpAndSettle();
    expect(pages, isEmpty);

    // 桌面鼠标横向拖拽不触发翻周
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(
      location: tester.getCenter(find.byType(ScheduleGrid)),
    );
    await mouse.down(tester.getCenter(find.byType(ScheduleGrid)));
    await mouse.moveBy(const Offset(-160, 0));
    await mouse.up();
    await tester.pumpAndSettle();
    expect(pages, isEmpty);
  });

  testWidgets('没有周末课时不占位，有周六课才展开周六', (tester) async {
    await pumpGrid(tester, courses: const <Course>[]);
    expect(find.text('周六'), findsNothing);
    expect(find.text('周日'), findsNothing);

    await pumpGrid(
      tester,
      courses: const <Course>[
        Course(name: '周六课', day: 5, start: 0, span: 1, room: '1'),
      ],
    );
    expect(find.text('周六'), findsOneWidget);
    expect(find.text('周日'), findsNothing);
  });

  testWidgets('周末列按「当周」判断：别的周有周六课不影响本周', (tester) async {
    // 周六课只在第 5 周上
    const courses = <Course>[
      Course(
        name: '周六课',
        day: 5,
        start: 0,
        span: 1,
        room: '1',
        weeks: <int>[5],
      ),
    ];

    // 看第 1 周：本周没有周六课，不该占位
    await pumpGrid(tester, courses: courses, selectedWeek: 1);
    expect(find.text('周六'), findsNothing);

    // 看第 5 周：这一周有周六课，展开周六列
    await pumpGrid(tester, courses: courses, selectedWeek: 5);
    expect(find.text('周六'), findsOneWidget);
  });

  testWidgets('当前节次高亮不崩、网格正常绘制', (tester) async {
    await pumpGrid(
      tester,
      activePeriod: 3,
      courses: const <Course>[
        Course(name: '高数', day: 0, start: 0, span: 2, room: '1'),
      ],
    );
    expect(tester.takeException(), isNull);
    expect(find.text('高数'), findsOneWidget);
  });

  testWidgets('快速连续横向微拖触发两次回弹打断无异常且最终复位', (tester) async {
    await pumpGrid(
      tester,
      selectedWeek: 2,
      courses: const <Course>[
        Course(name: '高数', day: 0, start: 0, span: 2, room: '1'),
      ],
    );

    final center = tester.getCenter(find.byType(ScheduleGrid));
    final g1 = await tester.startGesture(center);
    await g1.moveBy(const Offset(-28, 0));
    await tester.pump();
    await g1.up();
    await tester.pump(const Duration(milliseconds: 50));

    // 第一次回弹未结束时立刻再次微拖并松手
    final g2 = await tester.startGesture(center);
    await g2.moveBy(const Offset(-28, 0));
    await tester.pump();
    await g2.up();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(
      find.descendant(
        of: find.byType(ScheduleGrid),
        matching: find.byWidgetPredicate(
          (w) => w is Transform && w.transform.getTranslation().x != 0,
        ),
      ),
      findsNothing,
    );
  });

  test('GridPainter.shouldRepaint 在仅今天列变更时返回 true，相同今天列时返回 false', () {
    GridPainter buildPainter({required int? todayDay}) => GridPainter(
      periods: 13,
      activePeriod: null,
      visibleDays: const <int>[0, 1, 2, 3, 4],
      isTodayCol: (d) => d == todayDay,
      dayWidth: 60,
      rowHeight: 48,
      dividerColor: Colors.grey,
      accentColor: Colors.red,
    );

    final wednesday = buildPainter(todayDay: 2);
    final sameWednesday = buildPainter(todayDay: 2);
    final noToday = buildPainter(todayDay: null);
    final thursday = buildPainter(todayDay: 3);

    expect(wednesday.shouldRepaint(sameWednesday), isFalse);
    expect(wednesday.shouldRepaint(noToday), isTrue);
    expect(wednesday.shouldRepaint(thursday), isTrue);
  });

  testWidgets('ScheduleGrid 提供周课表网格与课程卡片星期/节次语义标签', (tester) async {
    await pumpGrid(
      tester,
      selectedWeek: 3,
      courses: const <Course>[
        Course(
          name: '线性代数',
          day: 1,
          start: 2,
          span: 2,
          room: '二教201',
          teacher: '李老师',
        ),
      ],
    );

    expect(find.bySemanticsLabel('第3周课表网格'), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp(r'周二，第3-4节，线性代数，二教201，李老师')),
      findsOneWidget,
    );
  });
}
