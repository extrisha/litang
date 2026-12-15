import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/pages/today/widgets/today_header_bar.dart';

/// 「今日」页右上角的动作现在是同一个小胶囊（浅灰底、胶囊圆角、最小高度 32）。
void main() {
  testWidgets('非当前学期隐藏本周，可点击学期副标题和回到本学期', (tester) async {
    var opens = 0;
    var resets = 0;
    final anchor = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: TodayHeaderBar(
            selectedWeek: 1,
            currentWeek: 1,
            isCurrentTerm: false,
            termLabel: '2025-2026 第2学期',
            termAnchorKey: anchor,
            onOpenTermMenu: () => opens++,
            onBackToCurrentTerm: () => resets++,
            weekMenuOpen: false,
            weekAnchorKey: GlobalKey(),
            onOpenWeekMenu: () {},
            onBackToCurrentWeek: () {},
          ),
        ),
      ),
    );
    expect(find.textContaining('本周'), findsNothing);
    expect(find.text('回到本学期'), findsOneWidget);
    expect(find.byKey(anchor), findsOneWidget);
    await tester.tap(find.text('2025-2026 第2学期'));
    await tester.tap(find.byTooltip('回到当前学期'));
    await tester.pumpAndSettle();
    expect(opens, 1);
    expect(resets, 1);
  });

  testWidgets('页头动作是 32 高的小胶囊，不是裸 IconButton', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: TodayHeaderBar(
            selectedWeek: 3,
            currentWeek: 3,
            termLabel: '2025-2026 第1学期',
            weekMenuOpen: false,
            weekAnchorKey: GlobalKey(),
            onOpenWeekMenu: () {},
            onBackToCurrentWeek: () {},
            onOpenMap: () {},
          ),
        ),
      ),
    );
    await tester.pump();

    final mapAction = find.byTooltip('校园地图');
    expect(mapAction, findsOneWidget);

    // 旧实现的 IconButton 是 48×48；现在的胶囊最小 32 高
    expect(tester.getSize(mapAction).height, 32);

    // 不再是 IconButton（那会带一层 48 的热区和 Material 的圆形水波）
    expect(
      find.descendant(of: mapAction, matching: find.byType(IconButton)),
      findsNothing,
    );

    final headerContainer = tester.widget<Container>(
      find
          .descendant(
            of: find.byType(TodayHeaderBar),
            matching: find.byType(Container),
          )
          .first,
    );
    expect(headerContainer.color, AppColors.bg);
  });

  testWidgets('桌面端展示上一周 / 下一周按钮并触发回调', (tester) async {
    var prev = 0;
    var next = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: TodayHeaderBar(
            selectedWeek: 3,
            currentWeek: 3,
            termLabel: '2025-2026 第1学期',
            weekMenuOpen: false,
            weekAnchorKey: GlobalKey(),
            onOpenWeekMenu: () {},
            onBackToCurrentWeek: () {},
            onOpenMap: () {},
            onPrevWeek: () => prev++,
            onNextWeek: () => next++,
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byTooltip('上一周'), findsOneWidget);
    expect(find.byTooltip('下一周'), findsOneWidget);

    final weekRect = tester.getRect(find.byTooltip('选择周次'));
    final prevRect = tester.getRect(find.byTooltip('上一周'));
    final nextRect = tester.getRect(find.byTooltip('下一周'));
    expect(prevRect.center.dy, closeTo(weekRect.center.dy, 6));
    expect(nextRect.center.dy, closeTo(weekRect.center.dy, 6));
    expect(prevRect.left, greaterThanOrEqualTo(weekRect.right - 1));
    expect(nextRect.left, greaterThanOrEqualTo(prevRect.right - 1));

    await tester.tap(find.byTooltip('上一周'));
    await tester.tap(find.byTooltip('下一周'));
    await tester.pump();

    expect(prev, 1);
    expect(next, 1);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
