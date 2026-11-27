import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../app_exception.dart';
import '../cache_store.dart';
import '../http/api_client.dart';
import 'forum_form_helper.dart';
import 'forum_models.dart';

/// 理评读取异常（已统一到 [AppException]）。
class ForumLoadException extends AppException {
  const ForumLoadException(
    String message, {
    AppFailure failure = AppFailure.network,
    Object? cause,
  }) : super(failure, message, cause);
}

/// 理评评价库的数据访问接口。
abstract class ForumRepository implements Listenable {
  Future<ForumPageResult> load({
    required ForumCategory category,
    ForumSort sort = ForumSort.rating,
    String query = '',
    String canteenFilter = '',
    int page = 0,
    int pageSize = 8,
    bool highRatedOnly = false,
    bool favoritesOnly = false,
  });

  Future<ForumSubject?> byId(String id);

  Future<ForumSubject> toggleFavorite(String id);

  Future<List<String>> listCanteens();

  Future<void> refresh({bool forceRemote = false});
}

/// 默认实例：从 [ForumFormConfig.defaults.feedUrl] 拉取评价库，配合本地快照缓存。
class ForumStore {
  ForumStore._();

  static final StaticForumRepository instance = StaticForumRepository(
    remoteUrl: ForumFormConfig.defaults.feedUrl,
  );
}

/// 静态评价库仓储：远端静态 JSON + 本地快照缓存 + 本地收藏持久化。
class StaticForumRepository extends ChangeNotifier implements ForumRepository {
  StaticForumRepository({
    this.remoteUrl = '',
    this.remoteFetcher,
    this.persist = true,
    List<ForumSubject>? fallbackSeed,
  }) : _fallbackSeed = fallbackSeed ?? const <ForumSubject>[];

  /// 静态 JSON 托管地址（Cloudflare Pages / GitHub 公开仓）。留空时直接用内置示例库。
  final String remoteUrl;

  /// 测试或自定义网络获取注入。
  final Future<List<ForumSubject>> Function()? remoteFetcher;

  /// 是否落盘缓存静态快照与收藏列表；单测可传 false。
  final bool persist;

  final List<ForumSubject> _fallbackSeed;

  static const Duration cacheTtl = Duration(hours: 6);
  static const String _snapshotCacheKey = 'forum_static_snapshot_v1';
  static const String _favoritesCacheKey = 'forum_favorites_v1';

  List<ForumSubject> _subjects = <ForumSubject>[];
  Set<String> _favorites = <String>{};
  bool _localLoaded = false;
  bool _hadPersistedData = false;
  bool _hadPersistedSnapshot = false;
  Future<void>? _localLoadInFlight;
  bool _initialized = false;
  Future<void>? _remoteInitInFlight;
  bool _isBackgroundSyncing = false;

  Future<CacheEntry?> _ensureLocalLoaded() async {
    CacheEntry? snapEntry;
    if (_localLoaded && persist) {
      snapEntry = await CacheStore.read(_snapshotCacheKey);
      final favEntry = await CacheStore.read(_favoritesCacheKey);
      if (snapEntry == null && favEntry == null && _hadPersistedData) {
        _localLoaded = false;
        _initialized = false;
        _hadPersistedData = false;
        _hadPersistedSnapshot = false;
        _subjects = <ForumSubject>[];
        _favorites = <String>{};
      } else if (snapEntry == null && _hadPersistedSnapshot) {
        _localLoaded = false;
        _initialized = false;
        _hadPersistedSnapshot = false;
        _subjects = <ForumSubject>[];
      }
    }
    if (_localLoaded) return snapEntry;
    final inFlight = _localLoadInFlight ??= _loadLocal();
    await inFlight;
    if (persist) {
      snapEntry ??= await CacheStore.read(_snapshotCacheKey);
    }
    return snapEntry;
  }

