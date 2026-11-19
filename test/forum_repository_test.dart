import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/forum/forum_form_helper.dart';
import 'package:project_usst/data/forum/forum_models.dart';
import 'package:project_usst/data/forum/forum_repository.dart';

void main() {
  group('ForumRepository & ForumSubject', () {
    test('load 按课程与食堂板块分开取，互不串场', () async {
      final repo = MemoryForumRepository();
      final courses = await repo.load(category: ForumCategory.course);
      final canteens = await repo.load(category: ForumCategory.canteen);

      expect(courses.items, isNotEmpty);
      expect(courses.items.every((e) => e.isCourse), isTrue);
      expect(canteens.items, isNotEmpty);
      expect(canteens.items.every((e) => e.isCanteen), isTrue);
    });

    test('load 支持评分、评价数与最近更新排序', () async {
      final now = DateTime.now();
      final repo = MemoryForumRepository(
        seed: <ForumSubject>[
          ForumSubject(
            id: 'a',
            category: ForumCategory.course,
            title: '低分多评旧课',
            subtitle: 'A',
            avgRating: 3.5,
            reviewCount: 10,
            updatedAt: now.subtract(const Duration(days: 10)),
          ),
          ForumSubject(
            id: 'b',
            category: ForumCategory.course,
            title: '高分少评旧课',
            subtitle: 'B',
            avgRating: 4.9,
            reviewCount: 1,
            updatedAt: now.subtract(const Duration(days: 5)),
          ),
          ForumSubject(
            id: 'c',
            category: ForumCategory.course,
            title: '中分新课',
            subtitle: 'C',
            avgRating: 4.2,
            reviewCount: 4,
            updatedAt: now.subtract(const Duration(days: 1)),
          ),
        ],
      );

      final byRating = await repo.load(
        category: ForumCategory.course,
        sort: ForumSort.rating,
      );
      expect(byRating.items.map((e) => e.id).toList(), <String>['b', 'c', 'a']);

      final byCount = await repo.load(
        category: ForumCategory.course,
        sort: ForumSort.count,
      );
      expect(byCount.items.map((e) => e.id).toList(), <String>['a', 'c', 'b']);

      final byLatest = await repo.load(
        category: ForumCategory.course,
        sort: ForumSort.latest,
      );
      expect(byLatest.items.map((e) => e.id).toList(), <String>['c', 'b', 'a']);
    });

    test('load 支持关键词搜索、食堂筛选、高分过滤与分页', () async {
      final now = DateTime.now();
      final repo = MemoryForumRepository(
        seed: <ForumSubject>[
          for (var i = 0; i < 5; i++)
            ForumSubject(
              id: 'ct_$i',
              category: ForumCategory.canteen,
              title: '档口 $i',
              subtitle: '北校区 · 第一食堂',
              canteenName: i.isEven ? '第一食堂' : '第二食堂',
              avgRating: i < 2 ? 4.6 : 3.5,
              reviewCount: 2,
              updatedAt: now,
            ),
        ],
      );

      final p0 = await repo.load(
        category: ForumCategory.canteen,
        page: 0,
        pageSize: 3,
      );
      expect(p0.items.length, 3);
      expect(p0.hasMore, isTrue);

      final p1 = await repo.load(
        category: ForumCategory.canteen,
        page: 1,
        pageSize: 3,
      );
      expect(p1.items.length, 2);
      expect(p1.hasMore, isFalse);

      final canteen1 = await repo.load(
        category: ForumCategory.canteen,
        canteenFilter: '第一食堂',
      );
      expect(canteen1.items.length, 3);

      final high = await repo.load(
        category: ForumCategory.canteen,
        highRatedOnly: true,
      );
      expect(high.items.length, 2);

      final searched = await repo.load(
        category: ForumCategory.canteen,
        query: '档口 3',
      );
      expect(searched.items.map((e) => e.id).toList(), <String>['ct_3']);
    });

    test('StaticForumRepository 支持远端抓取覆盖并叠加本地收藏', () async {
      final now = DateTime.now();
      final repo = StaticForumRepository(
        persist: false,
        remoteFetcher: () async => <ForumSubject>[
          ForumSubject(
            id: 'remote_1',
            category: ForumCategory.course,
            title: '远端静态课程',
            subtitle: '陈老师',
            avgRating: 4.8,
            reviewCount: 3,
            updatedAt: now,
          ),
        ],
      );

      final first = await repo.load(category: ForumCategory.course);
      expect(first.items.single.id, 'remote_1');

      final fav = await repo.toggleFavorite('remote_1');
      expect(fav.favorited, isTrue);

      final onlyFav = await repo.load(
        category: ForumCategory.course,
        favoritesOnly: true,
      );
      expect(onlyFav.items.single.id, 'remote_1');
    });

    test('ForumFormConfig.defaults.feedUrl 指向 /forum.json 且远端返回空列表时保留兜底示例库', () async {
      expect(ForumFormConfig.defaults.feedUrl, endsWith('/forum.json'));

      var returnNonEmpty = false;
      final repo = StaticForumRepository(
        persist: false,
        remoteFetcher: () async {
          if (!returnNonEmpty) return const <ForumSubject>[];
          return <ForumSubject>[
            ForumSubject(
              id: 'approved_1',
              category: ForumCategory.course,
              title: '已审核课程',
              subtitle: '林老师',
              avgRating: 4.5,
              reviewCount: 1,
              updatedAt: DateTime(2026, 11, 19),
            ),
          ];
        },
      );

      final initial = await repo.load(category: ForumCategory.course);
      expect(initial.items, isNotEmpty);
      expect(initial.items.any((e) => e.id == 'course_math_1'), isTrue);

      returnNonEmpty = true;
      await repo.refresh(forceRemote: true);
      final updated = await repo.load(category: ForumCategory.course);
      expect(updated.items.single.id, 'approved_1');
    });

    test('ForumSubject.fromJson 缺省均值与标签时能自动由 reviews 聚合', () {
      final subject = ForumSubject.fromJson(<String, dynamic>{
        'id': 'auto_1',
        'category': 'course',
        'title': '自动聚合测试',
        'subtitle': '测试教师',
        'updatedAt': '2026-11-01T10:00:00.000',
        'reviews': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'r1',
            'rating': 5.0,
            'tags': <String>['给分优厚', '划重点'],
            'body': '很好',
            'createdAt': '2026-11-01T10:00:00.000',
          },
          <String, dynamic>{
            'id': 'r2',
            'rating': 4.0,
            'tags': <String>['给分优厚'],
            'body': '不错',
            'createdAt': '2026-11-01T10:00:00.000',
          },
        ],
      });

      expect(subject.avgRating, closeTo(4.5, 0.001));
      expect(subject.reviewCount, 2);
      expect(subject.topTags.first, '给分优厚');
    });
  });

  group('ForumFormHelper & 匿名防重', () {
    test('同一个人对同一对象生成稳定不可逆校验码，换人或换对象即变化', () {
      final t1 = ForumFormHelper.buildVerificationToken(
        studentId: '22000101',
        targetKey: 'course:MATH1001',
      );
      final t2 = ForumFormHelper.buildVerificationToken(
        studentId: '22000101',
        targetKey: 'course:MATH1001',
      );
      final tOtherUser = ForumFormHelper.buildVerificationToken(
        studentId: '22000102',
        targetKey: 'course:MATH1001',
      );
      final tOtherCourse = ForumFormHelper.buildVerificationToken(
        studentId: '22000101',
        targetKey: 'course:CS2014',
      );

      expect(t1, t2);
      expect(t1.contains('22000101'), isFalse);
      expect(t1.split('-').first, tOtherCourse.split('-').first);
      expect(t1, isNot(tOtherCourse));
      expect(t1.split('-').first, isNot(tOtherUser.split('-').first));
    });

    test('buildFormUri 正确拼接 URL 预填参数与校验码', () {
      const config = ForumFormConfig(
        courseFormUrl: 'https://example.feishu.cn/share/base/form/shrcnTest',
      );
      const target = ForumFormTarget(
        category: ForumCategory.course,
        targetKey: 'course:MATH1001',
        title: '高等数学 (上)',
        teacher: '张老师',
        courseCode: 'MATH1001',
      );
      final uri = ForumFormHelper.buildFormUri(
        target: target,
        token: 'abc1234567-ef890123',
        config: config,
      );

      expect(uri, isNotNull);
      expect(uri!.queryParameters['prefill_课程名称'], '高等数学 (上)');
      expect(uri.queryParameters['prefill_任课教师'], '张老师');
      expect(uri.queryParameters['prefill_课程号'], 'MATH1001');
      expect(uri.queryParameters['prefill_校内校验码'], 'abc1234567-ef890123');
    });
  });
}
