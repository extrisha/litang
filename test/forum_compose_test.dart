import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/data/forum/forum_form_helper.dart';
import 'package:project_usst/data/forum/forum_models.dart';
import 'package:project_usst/data/forum/forum_repository.dart';
import 'package:project_usst/data/jwc/classroom_api.dart';
import 'package:project_usst/data/jwc/course_api.dart';
import 'package:project_usst/data/jwc/grade_api.dart';
import 'package:project_usst/data/models.dart';
import 'package:project_usst/pages/forum/widgets/compose_sheet.dart';
import 'package:project_usst/pages/forum_page.dart';

class _RacySubmitHistory extends ForumSubmitHistory {
  _RacySubmitHistory({
    required this.delayedTargetKey,
    required this.delayedResult,
  }) : super(persist: false);

  final String delayedTargetKey;
  final Completer<bool> delayedResult;

  @override
  Future<bool> hasSubmitted(String targetKey, {String? studentId}) {
    if (targetKey == delayedTargetKey) {
      return delayedResult.future;
    }
    return Future<bool>.value(false);
  }
}

class _SpyForumRepository extends MemoryForumRepository {
  int loadCount = 0;

  @override
  Future<ForumPageResult> load({
    required ForumCategory category,
    ForumSort sort = ForumSort.rating,
    String query = '',
    String canteenFilter = '',
    int page = 0,
    int pageSize = 8,
    bool highRatedOnly = false,
    bool favoritesOnly = false,
  }) {
    loadCount++;
    return super.load(
      category: category,
      sort: sort,
      query: query,
      canteenFilter: canteenFilter,
      page: page,
      pageSize: pageSize,
      highRatedOnly: highRatedOnly,
      favoritesOnly: favoritesOnly,
    );
  }
}

SchoolCourse _makeSchoolCourse({
  required String code,
  required String name,
  required String teacher,
  required String college,
}) {
  return SchoolCourse(
    courseCode: code,
    courseName: name,
    className: '01班',
    classCode: '$code-01',
    teacherName: teacher,
    teacherCode: 'T001',
    teacherTitle: '副教授',
    college: college,
    credit: '3.0',
    hours: '48',
    courseType: '必修',
    academicYear: '2026-2027',
    semester: '1',
    slots: const <CourseTimeSlot>[],
  );
}