  Future<void> _loadLocal() async {
    try {
      if (_localLoaded) return;
      if (persist) {
        await _loadFavorites();
        await _loadCachedSnapshot();
      }
      if (_subjects.isEmpty) {
        _subjects = List<ForumSubject>.from(_fallbackSeed);
      }
      _applyFavorites();
      _localLoaded = true;
    } finally {
      _localLoadInFlight = null;
    }
  }

  void _triggerBackgroundSync() {
    if (_isBackgroundSyncing) return;
    _isBackgroundSyncing = true;
    unawaited(
      _syncRemote(silent: true).whenComplete(() {
        _isBackgroundSyncing = false;
      }),
    );
  }

  Future<void> _ensureInitialized() async {
    final snapEntry = await _ensureLocalLoaded();
    if (_initialized) {
      if (persist &&
          snapEntry != null &&
          snapEntry.isStale(cacheTtl) &&
          (remoteUrl.trim().isNotEmpty || remoteFetcher != null)) {
        _triggerBackgroundSync();
      }
      return;
    }
    if (remoteUrl.trim().isEmpty && remoteFetcher == null) {
      _initialized = true;
      return;
    }
    if (_subjects.isNotEmpty) {
      // 已有本地快照或兜底数据时不阻塞首屏，后台静默拉取最新静态库
      _initialized = true;
      _triggerBackgroundSync();
      return;
    }
    final inFlight = _remoteInitInFlight ??= _runInitialRemoteSync();
    await inFlight;
  }

  Future<void> _runInitialRemoteSync() async {
    try {
      await _syncRemote(silent: false);
      _initialized = true;
    } finally {
      _remoteInitInFlight = null;
    }
  }

  Future<void> _loadFavorites() async {
    try {
      final entry = await CacheStore.read(_favoritesCacheKey);
      final data = entry?.data;
      if (data is List) {
        _favorites = <String>{for (final item in data) '$item'};
        _hadPersistedData = true;
      }
    } catch (e) {
      // 读收藏失败不影响展示
      debugPrint('[forum] 读取收藏缓存失败: ${e.runtimeType}');
    }
  }

  Future<void> _saveFavorites() async {
    if (!persist) return;
    try {
      await CacheStore.write(_favoritesCacheKey, _favorites.toList());
      _hadPersistedData = true;
    } catch (e) {
      debugPrint('[forum] 保存收藏缓存失败: ${e.runtimeType}');
    }
  }

  Future<void> _loadCachedSnapshot() async {
    try {
      final entry = await CacheStore.read(_snapshotCacheKey);
      final data = entry?.data;
      if (data is List) {
        final parsed = _parseSubjectList(data);
        if (parsed.isNotEmpty) {
          _subjects = parsed;
          _hadPersistedData = true;
          _hadPersistedSnapshot = true;
        }
      }
    } catch (e) {
      // 读缓存失败自动回退到内置示例库
      debugPrint('[forum] 读取快照缓存失败: ${e.runtimeType}');
    }
  }

  Future<void> _saveSnapshot(List<ForumSubject> list) async {
    if (!persist) return;
    try {
      await CacheStore.write(
        _snapshotCacheKey,
        list.map((e) => e.toJson()).toList(),
      );
      _hadPersistedData = true;
      _hadPersistedSnapshot = true;
    } catch (e) {
      debugPrint('[forum] 保存快照缓存失败: ${e.runtimeType}');
    }
  }

  void _applyFavorites() {
    _subjects = <ForumSubject>[
      for (final s in _subjects)
        s.copyWith(favorited: _favorites.contains(s.targetKey)),
    ];
  }

