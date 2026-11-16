import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/pages/internal_mode_page.dart';
import 'package:project_usst/widgets/app_motion.dart';
import 'package:project_usst/widgets/app_tile.dart';

/// 内部模式页也要跟全站同一套：
///   * 可点的行用 [AppTile]（按下整行柔光 + 内容内收），不是裸 `ListTile`；
///   * 破坏性操作（关闭内部模式）用危险色的 AppTile；
///   * 状态文案切换走 [MotionSwitcher] 淡化，不硬替换。
void main() {
  Future<void> mount(WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light(), home: const InternalModePage()),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('入口行都是 AppTile（有统一点击反馈）', (tester) async {
    await mount(tester);

    for (final title in <String>['打开诊断', '选定基准点', '清空已处理记录', '关闭内部模式']) {
      expect(
        find.widgetWithText(AppTile, title),
        findsOneWidget,
        reason: '$title 应该走 AppTile',
      );
    }
  });

  testWidgets('关闭内部模式是破坏性样式', (tester) async {
    await mount(tester);

    final tile = tester.widget<AppTile>(find.widgetWithText(AppTile, '关闭内部模式'));
    expect(tile.destructive, isTrue);
  });

  testWidgets('状态卡片用 MotionSwitcher 淡化切换', (tester) async {
    await mount(tester);

    expect(find.byType(MotionSwitcher), findsWidgets);
    expect(find.textContaining('监控'), findsWidgets);
  });
}
