import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/forum/forum_models.dart';
import 'package:project_usst/data/forum/forum_repository.dart';

void main() {
  late MemoryForumRepository repo;

  setUp(() {
    repo = MemoryForumRepository();
  });

  group('load', () {
    test('按类型分开取，评价与搭子互不串场', () async {
      final reviews = await repo.load(kind: ForumKind.review, pageSize: 20);
      final partners = await repo.load(kind: ForumKind.partner, pageSize: 20);

      expect(reviews.items, isNotEmpty);
      expect(partners.items, isNotEmpty);
      expect(reviews.items.every((p) => p.isReview), isTrue);
      expect(partners.items.every((p) => p.isPartner), isTrue);
    });

    test('最新排序：时间倒序', () async {
      final page = await repo.load(kind: ForumKind.review, pageSize: 20);
      for (var i = 1; i < page.items.length; i++) {
        expect(
          page.items[i - 1].createdAt.isBefore(page.items[i].createdAt),
          isFalse,
        );
      }
    });

    test('最热排序：点赞多的在前', () async {
      final page = await repo.load(
        kind: ForumKind.review,
        sort: ForumSort.hottest,
        pageSize: 20,
      );
      for (var i = 1; i < page.items.length; i++) {
        expect(
          page.items[i - 1].likes,
          greaterThanOrEqualTo(page.items[i].likes),
        );
      }
    });

    test('分页：第一页带 hasMore，最后一页收住', () async {
      final first = await repo.load(kind: ForumKind.review, pageSize: 4);
      expect(first.items, hasLength(4));
      expect(first.hasMore, isTrue);

      final second = await repo.load(
        kind: ForumKind.review,
        page: 1,
        pageSize: 4,
      );
      expect(second.items, isNotEmpty);
      expect(second.hasMore, isFalse);

      // 两页不重复
      final ids = <String>{
        ...first.items.map((p) => p.id),
        ...second.items.map((p) => p.id),
      };
      expect(ids, hasLength(first.items.length + second.items.length));
    });

    test('超出范围的页码返回空页而不是抛错', () async {
      final page = await repo.load(kind: ForumKind.review, page: 99);
      expect(page.items, isEmpty);
      expect(page.hasMore, isFalse);
    });

    test('只要 4 分以上', () async {
      final page = await repo.load(
        kind: ForumKind.review,
        highRatedOnly: true,
        pageSize: 20,
      );
      expect(page.items, isNotEmpty);
      expect(page.items.every((p) => p.rating >= 4.0), isTrue);
    });

    test('failNextLoad 只影响下一次', () async {
      repo.failNextLoad = true;
      await expectLater(
        repo.load(kind: ForumKind.review),
        throwsA(isA<ForumValidationException>()),
      );
      final page = await repo.load(kind: ForumKind.review);
      expect(page.items, isNotEmpty);
    });
  });

  group('点赞 / 收藏', () {
    test('点赞可来回撤销，计数不会变负', () async {
      final page = await repo.load(kind: ForumKind.review);
      final target = page.items.first;
      final base = target.likes;

      final liked = await repo.toggleLike(target.id);
      expect(liked.liked, isTrue);
      expect(liked.likes, base + 1);

      final unliked = await repo.toggleLike(target.id);
      expect(unliked.liked, isFalse);
      expect(unliked.likes, base);
    });

    test('收藏是独立开关', () async {
      final page = await repo.load(kind: ForumKind.review);
      final target = page.items.first;

      final on = await repo.toggleFavorite(target.id);
      expect(on.favorited, isTrue);
      expect(on.liked, isFalse);

      final off = await repo.toggleFavorite(target.id);
      expect(off.favorited, isFalse);
    });

    test('变更会通知监听者', () async {
      var notified = 0;
      void listener() => notified++;
      repo.addListener(listener);
      addTearDown(() => repo.removeListener(listener));

      final page = await repo.load(kind: ForumKind.review);
      await repo.toggleLike(page.items.first.id);
      expect(notified, 1);
    });
  });

  group('评论', () {
    test('追加到末尾并保留顺序', () async {
      final page = await repo.load(kind: ForumKind.review);
      final target = page.items.first;
      final before = target.comments.length;

      await repo.addComment(target.id, '  第二条评论  ', author: '我');
      final updated = await repo.byId(target.id);

      expect(updated!.comments, hasLength(before + 1));
      expect(updated.comments.last.body, '第二条评论');
      expect(updated.comments.last.author, '我');
    });

    test('空评论被拒绝', () async {
      final page = await repo.load(kind: ForumKind.review);
      await expectLater(
        repo.addComment(page.items.first.id, '   '),
        throwsA(isA<ForumValidationException>()),
      );
    });

    test('超长评论被拒绝', () async {
      final page = await repo.load(kind: ForumKind.review);
      await expectLater(
        repo.addComment(page.items.first.id, 'x' * 201),
        throwsA(isA<ForumValidationException>()),
      );
    });
  });

  group('发布', () {
    const okReview = ForumDraft(
      kind: ForumKind.review,
      courseName: '离散数学',
      body: '老师讲得细，作业量适中，期中不考。',
      rating: 4.5,
      tags: <String>['讲得清楚'],
    );

    test('校验通过后插到最前面，且标记为自己的', () async {
      final before = await repo.load(kind: ForumKind.review, pageSize: 50);
      final created = await repo.publish(okReview);

      final after = await repo.load(kind: ForumKind.review, pageSize: 50);
      expect(after.items.length, before.items.length + 1);
      expect(after.items.first.id, created.id);
      expect(created.mine, isTrue);
      expect(created.rating, 4.5);
      expect(created.tags, <String>['讲得清楚']);
    });

    test('课程名为空时不写库', () async {
      await expectLater(
        repo.publish(
          const ForumDraft(
            kind: ForumKind.review,
            courseName: '  ',
            body: '老师很好，给分高。',
            rating: 4,
          ),
        ),
        throwsA(
          isA<ForumValidationException>().having(
            (e) => e.errors.containsKey('courseName'),
            '包含 courseName 错误',
            isTrue,
          ),
        ),
      );
    });

    test('评价正文太短被拒', () async {
      await expectLater(
        repo.publish(
          const ForumDraft(
            kind: ForumKind.review,
            courseName: '离散数学',
            body: '很好',
            rating: 4,
          ),
        ),
        throwsA(isA<ForumValidationException>()),
      );
    });

    test('评价没打分被拒', () async {
      await expectLater(
        repo.publish(
          const ForumDraft(
            kind: ForumKind.review,
            courseName: '离散数学',
            body: '老师讲得细，作业量适中，期中不考。',
          ),
        ),
        throwsA(isA<ForumValidationException>()),
      );
    });

    test('搭子人数越界被拒', () async {
      await expectLater(
        repo.publish(
          const ForumDraft(
            kind: ForumKind.partner,
            courseName: '数据结构',
            body: '缺一个队友一起做课设',
            slots: 99,
          ),
        ),
        throwsA(isA<ForumValidationException>()),
      );
    });

    test('搭子发布后自己算作已加入 1 人', () async {
      final created = await repo.publish(
        const ForumDraft(
          kind: ForumKind.partner,
          courseName: '数据结构',
          body: '缺一个队友一起做课设',
          slots: 3,
        ),
      );
      expect(created.joined, 1);
      expect(created.remaining, 2);
      expect(created.joinable, isTrue);
    });
  });

  group('搭子', () {
    test('加满后自动关闭，再加会报错', () async {
      final page = await repo.load(kind: ForumKind.partner, pageSize: 20);
      final target = page.items.firstWhere((p) => p.joinable);

      var post = target;
      while (post.joinable) {
        post = await repo.joinPartner(post.id);
      }
      expect(post.closed, isTrue);
      expect(post.joined, post.slots);

      await expectLater(repo.joinPartner(post.id), throwsStateError);
    });
  });

  group('删除', () {
    test('只能删自己发的', () async {
      final page = await repo.load(kind: ForumKind.review);
      await expectLater(repo.remove(page.items.first.id), throwsStateError);

      final mine = await repo.publish(
        const ForumDraft(
          kind: ForumKind.review,
          courseName: '离散数学',
          body: '老师讲得细，作业量适中，期中不考。',
          rating: 4,
        ),
      );
      await repo.remove(mine.id);
      expect(await repo.byId(mine.id), isNull);
    });
  });
}
