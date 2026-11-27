import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../app_exception.dart';
import '../async_controller.dart';
import '../auth/jwgl_auth.dart';
import '../cache_store.dart';
import '../calendar/calendar_service.dart';
import 'classroom_api.dart';

class SchoolScheduleSnapshot {
  const SchoolScheduleSnapshot({
    required this.termKey,
    required this.items,
    required this.courses,
    required this.colleges,
    required this.savedAt,
  });

  final String termKey;
  final List<LappScheduleItem> items;
  final List<SchoolCourse> courses;
  final List<String> colleges;
  final DateTime? savedAt;
}

typedef _DecodedSchedulePayload = ({
  DateTime? savedAt,
  List<LappScheduleItem> items,
  List<SchoolCourse> courses,
});

_DecodedSchedulePayload? _decodeScheduleSnapshot(String raw) {
  final dynamic decoded = jsonDecode(raw);
  if (decoded is! Map<String, dynamic>) return null;
  final rawItems = decoded['items'];
  if (rawItems is! List) return null;
  final items = <LappScheduleItem>[
    for (final entry in rawItems)
      if (entry is Map)
        LappScheduleItem.fromJson(entry.cast<String, dynamic>()),
  ];
  if (items.isEmpty) return null;
  final savedAtStr = decoded['savedAt']?.toString();
  final savedAt = savedAtStr == null ? null : DateTime.tryParse(savedAtStr);
  final courses = ClassroomApi.groupIntoSchoolCourses(items);
  return (savedAt: savedAt, items: items, courses: courses);
}

String _encodeScheduleSnapshot(
  ({String savedAt, List<Map<String, dynamic>> items}) payload,
) => jsonEncode(<String, Object>{
  'savedAt': payload.savedAt,
  'items': payload.items,
});

/// 全校排课整学期本地快照仓库（空教室与全校课表两页共享同一份数据）。
///
/// 实测全校单学期约 9,000 条记录（并发拉取约 15–20 秒，落盘后仅 ~2 MB）：
///   * 初次使用同步一次并落盘（后台 isolate 编解码，不卡 UI 线程）；
///   * 之后整学期秒开、切筛选 0ms 本地过滤，离线或登录过期也可继续查询；
///   * 学期中有调停课或临时借教室时，下拉刷新即可覆盖更新（失败保留旧快照）。
class SchoolScheduleRepository extends ChangeNotifier {
  SchoolScheduleRepository({this.apiFactory, this.persist = true}) {
    _state.addListener(notifyListeners);
  }

  static final SchoolScheduleRepository instance = SchoolScheduleRepository();

  final ClassroomApi Function()? apiFactory;
  final bool persist;

  final AsyncController<SchoolScheduleSnapshot> _state =
      AsyncController<SchoolScheduleSnapshot>(fallbackError: '全校排课同步失败，请稍后重试');

  (int loaded, int total)? _progress;
  Future<String?>? _inFlight;
  bool _disposed = false;

  SchoolScheduleSnapshot? get _snapshot => _state.data;

  List<LappScheduleItem> get items =>
      _snapshot?.items ?? const <LappScheduleItem>[];
  List<SchoolCourse> get courses =>
      _snapshot?.courses ?? const <SchoolCourse>[];
  List<String> get colleges =>
      _snapshot?.colleges ?? ClassroomApi.defaultColleges;
  DateTime? get savedAt => _snapshot?.savedAt;

  bool get hasData => _state.hasData && items.isNotEmpty;
  bool get loading => _state.loading;
  String? get error => _state.error;
  AppFailure? get failure => _state.failure;
  (int loaded, int total)? get progress => _progress;

  /// 判断快照是否已跨天或超过 [maxAge]（供「空教室」决定是否后台静默保鲜）。
  bool isStale({Duration maxAge = const Duration(hours: 12), DateTime? now}) {
    final saved = savedAt;
    if (saved == null) return true;
    final current = now ?? DateTime.now();
    final today = DateTime(current.year, current.month, current.day);
    final savedDay = DateTime(saved.year, saved.month, saved.day);
    return savedDay != today || current.difference(saved) >= maxAge;
  }

