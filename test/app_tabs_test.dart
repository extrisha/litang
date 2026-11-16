import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/widgets/app_tabs.dart';

/// 带计数的 Tab 标签：空间不够时整体缩小，**不能丢字**。
///
/// 回归点：`Tab(text: '章节 55')` 在 3~5 个 Tab 平分屏宽 + 大字号时会被
/// M3 的淡出裁切，「55」只剩半截（用户报的就是这个）。
void main() {
  Future<void> host(
    WidgetTester tester, {
    required List<String> labels,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
          child: DefaultTabController(
            length: labels.length,
            child: Scaffold(
              appBar: AppBar(
                bottom: TabBar(
                  tabs: <Widget>[
                    for (final label in labels) AppTabLabel(label, count: 55),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('「章节 55」整行完整显示（三个 Tab）', (tester) async {
    await host(tester, labels: <String>['章节', '作业', '考试']);
    expect(find.text('章节 55'), findsOneWidget);

    final paragraph = tester.renderObject<RenderParagraph>(find.text('章节 55'));
    expect(paragraph.didExceedMaxLines, isFalse, reason: '不能被裁成两行');
    expect(paragraph.size.width, greaterThan(0));
  });

  testWidgets('2x 字号：缩小但仍是「章节 55」，两个 5 都在', (tester) async {
    await host(tester, labels: <String>['章节', '作业', '考试'], textScale: 2);
    final finder = find.text('章节 55');
    expect(finder, findsOneWidget);

    final paragraph = tester.renderObject<RenderParagraph>(finder);
    // 文本本身没被截断；FittedBox 只做缩放
    expect(paragraph.text.toPlainText(), '章节 55');
    expect(tester.takeException(), isNull);
  });

  testWidgets('五个 Tab（教务课程详情那种）也不丢字', (tester) async {
    await host(tester, labels: <String>['章节', '公告', '作业', '测试', '讨论']);
    for (final label in <String>['章节', '公告', '作业', '测试', '讨论']) {
      expect(find.text('$label 55'), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });
}
