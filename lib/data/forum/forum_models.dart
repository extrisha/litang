import 'package:flutter/foundation.dart';

/// 理评的帖子类型。
enum ForumKind {
  /// 选课评价
  review,

  /// 找搭子
  partner,
}

/// 排序方式。
enum ForumSort {
  /// 最新发布
  latest,

  /// 最多点赞
  hottest,
}

/// 一条评论。
@immutable
class ForumComment {
  const ForumComment({
    required this.id,
    required this.author,
    required this.body,
    required this.createdAt,
  });

  final String id;
  final String author;
  final String body;
  final DateTime createdAt;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'author': author,
    'body': body,
    'createdAt': createdAt.toIso8601String(),
  };

  static ForumComment fromJson(Map<String, dynamic> json) => ForumComment(
    id: '${json['id'] ?? ''}',
    author: '${json['author'] ?? '匿名'}',
    body: '${json['body'] ?? ''}',
    createdAt:
        DateTime.tryParse('${json['createdAt'] ?? ''}') ?? DateTime.now(),
  );
}

/// 一条理评帖子：选课评价与找搭子共用一套字段。
///
/// 两者的差异集中在
///   - [rating] / [tags] / [teacher]：评价才有
///   - [slots] / [joined] / [closed]：搭子才有
/// 用一个模型 + [kind] 分支，比两个模型各自实现一套列表/点赞/评论省事得多，
/// 以后接真实接口时字段也能一一对上。
@immutable
class ForumPost {
  const ForumPost({
    required this.id,
    required this.kind,
    required this.courseName,
    required this.author,
    required this.body,
    required this.createdAt,
    this.teacher = '',
    this.rating = 0,
    this.tags = const <String>[],
    this.slots = 0,
    this.joined = 0,
    this.closed = false,
    this.likes = 0,
    this.liked = false,
    this.favorited = false,
    this.mine = false,
    this.comments = const <ForumComment>[],
  });

  final String id;
  final ForumKind kind;
  final String courseName;
  final String author;
  final String body;
  final DateTime createdAt;

  /// 评价：任课教师 / 开课单位
  final String teacher;

  /// 评价：0~5 分，0.5 步进
  final double rating;

  /// 评价：标签（给分优厚、划重点…）
  final List<String> tags;

  /// 搭子：还需要的总人数
  final int slots;

  /// 搭子：已加入人数
  final int joined;

  /// 搭子：停止招募（满员 / 作者关闭）
  final bool closed;

  final int likes;
  final bool liked;
  final bool favorited;

  /// 本地发布的帖子：可以删除
  final bool mine;

  final List<ForumComment> comments;

  bool get isReview => kind == ForumKind.review;

  bool get isPartner => kind == ForumKind.partner;

  /// 搭子是否还能加入
  bool get joinable => isPartner && !closed && joined < slots;

  /// 剩余名额
  int get remaining => (slots - joined).clamp(0, slots);

  /// 评分展示：统一一位小数（4.0 / 4.5）
  String get ratingLabel => rating.toStringAsFixed(1);

  ForumPost copyWith({
    String? author,
    String? body,
    int? likes,
    bool? liked,
    bool? favorited,
    bool? closed,
    int? joined,
    List<ForumComment>? comments,
    List<String>? tags,
  }) {
    return ForumPost(
      id: id,
      kind: kind,
      courseName: courseName,
      author: author ?? this.author,
      body: body ?? this.body,
      createdAt: createdAt,
      teacher: teacher,
      rating: rating,
      tags: tags ?? this.tags,
      slots: slots,
      joined: joined ?? this.joined,
      closed: closed ?? this.closed,
      likes: likes ?? this.likes,
      liked: liked ?? this.liked,
      favorited: favorited ?? this.favorited,
      mine: mine,
      comments: comments ?? this.comments,
    );
  }

  /// 仅持久化"本地产生的记录"，所以不需要把展示用的作者/时间全部写全。
  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'kind': kind.name,
    'courseName': courseName,
    'author': author,
    'body': body,
    'createdAt': createdAt.toIso8601String(),
    'teacher': teacher,
    'rating': rating,
    'tags': tags,
    'slots': slots,
    'joined': joined,
    'closed': closed,
    'likes': likes,
    'liked': liked,
    'favorited': favorited,
    'mine': mine,
    'comments': comments.map((c) => c.toJson()).toList(),
  };

  static ForumPost fromJson(Map<String, dynamic> json) {
    final kindName = '${json['kind'] ?? 'review'}';
    return ForumPost(
      id: '${json['id'] ?? ''}',
      kind: ForumKind.values.firstWhere(
        (k) => k.name == kindName,
        orElse: () => ForumKind.review,
      ),
      courseName: '${json['courseName'] ?? ''}',
      author: '${json['author'] ?? '匿名'}',
      body: '${json['body'] ?? ''}',
      createdAt:
          DateTime.tryParse('${json['createdAt'] ?? ''}') ?? DateTime.now(),
      teacher: '${json['teacher'] ?? ''}',
      rating: (json['rating'] as num?)?.toDouble() ?? 0,
      tags: <String>[
        for (final t in (json['tags'] as List<dynamic>? ?? const <dynamic>[]))
          '$t',
      ],
      slots: (json['slots'] as num?)?.toInt() ?? 0,
      joined: (json['joined'] as num?)?.toInt() ?? 0,
      closed: json['closed'] == true,
      likes: (json['likes'] as num?)?.toInt() ?? 0,
      liked: json['liked'] == true,
      favorited: json['favorited'] == true,
      mine: json['mine'] == true,
      comments: <ForumComment>[
        for (final c
            in (json['comments'] as List<dynamic>? ?? const <dynamic>[]))
          ForumComment.fromJson(c as Map<String, dynamic>),
      ],
    );
  }
}

/// 一页结果：列表 + 还有没有下一页。
@immutable
class ForumPageResult {
  const ForumPageResult({required this.items, required this.hasMore});

  final List<ForumPost> items;
  final bool hasMore;

  static const ForumPageResult empty = ForumPageResult(
    items: <ForumPost>[],
    hasMore: false,
  );
}
