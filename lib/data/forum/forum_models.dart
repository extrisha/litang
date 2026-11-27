import 'package:flutter/foundation.dart';

/// 解析缺失或非法时间时的确定性占位时间（避免每次回退 `DateTime.now()` 导致排序抖动）。
final DateTime kForumUnknownTime = DateTime.fromMillisecondsSinceEpoch(
  0,
  isUtc: true,
);

/// 理评评价库板块类型。
enum ForumCategory {
  /// 课程点评库
  course,

  /// 食堂窗口评价库
  canteen,
}

/// 评价库排序方式。
enum ForumSort {
  /// 综合评分最高
  rating,

  /// 评价数最多
  count,

  /// 最近更新
  latest,
}

/// 食堂校区与食堂选项（基础学院 / 本部）。
class ForumCanteenOptions {
  ForumCanteenOptions._();

  static const List<String> campuses = <String>['基础学院', '本部'];

  static const Map<String, List<String>> canteensByCampus =
      <String, List<String>>{
        '基础学院': <String>['四食堂'],
        '本部': <String>['思餐厅', '二食堂(麦当劳)', '五食堂', '一食堂(咪昵餐厅)'],
      };

  static List<String> canteensFor(String campus) =>
      canteensByCampus[campus] ?? const <String>[];

  static List<String> get allCanteens => <String>[
    for (final list in canteensByCampus.values) ...list,
  ];
}

/// 单条已审核收录的评价。
@immutable
class ForumReviewItem {
  const ForumReviewItem({
    required this.id,
    required this.rating,
    required this.body,
    required this.createdAt,
    this.tags = const <String>[],
    this.term = '',
  });

  final String id;
  final double rating;
  final List<String> tags;
  final String body;
  final String term;
  final DateTime createdAt;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'rating': rating,
    'tags': tags,
    'body': body,
    'term': term,
    'createdAt': createdAt.toIso8601String(),
  };

  static double? _asDouble(Object? raw) {
    if (raw is num) return raw.isFinite ? raw.toDouble() : null;
    if (raw is String) {
      final v = double.tryParse(raw.trim());
      return (v != null && v.isFinite) ? v : null;
    }
    return null;
  }

  static int? _asInt(Object? raw) {
    if (raw is num) return raw.isFinite ? raw.toInt() : null;
    if (raw is String) return int.tryParse(raw.trim());
    return null;
  }

  static List<dynamic> _asList(Object? raw) =>
      raw is List<dynamic> ? raw : const <dynamic>[];

  static ForumReviewItem fromJson(Map<String, dynamic> json) => ForumReviewItem(
    id: '${json['id'] ?? ''}',
    rating: _asDouble(json['rating']) ?? 0,
    tags: <String>[for (final t in _asList(json['tags'])) '$t'],
    body: '${json['body'] ?? ''}',
    term: '${json['term'] ?? ''}',
    createdAt:
        DateTime.tryParse('${json['createdAt'] ?? ''}') ?? kForumUnknownTime,
  );
}

/// 聚合评价主体：一门课程（课程 + 教师）或一个食堂窗口。
@immutable
class ForumSubject {
  const ForumSubject({
    required this.id,
    required this.category,
    required this.title,
    required this.subtitle,
    required this.updatedAt,
    this.campus = '',
    this.canteenName = '',
    this.courseCode = '',
    this.teacher = '',
    this.meta = '',
    this.avgRating = 0,
    this.reviewCount = 0,
    this.topTags = const <String>[],
    this.reviews = const <ForumReviewItem>[],
    this.favorited = false,
  });

  final String id;
  final ForumCategory category;

  /// 课程名 或 食堂窗口名
  final String title;

  /// 任课教师·开课学院 或 校区·食堂·楼层
  final String subtitle;

  /// 校区（食堂筛选或课程归属用）
  final String campus;

  /// 食堂名称（仅食堂窗口有值，如「第一食堂」）
  final String canteenName;

  /// 课程号（与全校课表关联）
  final String courseCode;

  /// 任课教师
  final String teacher;

  /// 补充元信息（学分/课程性质 或 人均/招牌菜）
  final String meta;

  final double avgRating;
  final int reviewCount;
  final List<String> topTags;
  final DateTime updatedAt;
  final List<ForumReviewItem> reviews;

  /// 本地收藏标记（不随远端下发，由本地持久化叠加）
  final bool favorited;

  bool get isCourse => category == ForumCategory.course;

  bool get isCanteen => category == ForumCategory.canteen;

  /// 本地防重与收藏用的稳定键
  String get targetKey => '${category.name}:$id';

