import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/data/app_appearance.dart';
import 'package:project_usst/pages/settings_page.dart';
import 'package:project_usst/widgets/filter_panel.dart';

void main() {
  setUp(() {
    AppAppearance.instance.debugReset();
  });

  Future<void> pumpSettings(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light(), home: const SettingsPage()),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('跟随系统时同时显示浅/深主题色，切到浅色或深色后按需隐藏', (tester) async {
    await pumpSettings(tester);

    expect(find.text('外观'), findsOneWidget);
    expect(find.text('桌面小组件'), findsOneWidget);
    expect(find.text('界面字体'), findsNothing);
    expect(find.text('浅色主题色'), findsOneWidget);
    expect(find.text('深色主题色'), findsOneWidget);

    // 点开「深色模式」胶囊下拉菜单（FilterPanel）切换到「浅色」
    await tester.tap(find.text('跟随系统').first);
    await tester.pumpAndSettle();
    expect(find.byType(FilterPanel), findsOneWidget);

    await tester.tap(find.text('浅色').last);
    await tester.pumpAndSettle();
    expect(find.text('浅色主题色'), findsOneWidget);
    expect(find.text('深色主题色'), findsNothing);

    // 切换到「深色」
    await tester.tap(find.text('浅色').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('深色').last);
    await tester.pumpAndSettle();
    expect(find.text('浅色主题色'), findsNothing);
    expect(find.text('深色主题色'), findsOneWidget);
  });

  testWidgets('自定义主题色后显示重置按钮，点重置恢复默认', (tester) async {
    AppAppearance.instance.lightAccent.value = const Color(0xFF2563EB);
    await pumpSettings(tester);

    expect(find.text('重置'), findsOneWidget);
    await tester.tap(find.text('重置'));
    await tester.pumpAndSettle();

    expect(AppAppearance.instance.lightAccent.value, isNull);
    expect(find.text('重置'), findsNothing);
  });
}