  /// 在已有可用快照的前提下后台静默保鲜，不阻塞列表展示、失败也不打扰用户。
  Future<void> refreshSilentlyIfStale({
    Duration maxAge = const Duration(hours: 12),
  }) async {
    if (!hasData || loading) return;
    if (JwglAuth.instance.client == null && apiFactory == null) return;
    if (!isStale(maxAge: maxAge)) return;
    await ensureLoaded(forceRefresh: true);
  }

  static String _currentTermKey() {
    final id = CalendarService.instance.termId.trim();
    return id.isEmpty ? 'current' : id;
  }

  static String _cacheKeyFor(String termKey) =>
      'school_schedule_v1_${termKey.replaceAll(RegExp(r'[^0-9A-Za-z_.-]'), '_')}';

  static (String xn, String xq) _splitTerm(String termKey) {
    if (!termKey.contains('-')) return ('', '');
    final lastIdx = termKey.lastIndexOf('-');
    return (termKey.substring(0, lastIdx), termKey.substring(lastIdx + 1));
  }

  static List<String> _extractColleges(List<SchoolCourse> courses) {
    final set = <String>{
      for (final c in courses)
        if (c.college.trim().isNotEmpty) c.college.trim(),
    };
    if (set.isEmpty) return ClassroomApi.defaultColleges;
    final list = set.toList()..sort();
    return List<String>.unmodifiable(list);
  }

  /// 仅从磁盘快照加载全校排课（不触发网络同步），供评价弹窗等轻量入口使用。
  Future<void> loadCachedOnly() async {
    if (!persist || hasData || _inFlight != null) return;
    final term = _currentTermKey();
    try {
      final raw = await CacheStore.readRaw(_cacheKeyFor(term));
      if (raw == null || raw.isEmpty) return;
      final decoded = await compute(_decodeScheduleSnapshot, raw);
      if (decoded != null && decoded.items.isNotEmpty) {
        _state.seed(
          SchoolScheduleSnapshot(
            termKey: term,
            items: List<LappScheduleItem>.unmodifiable(decoded.items),
            courses: List<SchoolCourse>.unmodifiable(decoded.courses),
            colleges: _extractColleges(decoded.courses),
            savedAt: decoded.savedAt,
          ),
        );
      }
    } catch (_) {
      // 忽略损坏或不可用的缓存
    }
  }

  /// 确保当前学期排课数据可用：优先内存 → 磁盘快照 → 网络全量同步。
  ///
  /// 若 [forceRefresh] 为 true 但同步失败且本地已有快照，会保留旧快照并通过
  /// 返回值把错误文案交回调用方弹提示，不会擦掉当前页面内容。
  Future<String?> ensureLoaded({bool forceRefresh = false}) {
    final term = _currentTermKey();
    if (_snapshot != null && _snapshot!.termKey != term) {
      _progress = null;
      _state.clear();
    }

    if (!forceRefresh && hasData) {
      return Future<String?>.value();
    }
    if (_inFlight != null && !forceRefresh) {
      return _inFlight!;
    }

    final task = _runLoad(term: term, forceRefresh: forceRefresh);
    _inFlight = task;
    task.whenComplete(() {
      if (identical(_inFlight, task)) {
        _inFlight = null;
      }
    });
    return task;
  }