  ForumSubject copyWith({
    bool? favorited,
    double? avgRating,
    int? reviewCount,
    List<String>? topTags,
    List<ForumReviewItem>? reviews,
  }) {
    return ForumSubject(
      id: id,
      category: category,
      title: title,
      subtitle: subtitle,
      campus: campus,
      canteenName: canteenName,
      courseCode: courseCode,
      teacher: teacher,
      meta: meta,
      avgRating: avgRating ?? this.avgRating,
      reviewCount: reviewCount ?? this.reviewCount,
      topTags: topTags ?? this.topTags,
      updatedAt: updatedAt,
      reviews: reviews ?? this.reviews,
      favorited: favorited ?? this.favorited,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'category': category.name,
    'title': title,
    'subtitle': subtitle,
    'campus': campus,
    'canteenName': canteenName,
    'courseCode': courseCode,
    'teacher': teacher,
    'meta': meta,
    'avgRating': avgRating,
    'reviewCount': reviewCount,
    'topTags': topTags,
    'updatedAt': updatedAt.toIso8601String(),
    'reviews': reviews.map((r) => r.toJson()).toList(),
  };

  static ForumSubject fromJson(Map<String, dynamic> json) {
    final catName = '${json['category'] ?? 'course'}';
    final category = ForumCategory.values.firstWhere(
      (c) => c.name == catName,
      orElse: () => ForumCategory.course,
    );

    final reviews = <ForumReviewItem>[
      for (final raw in ForumReviewItem._asList(json['reviews']))
        if (raw is Map<String, dynamic>)
          ForumReviewItem.fromJson(raw)
        else if (raw is Map)
          ForumReviewItem.fromJson(<String, dynamic>{
            for (final e in raw.entries)
              if (e.key is String) e.key as String: e.value,
          }),
    ];

    final rawAvg = ForumReviewItem._asDouble(json['avgRating']);
    final avgRating = rawAvg != null && rawAvg > 0
        ? rawAvg
        : (reviews.isEmpty
              ? 0.0
              : reviews.fold<double>(0, (s, r) => s + r.rating) /
                    reviews.length);

    final rawCount = ForumReviewItem._asInt(json['reviewCount']);
    final reviewCount = rawCount != null && rawCount > 0
        ? rawCount
        : reviews.length;

    final rawTopTags = <String>[
      for (final t in ForumReviewItem._asList(json['topTags'])) '$t',
    ];
    final topTags = rawTopTags.isNotEmpty
        ? rawTopTags
        : _deriveTopTags(reviews);

    final parsedUpdatedAt = DateTime.tryParse('${json['updatedAt'] ?? ''}');
    final updatedAt = parsedUpdatedAt ?? _deriveUpdatedAt(reviews);

    return ForumSubject(
      id: '${json['id'] ?? ''}',
      category: category,
      title: '${json['title'] ?? ''}',
      subtitle: '${json['subtitle'] ?? ''}',
      campus: '${json['campus'] ?? ''}',
      canteenName: '${json['canteenName'] ?? ''}',
      courseCode: '${json['courseCode'] ?? ''}',
      teacher: '${json['teacher'] ?? ''}',
      meta: '${json['meta'] ?? ''}',
      avgRating: avgRating,
      reviewCount: reviewCount,
      topTags: topTags,
      updatedAt: updatedAt,
      reviews: reviews,
    );
  }

  static DateTime _deriveUpdatedAt(List<ForumReviewItem> reviews) {
    DateTime? latest;
    for (final r in reviews) {
      if (r.createdAt.millisecondsSinceEpoch <= 0) continue;
      if (latest == null || r.createdAt.isAfter(latest)) {
        latest = r.createdAt;
      }
    }
    return latest ?? kForumUnknownTime;
  }

  static List<String> _deriveTopTags(List<ForumReviewItem> reviews) {
    if (reviews.isEmpty) return const <String>[];
    final counts = <String, int>{};
    for (final r in reviews) {
      for (final t in r.tags) {
        final trimmed = t.trim();
        if (trimmed.isNotEmpty) {
          counts[trimmed] = (counts[trimmed] ?? 0) + 1;
        }
      }
    }
    final sorted = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return sorted.take(5).map((e) => e.key).toList();
  }
}

/// 一页结果：列表 + 还有没有下一页。
@immutable
class ForumPageResult {
  const ForumPageResult({required this.items, required this.hasMore});

  final List<ForumSubject> items;
  final bool hasMore;

  static const ForumPageResult empty = ForumPageResult(
    items: <ForumSubject>[],
    hasMore: false,
  );
}
