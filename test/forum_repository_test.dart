import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/app_exception.dart';
import 'package:project_usst/data/cache_store.dart';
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

    test(
      'ForumFormConfig.defaults.feedUrl 指向 /forum.json 且默认无内置假样例数据',
      () async {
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
        expect(initial.items, isEmpty);

        returnNonEmpty = true;
        await repo.refresh(forceRemote: true);
        final updated = await repo.load(category: ForumCategory.course);
        expect(updated.items.single.id, 'approved_1');
      },
    );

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

    test(
      'StaticForumRepository 初次远端失败抛出 ForumLoadException，后续 refresh 可恢复',
      () async {
        var shouldFail = true;
        final repo = StaticForumRepository(
          persist: false,
          remoteFetcher: () async {
            if (shouldFail) {
              throw Exception('network down');
            }
            return <ForumSubject>[
              ForumSubject(
                id: 'recovered_1',
                category: ForumCategory.course,
                title: '恢复课程',
                subtitle: '王老师',
                avgRating: 4.7,
                reviewCount: 1,
                updatedAt: DateTime(2026, 11, 19),
              ),
            ];
          },
        );

        await expectLater(
          repo.load(category: ForumCategory.course),
          throwsA(
            allOf(
              isA<ForumLoadException>(),
              isA<AppException>().having(
                (e) => e.failure,
                'failure',
                AppFailure.network,
              ),
            ),
          ),
        );

        shouldFail = false;
        await repo.refresh(forceRemote: true);
        final loaded = await repo.load(category: ForumCategory.course);
        expect(loaded.items.single.id, 'recovered_1');
      },
    );

    test('StaticForumRepository 已有数据时 forceRemote 失败仍抛异常并保留旧数据', () async {
      var shouldFail = false;
      final repo = StaticForumRepository(
        persist: false,
        remoteFetcher: () async {
          if (shouldFail) {
            throw Exception('timeout');
          }
          return <ForumSubject>[
            ForumSubject(
              id: 'cached_1',
              category: ForumCategory.course,
              title: '已有课程',
              subtitle: '张老师',
              avgRating: 4.5,
              reviewCount: 2,
              updatedAt: DateTime(2026, 11, 18),
            ),
          ];
        },
      );

      final initial = await repo.load(category: ForumCategory.course);
      expect(initial.items.single.id, 'cached_1');

      shouldFail = true;
      await expectLater(
        repo.refresh(forceRemote: true),
        throwsA(isA<ForumLoadException>()),
      );

      final after = await repo.load(category: ForumCategory.course);
      expect(after.items.single.id, 'cached_1');
    });

    test('ForumSubject.fromJson 与 ForumReviewItem.fromJson 缺失时间戳时确定性回退', () {
      final derived = ForumSubject.fromJson(<String, dynamic>{
        'id': 'time_derived',
        'category': 'course',
        'title': '派生时间课程',
        'subtitle': '测试教师',
        'reviews': <Map<String, dynamic>>[
          <String, dynamic>{'id': 'r1', 'rating': 4.0, 'body': '无时间'},
          <String, dynamic>{
            'id': 'r2',
            'rating': 5.0,
            'body': '有时间',
            'createdAt': '2026-11-01T10:00:00.000',
          },
        ],
      });

      expect(derived.reviews.first.createdAt, kForumUnknownTime);
      expect(derived.updatedAt, DateTime(2026, 11, 1, 10));

      final unknown = ForumSubject.fromJson(<String, dynamic>{
        'id': 'time_unknown',
        'category': 'course',
        'title': '无时间课程',
        'subtitle': '测试教师',
        'updatedAt': 'not-a-date',
      });
      expect(unknown.updatedAt, kForumUnknownTime);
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
      expect(t1.split('-').first, isNot(tOtherCourse.split('-').first));
      expect(t1, isNot(tOtherCourse));
      expect(t1.split('-').first, isNot(tOtherUser.split('-').first));
    });

    test('canonicalTargetKey 折叠大小写、空格与常见教师分隔符后生成一致校验码', () {
      final a = ForumFormHelper.buildVerificationToken(
        studentId: '22000101',
        targetKey: 'course:course_MATH1001_黎明、李家玉',
      );
      final b = ForumFormHelper.buildVerificationToken(
        studentId: '22000101',
        targetKey: 'course:course_math1001_黎明, 李家玉',
      );
      expect(a, b);
      expect(a, '8d148f3307-d47ac43f');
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

    test('ForumSubmitHistory 通过 CacheStore 脱敏持久化、按账号隔离并响应统一清理缓存', () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'litang_forum_hist',
      );
      CacheStore.directoryOverride = () async => tempDir;
      CacheStore.clearMemory();
      addTearDown(() async {
        CacheStore.directoryOverride = null;
        CacheStore.clearMemory();
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final history = ForumSubmitHistory(persist: true);
      await history.markSubmitted('course:MATH1001', studentId: '22000101');

      expect(
        await history.hasSubmitted('course:MATH1001', studentId: '22000101'),
        isTrue,
      );
      expect(
        await history.hasSubmitted('course:MATH1001', studentId: '22000102'),
        isFalse,
      );

      CacheStore.clearMemory();
      expect(
        await history.hasSubmitted('course:MATH1001', studentId: '22000101'),
        isTrue,
      );

      final raw = await CacheStore.readRaw('forum_submitted_targets_v2');
      expect(raw, isNotNull);
      expect(raw!.contains('22000101'), isFalse);
      expect(raw.contains('course:MATH1001'), isFalse);

      await CacheStore.clearCache();
      expect(
        await history.hasSubmitted('course:MATH1001', studentId: '22000101'),
        isFalse,
      );
    });

    test('StaticForumRepository 在 CacheStore.clearCache 后会重新加载远端数据', () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'litang_forum_repo',
      );
      CacheStore.directoryOverride = () async => tempDir;
      CacheStore.clearMemory();
      addTearDown(() async {
        CacheStore.directoryOverride = null;
        CacheStore.clearMemory();
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      var fetchCount = 0;
      final repo = StaticForumRepository(
        persist: true,
        remoteFetcher: () async {
          fetchCount++;
          return <ForumSubject>[
            ForumSubject(
              id: 'fetch_$fetchCount',
              category: ForumCategory.course,
              title: '课程_$fetchCount',
              subtitle: '教师',
              avgRating: 4.5,
              reviewCount: 1,
              updatedAt: DateTime(2026, 11, 19),
            ),
          ];
        },
      );

      final first = await repo.load(category: ForumCategory.course);
      expect(first.items.single.id, 'fetch_1');
      expect(fetchCount, 1);

      await CacheStore.clearCache();

      final second = await repo.load(category: ForumCategory.course);
      expect(fetchCount, 2);
      expect(second.items.single.id, 'fetch_2');
    });
  });
}
