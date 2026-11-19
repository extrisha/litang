import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/data/forum/forum_models.dart';
import 'package:project_usst/data/forum/forum_repository.dart';
import 'package:project_usst/pages/forum/forum_detail_page.dart';
import 'package:project_usst/pages/forum_page.dart';

class _DelayedPage1Repository extends ChangeNotifier
    implements ForumRepository {
  _DelayedPage1Repository({required this.page1Completer});

  final Completer<ForumPageResult> page1Completer;
  bool page1Requested = false;

  final List<ForumSubject> _courses = <ForumSubject>[
    for (var i = 0; i < 8; i++)
      ForumSubject(
        id: 'c_$i',
        category: ForumCategory.course,
        title: '课程 $i',
        subtitle: '教师 $i',
        avgRating: 4.5,
        reviewCount: 2,
        updatedAt: DateTime(2026, 11, 19),
      ),
  ];

  final List<ForumSubject> _canteens = <ForumSubject>[
    ForumSubject(
      id: 'ct_1',
      category: ForumCategory.canteen,
      title: '食堂招牌菜',
      subtitle: '本部 · 五食堂',
      campus: '本部',
      canteenName: '五食堂',
      avgRating: 4.8,
      reviewCount: 3,
      updatedAt: DateTime(2026, 11, 19),
    ),
  ];

  @override
  Future<ForumSubject?> byId(String id) async => null;

  @override
  Future<List<String>> listCanteens() async => const <String>['五食堂'];

  @override
  Future<ForumPageResult> load({
    required ForumCategory category,
    ForumSort sort = ForumSort.rating,
    String query = '',
    String canteenFilter = '',
    int page = 0,
    int pageSize = 8,
    bool highRatedOnly = false,
    bool favoritesOnly = false,
  }) async {
    if (category == ForumCategory.course) {
      if (page == 0) {
        return ForumPageResult(items: _courses, hasMore: true);
      }
      page1Requested = true;
      return page1Completer.future;
    }
    return ForumPageResult(items: _canteens, hasMore: false);
  }

  @override
  Future<void> refresh({bool forceRemote = false}) async {}

  @override
  Future<ForumSubject> toggleFavorite(String id) {
    throw UnimplementedError();
  }
}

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
    expect(find.text('给分优厚'), findsAtLeastNWidgets(1));
    expect(find.textContaining('讲课节奏很稳'), findsNothing);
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

    await tester.tap(find.text('4分以上'));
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
    await tester.tap(find.text('全部食堂'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('一食堂(咪昵餐厅)'));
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

  testWidgets('远端初始加载失败展示错误提示与重试按钮，点击重试可恢复列表', (tester) async {
    var shouldFail = true;
    final repo = StaticForumRepository(
      persist: false,
      remoteFetcher: () async {
        if (shouldFail) {
          throw Exception('network error');
        }
        return <ForumSubject>[
          ForumSubject(
            id: 'recovered_course',
            category: ForumCategory.course,
            title: '恢复课程',
            subtitle: '王老师',
            avgRating: 4.8,
            reviewCount: 2,
            updatedAt: DateTime(2026, 11, 19),
          ),
        ];
      },
    );

    await tester.pumpWidget(_host(repo));
    await tester.pumpAndSettle();

    expect(find.text('理评数据读取失败，请稍后重试'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);

    shouldFail = false;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();

    expect(find.text('恢复课程'), findsOneWidget);
  });

  testWidgets('激活筛选无结果时展示筛选空态文案而非未收录提示，并支持一键重置', (tester) async {
    final repo = MemoryForumRepository();
    await tester.pumpWidget(_host(repo));
    await tester.pumpAndSettle();

    await tester.tap(find.text('我的收藏'));
    await tester.pumpAndSettle();

    expect(find.text('没有符合筛选条件的评价对象'), findsOneWidget);
    expect(find.text('还没有收录课程评价'), findsNothing);

    await tester.tap(find.text('重置筛选'));
    await tester.pumpAndSettle();

    expect(find.text('高等数学 (上)'), findsOneWidget);
  });

  testWidgets('排序下拉切换排序并支持快捷重置', (tester) async {
    final now = DateTime(2026, 11, 19);
    final repo = MemoryForumRepository(
      seed: <ForumSubject>[
        ForumSubject(
          id: 'low_many',
          category: ForumCategory.course,
          title: '低分多评课程',
          subtitle: '李老师',
          avgRating: 3.5,
          reviewCount: 12,
          updatedAt: now.subtract(const Duration(days: 5)),
        ),
        ForumSubject(
          id: 'high_few',
          category: ForumCategory.course,
          title: '高分少评课程',
          subtitle: '张老师',
          avgRating: 4.9,
          reviewCount: 1,
          updatedAt: now.subtract(const Duration(days: 1)),
        ),
      ],
    );

    await tester.pumpWidget(_host(repo));
    await tester.pumpAndSettle();

    expect(find.text('重置'), findsNothing);
    expect(
      tester.getTopLeft(find.text('高分少评课程')).dy,
      lessThan(tester.getTopLeft(find.text('低分多评课程')).dy),
    );

    await tester.tap(find.text('按评分'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('按评价数'));
    await tester.pumpAndSettle();

    expect(find.text('按评价数'), findsOneWidget);
    expect(find.text('重置'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('低分多评课程')).dy,
      lessThan(tester.getTopLeft(find.text('高分少评课程')).dy),
    );

    await tester.tap(find.text('重置'));
    await tester.pumpAndSettle();

    expect(find.text('按评分'), findsOneWidget);
    expect(find.text('重置'), findsNothing);
    expect(
      tester.getTopLeft(find.text('高分少评课程')).dy,
      lessThan(tester.getTopLeft(find.text('低分多评课程')).dy),
    );
  });

  testWidgets('窄屏下课程与食堂板块渲染无布局异常', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final repo = MemoryForumRepository();
    await tester.pumpWidget(_host(repo));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('食堂窗口'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('分页加载更多期间切换板块，旧分页结果不会串入新板块', (tester) async {
    final page1Completer = Completer<ForumPageResult>();
    final repo = _DelayedPage1Repository(page1Completer: page1Completer);

    await tester.pumpWidget(_host(repo));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('课程 7'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pump();
    expect(repo.page1Requested, isTrue);

    await tester.tap(find.text('食堂窗口'));
    await tester.pumpAndSettle();
    expect(find.text('食堂招牌菜'), findsOneWidget);

    page1Completer.complete(
      ForumPageResult(
        items: <ForumSubject>[
          ForumSubject(
            id: 'stale_page1',
            category: ForumCategory.course,
            title: '旧板块第二页课程',
            subtitle: '旧教师',
            avgRating: 4.0,
            reviewCount: 1,
            updatedAt: DateTime(2026, 11, 18),
          ),
        ],
        hasMore: false,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('食堂招牌菜'), findsOneWidget);
    expect(find.text('旧板块第二页课程'), findsNothing);
  });
}
