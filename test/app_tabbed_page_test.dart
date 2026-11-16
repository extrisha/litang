import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/widgets/app_tabbed_page.dart';
import 'package:project_usst/widgets/app_tabs.dart';

/// 分页详情骨架：标题、TabBar、TabBarView 三者必须一一对应。
void main() {
  Widget host({List<Widget>? tabs, List<Widget>? children}) {
    return MaterialApp(
      theme: AppTheme.light(),
      home: AppTabbedPage(
        title: '高等数学（下）',
        tabs:
            tabs ??
            const <Widget>[AppTabLabel('章节'), AppTabLabel('作业', count: 2)],
        children:
            children ??
            const <Widget>[
              Center(child: Text('章节内容')),
              Center(child: Text('作业内容')),
            ],
      ),
    );
  }

  testWidgets('标题、Tab 与页面一一对应，切换后换内容', (tester) async {
    await tester.pumpWidget(host());
    await tester.pumpAndSettle();

    expect(find.text('高等数学（下）'), findsOneWidget);
    expect(find.text('章节内容'), findsOneWidget);
    expect(find.text('作业内容'), findsNothing, reason: '默认停在第一个 Tab');

    await tester.tap(find.text('作业 2'));
    await tester.pumpAndSettle();
    expect(find.text('作业内容'), findsOneWidget);
  });

  testWidgets('长标题用省略号收住，不把 TabBar 挤歪', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const AppTabbedPage(
          title: '一门名字特别特别长的课程用来验证标题栏不会被撑破（2026 秋）',
          tabs: <Widget>[AppTabLabel('章节'), AppTabLabel('作业')],
          children: <Widget>[SizedBox(), SizedBox()],
        ),
      ),
    );
    await tester.pumpAndSettle();

    final title = tester.widget<Text>(find.textContaining('一门名字特别'));
    expect(title.overflow, TextOverflow.ellipsis);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tabs 与 children 数量不一致时断言', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const AppTabbedPage(
          title: 'x',
          tabs: <Widget>[AppTabLabel('章节'), AppTabLabel('作业')],
          children: <Widget>[SizedBox()],
        ),
      ),
    );
    expect(tester.takeException(), isAssertionError);
  });
}
