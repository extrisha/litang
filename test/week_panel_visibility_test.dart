import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import 'package:project_usst/app_theme.dart';
import 'package:project_usst/widgets/filter_panel.dart';

/// 回归测试：周次面板必须直接定位到当前选中的那一周。
///
/// 周次面板现在复用首页「学院筛选」那套 [FilterPanel]（锚在标题下方、
/// 同宽、常显滚动条、无搜索框）。面板只露 8 行，而周次有 20 行，
/// 如果打开时从头显示，第 12 周连 widget 都不会被创建——用户既看不到它、
/// 也看不到勾选标记。`initialScrollOffset` 就是为这条服务的。
void main() {
  List<FilterOption> weeks({required int selected, required int current}) =>
      <FilterOption>[
        for (var week = 1; week <= 20; week++)
          FilterOption(
            value: '$week',
            label: week == current ? '第$week周（本周）' : '第$week周',
            selected: week == selected,
          ),
      ];

  Future<void> pumpPanel(
    WidgetTester tester, {
    required int selectedWeek,
    int? currentWeek,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 172,
              height: 8 * 44 + 16,
              child: FilterPanel(
                items: weeks(
                  selected: selectedWeek,
                  current: currentWeek ?? selectedWeek,
                ),
                // 与 today_page 一致：选中周滚到第 3 行位置
                initialScrollOffset: (selectedWeek - 3) * 44.0 < 0
                    ? 0
                    : (selectedWeek - 3) * 44.0,
                onPick: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('选中第 12 周时该行直接可见，并带勾选', (tester) async {
    await pumpPanel(tester, selectedWeek: 12);
    expect(find.text('第12周（本周）').hitTestable(), findsOneWidget);
    expect(
      find.byIcon(PhosphorIconsRegular.check).hitTestable(),
      findsOneWidget,
    );
  });

  testWidgets('选中第 1 周时不会莫名其妙往下滚', (tester) async {
    await pumpPanel(tester, selectedWeek: 1);
    expect(find.text('第1周（本周）').hitTestable(), findsOneWidget);
  });

  testWidgets('选中最后一周时该行可见', (tester) async {
    await pumpPanel(tester, selectedWeek: 20);
    expect(find.text('第20周（本周）').hitTestable(), findsOneWidget);
  });

  testWidgets('没有搜索框：周次面板不照搬学院那套', (tester) async {
    await pumpPanel(tester, selectedWeek: 5);
    expect(find.byType(TextField), findsNothing);
    expect(find.byIcon(PhosphorIconsRegular.magnifyingGlass), findsNothing);
  });

  testWidgets('点一行把 value 交回去', (tester) async {
    String? picked;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: SizedBox(
            width: 172,
            height: 8 * 44 + 16,
            child: FilterPanel(
              items: weeks(selected: 1, current: 1),
              onPick: (value) => picked = value,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('第2周'));
    await tester.pumpAndSettle();
    expect(picked, '2');
  });
}
