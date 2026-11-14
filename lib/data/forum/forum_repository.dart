import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'forum_models.dart';

/// 发布失败的字段级错误：字段名 -> 提示文案。
class ForumValidationException implements Exception {
  const ForumValidationException(this.errors);

  final Map<String, String> errors;

  String get firstMessage =>
      errors.values.isEmpty ? '内容不完整' : errors.values.first;

  @override
  String toString() => 'ForumValidationException($errors)';
}

/// 发布草稿。
///
/// 校验规则放在这里而不是表单里：表单只负责"什么时候提示"，仓储负责
/// "到底能不能写进去"。两边共用 [validate]，接真实接口后规则改一处就够。
@immutable
class ForumDraft {
  const ForumDraft({
    required this.kind,
    required this.courseName,
    required this.body,
    this.teacher = '',
    this.rating = 0,
    this.tags = const <String>[],
    this.slots = 3,
    this.author = '我',
  });

  final ForumKind kind;
  final String courseName;
  final String body;
  final String teacher;
  final double rating;
  final List<String> tags;
  final int slots;
  final String author;

  static const int maxCourseName = 30;
  static const int maxBody = 500;
  static const int minReviewBody = 10;
  static const int minPartnerBody = 5;
  static const int maxTags = 5;
  static const int maxSlots = 8;

  Map<String, String> validate() {
    final errors = <String, String>{};

    final course = courseName.trim();
    if (course.isEmpty) {
      errors['courseName'] = '请填写课程名';
    } else if (course.length > maxCourseName) {
      errors['courseName'] = '课程名最多 $maxCourseName 字';
    }

    final text = body.trim();
    final minBody = kind == ForumKind.review ? minReviewBody : minPartnerBody;
    if (text.isEmpty) {
      errors['body'] = kind == ForumKind.review ? '请写点具体评价' : '请写清楚想找什么样的搭子';
    } else if (text.length < minBody) {
      errors['body'] = '至少 $minBody 个字，太短别人不好判断';
    } else if (text.length > maxBody) {
      errors['body'] = '最多 $maxBody 字';
    }

    if (kind == ForumKind.review) {
      if (rating <= 0 || rating > 5) {
        errors['rating'] = '请先打分';
      }
      if (tags.length > maxTags) {
        errors['tags'] = '标签最多选 $maxTags 个';
      }
    } else {
      if (slots < 2 || slots > maxSlots) {
        errors['slots'] = '人数需在 2~$maxSlots 之间';
      }
    }

    return errors;
  }

  bool get isValid => validate().isEmpty;
}

/// 理评的数据访问接口。
///
/// 现在只有 [MemoryForumRepository]（纯内存 + 种子数据）。接真实接口时
/// 新写一个远端实现即可，页面不用改。
abstract class ForumRepository implements Listenable {
  Future<ForumPageResult> load({
    required ForumKind kind,
    ForumSort sort = ForumSort.latest,
    int page = 0,
    int pageSize = 8,
    bool highRatedOnly = false,
    bool favoritesOnly = false,
  });

  Future<ForumPost?> byId(String id);

  Future<ForumPost> publish(ForumDraft draft);

  Future<ForumPost> toggleLike(String id);

  Future<ForumPost> toggleFavorite(String id);

  Future<ForumPost> addComment(String id, String body, {String author});

  Future<ForumPost> joinPartner(String id);

  /// 只有本地发布的帖子能删；别人的抛 [StateError]。
  Future<void> remove(String id);
}

/// 默认实例：页面直接用这个，测试自己 new 一个注入。
///
/// 现在没有远端服务，所以是内存 + 种子数据；接真实接口后把这里换成
/// 远端实现即可，调用方（`ForumPage` / `ForumDetailPage`）不用动。
class ForumStore {
  ForumStore._();

  static final MemoryForumRepository instance = MemoryForumRepository();
}

/// 内存实现：种子数据 + 全部操作本地生效。
///
/// 之所以先做这个：理评还没接内容源，但页面的交互（分页、排序、点赞、
/// 收藏、评论、发布、删除）可以先跑通并被测试覆盖，等接口就绪时只需
/// 换掉 `ForumRepository` 的实现。
class MemoryForumRepository extends ChangeNotifier implements ForumRepository {
  MemoryForumRepository({
    List<ForumPost>? seed,
    this.latency = Duration.zero,
    this.failNextLoad = false,
  }) : _posts = <ForumPost>[...(seed ?? _seedPosts())];

  /// 模拟网络延迟，用于在真机上观察加载态；测试传 [Duration.zero]。
  final Duration latency;

  /// 让下一次 [load] 抛错，用来验证页面的失败态（测试与调试用）。
  bool failNextLoad;

  final List<ForumPost> _posts;
  int _seq = 0;

  List<ForumPost> get all => List<ForumPost>.unmodifiable(_posts);