  Future<bool> _syncRemote({bool silent = false}) async {
    final fetcher = remoteFetcher;
    final url = remoteUrl.trim();
    if (fetcher == null && url.isEmpty) return false;
    try {
      final fetched = fetcher != null
          ? await fetcher()
          : await _fetchFromUrl(url);
      if (fetched.isNotEmpty) {
        _subjects = fetched;
        _applyFavorites();
        await _saveSnapshot(fetched);
        notifyListeners();
      }
      return true;
    } on ForumLoadException catch (e) {
      if (!silent) rethrow;
      debugPrint('[forum] 后台同步失败: ${e.failure.name}');
      return false;
    } catch (e) {
      if (!silent) {
        throw ForumLoadException('理评数据读取失败，请稍后重试', cause: e);
      }
      debugPrint('[forum] 后台同步异常: ${e.runtimeType}');
      return false;
    }
  }

  Future<List<ForumSubject>> _fetchFromUrl(String url) async {
    final Response<dynamic> resp;
    try {
      resp = await ApiClient.dio.get<dynamic>(url);
    } catch (e) {
      final isServer =
          e is DioException &&
          e.type == DioExceptionType.badResponse &&
          (e.response?.statusCode ?? 0) >= 500;
      throw ForumLoadException(
        isServer ? '理评服务暂时不可用，请稍后重试' : '理评数据拉取失败，请检查网络',
        failure: isServer ? AppFailure.server : AppFailure.network,
        cause: e,
      );
    }
    final status = resp.statusCode ?? 0;
    if (status < 200 || status >= 300) {
      throw ForumLoadException(
        '理评数据读取失败（HTTP $status）',
        failure: AppFailure.server,
      );
    }
    final raw = resp.data;
    try {
      final dynamic decoded = raw is String ? jsonDecode(raw) : raw;
      if (decoded is List) {
        return _parseSubjectList(decoded);
      }
      if (decoded is Map && decoded['items'] is List) {
        return _parseSubjectList(decoded['items'] as List<dynamic>);
      }
    } on FormatException catch (e) {
      throw ForumLoadException(
        '理评数据格式异常，请稍后重试',
        failure: AppFailure.parse,
        cause: e,
      );
    }
    throw const ForumLoadException('理评数据格式异常，请稍后重试', failure: AppFailure.parse);
  }

  static List<ForumSubject> _parseSubjectList(List<dynamic> rawList) {
    final result = <ForumSubject>[];
    for (final item in rawList) {
      if (item is Map<String, dynamic>) {
        result.add(ForumSubject.fromJson(item));
      } else if (item is Map) {
        result.add(ForumSubject.fromJson(item.cast<String, dynamic>()));
      }
    }
    return result;
  }

  @override
  Future<void> refresh({bool forceRemote = false}) async {
    if (forceRemote) {
      await _ensureLocalLoaded();
      await _syncRemote(silent: false);
      _initialized = true;
      return;
    }
    await _ensureInitialized();
  }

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
    await _ensureInitialized();
    return _querySubjects(
      subjects: _subjects,
      category: category,
      sort: sort,
      query: query,
      canteenFilter: canteenFilter,
      page: page,
      pageSize: pageSize,
      highRatedOnly: highRatedOnly,
      favoritesOnly: favoritesOnly,
    );
  }

  @override
  Future<ForumSubject?> byId(String id) async {
    await _ensureInitialized();
    for (final s in _subjects) {
      if (s.id == id) return s;
    }
    return null;
  }

  @override
  Future<ForumSubject> toggleFavorite(String id) async {
    await _ensureInitialized();
    final idx = _subjects.indexWhere((s) => s.id == id);
    if (idx < 0) {
      throw StateError('条目不存在: $id');
    }
    final target = _subjects[idx];
    final nextFav = !target.favorited;
    if (nextFav) {
      _favorites.add(target.targetKey);
    } else {
      _favorites.remove(target.targetKey);
    }
    final updated = target.copyWith(favorited: nextFav);
    _subjects[idx] = updated;
    await _saveFavorites();
    notifyListeners();
    return updated;
  }

  @override
  Future<List<String>> listCanteens() async {
    await _ensureInitialized();
    final set = <String>{
      for (final s in _subjects)
        if (s.isCanteen && s.canteenName.trim().isNotEmpty)
          s.canteenName.trim(),
    };
    return set.toList()..sort();
  }

  /// 清理本地快照与收藏缓存（供外部缓存管理或测试使用）。
  Future<void> clearCache() async {
    _subjects = List<ForumSubject>.from(_fallbackSeed);
    _favorites = <String>{};
    _localLoaded = false;
    _initialized = false;
    _hadPersistedData = false;
    _hadPersistedSnapshot = false;
    if (persist) {
      await CacheStore.remove(_snapshotCacheKey);
      await CacheStore.remove(_favoritesCacheKey);
    }
    notifyListeners();
  }
}

