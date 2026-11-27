import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/data/forum/forum_form_helper.dart';
import 'package:project_usst/data/forum/forum_repository.dart';
import 'package:project_usst/pages/forum/forum_detail_page.dart';

void main() {
  testWidgets('详情页展示聚合概览、已收录评价列表及本地收藏', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final repo = MemoryForumRepository();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: ForumDetailPage(
          repository: repo,
          subjectId: 'course_math_1',
          submitHistory: ForumSubmitHistory(persist: false),
          studentIdOverride: '22000101',
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('高等数学 (上)'), findsOneWidget);
    expect(find.text('已收录评价'), findsOneWidget);
    expect(find.textContaining('定理推导会一步步板书带过'), findsOneWidget);

    await tester.tap(find.text('收藏').last);
    await tester.pumpAndSettle();

    expect(find.text('已收藏'), findsAtLeastNWidgets(1));
    final updated = await repo.byId('course_math_1');
    expect(updated?.favorited, isTrue);
  });

  testWidgets('点击补充评价/纠错打开确认弹窗并跳转预填表单', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final repo = MemoryForumRepository();
    final history = ForumSubmitHistory(persist: false);
    ForumFormTarget? openedTarget;
    Uri? openedUri;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: ForumDetailPage(
          repository: repo,
          subjectId: 'course_math_1',
          submitHistory: history,
          studentIdOverride: '22000101',
          onOpenForm: (target, uri) async {
            openedTarget = target;
            openedUri = uri;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('补充评价 / 纠错'));
    await tester.pumpAndSettle();

    expect(find.text('写课程点评'), findsOneWidget);
    final expectedToken = ForumFormHelper.currentTokenFor(
      'course:course_math_1',
      studentIdOverride: '22000101',
    );
    expect(find.textContaining('feishu.cn'), findsNothing);
    expect(find.textContaining(expectedToken), findsNothing);

    await tester.ensureVisible(find.text('前往填写表单'));
    await tester.tap(find.text('前往填写表单'));
    await tester.pumpAndSettle();

    expect(openedTarget?.title, '高等数学 (上)');
    expect(openedUri?.queryParameters['prefill_课程名称'], '高等数学 (上)');
    expect(openedUri?.queryParameters['prefill_校内校验码'], expectedToken);
    expect(await history.hasSubmitted('course:course_math_1'), isTrue);
  });
}