  Future<void> _tick() async {
    if (latency > Duration.zero) {
      await Future<void>.delayed(latency);
    }
  }

  @override
  Future<ForumPageResult> load({
    required ForumKind kind,
    ForumSort sort = ForumSort.latest,
    int page = 0,
    int pageSize = 8,
    bool highRatedOnly = false,
    bool favoritesOnly = false,
  }) async {
    await _tick();
    if (failNextLoad) {
      failNextLoad = false;
      throw const ForumValidationException(<String, String>{
        'load': '理评数据读取失败，请稍后重试',
      });
    }

    var items = _posts.where((p) => p.kind == kind).toList();
    if (highRatedOnly && kind == ForumKind.review) {
      items = items.where((p) => p.rating >= 4.0).toList();
    }
    if (favoritesOnly) {
      items = items.where((p) => p.favorited).toList();
    }

    switch (sort) {
      case ForumSort.latest:
        items.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      case ForumSort.hottest:
        items.sort((a, b) {
          final byLike = b.likes.compareTo(a.likes);
          return byLike != 0 ? byLike : b.createdAt.compareTo(a.createdAt);
        });
    }

    final start = page * pageSize;
    if (start >= items.length) {
      return ForumPageResult(items: const <ForumPost>[], hasMore: false);
    }
    final end = math.min(start + pageSize, items.length);
    return ForumPageResult(
      items: items.sublist(start, end),
      hasMore: end < items.length,
    );
  }

  @override
  Future<ForumPost?> byId(String id) async {
    await _tick();
    for (final p in _posts) {
      if (p.id == id) return p;
    }
    return null;
  }

  @override
  Future<ForumPost> publish(ForumDraft draft) async {
    await _tick();
    final errors = draft.validate();
    if (errors.isNotEmpty) {
      throw ForumValidationException(errors);
    }

    _seq++;
    final post = ForumPost(
      id: 'local_${DateTime.now().microsecondsSinceEpoch}_$_seq',
      kind: draft.kind,
      courseName: draft.courseName.trim(),
      author: draft.author.trim().isEmpty ? '我' : draft.author.trim(),
      body: draft.body.trim(),
      createdAt: DateTime.now(),
      teacher: draft.teacher.trim(),
      rating: draft.kind == ForumKind.review ? draft.rating : 0,
      tags: draft.kind == ForumKind.review
          ? List<String>.unmodifiable(draft.tags)
          : const <String>[],
      slots: draft.kind == ForumKind.partner ? draft.slots : 0,
      joined: draft.kind == ForumKind.partner ? 1 : 0,
      mine: true,
    );
    _posts.insert(0, post);
    notifyListeners();
    return post;
  }

  ForumPost _require(String id) {
    for (final p in _posts) {
      if (p.id == id) return p;
    }
    throw StateError('帖子不存在: $id');
  }

  int _indexOf(String id) {
    for (var i = 0; i < _posts.length; i++) {
      if (_posts[i].id == id) return i;
    }
    return -1;
  }

  void _replace(ForumPost post) {
    final i = _indexOf(post.id);
    if (i >= 0) _posts[i] = post;
    notifyListeners();
  }

  @override
  Future<ForumPost> toggleLike(String id) async {
    await _tick();
    final post = _require(id);
    final liked = !post.liked;
    final next = post.copyWith(
      liked: liked,
      likes: math.max(0, post.likes + (liked ? 1 : -1)),
    );
    _replace(next);
    return next;
  }

  @override
  Future<ForumPost> toggleFavorite(String id) async {
    await _tick();
    final post = _require(id);
    final next = post.copyWith(favorited: !post.favorited);
    _replace(next);
    return next;
  }

  @override
  Future<ForumPost> addComment(
    String id,
    String body, {
    String author = '我',
  }) async {
    await _tick();
    final text = body.trim();
    if (text.isEmpty) {
      throw const ForumValidationException(<String, String>{
        'comment': '评论不能为空',
      });
    }
    if (text.length > 200) {
      throw const ForumValidationException(<String, String>{
        'comment': '评论最多 200 字',
      });
    }
    final post = _require(id);
    _seq++;
    final comment = ForumComment(
      id: 'c_${DateTime.now().microsecondsSinceEpoch}_$_seq',
      author: author.trim().isEmpty ? '我' : author.trim(),
      body: text,
      createdAt: DateTime.now(),
    );
    final next = post.copyWith(
      comments: <ForumComment>[...post.comments, comment],
    );
    _replace(next);
    return next;
  }

  @override
  Future<ForumPost> joinPartner(String id) async {
    await _tick();
    final post = _require(id);
    if (!post.isPartner) {
      throw StateError('这条不是找搭子: $id');
    }
    if (!post.joinable) {
      throw StateError('这队已经满了');
    }
    final joined = post.joined + 1;
    final next = post.copyWith(joined: joined, closed: joined >= post.slots);
    _replace(next);
    return next;
  }