/// 纯内存实现：主要用于单元测试与调试。
class MemoryForumRepository extends ChangeNotifier implements ForumRepository {
  MemoryForumRepository({
    List<ForumSubject>? seed,
    this.latency = Duration.zero,
    this.failNextLoad = false,
  }) : _subjects = <ForumSubject>[...(seed ?? _seedSubjects())];

  final Duration latency;
  bool failNextLoad;
  final List<ForumSubject> _subjects;

  Future<void> _tick() async {
    if (latency > Duration.zero) {
      await Future<void>.delayed(latency);
    }
  }

  @override
  Future<void> refresh({bool forceRemote = false}) async {
    await _tick();
  }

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
    await _tick();
    if (failNextLoad) {
      failNextLoad = false;
      throw const ForumLoadException('理评数据读取失败，请稍后重试');
    }
    return _querySubjects(
      subjects: _subjects,
      category: category,
      sort: sort,
      query: query,
      canteenFilter: canteenFilter,
      page: page,
      pageSize: pageSize,
      highRatedOnly: highRatedOnly,
      favoritesOnly: favoritesOnly,
    );
  }

  @override
  Future<ForumSubject?> byId(String id) async {
    await _tick();
    for (final s in _subjects) {
      if (s.id == id) return s;
    }
    return null;
  }

  @override
  Future<ForumSubject> toggleFavorite(String id) async {
    await _tick();
    final idx = _subjects.indexWhere((s) => s.id == id);
    if (idx < 0) {
      throw StateError('条目不存在: $id');
    }
    final next = _subjects[idx].copyWith(favorited: !_subjects[idx].favorited);
    _subjects[idx] = next;
    notifyListeners();
    return next;
  }

  @override
  Future<List<String>> listCanteens() async {
    await _tick();
    final set = <String>{
      for (final s in _subjects)
        if (s.isCanteen && s.canteenName.trim().isNotEmpty)
          s.canteenName.trim(),
    };
    return set.toList()..sort();
  }
}

ForumPageResult _querySubjects({
  required List<ForumSubject> subjects,
  required ForumCategory category,
  required ForumSort sort,
  required String query,
  required String canteenFilter,
  required int page,
  required int pageSize,
  required bool highRatedOnly,
  required bool favoritesOnly,
}) {
  var items = subjects.where((s) => s.category == category).toList();

  final trimmedQuery = query.trim().toLowerCase();
  if (trimmedQuery.isNotEmpty) {
    items = items.where((s) => _matchesQuery(s, trimmedQuery)).toList();
  }

  final trimmedCanteen = canteenFilter.trim();
  if (category == ForumCategory.canteen && trimmedCanteen.isNotEmpty) {
    items = items.where((s) => s.canteenName == trimmedCanteen).toList();
  }

  if (highRatedOnly) {
    items = items.where((s) => s.avgRating >= 4.0).toList();
  }

  if (favoritesOnly) {
    items = items.where((s) => s.favorited).toList();
  }

  switch (sort) {
    case ForumSort.rating:
      items.sort((a, b) {
        final byRating = b.avgRating.compareTo(a.avgRating);
        if (byRating != 0) return byRating;
        final byCount = b.reviewCount.compareTo(a.reviewCount);
        return byCount != 0 ? byCount : b.updatedAt.compareTo(a.updatedAt);
      });
    case ForumSort.count:
      items.sort((a, b) {
        final byCount = b.reviewCount.compareTo(a.reviewCount);
        if (byCount != 0) return byCount;
        return b.avgRating.compareTo(a.avgRating);
      });
    case ForumSort.latest:
      items.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  }

  final start = page * pageSize;
  if (start >= items.length) {
    return ForumPageResult.empty;
  }
  final end = math.min(start + pageSize, items.length);
  return ForumPageResult(
    items: items.sublist(start, end),
    hasMore: end < items.length,
  );
}

