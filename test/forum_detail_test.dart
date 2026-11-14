import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/data/forum/forum_models.dart';
import 'package:project_usst/data/forum/forum_repository.dart';
import 'package:project_usst/pages/forum/forum_detail_page.dart';
import 'package:project_usst/pages/forum/widgets/forum_cards.dart';
import 'package:project_usst/pages/forum_page.dart';

Widget host(ForumRepository repo) {
  return MaterialApp(
    theme: AppTheme.light(),
    home: ForumPage(repository: repo),
  );
}

ForumPost review({int likes = 3, String id = 'r1'}) => ForumPost(
  id: id,
  kind: ForumKind.review,
  courseName: '离散数学',
  author: '匿名',
  body: '老师讲得细，作业量适中，期中不考。',
  createdAt: DateTime.now().subtract(const Duration(hours: 2)),
  teacher: '理学院 · 周老师',
  rating: 4.5,
  tags: const <String>['划重点'],
  likes: likes,
);

ForumPost partner({int slots = 3, int joined = 1, String id = 'p1'}) =>
    ForumPost(
      id: id,
      kind: ForumKind.partner,
      courseName: '嵌入式系统设计',
      author: '同学',
      body: '缺一位做上位机的队友，硬件已调通。',
      createdAt: DateTime.now().subtract(const Duration(hours: 1)),
      slots: slots,
      joined: joined,
      likes: 1,
    );

Future<void> openFirstCard(WidgetTester tester) async {
  await tester.tap(find.byType(ReviewCard).first);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('详情页显示正文、教师与已有评论', (tester) async {
    final repo = MemoryForumRepository(seed: <ForumPost>[review()]);
    await repo.addComment('r1', '补充：期末是机考。', author: '同班');
    await tester.pumpWidget(host(repo));
    await tester.pumpAndSettle();
    await openFirstCard(tester);

    expect(find.byType(ForumDetailPage), findsOneWidget);
    expect(find.text('老师讲得细，作业量适中，期中不考。'), findsWidgets);
    expect(find.text('理学院 · 周老师'), findsOneWidget);
    expect(find.text('补充：期末是机考。'), findsOneWidget);
    expect(find.text('评论'), findsOneWidget);
  });

  testWidgets('发评论：内容立刻出现在列表末尾', (tester) async {
    final repo = MemoryForumRepository(seed: <ForumPost>[review()]);
    await tester.pumpWidget(host(repo));
    await tester.pumpAndSettle();
    await openFirstCard(tester);

    await tester.enterText(find.byType(TextField).last, '谢谢，很有用');
    await tester.tap(find.text('发送'));
    await tester.pumpAndSettle();

    expect(find.text('谢谢，很有用'), findsOneWidget);
    expect((await repo.byId('r1'))!.comments, hasLength(1));
  });

  testWidgets('空评论不发送', (tester) async {
    final repo = MemoryForumRepository(seed: <ForumPost>[review()]);
    await tester.pumpWidget(host(repo));
    await tester.pumpAndSettle();
    await openFirstCard(tester);

    await tester.tap(find.text('发送'));
    await tester.pumpAndSettle();

    expect((await repo.byId('r1'))!.comments, isEmpty);
  });

  testWidgets('详情页点赞会写回并同步列表', (tester) async {
    final repo = MemoryForumRepository(seed: <ForumPost>[review(likes: 3)]);
    await tester.pumpWidget(host(repo));
    await tester.pumpAndSettle();
    await openFirstCard(tester);

    await tester.tap(find.byIcon(Icons.favorite_border_rounded).first);
    await tester.pumpAndSettle();
    expect((await repo.byId('r1'))!.likes, 4);

    // 返回列表后计数也是新的
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(ReviewCard).first,
        matching: find.text('4'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('搭子详情：加入后名额减少', (tester) async {
    final repo = MemoryForumRepository(seed: <ForumPost>[partner()]);
    await tester.pumpWidget(host(repo));
    await tester.pumpAndSettle();

    await tester.tap(find.text('找搭子'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(PartnerCard).first);
    await tester.pumpAndSettle();

    expect(find.text('队伍 1/3 人'), findsOneWidget);

    await tester.tap(find.text('加入这队'));
    await tester.pumpAndSettle();

    expect(find.text('队伍 2/3 人'), findsOneWidget);
    expect(find.textContaining('还差 1 人'), findsWidgets);
  });

  testWidgets('自己发布的帖子可以删除，删完列表里就没有了', (tester) async {
    final repo = MemoryForumRepository(seed: const <ForumPost>[]);
    await repo.publish(
      const ForumDraft(
        kind: ForumKind.review,
        courseName: '离散数学',
        body: '老师讲得细，作业量适中，期中不考。',
        rating: 4,
      ),
    );
    await tester.pumpWidget(host(repo));
    await tester.pumpAndSettle();
    expect(find.byType(ReviewCard), findsOneWidget);

    await openFirstCard(tester);
    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();

    // 回到列表，已经空了
    expect(find.byType(ForumDetailPage), findsNothing);
    expect(find.byType(ReviewCard), findsNothing);
    expect(find.text('还没有人写评价'), findsOneWidget);
    expect(repo.all, isEmpty);
  });

  testWidgets('别人的帖子没有删除入口', (tester) async {
    final repo = MemoryForumRepository(seed: <ForumPost>[review()]);
    await tester.pumpWidget(host(repo));
    await tester.pumpAndSettle();
    await openFirstCard(tester);

    expect(find.byIcon(Icons.delete_outline), findsNothing);
  });
}
