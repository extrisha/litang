import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/app_tokens.dart';
import 'package:project_usst/data/lms/todo_api.dart';
import 'package:project_usst/pages/life/widgets/life_course_card.dart';

/// 切源胶囊的**切换动画**：底色在红/蓝之间过渡、文案交叉淡化，而不是"啪"地
/// 换一个字符串。这里只钉住"动画确实存在且会跑"——具体曲线交给 AppMotion。
void main() {
  List<LmsCourseInfo> courses() => <LmsCourseInfo>[
    const LmsCourseInfo(
      id: '1',
      name: '高等数学（下）',
      teacher: '张老师',
      termCode: '2026-2027-1',
    ),
  ];

  testWidgets('切换时底色与文案都是过渡过去的', (tester) async {
    var showChaoxing = false;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => Padding(
              padding: const EdgeInsets.all(16),
              child: LifeCourseCard(
                courseInfos: courses(),
                onOpenCourse: (_) {},
                coursesLoading: false,
                coursesError: null,
                showChaoxingCourses: showChaoxing,
                onToggleSource: () => setState(() => showChaoxing = true),
                onRetry: () {},
                onLoginChaoxing: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('一网畅学'), findsOneWidget);
    // 胶囊底色：一网畅学 = infoBg
    Color pillColor() {
      final box = tester.widgetList<AnimatedContainer>(
        find.byType(AnimatedContainer),
      );
      final decoration =
          box.firstWhere((c) => c.decoration is BoxDecoration).decoration!
              as BoxDecoration;
      return decoration.color!;
    }

    final before = pillColor();

    await tester.tap(find.text('一网畅学'));
    await tester.pump();
    // 动画进行中：两个文案同时在场（交叉淡化）
    await tester.pump(const Duration(milliseconds: 80));
    expect(find.text('一网畅学'), findsOneWidget);
    expect(find.text('学习通'), findsOneWidget, reason: '淡出中的旧文案还在');

    await tester.pumpAndSettle();
    expect(find.text('学习通'), findsOneWidget);
    expect(find.text('一网畅学'), findsNothing);
    expect(pillColor(), isNot(before), reason: '底色要换成学习通那一档');
  });

  testWidgets('系统移除动画时直接切换（不会有过渡残留）', (tester) async {
    var showChaoxing = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => Padding(
                padding: const EdgeInsets.all(16),
                child: LifeCourseCard(
                  courseInfos: courses(),
                  onOpenCourse: (_) {},
                  coursesLoading: false,
                  coursesError: null,
                  showChaoxingCourses: showChaoxing,
                  onToggleSource: () => setState(() => showChaoxing = true),
                  onRetry: () {},
                  onLoginChaoxing: () {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('一网畅学'));
    await tester.pump();
    expect(find.text('学习通'), findsOneWidget);
    expect(find.text('一网畅学'), findsNothing);
  });

  testWidgets('课表色块用课程自己的 accent 做外发光（深浅都有）', (tester) async {
    for (final brightness in Brightness.values) {
      final glow = AppShadow.tileGlow(
        const Color(0xFF1677FF),
        dark: brightness == Brightness.dark,
      );
      expect(glow.length, 2, reason: '中性投影 + 一层色光');
      final light = glow.last;
      expect(light.color.a, greaterThan(0), reason: '$brightness 下要有光');
      expect(light.blurRadius, greaterThan(6), reason: '要晕开，不是硬边');
      expect(
        light.color.a,
        brightness == Brightness.dark ? greaterThan(0.25) : lessThan(0.25),
        reason: '深色要更亮才看得见',
      );
    }
  });
}
