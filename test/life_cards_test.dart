import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/widgets/app_chevron.dart';
import 'package:project_usst/data/chaoxing/chaoxing_client.dart';
import 'package:project_usst/data/chaoxing/chaoxing_course_detail.dart';
import 'package:project_usst/data/lms/todo_api.dart';
import 'package:project_usst/data/sign/sign_target.dart';
import 'package:project_usst/pages/life/widgets/life_course_card.dart';
import 'package:project_usst/pages/life/widgets/life_exam_card.dart';
import 'package:project_usst/pages/life/widgets/life_todo_card.dart';
import 'package:project_usst/pages/life/widgets/rollcall_card.dart';

/// 「校园服务」三张卡的行为契约：
///   * 待办默认只铺 3 条、右上角箭头展开/收起、「N 项」跟在标题后面；
///   * 课程卡的「N 门」也跟在标题后面（右上角只留切源）；
///   * 空态居中。
void main() {
  Future<void> host(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Padding(padding: const EdgeInsets.all(16), child: child),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  LmsTodo todo(int i) => LmsTodo(
    id: i,
    courseId: 100 + i,
    title: '作业 $i',
    courseName: '课程 $i',
    type: '作业',
    deadline: null,
  );

  Widget todoCard(int count) => LifeTodoCard(
    todos: <LmsTodo>[for (var i = 0; i < count; i++) todo(i)],
    cxWorks: const <ChaoxingWork>[],
    onOpenTodo: (_) {},
    onOpenCxWork: (_) {},
  );

  testWidgets('待办默认只铺 3 条，点右上角箭头往下展开/收起', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: todoCard(8),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('待办事项'), findsOneWidget);
    expect(find.text('8 项'), findsOneWidget);
    expect(find.text('作业 7'), findsNothing);

    final collapsed = tester.getSize(find.byType(LifeTodoCard)).height;
    final row0 = tester.getRect(find.byKey(const ValueKey('todo-row-tron_0')));
    expect(row0.height, greaterThan(0), reason: '前三条本来就是露着的');

    await tester.tap(find.byType(AppChevronButton));
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.byType(LifeTodoCard)).height,
      greaterThan(collapsed),
      reason: '点右上角箭头应往下展开',
    );
    expect(find.text('作业 7'), findsOneWidget);

    await tester.tap(find.byType(AppChevronButton));
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.byType(LifeTodoCard)).height,
      closeTo(collapsed, 0.5),
    );
    expect(find.text('作业 7'), findsNothing);
  });

  testWidgets('收起的箭头会翻转（同一颗 AppChevronFlip）', (tester) async {
    await host(tester, todoCard(8));
    final chevron = find.byType(AppChevronFlip);
    expect(chevron, findsOneWidget);
    expect(tester.widget<AppChevronFlip>(chevron).open, isFalse);

    await tester.tap(find.byType(AppChevronButton));
    await tester.pumpAndSettle();
    expect(
      tester.widget<AppChevronFlip>(find.byType(AppChevronFlip)).open,
      isTrue,
    );
  });

  testWidgets('只有 3 条时不给箭头（没有可收的东西）', (tester) async {
    await host(tester, todoCard(3));
    expect(find.text('3 项'), findsOneWidget);
    expect(find.byType(AppChevronFlip), findsNothing);
    expect(find.byType(AppChevronButton), findsNothing);
    expect(find.text('作业 2'), findsOneWidget);
  });

  testWidgets('学习通考试进待办：来源仍是学习通，额外标「考试」，可点开', (tester) async {
    var opened = '';
    const course = ChaoxingCourse(
      courseId: 'c1',
      classId: 'k1',
      cpi: '1',
      name: '高等数学',
      teacher: '张老师',
    );

    await host(
      tester,
      LifeTodoCard(
        todos: <LmsTodo>[todo(0)],
        cxWorks: const <ChaoxingWork>[],
        cxExams: const <({ChaoxingCourse course, ChaoxingExam exam})>[
          (
            course: course,
            exam: ChaoxingExam(
              id: 'e9',
              title: '期中测验',
              status: '待考',
              remaining: '剩余 3 天',
            ),
          ),
        ],
        onOpenTodo: (_) {},
        onOpenCxWork: (_) {},
        onOpenCxExam: (c, e) => opened = '${c.name}/${e.id}',
      ),
    );

    expect(find.text('2 项'), findsOneWidget);
    expect(find.text('期中测验'), findsOneWidget);
    expect(find.text('考试'), findsOneWidget);
    expect(find.text('剩余 3 天'), findsOneWidget);

    await tester.tap(find.text('期中测验'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(opened, '高等数学/e9', reason: '考试属于待办，点了要能进考试详情');
  });

  testWidgets('课程卡：门数在标题旁，右上角只有切源', (tester) async {
    await host(
      tester,
      LifeCourseCard(
        courseInfos: const <LmsCourseInfo>[],
        onOpenCourse: (_) {},
        coursesLoading: false,
        coursesError: null,
        showChaoxingCourses: false,
        onToggleSource: () {},
        onRetry: () {},
        onLoginChaoxing: () {},
      ),
    );

    final title = tester.getRect(find.text('课程信息'));
    final count = tester.getRect(find.text('0 门'));
    expect(count.left, greaterThan(title.right));
    expect(
      (count.center.dy - title.center.dy).abs(),
      lessThan(4),
      reason: '门数要和标题同一行',
    );
    // 空态居中
    final empty = tester.getRect(find.text('本学期暂无课程'));
    expect((empty.center.dx - 195).abs(), lessThan(2));
  });

  testWidgets('签到卡：暂无签到的提示居中', (tester) async {
    await host(
      tester,
      RollcallCard(
        targets: const <SignTarget>[],
        error: null,
        refreshing: false,
        onRetry: () {},
        onSign: (_) {},
      ),
    );

    final text = tester.getRect(find.text('暂无进行中的签到'));
    // 卡片占满 390 - 32 的宽度，居中点应在 195
    expect((text.center.dx - 195).abs(), lessThan(2));
  });

  group('考试卡三态', () {
    const examA = LmsExam(
      courseName: '高等数学',
      examName: '期末考试',
      termLabel: '2026-1',
      timeText: '2026-01-08 09:00',
      location: '一教 302',
      teacher: '张老师',
    );
    const examB = LmsExam(
      courseName: '大学英语',
      examName: '期末考试',
      termLabel: '2026-1',
      timeText: '',
      location: '',
      teacher: '李老师',
    );

    DateTime fixedNow() => DateTime(2026, 1, 1, 9, 0);

    testWidgets('没有考试：整卡不占位', (tester) async {
      await host(tester, LifeExamCard(exams: const <LmsExam>[], now: fixedNow));
      expect(find.text('考试安排'), findsNothing);
      expect(find.textContaining('暂无考试'), findsNothing);
    });

    testWidgets('拉取失败且没有旧数据：卡片出现并给重试，不显示「0 场」', (tester) async {
      var retried = 0;
      await host(
        tester,
        LifeExamCard(
          exams: const <LmsExam>[],
          error: '考试安排拉取失败：网络中断',
          onRetry: () => retried++,
          now: fixedNow,
        ),
      );

      expect(find.text('考试安排'), findsOneWidget, reason: '不能靠整卡消失表达「取不到」');
      expect(find.textContaining('网络中断'), findsOneWidget);
      expect(find.textContaining('场'), findsNothing);

      await tester.tap(find.text('重试'));
      expect(retried, 1);
    });

    testWidgets('有旧数据时刷新失败：照常显示，并注明是上次结果', (tester) async {
      await host(
        tester,
        LifeExamCard(
          exams: const <LmsExam>[examA, examB],
          error: '考试安排拉取失败：网络中断',
          now: fixedNow,
        ),
      );

      expect(find.text('2 场'), findsOneWidget);
      expect(find.text('高等数学'), findsOneWidget);
      expect(find.textContaining('下面是上次的结果'), findsOneWidget);
    });

    testWidgets('正常：场数在标题旁，时间待公布用警示色，显示临考倒计时', (tester) async {
      await host(
        tester,
        LifeExamCard(exams: const <LmsExam>[examA, examB], now: fixedNow),
      );
      expect(find.text('考试安排'), findsOneWidget);
      expect(find.text('2 场'), findsOneWidget);
      expect(find.text('高等数学'), findsOneWidget);
      expect(find.text('7 天后'), findsOneWidget);
      expect(find.textContaining('时间待公布'), findsOneWidget);
    });

    testWidgets('每行要给出「哪一场 · 在哪 · 找谁」', (tester) async {
      await host(
        tester,
        LifeExamCard(exams: const <LmsExam>[examA], now: fixedNow),
      );
      // 考试名称 / 考场 / 老师
      expect(find.textContaining('期末考试'), findsOneWidget);
      expect(find.textContaining('一教 302'), findsOneWidget);
      expect(find.textContaining('张老师'), findsOneWidget);
      // 时间在右侧单独显示
      expect(find.text('2026-01-08 09:00'), findsOneWidget);
    });

    testWidgets('按考试时间升序，未公布的排最后', (tester) async {
      await host(
        tester,
        LifeExamCard(
          now: fixedNow,
          exams: const <LmsExam>[
            // 未公布时间的那场（examB）即使先给，也要排到后面
            examB,
            LmsExam(
              courseName: '线性代数',
              examName: '期末考试',
              termLabel: '2026-1',
              timeText: '2026-01-20 14:00~16:00',
              location: '三教 201',
              teacher: '王老师',
            ),
            examA,
          ],
        ),
      );
      final xian = tester.getRect(find.text('线性代数')).top;
      final gao = tester.getRect(find.text('高等数学')).top;
      final english = tester.getRect(find.text('大学英语')).top;
      expect(gao, lessThan(xian), reason: '1 月 8 日应排在 1 月 20 日之前');
      expect(english, greaterThan(xian), reason: '时间未公布排最后');
    });

    testWidgets('已结束考试自动隐藏，未考场次保留座位号', (tester) async {
      await host(
        tester,
        LifeExamCard(
          now: () => DateTime(2026, 1, 10, 12, 0),
          exams: const <LmsExam>[
            examA, // 2026-01-08 09:00 已结束
            LmsExam(
              courseName: '大学物理',
              examName: '期末考试',
              termLabel: '2026-1',
              timeText: '2026-01-12 09:00~11:00',
              location: '二教 202',
              teacher: '赵老师',
              seatNumber: '12',
            ),
          ],
        ),
      );
      expect(find.text('1 场'), findsOneWidget);
      expect(find.text('高等数学'), findsNothing);
      expect(find.text('大学物理'), findsOneWidget);
      expect(find.textContaining('二教 202 · 12号座'), findsOneWidget);
    });

    testWidgets('全部考试结束且无错时整卡不占位', (tester) async {
      await host(
        tester,
        LifeExamCard(
          now: () => DateTime(2026, 1, 20, 12, 0),
          exams: const <LmsExam>[examA],
        ),
      );
      expect(find.text('考试安排'), findsNothing);
    });

    testWidgets('点击考试条目触发回调', (tester) async {
      LmsExam? tapped;
      await host(
        tester,
        LifeExamCard(
          now: fixedNow,
          exams: const <LmsExam>[examA],
          onTapExam: (exam) => tapped = exam,
        ),
      );
      await tester.tap(find.text('高等数学'));
      expect(tapped?.courseName, '高等数学');
    });
  });

  testWidgets('待办卡片内每分钟自动刷新倒计时，不依赖整页重建', (tester) async {
    var fakeNow = DateTime(2026, 11, 18, 10, 0);
    final deadline = DateTime(2026, 11, 18, 10, 10, 30);
    await host(
      tester,
      LifeTodoCard(
        todos: <LmsTodo>[
          LmsTodo(
            id: 1,
            courseId: 100,
            title: '高等数学作业',
            courseName: '高等数学',
            type: '作业',
            deadline: deadline,
          ),
        ],
        cxWorks: const <ChaoxingWork>[],
        now: () => fakeNow,
        onOpenTodo: (_) {},
        onOpenCxWork: (_) {},
      ),
    );

    expect(find.text('还有 10 分钟'), findsOneWidget);

    fakeNow = fakeNow.add(const Duration(minutes: 1));
    await tester.pump(const Duration(minutes: 1));
    expect(find.text('还有 9 分钟'), findsOneWidget);
  });
}
