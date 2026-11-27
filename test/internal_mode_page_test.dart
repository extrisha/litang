import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/pages/internal_mode_page.dart';
import 'package:project_usst/widgets/app_tile.dart';

/// 内部测试页也要跟全站同一套：
///   * 可点的行用 [AppTile]（按下整行柔光 + 内容内收），不是裸 `ListTile`；
///   * 破坏性操作（关闭内部测试）用危险色的 AppTile。
void main() {
  Future<void> mount(WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light(), home: const InternalModePage()),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('标题为「内部测试」且入口行都是 AppTile', (tester) async {
    await mount(tester);

    expect(find.text('内部测试'), findsOneWidget);
    for (final title in <String>['定位诊断与采样导出', '关闭内部测试']) {
      expect(
        find.widgetWithText(AppTile, title),
        findsOneWidget,
        reason: '$title 应该走 AppTile',
      );
    }
  });

  testWidgets('关闭内部测试是破坏性样式', (tester) async {
    await mount(tester);

    final tile = tester.widget<AppTile>(find.widgetWithText(AppTile, '关闭内部测试'));
    expect(tile.destructive, isTrue);
  });
}