  @override
  Future<void> remove(String id) async {
    await _tick();
    final post = _require(id);
    if (!post.mine) {
      throw StateError('只能删除自己发布的内容');
    }
    final i = _indexOf(id);
    if (i >= 0) _posts.removeAt(i);
    notifyListeners();
  }

  // ------------------------------------------------------------------ 种子
  //
  // 迁移自原来写死在页面里的 3 条评价 + 3 条搭子，再补几条让分页真的有第二页。

  static List<ForumPost> _seedPosts() {
    var i = 0;
    ForumPost review(
      String course,
      String teacher,
      double rating,
      List<String> tags,
      String body,
      DateTime at,
      int likes,
    ) {
      i++;
      return ForumPost(
        id: 'seed_r$i',
        kind: ForumKind.review,
        courseName: course,
        teacher: teacher,
        rating: rating,
        tags: tags,
        body: body,
        author: '匿名同学',
        createdAt: at,
        likes: likes,
        comments: <ForumComment>[
          if (i == 1)
            ForumComment(
              id: 'seed_c1',
              author: '同班同学',
              body: '补充一下：期中会有一次小测，占 20%。',
              createdAt: at.add(const Duration(days: 2)),
            ),
        ],
      );
    }

    ForumPost partner(
      String course,
      String demand,
      int slots,
      int joined,
      String author,
      DateTime at,
      int likes,
    ) {
      i++;
      return ForumPost(
        id: 'seed_p$i',
        kind: ForumKind.partner,
        courseName: course,
        body: demand,
        slots: slots,
        joined: joined,
        closed: joined >= slots,
        author: author,
        createdAt: at,
        likes: likes,
      );
    }

    final now = DateTime(2026, 11, 14, 12);
    return <ForumPost>[
      review(
        '高等数学 (上)',
        '理学院 · 张老师',
        4.9,
        <String>['给分优厚', '划重点', '干货满满'],
        '老师板书非常清晰，考前会有针对性的重难点习题串讲。平时作业认真写、不缺勤，期末总评很厚道，强烈推荐！',
        now.subtract(const Duration(hours: 3)),
        42,
      ),
      review(
        '大学物理实验',
        '基础物理实验中心',
        4.3,
        <String>['规范预习', '早出数据早走', '注重动手'],
        '预习报告必须提前画好表格。做实验时注意仪器微调和有效数字规范，数据处理完给老师签字就可以提前离场。',
        now.subtract(const Duration(days: 1)),
        18,
      ),
      review(
        '工程制图与CAD',
        '机械学院 · 李老师',
        4.7,
        <String>['耐心细致', 'CAD实操多', '大作业避坑'],
        '每周会有机房实操指导，期末的大作业模型早点搭，不要拖到最后一周渲染。老师答疑很耐心。',
        now.subtract(const Duration(days: 2)),
        27,
      ),
      review(
        '线性代数',
        '理学院 · 王老师',
        3.9,
        <String>['作业偏多', '考试不难'],
        '作业每周一次，量不小但都是基础题。考试题型跟平时作业高度重合，把作业吃透基本就稳了。',
        now.subtract(const Duration(days: 4)),
        12,
      ),
      review(
        '大学英语 (三)',
        '外语学院 · 陈老师',
        4.1,
        <String>['口语多练', '期末小组展示'],
        '课堂以小组讨论为主，出勤和参与度占分不少。期末是小组展示 + 一次机考，提前排练会舒服很多。',
        now.subtract(const Duration(days: 6)),
        9,
      ),
      review(
        '概率论与数理统计',
        '理学院 · 赵老师',
        3.6,
        <String>['概念抽象', '考前冲刺有效'],
        '前半学期概念多且抽象，建议配套看网课。老师会给一份考点清单，按清单复习效率很高。',
        now.subtract(const Duration(days: 9)),
        7,
      ),
      partner(
        '数据结构',
        '课程大作业找 2 名队友，一起做图算法与可视化部分',
        3,
        1,
        '22 计科 · 小王',
        now.subtract(const Duration(hours: 6)),
        5,
      ),
      partner(
        '大学物理实验',
        '求组队做双缝干涉实验，一起核对数据报告',
        2,
        1,
        '22 光电 · A 同学',
        now.subtract(const Duration(days: 1, hours: 4)),
        3,
      ),
      partner(
        '机械设计基础',
        '想找人一起复习期末，约图书馆 3 楼自习室',
        3,
        3,
        '22 机械 · 阿哲',
        now.subtract(const Duration(days: 3)),
        8,
      ),
      partner(
        '嵌入式系统设计',
        'STM32 课程设计缺一人负责上位机，我这边硬件已经调通',
        2,
        1,
        '22 电子 · 阿欣',
        now.subtract(const Duration(days: 5)),
        6,
      ),
    ];
  }
}
