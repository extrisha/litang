import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/data/forum/forum_form_helper.dart';
import 'package:project_usst/data/forum/forum_repository.dart';
import 'package:project_usst/data/jwc/classroom_api.dart';
import 'package:project_usst/pages/forum/widgets/compose_sheet.dart';
import 'package:project_usst/pages/forum_page.dart';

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
  testWidgets('FAB 打开课程选择器，联动全校课表搜索并跳转预填表单', (tester) async {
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
          schoolCoursesOverride: <SchoolCourse>[
            _makeSchoolCourse(
              code: 'COMP3001',
              name: '编译原理',
              teacher: '赵老师',
              college: '光电学院',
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

    await tester.tap(find.text('编译原理'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('前往填写表单'));
    await tester.tap(find.text('前往填写表单'));
    await tester.pumpAndSettle();

    expect(openedTarget?.title, '编译原理');
    expect(openedTarget?.teacher, '赵老师');
    expect(openedTarget?.courseCode, 'COMP3001');
    expect(openedUri?.host, 'my.feishu.cn');
    expect(openedUri?.queryParameters['prefill_课程名称'], '编译原理');
    expect(openedUri?.queryParameters['prefill_任课教师'], '赵老师');
    expect(openedUri?.queryParameters['prefill_课程号'], 'COMP3001');
    final token = openedUri?.queryParameters['prefill_校内校验码'] ?? '';
    expect(token, isNotEmpty);
    expect(token.startsWith('guest-'), isFalse);
  });

  testWidgets('本地防重：再次选择同一对象时给出已提交提醒', (tester) async {
    final repo = MemoryForumRepository();
    final history = ForumSubmitHistory(persist: false);
    await history.markSubmitted('course:course_math_1');

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: ForumPage(
          repository: repo,
          submitHistory: history,
          studentIdOverride: '22000199',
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

    final manualFields = find.descendant(
      of: find.byType(ComposeSheet),
      matching: find.byType(TextField),
    );
    await tester.enterText(manualFields.at(0), '黄焖鸡米饭');
    await tester.enterText(manualFields.at(1), '第四食堂');
    await tester.enterText(manualFields.at(2), '军工路北校区');

    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('前往填写表单'));
    await tester.tap(find.text('前往填写表单'));
    await tester.pumpAndSettle();

    expect(openedTarget?.title, '黄焖鸡米饭');
    expect(openedTarget?.canteenName, '第四食堂');
    expect(openedTarget?.campus, '军工路北校区');
    expect(openedUri?.queryParameters['prefill_窗口名称'], '黄焖鸡米饭');
    expect(openedUri?.queryParameters['prefill_食堂'], '第四食堂');
    expect(openedUri?.queryParameters['prefill_校区'], '军工路北校区');
    final token = openedUri?.queryParameters['prefill_校内校验码'] ?? '';
    expect(token, isNotEmpty);
    expect(token.startsWith('guest-'), isFalse);
  });
}
