import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/data/chaoxing/chaoxing_client.dart';
import 'package:project_usst/data/chaoxing/chaoxing_course_detail.dart';
import 'package:project_usst/data/lms/todo_api.dart';
import 'package:project_usst/pages/life/widgets/life_todo_card.dart';
import 'package:project_usst/widgets/app_chevron.dart';

/// 待办卡的零嵌套滚动交互契约：
///   * 卡片内部无 Scrollable，手指落在作业行上拖动直接驱动外层页面滚动；
///   * 默认展示前 3 条，底部展开条平滑展开/收起；
///   * 点作业行打开详情，点标题行不展开。
void main() {
  List<LmsTodo> todos(int n) => <LmsTodo>[
    for (var i = 0; i < n; i++)
      LmsTodo(
        id: i,
        title: '作业 $i',
        courseId: 1,
        courseName: '课程 $i',
        type: 'homework',
        deadline: DateTime.now().add(Duration(days: i + 1)),
      ),
  ];

  Future<void> pump(
    WidgetTester tester, {
    required List<String> opened,
    bool reduceMotion = false,
    double textScale = 1,
    int count = 6,
    Widget? trailingBox,
  }) async {
    Widget card = LifeTodoCard(
      todos: todos(count),
      cxWorks: const <ChaoxingWork>[],
      onOpenTodo: (t) => opened.add(t.title),
      onOpenCxWork: (_) {},
    );
    if (reduceMotion || textScale != 1) {
      card = MediaQuery(
        data: MediaQueryData(
          disableAnimations: reduceMotion,
          textScaler: TextScaler.linear(textScale),
        ),
        child: card,
      );
    }
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: <Widget>[card, ?trailingBox],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  double cardHeight(WidgetTester tester) =>
      tester.getSize(find.byType(LifeTodoCard)).height;

  double chevronTurns(WidgetTester tester) => tester
      .widget<RotationTransition>(
        find.descendant(
          of: find.byType(AppChevronFlip),
          matching: find.byType(RotationTransition),
        ),
      )
      .turns
      .value;

  testWidgets('卡片内部无嵌套 Scrollable，按住作业行拖动直接滚外层页面', (tester) async {
    final opened = <String>[];
    await pump(
      tester,
      opened: opened,
      trailingBox: const SizedBox(height: 1200),
    );

    expect(
      find.descendant(
        of: find.byType(LifeTodoCard),
        matching: find.byType(Scrollable),
      ),
      findsNothing,
    );

    final pagePos = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    expect(pagePos.pixels, 0);

    await tester.drag(
      find.byKey(const ValueKey('todo-row-tron_0')),
      const Offset(0, -300),
    );
    await tester.pumpAndSettle();

    expect(pagePos.pixels, greaterThan(0));
    expect(opened, isEmpty);
  });

  testWidgets('点作业行打开作业，点标题行与行间空隙不展开', (tester) async {
    final opened = <String>[];
    await pump(tester, opened: opened);
    final collapsed = cardHeight(tester);

    await tester.tap(find.text('待办事项'));
    await tester.pumpAndSettle();
    expect(cardHeight(tester), closeTo(collapsed, 0.5));
    expect(opened, isEmpty);

    final row0 = tester.getRect(find.byKey(const ValueKey('todo-row-tron_0')));
    final row1 = tester.getRect(find.byKey(const ValueKey('todo-row-tron_1')));
    await tester.tapAt(Offset(row1.center.dx, (row0.bottom + row1.top) / 2));
    await tester.pumpAndSettle();
    expect(opened, isEmpty);

    await tester.tap(find.byKey(const ValueKey('todo-row-tron_1')));
    await tester.pumpAndSettle();
    expect(opened, <String>['作业 1']);
    expect(cardHeight(tester), closeTo(collapsed, 0.5));
  });

  testWidgets('右上角箭头支持平滑展开与收起，动画含中间帧且可被移除动画跳过', (tester) async {
    final opened = <String>[];
    await pump(tester, opened: opened);

    final collapsed = cardHeight(tester);
    expect(chevronTurns(tester), closeTo(0, 0.001));
    expect(find.text('作业 5'), findsNothing);

    await tester.tap(find.byType(AppChevronButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 110));
    final midOpen = cardHeight(tester);
    expect(midOpen, greaterThan(collapsed));

    await tester.pumpAndSettle();
    final expanded = cardHeight(tester);
    expect(expanded, greaterThan(midOpen));
    expect(chevronTurns(tester), closeTo(0.5, 0.001));
    expect(find.text('作业 5'), findsOneWidget);

    await tester.tap(find.byType(AppChevronButton));
    await tester.pumpAndSettle();
    expect(cardHeight(tester), closeTo(collapsed, 0.5));
    expect(chevronTurns(tester), closeTo(0, 0.001));
    expect(find.text('作业 5'), findsNothing);
  });

  testWidgets('系统移除动画时一帧直达终态', (tester) async {
    final opened = <String>[];
    await pump(tester, opened: opened, reduceMotion: true);

    final collapsed = cardHeight(tester);
    await tester.tap(find.byType(AppChevronButton));
    await tester.pump();
    expect(cardHeight(tester), greaterThan(collapsed));
    expect(find.text('作业 5'), findsOneWidget);

    await tester.tap(find.byType(AppChevronButton));
    await tester.pump();
    expect(cardHeight(tester), closeTo(collapsed, 0.5));
    expect(find.text('作业 5'), findsNothing);
  });

  testWidgets('条目不超过 3 条时不显示展开入口', (tester) async {
    final opened = <String>[];
    await pump(tester, opened: opened, count: 3);
    expect(find.byType(AppChevronFlip), findsNothing);
    expect(find.byType(AppChevronButton), findsNothing);
    expect(find.text('作业 2'), findsOneWidget);
  });

  testWidgets('已逾期与已结束的作业、测验、考试均不进待办；剩余分钟级考试排在最前', (tester) async {
    final now = DateTime(2026, 11, 1, 14, 0);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: LifeTodoCard(
              now: () => now,
              todos: <LmsTodo>[
                LmsTodo(
                  id: 1,
                  courseId: 10,
                  title: '已截止畅学作业',
                  courseName: '高等数学',
                  type: 'homework',
                  deadline: now.subtract(const Duration(minutes: 5)),
                ),
                LmsTodo(
                  id: 2,
                  courseId: 10,
                  title: '正常畅学作业',
                  courseName: '高等数学',
                  type: 'homework',
                  deadline: now.add(const Duration(days: 2)),
                ),
              ],
              cxWorks: <ChaoxingWork>[
                const ChaoxingWork(
                  workId: 'w1',
                  courseId: 'c1',
                  courseName: '大学物理',
                  title: '已逾期学习通作业',
                  deadline: '2026-10-31 23:59',
                  statusText: '未提交',
                  expired: true,
                  taskUrl: 'https://mooc1.chaoxing.com/work/1',
                ),
              ],
              cxExams: <({ChaoxingCourse course, ChaoxingExam exam})>[
                (
                  course: const ChaoxingCourse(
                    courseId: 'c2',
                    name: '离散数学',
                    teacher: '王老师',
                    classId: 'cl2',
                    cpi: '1',
                  ),
                  exam: ChaoxingExam(
                    id: 'e1',
                    title: '随堂小测',
                    status: '进行中',
                    remaining: '剩45分钟',
                    deadlineAt: now.add(const Duration(minutes: 45)),
                  ),
                ),
                (
                  course: const ChaoxingCourse(
                    courseId: 'c2',
                    name: '离散数学',
                    teacher: '王老师',
                    classId: 'cl2',
                    cpi: '1',
                  ),
                  exam: const ChaoxingExam(
                    id: 'e2',
                    title: '已结束考试',
                    status: '已结束',
                    remaining: '',
                  ),
                ),
              ],
              onOpenTodo: (_) {},
              onOpenCxWork: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('已截止畅学作业'), findsNothing);
    expect(find.text('已逾期学习通作业'), findsNothing);
    expect(find.text('已结束考试'), findsNothing);
    expect(find.text('随堂小测'), findsOneWidget);
    expect(find.text('正常畅学作业'), findsOneWidget);

    final examTop = tester.getRect(find.text('随堂小测')).top;
    final workTop = tester.getRect(find.text('正常畅学作业')).top;
    expect(examTop, lessThan(workTop));
  });

  testWidgets('2.0x 大字号下展开收起无溢出', (tester) async {
    final opened = <String>[];
    await pump(tester, opened: opened, textScale: 2.0);
    await tester.tap(find.byType(AppChevronButton));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
