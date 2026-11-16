import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/widgets/app_choice_chip.dart';
import 'package:project_usst/widgets/space_date_bar.dart';
import 'package:project_usst/pages/space/widgets/space_controls_bar.dart';

/// 空间预约列表顶部的控制条：**两行都占满，且每行内部手势一致**。
///
/// 改之前：第一行是「日期横向滚动条 + 人数下拉」，左边一坨、右边空一块，
/// 而且同一行里左边"点一下就选中"、右边"点开面板再选"，两种手势并排很别扭；
/// 第二行只有场馆一颗，占满整行。
///
/// 现在：第一行 = 日期三颗等分；第二行 = 场馆 / 人数两个下拉等分。
void main() {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);

  Widget host(Widget child, {double width = 320}) => MaterialApp(
    theme: AppTheme.light(),
    home: Scaffold(
      body: Center(
        child: SizedBox(width: width, child: child),
      ),
    ),
  );

  Widget bar({bool buildingOpen = false, bool capacityOpen = false}) =>
      SpaceControlsBar(
        date: today,
        onDateChanged: (_) {},
        capacityLabel: '人数',
        capacityFiltered: false,
        capacityOpen: capacityOpen,
        capacityAnchorKey: GlobalKey(),
        onCapacityTap: () {},
        buildingLabel: '全部场馆 · 3 间',
        buildingFiltered: false,
        buildingOpen: buildingOpen,
        buildingAnchorKey: GlobalKey(),
        onBuildingTap: () {},
      );

  testWidgets('两行都占满宽度（右侧不留空）', (tester) async {
    await tester.pumpWidget(host(bar()));
    await tester.pumpAndSettle();

    // 控制条自己左右各 16 的内边距，所以内容区宽 320-32=288
    final dateBar = tester.getRect(find.byType(SpaceDateBar));
    expect(dateBar.width, closeTo(288, 1), reason: '第一行整条铺满');

    final chips = find.byType(AppChoiceChip);
    // 3 颗日期 + 场馆 + 人数
    expect(chips, findsNWidgets(5));

    // 第二行两颗等分：场馆与人数同宽，且和第一行左右对齐、合起来铺满
    final building = tester.getRect(chips.at(3));
    final capacity = tester.getRect(chips.at(4));
    expect(building.width, closeTo(capacity.width, 1.5));
    expect(building.left, closeTo(dateBar.left, 1));
    expect(capacity.right, closeTo(dateBar.right, 1));
  });

  testWidgets('第二行两颗都是下拉（都带尾部箭头），不再混段选', (tester) async {
    await tester.pumpWidget(host(bar()));
    await tester.pumpAndSettle();

    final chips = tester.widgetList<AppChoiceChip>(find.byType(AppChoiceChip));
    final dropdowns = chips.where((c) => c.trailingIcon != null).toList();
    expect(dropdowns, hasLength(2), reason: '场馆 + 人数都是下拉');
    expect(
      chips.where((c) => c.trailingIcon == null),
      hasLength(3),
      reason: '日期三颗是段选',
    );
  });

  testWidgets('面板展开时箭头翻转（open 传到底）', (tester) async {
    await tester.pumpWidget(host(bar(buildingOpen: true, capacityOpen: true)));
    await tester.pumpAndSettle();

    final chips = tester.widgetList<AppChoiceChip>(find.byType(AppChoiceChip));
    expect(chips.where((c) => c.open).length, 2);
  });

  testWidgets('2x 字号 + 320 宽不溢出', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 640),
            textScaler: TextScaler.linear(2),
          ),
          child: Scaffold(
            body: Center(child: SizedBox(width: 320, child: bar())),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
