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

ForumPost makeReview({
  required String id,
  required String course,
  required int likes,
  required Duration age,
  String body = '老师讲得清楚，作业量适中，给分厚道。',
}) {
  return ForumPost(
    id: id,
    kind: ForumKind.review,
    courseName: course,
    author: '匿名',
    body: body,
    createdAt: DateTime.now().subtract(age),
    teacher: '理学院',
    rating: 4.5,
    tags: const <String>['划重点'],
    likes: likes,
  );
}

ForumPost makePartner({
  required String id,
  required String course,
  required int likes,
  required Duration age,
  int slots = 3,
  int joined = 1,
}) {
  return ForumPost(
    id: id,
    kind: ForumKind.partner,
    courseName: course,
    author: '同学',
    body: '缺一位一起做课设的队友',
    createdAt: DateTime.now().subtract(age),
    slots: slots,
    joined: joined,
    likes: likes,
  );
}

void main() {
  testWidgets('首屏显示种子评价，并带评分与标签', (tester) async {
    await tester.pumpWidget(host(MemoryForumRepository()));
    await tester.pumpAndSettle();

    expect(find.byType(ReviewCard), findsWidgets);
    expect(find.text('高等数学 (上)'), findsOneWidget);
    expect(find.byType(RatingBadge), findsWidgets);
  });

  testWidgets('切到找搭子会换成搭子卡片', (tester) async {
    await tester.pumpWidget(host(MemoryForumRepository()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('找搭子'));
    await tester.pumpAndSettle();

    expect(find.byType(PartnerCard), findsWidgets);
    expect(find.byType(ReviewCard), findsNothing);
  });

  testWidgets('点卡片进详情，AppBar 标题跟着类型走', (tester) async {
    final repo = MemoryForumRepository(
      seed: <ForumPost>[
        makeReview(
          id: 'r1',
          course: '离散数学',
          likes: 3,
          age: const Duration(hours: 1),
        ),
      ],
    );
    await tester.pumpWidget(host(repo));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(ReviewCard).first);
    await tester.pumpAndSettle();

    expect(find.byType(ForumDetailPage), findsOneWidget);
    expect(find.text('课程评价'), findsOneWidget);
    expect(find.text('离散数学'), findsWidgets);
  });

  testWidgets('点赞后计数 +1，图标变实心', (tester) async {
    final repo = MemoryForumRepository(
      seed: <ForumPost>[
        makeReview(
          id: 'r1',
          course: '离散数学',
          likes: 3,
          age: const Duration(hours: 1),
        ),
      ],
    );
    await tester.pumpWidget(host(repo));
    await tester.pumpAndSettle();

    final card = find.byType(ReviewCard).first;
    expect(find.descendant(of: card, matching: find.text('3')), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: card,
        matching: find.byIcon(Icons.favorite_border_rounded),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.descendant(of: card, matching: find.text('4')), findsOneWidget);
    expect(
      find.descendant(of: card, matching: find.byIcon(Icons.favorite_rounded)),
      findsOneWidget,
    );
  });

  testWidgets('收藏后给出提示', (tester) async {
    final repo = MemoryForumRepository(
      seed: <ForumPost>[
        makeReview(
          id: 'r1',
          course: '离散数学',
          likes: 0,
          age: const Duration(hours: 1),
        ),
      ],
    );
    await tester.pumpWidget(host(repo));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.bookmark_border_rounded).first);
    await tester.pumpAndSettle();

    expect(find.text('已收藏'), findsOneWidget);
    expect(find.byIcon(Icons.bookmark_rounded), findsWidgets);
  });

  testWidgets('排序：最新 → 最热，第一位换人', (tester) async {
    final repo = MemoryForumRepository(
      seed: <ForumPost>[
        makeReview(
          id: 'new',
          course: '新课',
          likes: 1,
          age: const Duration(minutes: 30),
        ),
        makeReview(
          id: 'hot',
          course: '热门课',
          likes: 99,
          age: const Duration(days: 3),
        ),
      ],
    );
    await tester.pumpWidget(host(repo));
    await tester.pumpAndSettle();

    expect(
      tester.widget<ReviewCard>(find.byType(ReviewCard).first).post.courseName,
      '新课',
    );

    await tester.tap(find.text('最新'));
    await tester.pumpAndSettle();

    expect(find.text('最热'), findsOneWidget);
    expect(
      tester.widget<ReviewCard>(find.byType(ReviewCard).first).post.courseName,
      '热门课',
    );
  });

  testWidgets('空列表显示空态文案', (tester) async {
    await tester.pumpWidget(
      host(MemoryForumRepository(seed: const <ForumPost>[])),
    );
    await tester.pumpAndSettle();

    expect(find.text('还没有人写评价'), findsOneWidget);
    expect(find.byType(ReviewCard), findsNothing);
  });

  testWidgets('读取失败显示错误与重试，重试后恢复', (tester) async {
    final repo = MemoryForumRepository()..failNextLoad = true;
    await tester.pumpWidget(host(repo));
    await tester.pumpAndSettle();

    expect(find.text('理评数据读取失败，请稍后重试'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);

    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();

    expect(find.byType(ReviewCard), findsWidgets);
  });

  testWidgets('滚到底自动加载下一页', (tester) async {
    final repo = MemoryForumRepository(
      seed: <ForumPost>[
        for (var i = 0; i < 12; i++)
          makeReview(
            id: 'r$i',
            course: '课程 $i',
            likes: i,
            age: Duration(hours: i + 1),
          ),
      ],
    );
    await tester.pumpWidget(host(repo));
    await tester.pumpAndSettle();

    // 还有下一页时不该出现"没有更多了"
    expect(find.text('没有更多了'), findsNothing);

    // 懒加载列表只构建可见项，所以靠"滚到底 + 看结尾文案"判断分页是否接上
    for (var i = 0; i < 10 && find.text('没有更多了').evaluate().isEmpty; i++) {
      await tester.drag(find.byType(ListView), const Offset(0, -1200));
      await tester.pumpAndSettle();
    }

    expect(find.text('没有更多了'), findsOneWidget);
    expect(find.text('课程 11'), findsWidgets);
  });

  testWidgets('筛选：只看 4 分以上会过滤掉低分', (tester) async {
    final repo = MemoryForumRepository(
      seed: <ForumPost>[
        makeReview(
          id: 'good',
          course: '好课',
          likes: 5,
          age: const Duration(hours: 1),
        ),
        ForumPost(
          id: 'bad',
          kind: ForumKind.review,
          courseName: '一般课',
          author: '匿名',
          body: '给分很一般，作业还多，慎重。',
          createdAt: DateTime.now().subtract(const Duration(hours: 2)),
          rating: 2.5,
        ),
      ],
    );
    await tester.pumpWidget(host(repo));
    await tester.pumpAndSettle();
    expect(find.byType(ReviewCard), findsNWidgets(2));

    await tester.tap(find.byIcon(Icons.filter_alt_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.text('只看 4 分以上'));
    await tester.tap(find.text('应用'));
    await tester.pumpAndSettle();

    expect(find.byType(ReviewCard), findsOneWidget);
    expect(find.text('好课'), findsOneWidget);
    expect(find.text('一般课'), findsNothing);
  });
}