bool _matchesQuery(ForumSubject s, String q) {
  if (s.title.toLowerCase().contains(q)) return true;
  if (s.subtitle.toLowerCase().contains(q)) return true;
  if (s.teacher.toLowerCase().contains(q)) return true;
  if (s.courseCode.toLowerCase().contains(q)) return true;
  if (s.canteenName.toLowerCase().contains(q)) return true;
  if (s.campus.toLowerCase().contains(q)) return true;
  if (s.meta.toLowerCase().contains(q)) return true;
  for (final tag in s.topTags) {
    if (tag.toLowerCase().contains(q)) return true;
  }
  return false;
}

/// 内置静态示例库（未接远端静态 JSON 前作为默认数据，也用于离线兜底）。
List<ForumSubject> _seedSubjects() {
  final now = DateTime.now();
  return <ForumSubject>[
    // ---------- 课程点评库 ----------
    ForumSubject(
      id: 'course_math_1',
      category: ForumCategory.course,
      title: '高等数学 (上)',
      subtitle: '张老师 · 理学院',
      teacher: '张老师',
      courseCode: 'MATH1001',
      meta: '5.0 学分 · 公共基础课',
      avgRating: 4.8,
      reviewCount: 2,
      topTags: const <String>['给分优厚', '划重点', '板书清晰', '耐心细致'],
      updatedAt: now.subtract(const Duration(days: 2)),
      reviews: <ForumReviewItem>[
        ForumReviewItem(
          id: 'cr_1',
          rating: 5.0,
          tags: const <String>['给分优厚', '划重点', '板书清晰'],
          body: '讲课节奏很稳，定理推导会一步步板书带过，考前两周划的重点基本覆盖期末大题，平时作业认真交总评很稳。',
          term: '2026-2027-1',
          createdAt: now.subtract(const Duration(days: 2)),
        ),
        ForumReviewItem(
          id: 'cr_2',
          rating: 4.5,
          tags: const <String>['耐心细致', '作业适中'],
          body: '下课答疑非常耐心，习题课会挑典型题讲透，偶尔抽点名但主要是提醒出勤。',
          term: '2025-2026-2',
          createdAt: now.subtract(const Duration(days: 45)),
        ),
      ],
    ),
    ForumSubject(
      id: 'course_cs_ds',
      category: ForumCategory.course,
      title: '数据结构与算法',
      subtitle: '李老师 · 光电学院',
      teacher: '李老师',
      courseCode: 'CS2014',
      meta: '3.5 学分 · 专业核心课',
      avgRating: 4.6,
      reviewCount: 2,
      topTags: const <String>['干货满满', '实操多', '给分客观'],
      updatedAt: now.subtract(const Duration(days: 5)),
      reviews: <ForumReviewItem>[
        ForumReviewItem(
          id: 'cr_3',
          rating: 4.5,
          tags: const <String>['干货满满', '实操多'],
          body: '每周都有上机实验，手写链表和树之后面试刷题顺手很多，代码规范要求比较细。',
          term: '2026-2027-1',
          createdAt: now.subtract(const Duration(days: 5)),
        ),
        ForumReviewItem(
          id: 'cr_4',
          rating: 4.7,
          tags: const <String>['干货满满', '给分客观'],
          body: '期末难度适中，实验分占比不低，只要自己动手写代码基本都能拿到不错成绩。',
          term: '2025-2026-2',
          createdAt: now.subtract(const Duration(days: 60)),
        ),
      ],
    ),
    ForumSubject(
      id: 'course_eng_speech',
      category: ForumCategory.course,
      title: '英语演讲与沟通',
      subtitle: '王老师 · 外语学院',
      teacher: '王老师',
      courseCode: 'ENG1108',
      meta: '2.0 学分 · 通识选修',
      avgRating: 4.2,
      reviewCount: 1,
      topTags: const <String>['课堂活跃', '展示多', '不点名'],
      updatedAt: now.subtract(const Duration(days: 9)),
      reviews: <ForumReviewItem>[
        ForumReviewItem(
          id: 'cr_5',
          rating: 4.2,
          tags: const <String>['课堂活跃', '展示多', '不点名'],
          body: '基本每次课都有 2 分钟即兴发言，对练口语很有帮助；不喜欢上台展示的同学慎选。',
          term: '2026-2027-1',
          createdAt: now.subtract(const Duration(days: 9)),
        ),
      ],
    ),
    ForumSubject(
      id: 'course_phy_exp',
      category: ForumCategory.course,
      title: '大学物理实验 (二)',
      subtitle: '刘老师 · 理学院',
      teacher: '刘老师',
      courseCode: 'PHYS1022',
      meta: '1.5 学分 · 必修实验',
      avgRating: 3.4,
      reviewCount: 2,
      topTags: const <String>['考核严格', '报告工作量大', '注重细节'],
      updatedAt: now.subtract(const Duration(days: 14)),
      reviews: <ForumReviewItem>[
        ForumReviewItem(
          id: 'cr_6',
          rating: 3.5,
          tags: const <String>['考核严格', '报告工作量大'],
          body: '误差分析写得不够细会被退回重写，预习报告一定要提前画好数据表，整体比较耗时间。',
          term: '2026-2027-1',
          createdAt: now.subtract(const Duration(days: 14)),
        ),
        ForumReviewItem(
          id: 'cr_7',
          rating: 3.3,
          tags: const <String>['注重细节'],
          body: '有效数字和作图规范抓得很严，不过按要求改完之后给分还算公道。',
          term: '2025-2026-2',
          createdAt: now.subtract(const Duration(days: 70)),
        ),
      ],
    ),
    ForumSubject(
      id: 'course_art_film',
      category: ForumCategory.course,
      title: '现代影视赏析',
      subtitle: '周老师 · 出版学院',
      teacher: '周老师',
      courseCode: 'ART1005',
      meta: '2.0 学分 · 美育公选',
      avgRating: 4.9,
      reviewCount: 1,
      topTags: const <String>['给分优厚', '氛围轻松', '考试不难'],
      updatedAt: now.subtract(const Duration(days: 4)),
      reviews: <ForumReviewItem>[
        ForumReviewItem(
          id: 'cr_8',
          rating: 4.9,
          tags: const <String>['给分优厚', '氛围轻松', '考试不难'],
          body: '选片品味很好，期末写一篇观影分析论文即可，字数要求合理，公选课强推。',
          term: '2026-2027-1',
          createdAt: now.subtract(const Duration(days: 4)),
        ),
      ],
    ),

    // ---------- 食堂窗口评价库 ----------
    ForumSubject(
      id: 'canteen_1_malatang',
      category: ForumCategory.canteen,
      title: '川香自选麻辣烫',
      subtitle: '本部 · 一食堂(咪昵餐厅)',
      campus: '本部',
      canteenName: '一食堂(咪昵餐厅)',
      meta: '人均 ¥15 · 骨汤/藤椒锅底',
      avgRating: 4.6,
      reviewCount: 2,
      topTags: const <String>['出餐快', '汤底浓郁', '分量足'],
      updatedAt: now.subtract(const Duration(days: 1)),
      reviews: <ForumReviewItem>[
        ForumReviewItem(
          id: 'ct_1',
          rating: 4.5,
          tags: const <String>['出餐快', '汤底浓郁'],
          body: '藤椒微麻很香，中午十一点半之前去几乎不用排队，加一份麻酱拌着吃很顶饱。',
          term: '2026-11',
          createdAt: now.subtract(const Duration(days: 1)),
        ),
        ForumReviewItem(
          id: 'ct_2',
          rating: 4.7,
          tags: const <String>['分量足', '性价比高'],
          body: '素菜荤菜称重算下来一般十四五块，绿叶菜洗得比较干净。',
          term: '2026-10',
          createdAt: now.subtract(const Duration(days: 18)),
        ),
      ],
    ),
    ForumSubject(
      id: 'canteen_2_noodles',
      category: ForumCategory.canteen,
      title: '西北手拉面档口',
      subtitle: '本部 · 二食堂(麦当劳)',
      campus: '本部',
      canteenName: '二食堂(麦当劳)',
      meta: '人均 ¥13 · 牛肉拉面/刀削面',
      avgRating: 4.7,
      reviewCount: 2,
      topTags: const <String>['面条劲道', '可免费续面', '性价比高'],
      updatedAt: now.subtract(const Duration(days: 3)),
      reviews: <ForumReviewItem>[
        ForumReviewItem(
          id: 'ct_3',
          rating: 4.8,
          tags: const <String>['面条劲道', '可免费续面'],
          body: '现拉的面条很劲道，牛肉汤不咸不油，吃不够可以直接跟师傅说加一两面。',
          term: '2026-11',
          createdAt: now.subtract(const Duration(days: 3)),
        ),
        ForumReviewItem(
          id: 'ct_4',
          rating: 4.6,
          tags: const <String>['性价比高', '出餐快'],
          body: '油泼面加煎蛋 14 块解决晚饭，辣椒香而不燥，冬天吃很舒服。',
          term: '2026-10',
          createdAt: now.subtract(const Duration(days: 22)),
        ),
      ],
    ),
    ForumSubject(
      id: 'canteen_3_ironplate',
      category: ForumCategory.canteen,
      title: '铁板黑椒鸡排饭',
      subtitle: '本部 · 五食堂',
      campus: '本部',
      canteenName: '五食堂',
      meta: '人均 ¥17 · 铁板饭/意面',
      avgRating: 4.3,
      reviewCount: 1,
      topTags: const <String>['现煎酥脆', '酱汁足', '高峰期略慢'],
      updatedAt: now.subtract(const Duration(days: 6)),
      reviews: <ForumReviewItem>[
        ForumReviewItem(
          id: 'ct_5',
          rating: 4.3,
          tags: const <String>['现煎酥脆', '酱汁足', '高峰期略慢'],
          body: '鸡排现煎外酥里嫩，黑椒汁给得很足；12 点正点去大约要等 8-10 分钟。',
          term: '2026-11',
          createdAt: now.subtract(const Duration(days: 6)),
        ),
      ],
    ),
    ForumSubject(
      id: 'canteen_south_duck',
      category: ForumCategory.canteen,
      title: '广式烧腊双拼档',
      subtitle: '基础学院 · 四食堂',
      campus: '基础学院',
      canteenName: '四食堂',
      meta: '人均 ¥18 · 叉烧/烧鸭',
      avgRating: 3.7,
      reviewCount: 1,
      topTags: const <String>['叉烧偏甜', '肥瘦看运气'],
      updatedAt: now.subtract(const Duration(days: 11)),
      reviews: <ForumReviewItem>[
        ForumReviewItem(
          id: 'ct_6',
          rating: 3.7,
          tags: const <String>['叉烧偏甜', '肥瘦看运气'],
          body: '梅菜和酸甜汁拌饭不错，烧鸭皮有时不够脆，建议早点去挑刚出炉的那批。',
          term: '2026-10',
          createdAt: now.subtract(const Duration(days: 11)),
        ),
      ],
    ),
  ];
}
