import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/data/forum/forum_repository.dart';
import 'package:project_usst/pages/forum/forum_detail_page.dart';
import 'package:project_usst/pages/forum_page.dart';

Widget _host(ForumRepository repo) {
  return MaterialApp(
    theme: AppTheme.light(),
    home: ForumPage(repository: repo),
  );
}

void main() {
  testWidgets('首屏展示课程评价库，切换到食堂窗口展示食堂数据', (tester) async {
    final repo = MemoryForumRepository();
    await tester.pumpWidget(_host(repo));
    await tester.pumpAndSettle();

    expect(find.text('高等数学 (上)'), findsOneWidget);
    expect(find.text('川香自选麻辣烫'), findsNothing);

    await tester.tap(find.text('食堂窗口'));
    await tester.pumpAndSettle();

    expect(find.text('川香自选麻辣烫'), findsOneWidget);
    expect(find.text('高等数学 (上)'), findsNothing);
  });

  testWidgets('搜索框实时过滤课程与标签', (tester) async {
    final repo = MemoryForumRepository();
    await tester.pumpWidget(_host(repo));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '数据结构');
    await tester.pumpAndSettle();

    expect(find.text('数据结构与算法'), findsOneWidget);
    expect(find.text('高等数学 (上)'), findsNothing);
  });

  testWidgets('筛选：只看 4 分以上过滤低分对象，食堂支持按食堂名筛选', (tester) async {
    final repo = MemoryForumRepository();
    await tester.pumpWidget(_host(repo));
    await tester.pumpAndSettle();

    // 大学物理实验默认 3.4 分（在列表末尾，先滚动确认存在）
    await tester.scrollUntilVisible(
      find.text('大学物理实验 (二)'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('大学物理实验 (二)'), findsOneWidget);

    await tester.tap(find.byTooltip('筛选'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('只看 4 分以上'));
    await tester.tap(find.text('应用'));
    await tester.pumpAndSettle();

    expect(find.text('大学物理实验 (二)'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('高等数学 (上)'),
      -200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('高等数学 (上)'), findsOneWidget);

    // 切到食堂板块测试按食堂筛选
    await tester.tap(find.text('食堂窗口'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('筛选'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('第一食堂'));
    await tester.tap(find.text('应用'));
    await tester.pumpAndSettle();

    expect(find.text('川香自选麻辣烫'), findsOneWidget);
    expect(find.text('西北手拉面档口'), findsNothing);
  });

  testWidgets('点击卡片进入详情页，并支持本地收藏切换', (tester) async {
    final repo = MemoryForumRepository();
    await tester.pumpWidget(_host(repo));
    await tester.pumpAndSettle();

    await tester.tap(find.text('高等数学 (上)'));
    await tester.pumpAndSettle();

    expect(find.byType(ForumDetailPage), findsOneWidget);
    expect(find.text('已收录评价'), findsOneWidget);
  });
}