void main() {
  testWidgets('FAB 打开课程选择器，仅联动教务在修与已修课程并预填完整字段', (tester) async {
    final repo = MemoryForumRepository();
    final history = ForumSubmitHistory(persist: false);
    ForumFormTarget? openedTarget;
    Uri? openedUri;

    final enrolled = CourseSnapshot(
      termLabel: '2026-2027 第1学期',
      xnm: '2026',
      xqm: '3',
      updatedAt: DateTime(2026, 10, 1),
      courses: const <Course>[
        Course(
          name: '编译原理',
          day: 0,
          start: 0,
          span: 2,
          room: '一教201',
          teacher: '赵老师',
          courseCode: 'COMP3001',
          courseKind: '专业核心课',
          credit: 3.0,
        ),
      ],
    );
    final grades = GradeSnapshot(
      updatedAt: DateTime(2026, 10, 1),
      grades: const <Grade>[
        Grade(
          name: '线性代数',
          code: 'MATH1002',
          termLabel: '2025-2026 第2学期',
          credit: 2.5,
          gradePoint: 4.0,
          scoreText: '92',
          scoreValue: 92,
          courseKind: '学科基础课程',
          teacher: '钱老师',
          key: 'k1',
          kchId: 'MATH1002',
          jxbId: 'j1',
          xnm: '2025',
          xqm: '12',
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: ForumPage(
          repository: repo,
          submitHistory: history,
          studentIdOverride: '22000199',
          enrolledCoursesOverride: enrolled,
          gradesOverride: grades,
          schoolCoursesOverride: <SchoolCourse>[
            _makeSchoolCourse(
              code: 'PHYS9999',
              name: '未修全校课程',
              teacher: '孙老师',
              college: '理学院',
            ),
          ],
          onOpenForm: (target, uri) async {
            openedTarget = target;
            openedUri = uri;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('写课程点评'));
    await tester.pumpAndSettle();

    expect(find.text('选择要评价的课程'), findsOneWidget);
    expect(find.text('编译原理'), findsOneWidget);
    expect(find.text('线性代数'), findsOneWidget);
    expect(find.text('未修全校课程'), findsNothing);
    expect(find.text('手动填写课程'), findsNothing);

    await tester.tap(find.text('编译原理'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('前往填写表单'));
    await tester.tap(find.text('前往填写表单'));
    await tester.pumpAndSettle();

    expect(openedTarget?.title, '编译原理');
    expect(openedTarget?.teacher, '赵老师');
    expect(openedTarget?.courseCode, 'COMP3001');
    expect(openedTarget?.courseKind, '专业核心课');
    expect(openedTarget?.credit, '3.0');
    expect(openedUri?.host, 'my.feishu.cn');
    expect(openedUri?.queryParameters['prefill_课程名称'], '编译原理');
    expect(openedUri?.queryParameters['prefill_任课教师'], '赵老师');
    expect(openedUri?.queryParameters['prefill_课程号'], 'COMP3001');
    expect(openedUri?.queryParameters['prefill_学期'], '2026-2027 第1学期');
    expect(openedUri?.queryParameters.containsKey('prefill_课程类型'), isFalse);
    expect(openedUri?.queryParameters.containsKey('prefill_学分'), isFalse);
    final token = openedUri?.queryParameters['prefill_校内校验码'] ?? '';
    expect(token, isNotEmpty);
    expect(token.startsWith('guest-'), isFalse);
  });

  testWidgets('本地防重：再次选择同一对象时给出已提交提醒', (tester) async {
    final repo = MemoryForumRepository();
    final history = ForumSubmitHistory(persist: false);
    await history.markSubmitted('course:course_MATH1001_张老师');

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: ForumPage(
          repository: repo,
          submitHistory: history,
          studentIdOverride: '22000199',
          enrolledCoursesOverride: CourseSnapshot(
            termLabel: '2026-2027 第1学期',
            xnm: '2026',
            xqm: '3',
            updatedAt: DateTime(2026, 10, 1),
            courses: const <Course>[
              Course(
                name: '高等数学 (上)',
                day: 0,
                start: 0,
                span: 2,
                room: '一教101',
                teacher: '张老师',
                courseCode: 'MATH1001',
                courseKind: '公共基础课',
                credit: 5.0,
              ),
            ],
          ),
          gradesOverride: GradeSnapshot(
            updatedAt: DateTime(2026, 10, 1),
            grades: const <Grade>[],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('写课程点评'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('高等数学 (上)').last);
    await tester.pumpAndSettle();

    expect(find.textContaining('你之前已跳转评价过该对象'), findsOneWidget);
  });

  testWidgets('食堂板块支持手动新增未收录档口并跳转预填表单', (tester) async {
    final repo = MemoryForumRepository();
    final history = ForumSubmitHistory(persist: false);
    ForumFormTarget? openedTarget;
    Uri? openedUri;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: ForumPage(
          repository: repo,
          submitHistory: history,
          studentIdOverride: '22000199',
          onOpenForm: (target, uri) async {
            openedTarget = target;
            openedUri = uri;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('食堂窗口'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('评价食堂窗口'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('新增未收录档口'));
    await tester.pumpAndSettle();

    expect(find.text('基础学院'), findsOneWidget);
    expect(find.text('本部'), findsOneWidget);
    expect(find.text('四食堂'), findsOneWidget);
    expect(find.text('思餐厅'), findsNothing);

    await tester.tap(find.text('本部'));
    await tester.pumpAndSettle();
    expect(find.text('四食堂'), findsNothing);
    expect(find.text('思餐厅'), findsOneWidget);
    expect(find.text('二食堂(麦当劳)'), findsOneWidget);
    expect(find.text('五食堂'), findsOneWidget);
    expect(find.text('一食堂(咪昵餐厅)'), findsOneWidget);

    await tester.tap(find.text('五食堂'));
    await tester.pumpAndSettle();

    final manualFields = find.descendant(
      of: find.byType(ComposeSheet),
      matching: find.byType(TextField),
    );
    await tester.enterText(manualFields.at(0), '黄焖鸡米饭');

    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('前往填写表单'));
    await tester.tap(find.text('前往填写表单'));
    await tester.pumpAndSettle();

    expect(openedTarget?.title, '黄焖鸡米饭');
    expect(openedTarget?.canteenName, '五食堂');
    expect(openedTarget?.campus, '本部');
    expect(openedUri?.queryParameters['prefill_窗口名称'], '黄焖鸡米饭');
    expect(openedUri?.queryParameters['prefill_食堂'], '五食堂');
    expect(openedUri?.queryParameters['prefill_校区'], '本部');
    final token = openedUri?.queryParameters['prefill_校内校验码'] ?? '';
    expect(token, isNotEmpty);
    expect(token.startsWith('guest-'), isFalse);
  });

  testWidgets('多节次乱序教师列表与成绩分隔符差异合并去重为同一门课', (tester) async {
    final repo = MemoryForumRepository();
    final history = ForumSubmitHistory(persist: false);

    final enrolled = CourseSnapshot(
      termLabel: '2026-2027 第1学期',
      xnm: '2026',
      xqm: '3',
      updatedAt: DateTime(2026, 10, 1),
      courses: const <Course>[
        Course(
          name: '金工实习B',
          day: 0,
          start: 0,
          span: 4,
          room: '工程中心',
          teacher: '黎明,李家玉,张梦真',
          courseCode: '34100012',
          courseKind: '实践类课程',
          credit: 2.0,
        ),
        Course(
          name: '金工实习B',
          day: 2,
          start: 0,
          span: 4,
          room: '工程中心',
          teacher: '张梦真,黎明,李家玉',
          courseCode: '34100012',
          courseKind: '实践类课程',
          credit: 2.0,
        ),
      ],
    );
    final grades = GradeSnapshot(
      updatedAt: DateTime(2026, 10, 1),
      grades: const <Grade>[
        Grade(
          name: '金工实习B',
          code: '34100012',
          termLabel: '2026-2027 第1学期',
          credit: 2.0,
          gradePoint: 4.0,
          scoreText: '90',
          scoreValue: 90,
          courseKind: '学科基础课程',
          teacher: '李家玉;张梦真;黎明',
          key: 'k1',
          kchId: '34100012',
          jxbId: 'j1',
          xnm: '2026',
          xqm: '3',
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: ForumPage(
          repository: repo,
          submitHistory: history,
          studentIdOverride: '2535055309',
          enrolledCoursesOverride: enrolled,
          gradesOverride: grades,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('写课程点评'));
    await tester.pumpAndSettle();

    expect(find.text('金工实习B'), findsOneWidget);
    expect(find.text('已联动教务在修与已修课程（1 门）'), findsOneWidget);
  });

  testWidgets('快速切换目标时 _checkHistory 竞态不会覆盖当前防重提示状态', (tester) async {
    final repo = MemoryForumRepository();
    final delayed = Completer<bool>();
    final history = _RacySubmitHistory(
      delayedTargetKey: 'course:course_COMP3001_赵老师',
      delayedResult: delayed,
    );
    final enrolled = CourseSnapshot(
      termLabel: '2026-2027 第1学期',
      xnm: '2026',
      xqm: '3',
      updatedAt: DateTime(2026, 10, 1),
      courses: const <Course>[
        Course(
          name: '编译原理',
          day: 0,
          start: 0,
          span: 2,
          room: '一教201',
          teacher: '赵老师',
          courseCode: 'COMP3001',
          courseKind: '专业核心课',
          credit: 3.0,
        ),
        Course(
          name: '线性代数',
          day: 1,
          start: 0,
          span: 2,
          room: '一教202',
          teacher: '钱老师',
          courseCode: 'MATH1002',
          courseKind: '学科基础课',
          credit: 2.5,
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: ForumPage(
          repository: repo,
          submitHistory: history,
          studentIdOverride: '22000199',
          enrolledCoursesOverride: enrolled,
          gradesOverride: GradeSnapshot(
            updatedAt: DateTime(2026, 10, 1),
            grades: const <Grade>[],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('写课程点评'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('编译原理'));
    await tester.pump();

    await tester.tap(find.text('重选'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('线性代数'));
    await tester.pumpAndSettle();

    delayed.complete(true);
    await tester.pumpAndSettle();

    expect(find.textContaining('你之前已跳转评价过该对象'), findsNothing);
  });

  testWidgets('传入 initialTarget 时不触发多余的仓库候选池加载', (tester) async {
    final spyRepo = _SpyForumRepository();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: ComposeSheet(
            repository: spyRepo,
            category: ForumCategory.canteen,
            initialTarget: const ForumFormTarget(
              category: ForumCategory.canteen,
              targetKey: 'canteen:c1',
              title: '测试档口',
              campus: '本部',
              canteenName: '五食堂',
            ),
            submitHistory: ForumSubmitHistory(persist: false),
            studentIdOverride: '22000101',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(spyRepo.loadCount, 0);
  });

  testWidgets('在修课程缺教师名但成绩有教师名时，合并后 targetKey 与预填教师保持一致', (tester) async {
    final repo = MemoryForumRepository();
    final history = ForumSubmitHistory(persist: false);
    ForumFormTarget? openedTarget;
    Uri? openedUri;

    final enrolled = CourseSnapshot(
      termLabel: '2026-2027 第1学期',
      xnm: '2026',
      xqm: '3',
      updatedAt: DateTime(2026, 10, 1),
      courses: const <Course>[
        Course(
          name: '线性代数',
          day: 0,
          start: 0,
          span: 2,
          room: '一教102',
          teacher: '',
          courseCode: 'MATH1002',
          courseKind: '学科基础课',
          credit: 2.5,
        ),
      ],
    );
    final grades = GradeSnapshot(
      updatedAt: DateTime(2026, 10, 1),
      grades: const <Grade>[
        Grade(
          name: '线性代数',
          code: 'MATH1002',
          termLabel: '2025-2026 第2学期',
          credit: 2.5,
          gradePoint: 4.0,
          scoreText: '92',
          scoreValue: 92,
          courseKind: '学科基础课',
          teacher: '钱老师',
          key: 'k1',
          kchId: 'MATH1002',
          jxbId: 'j1',
          xnm: '2025',
          xqm: '12',
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: ForumPage(
          repository: repo,
          submitHistory: history,
          studentIdOverride: '22000199',
          enrolledCoursesOverride: enrolled,
          gradesOverride: grades,
          onOpenForm: (target, uri) async {
            openedTarget = target;
            openedUri = uri;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('写课程点评'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('线性代数'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('前往填写表单'));
    await tester.tap(find.text('前往填写表单'));
    await tester.pumpAndSettle();

    expect(openedTarget?.teacher, '钱老师');
    expect(openedTarget?.targetKey, 'course:course_MATH1002_钱老师');
    final expectedToken = ForumFormHelper.currentTokenFor(
      'course:course_MATH1002_钱老师',
      studentIdOverride: '22000199',
    );
    expect(openedUri?.queryParameters['prefill_任课教师'], '钱老师');
    expect(openedUri?.queryParameters['prefill_校内校验码'], expectedToken);
  });
}
