import 'package:flutter/foundation.dart';

import 'cache_store.dart';
import 'lms/rollcall_api.dart';
import 'lms/todo_api.dart';

/// 生活页数据的本地缓存：冷启动先显示上次的内容，再后台刷新。
///
/// 这是 stale-while-revalidate 模式——用户打开 App 立刻看到东西，
/// 网络慢或断网时至少还有旧数据可用，不至于整页空白。
///
/// 只缓存"非敏感、可重建"的列表（待办、考试、签到），
/// 不做增量合并，整份覆盖写入。
class LifeCache {
  LifeCache._();

  static const String _todosKey = 'life_todos_v1';
  static const String _submittedTodosKey = 'life_submitted_todos_v1';
  static const String _examsKey = 'life_exams_v1';
  static const String _rollcallsKey = 'life_rollcalls_v1';

  /// 一网畅学待办缓存更新通知（供静默日程同步与扩展宿主监听）。
  static final ValueNotifier<int> todoChanges = ValueNotifier<int>(0);

  static String _key(String base, String username) {
    final user = username.trim();
    return user.isEmpty ? base : '${base}_$user';
  }

  /// 超过这个时间的数据仍然显示，但会立刻触发后台刷新。
  static const Duration ttl = Duration(hours: 6);

  // ------------------------------------------------------------------ 待办

  static Future<List<LmsTodo>?> readTodos({String username = ''}) =>
      _readList(_key(_todosKey, username), LmsTodo.fromCacheJson);

  static Future<void> writeTodos(
    List<LmsTodo> items, {
    String username = '',
  }) async {
    await _writeList(
      _key(_todosKey, username),
      items.map((e) => e.toCacheJson()).toList(),
    );
    todoChanges.value++;
  }

  static Future<Set<int>> readSubmittedTodoIds({String username = ''}) async {
    final entry = await CacheStore.read(_key(_submittedTodosKey, username));
    final data = entry?.data;
    if (data is! List) return const <int>{};
    final out = <int>{};
    for (final raw in data) {
      if (raw is num) {
        out.add(raw.toInt());
      } else if (raw is String) {
        final v = int.tryParse(raw);
        if (v != null) out.add(v);
      }
    }
    return out;
  }

  static Future<void> writeSubmittedTodoIds(
    Set<int> ids, {
    String username = '',
  }) => CacheStore.write(_key(_submittedTodosKey, username), ids.toList());

  // ------------------------------------------------------------------ 考试

  /// 考试缓存按**学期**分开存：只查当前学期之后，换学期那天缓存里躺着的
  /// 还是上一学期的排考，混着显示会让人以为考试还没考。
  static String _examsKeyFor(String username, String termId) {
    final term = termId.trim();
    final base = term.isEmpty ? _examsKey : '${_examsKey}_$term';
    return _key(base, username);
  }

  static Future<List<LmsExam>?> readExams({
    String username = '',
    String termId = '',
  }) => _readList(_examsKeyFor(username, termId), LmsExam.fromCacheJson);

  static Future<({List<LmsExam> items, DateTime savedAt})?> readExamsEntry({
    String username = '',
    String termId = '',
  }) async {
    final entry = await CacheStore.read(_examsKeyFor(username, termId));
    final items = _parseList(entry?.data, LmsExam.fromCacheJson);
    if (entry == null || items == null) return null;
    return (items: items, savedAt: entry.savedAt);
  }

  static Future<void> writeExams(
    List<LmsExam> items, {
    String username = '',
    String termId = '',
  }) => _writeList(
    _examsKeyFor(username, termId),
    items.map((e) => e.toCacheJson()).toList(),
  );

  // ------------------------------------------------------------------ 签到

  static Future<List<Rollcall>?> readRollcalls({String username = ''}) =>
      _readList(_key(_rollcallsKey, username), Rollcall.fromCacheJson);

  static Future<void> writeRollcalls(
    List<Rollcall> items, {
    String username = '',
  }) => _writeList(
    _key(_rollcallsKey, username),
    items.map((e) => e.toCacheJson()).toList(),
  );

  // ------------------------------------------------------------------ 内部

  static List<T>? _parseList<T>(
    Object? data,
    T? Function(Map<String, dynamic>) parse,
  ) {
    if (data is! List) {
      return null;
    }
    final items = <T>[];
    for (final raw in data) {
      if (raw is! Map) {
        continue;
      }
      final parsed = parse(Map<String, dynamic>.from(raw));
      if (parsed != null) {
        items.add(parsed);
      }
    }
    return items;
  }

  static Future<List<T>?> _readList<T>(
    String key,
    T? Function(Map<String, dynamic>) parse,
  ) async {
    final entry = await CacheStore.read(key);
    return _parseList(entry?.data, parse);
  }

  static Future<void> _writeList(
    String key,
    List<Map<String, dynamic>> items,
  ) => CacheStore.write(key, items);
}
