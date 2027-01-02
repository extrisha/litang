import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphor_icons/phosphor_icons.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/widgets/app_search_field.dart';

/// 页面级搜索框：白底细边 + 放大镜 + 清空键，输入时只重建清空键。
void main() {
  Widget host(Widget child, {double textScale = 1}) => MaterialApp(
    theme: AppTheme.light(),
    home: MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
      child: Scaffold(
        body: Padding(padding: const EdgeInsets.all(16), child: child),
      ),
    ),
  );

  testWidgets('显示提示语；输入触发 onChanged；清空键只在有内容时出现', (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    final changes = <String>[];

    await tester.pumpWidget(
      host(
        AppSearchField(
          controller: controller,
          hintText: '搜索教室名',
          onChanged: changes.add,
        ),
      ),
    );

    expect(find.text('搜索教室名'), findsOneWidget);
    expect(find.byIcon(PhosphorIconsFill.xCircle), findsNothing);

    await tester.enterText(find.byType(TextField), '一教');
    await tester.pump();
    expect(changes, contains('一教'));
    expect(find.byIcon(PhosphorIconsFill.xCircle), findsOneWidget);

    await tester.tap(find.byIcon(PhosphorIconsFill.xCircle));
    await tester.pump();
    expect(controller.text, isEmpty);
    expect(changes.last, isEmpty);
    expect(find.byIcon(PhosphorIconsFill.xCircle), findsNothing);
  });

  testWidgets('2x 字号下不溢出', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final controller = TextEditingController(text: '很长很长的搜索词');
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      host(
        AppSearchField(controller: controller, hintText: '搜索课程名、教师或8位课程代码'),
        textScale: 2,
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('默认提示文案为「搜索」，且支持自定义 onClear 回调', (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    var cleared = false;

    await tester.pumpWidget(
      host(
        AppSearchField(controller: controller, onClear: () => cleared = true),
      ),
    );

    expect(find.text('搜索'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '测试');
    await tester.pump();
    expect(find.byIcon(PhosphorIconsFill.xCircle), findsOneWidget);

    await tester.tap(find.byIcon(PhosphorIconsFill.xCircle));
    await tester.pump();
    expect(controller.text, isEmpty);
    expect(cleared, isTrue);
  });
}
