import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/data/forum/forum_models.dart';
import 'package:project_usst/data/forum/forum_repository.dart';
import 'package:project_usst/pages/forum/widgets/compose_sheet.dart';
import 'package:project_usst/pages/forum/widgets/forum_cards.dart';
import 'package:project_usst/pages/forum_page.dart';

Widget host(ForumRepository repo) {
  return MaterialApp(
    theme: AppTheme.light(),
    home: ForumPage(repository: repo),
  );
}

Future<void> openCompose(WidgetTester tester) async {
  await tester.tap(find.text('写课程点评'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('FAB 打开评价表单', (tester) async {
    await tester.pumpWidget(host(MemoryForumRepository()));
    await tester.pumpAndSettle();

    await openCompose(tester);

    expect(find.byType(ComposeSheet), findsOneWidget);
    expect(find.text('写课程点评'), findsWidgets); // FAB 与表单标题重名
    expect(find.text('发布点评'), findsOneWidget);
  });

  testWidgets('什么都不填就提交，提示填写课程名', (tester) async {
    await tester.pumpWidget(host(MemoryForumRepository()));
    await tester.pumpAndSettle();
    await openCompose(tester);

    await tester.ensureVisible(find.text('发布点评'));
    await tester.tap(find.text('发布点评'));
    await tester.pumpAndSettle();

    expect(find.text('请填写课程名'), findsOneWidget);
    // 表单没关，用户可以继续填
    expect(find.byType(ComposeSheet), findsOneWidget);
  });

  testWidgets('填完课程名、评分、正文后发布成功并出现在列表首位', (tester) async {
    final repo = MemoryForumRepository(seed: const <ForumPost>[]);
    await tester.pumpWidget(host(repo));
    await tester.pumpAndSettle();
    await openCompose(tester);

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '离散数学');
    await tester.enterText(fields.at(1), '理学院 · 周老师');
    await tester.enterText(fields.at(2), '老师讲得细，作业量适中，期中不考，给分厚道。');

    // 打 5 分
    await tester.tap(find.byIcon(Icons.star_border_rounded).at(4));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('发布点评'));
    await tester.tap(find.text('发布点评'));
    await tester.pumpAndSettle();

    expect(find.byType(ComposeSheet), findsNothing);
    expect(find.byType(ReviewCard), findsOneWidget);
    expect(find.text('离散数学'), findsWidgets);
    expect(find.text('点评已发布，感谢分享'), findsOneWidget);
    expect(find.text('我发布的'), findsWidgets);
  });

  testWidgets('校验按类型走：搭子发布用另一套文案与字段', (tester) async {
    await tester.pumpWidget(host(MemoryForumRepository()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('找搭子'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('发布找搭子'));
    await tester.pumpAndSettle();

    expect(find.text('队伍人数'), findsOneWidget);
    // 评价才有的字段不该出现
    expect(find.text('打分'), findsNothing);
    expect(find.text('发布点评'), findsNothing);
  });

  testWidgets('发布找搭子后切到搭子列表', (tester) async {
    final repo = MemoryForumRepository(seed: const <ForumPost>[]);
    await tester.pumpWidget(host(repo));
    await tester.pumpAndSettle();

    await tester.tap(find.text('找搭子'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('发布找搭子'));
    await tester.pumpAndSettle();

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '嵌入式系统设计');
    await tester.enterText(fields.at(1), '缺一位做上位机的队友，硬件已经调通。');

    await tester.ensureVisible(find.text('发布'));
    await tester.tap(find.text('发布'));
    await tester.pumpAndSettle();

    expect(find.byType(PartnerCard), findsOneWidget);
    expect(find.text('已发布，等待同学加入'), findsOneWidget);
  });

  testWidgets('正文太短时给出提示且不发布', (tester) async {
    final repo = MemoryForumRepository(seed: const <ForumPost>[]);
    await tester.pumpWidget(host(repo));
    await tester.pumpAndSettle();
    await openCompose(tester);

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '离散数学');
    await tester.enterText(fields.at(2), '很好');
    await tester.tap(find.byIcon(Icons.star_border_rounded).at(4));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('发布点评'));
    await tester.tap(find.text('发布点评'));
    await tester.pumpAndSettle();

    expect(find.byType(ComposeSheet), findsOneWidget);
    expect(find.textContaining('至少'), findsOneWidget);
    expect(repo.all, isEmpty);
  });
}