  Future<String?> _runLoad({
    required String term,
    required bool forceRefresh,
  }) async {
    if (persist && !forceRefresh) {
      final raw = await CacheStore.readRaw(_cacheKeyFor(term));
      if (raw != null && raw.isNotEmpty) {
        try {
          final decoded = await compute(_decodeScheduleSnapshot, raw);
          if (decoded != null && decoded.items.isNotEmpty) {
            _state.seed(
              SchoolScheduleSnapshot(
                termKey: term,
                items: List<LappScheduleItem>.unmodifiable(decoded.items),
                courses: List<SchoolCourse>.unmodifiable(decoded.courses),
                colleges: _extractColleges(decoded.courses),
                savedAt: decoded.savedAt,
              ),
            );
            return null;
          }
        } catch (_) {
          // 损坏的旧缓存忽略，走网络重拉
        }
      }
    }

    final client = JwglAuth.instance.client;
    if (client == null && apiFactory == null) {
      if (!hasData && forceRefresh) {
        return '请先登录教务系统后同步全校排课';
      }
      return forceRefresh ? '请先登录教务系统后再刷新' : null;
    }

    final hadData = hasData;
    String? refreshError;
    _progress = null;

    final ok = await _state.run(
      () async {
        final api = apiFactory?.call() ?? ClassroomApi(client!);
        final (xn, xq) = _splitTerm(term);
        final fetched = await api.fetchAllSchedule(
          xn: xn,
          xq: xq,
          onProgress: (loaded, total) {
            if (_disposed) return;
            _progress = (loaded, total);
            notifyListeners();
          },
        );
        if (fetched.isEmpty) {
          throw const AppException(AppFailure.parse, '未获取到全校排课数据，请稍后重试');
        }
        final grouped = ClassroomApi.groupIntoSchoolCourses(fetched);
        final now = DateTime.now();

        return SchoolScheduleSnapshot(
          termKey: term,
          items: fetched,
          courses: List<SchoolCourse>.unmodifiable(grouped),
          colleges: _extractColleges(grouped),
          savedAt: now,
        );
      },
      preempt: forceRefresh,
      onFailure: hadData ? (msg) => refreshError = msg : null,
    );

    _progress = null;
    if (ok && persist && _snapshot != null) {
      final snap = _snapshot!;
      final serialized = await compute(_encodeScheduleSnapshot, (
        savedAt: (snap.savedAt ?? DateTime.now()).toIso8601String(),
        items: <Map<String, dynamic>>[
          for (final item in snap.items) item.toJson(),
        ],
      ));
      await CacheStore.writeEncoded(_cacheKeyFor(term), serialized);
    }
    if (!ok && hadData) {
      return refreshError;
    }
    return null;
  }

  /// 格式化快照同步时间，供空教室与全校课表页统计栏展示。
  static String formatSyncTime(DateTime savedAt, {DateTime? now}) {
    final current = now ?? DateTime.now();
    final diff = current.difference(savedAt);
    if (diff.inMinutes < 1) return '刚刚同步';
    final hh = savedAt.hour.toString().padLeft(2, '0');
    final mm = savedAt.minute.toString().padLeft(2, '0');
    final today = DateTime(current.year, current.month, current.day);
    final savedDay = DateTime(savedAt.year, savedAt.month, savedAt.day);
    final dayDiff = today.difference(savedDay).inDays;
    if (dayDiff == 0) return '今日 $hh:$mm 快照';
    if (dayDiff == 1) return '昨日 $hh:$mm 快照';
    return '${savedAt.month}月${savedAt.day}日快照';
  }

  /// 格式化全校排课同步进度文案。
  static String formatSyncProgress((int loaded, int total)? progress) {
    if (progress == null) {
      return '正在同步本学期全校排课…\n首次同步后将缓存到本地，后续秒开';
    }
    if (progress.$2 > 0) {
      return '正在同步本学期全校排课 (${progress.$1}/${progress.$2})…\n首次同步后将缓存到本地，后续秒开';
    }
    return '正在同步本学期全校排课 (${progress.$1} 条)…';
  }

  @override
  void dispose() {
    _disposed = true;
    _state.removeListener(notifyListeners);
    _state.dispose();
    super.dispose();
  }

  /// 清空内存快照（设置清理缓存、登出或测试重置时用）。
  void clearMemory() {
    _progress = null;
    _inFlight = null;
    _state.clear();
  }

  /// 清空内存快照（测试重置用）。
  @visibleForTesting
  void resetForTesting() => clearMemory();
}
