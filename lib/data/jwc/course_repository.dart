import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../auth/cas_client.dart';
import '../auth/jwgl_auth.dart';
import '../auth/session_store.dart';
import '../cache_store.dart';
import '../app_exception.dart';
import 'course_api.dart';

/// 课表本地缓存：走 [CacheStore] 的加密后端（Android Keystore / iOS Keychain），
/// 不用每次联网。
class CourseRepository {
  static final changes = ValueNotifier<int>(0);
  static const _legacyKey = 'usst_course_snapshot_v2';
  static String _accountKey(String username) =>
      'usst_course_v3_${sha256.convert(utf8.encode(username))}';
  static Future<String> _account(String? username) async =>
      username ??
      (JwglAuth.instance.savedUsername.isNotEmpty
          ? JwglAuth.instance.savedUsername
          : await SessionStore().loadUsername());
  static Expando<Future<CourseSnapshot>> _inFlight =
      Expando<Future<CourseSnapshot>>();
  static int _generation = 0;
  static final Map<String, Future<void>> _writes = {};
  static final Map<String, int> _requests = {};

  /// 课表一天多次刷新没必要；留出 TTL 方便以后做后台刷新。
  static const Duration ttl = Duration(hours: 12);

  static Future<CourseSnapshot?> loadCache({String? username}) async {
    final account = await _account(username);
    if (account.isEmpty) return null;
    await _writes[account];
    final index = (await CacheStore.read(
      _accountKey(account),
      secure: true,
    ))?.data;
    if (index == null || (index is Map && !index.containsKey('active'))) {
      return _migrateLegacy(account);
    }
    if (index is! Map || index['active'] is! String) return null;
    final entry = await CacheStore.read(
      index['active'] as String,
      secure: true,
    );
    return _decode(entry?.data);
  }

  static CourseSnapshot? _decode(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    try {
      final snapshot = CourseSnapshot.fromJson(raw.cast<String, dynamic>());
      // 数据里一条周次都没有，说明是旧版本缓存，直接丢弃等刷新
      if (snapshot.courses.isNotEmpty &&
          snapshot.courses.every(
            (c) => c.weeksText.isEmpty && (c.weeks?.isEmpty ?? true),
          )) {
        return null;
      }
      return snapshot;
    } catch (_) {
      return null;
    }
  }

  static Future<CourseSnapshot?> _migrateLegacy(String account) async {
    final generation = _generation;
    // The old global key belongs only to the locally persisted account.
    try {
      if (await SessionStore().loadUsername() != account) return null;
    } catch (_) {
      return null;
    }
    final legacy = await CacheStore.read(_legacyKey, secure: true);
    final snapshot = _decode(legacy?.data);
    if (snapshot == null || generation != _generation) return null;
    try {
      await _save(snapshot, username: account, requirePersistence: true);
      if (generation != _generation) return null;
      await CacheStore.remove(_legacyKey, secure: true);
    } catch (_) {
      // Keep the original readable if migration cannot be persisted.
    }
    return generation == _generation ? snapshot : null;
  }

  /// 缓存是否还在有效期内（页面可以用它决定要不要后台刷新）。
  static Future<bool> isFresh({String? username}) async {
    final snapshot = await loadCache(username: username);
    return snapshot != null &&
        DateTime.now().difference(snapshot.updatedAt) < ttl;
  }

  static Future<void> save(CourseSnapshot snapshot, {String? username}) =>
      _save(snapshot, username: username);

  static Future<void> _save(
    CourseSnapshot snapshot, {
    String? username,
    bool requirePersistence = false,
  }) async {
    final saved = await _updateIndex(username, (indexKey, index) async {
      final key = '${indexKey}_${snapshot.xnm}_${snapshot.xqm}';
      final active = index['active'] as String?;
      final previous = index['previous'] as String?;
      await CacheStore.write(
        key,
        snapshot.toJson(),
        secure: true,
        requirePersistence: requirePersistence,
      );
      index['active'] = key;
      index['previous'] = active == key ? previous : active;
      await CacheStore.write(
        indexKey,
        index,
        secure: true,
        requirePersistence: requirePersistence,
      );
      if (active != key &&
          previous != null &&
          previous != key &&
          previous != active &&
          !_termKeys(index).contains(previous)) {
        await CacheStore.remove(previous, secure: true);
      }
    });
    if (saved) changes.value++;
  }

  static Future<Map<String, dynamic>> _readIndex(String key) async {
    final data = (await CacheStore.read(key, secure: true))?.data;
    return data is Map ? Map<String, dynamic>.from(data) : {};
  }

  static Map<String, dynamic> _terms(Map index) {
    final terms = index['terms'];
    return terms is Map ? Map<String, dynamic>.from(terms) : {};
  }

  static Iterable<String> _termKeys(Map index) =>
      _terms(index).values
          .whereType<Map>()
          .map((m) => m['key'])
          .whereType<String>();

  // 所有索引更新共用账号写队列，避免同时拉取列表与课表时丢字段。
  static Future<bool> _updateIndex(
    String? username,
    Future<void> Function(String key, Map<String, dynamic> index) update,
  ) async {
    final generation = _generation;
    final account = await _account(username);
    if (account.isEmpty || generation != _generation) return false;
    var saved = false;
    final key = _accountKey(account);
    late final Future<void> operation;
    operation = (_writes[account] ?? Future<void>.value())
        .then((_) async {
          final index = await _readIndex(key);
          if (generation != _generation) return;
          await update(key, index);
          saved = true;
        })
        .whenComplete(() {
          if (identical(_writes[account], operation)) _writes.remove(account);
        });
    _writes[account] = operation;
    await operation;
    return saved;
  }

  static Future<Map<String, dynamic>> _loadIndex(String? username) async {
    final account = await _account(username);
    if (account.isEmpty) return {};
    await _writes[account];
    return _readIndex(_accountKey(account));
  }

  static Future<CourseSnapshot?> loadTermCache(
    String xnm,
    String xqm, {
    String? username,
  }) async {
    final index = await _loadIndex(username);
    final entry = _terms(index)['${xnm}_$xqm'];
    if (entry is! Map || entry['key'] is! String) return null;
    final raw = await CacheStore.read(entry['key'] as String, secure: true);
    final snapshot = _decode(raw?.data);
    return snapshot?.xnm == xnm && snapshot?.xqm == xqm ? snapshot : null;
  }

  static Future<void> saveTermCache(
    CourseSnapshot snapshot, {
    String? username,
  }) async {
    await _updateIndex(username, (indexKey, index) async {
      final option = CourseTermOption(
        xnm: snapshot.xnm,
        xqm: snapshot.xqm,
        label: snapshot.termLabel,
      );
      final key = '${indexKey}_${option.id}';
      // 学期切换期间默认课表可能已滚动到同一学期，保留其完整学籍信息。
      if (key != index['active']) {
        await CacheStore.write(key, snapshot.toJson(), secure: true);
      }
      index['terms'] = _terms(index)
        ..[option.id] = {'key': key, ...option.toJson()};
      await CacheStore.write(indexKey, index, secure: true);
    });
  }

  static List<CourseTermOption> _decodeOptions(Iterable<dynamic> values) =>
      values
          .whereType<Map>()
          .map((m) => CourseTermOption.fromJson(m.cast<String, dynamic>()))
          .whereType<CourseTermOption>()
          .toList();

  static Future<List<CourseTermOption>> loadCachedTerms({
    String? username,
  }) async {
    return _decodeOptions(_terms(await _loadIndex(username)).values)
      ..sort(CourseTermOption.compareDesc);
  }

  static Future<List<CourseTermOption>> loadTermOptions({
    String? username,
  }) async {
    final values = (await _loadIndex(username))['termOptions'];
    return values is List ? _decodeOptions(values) : [];
  }

  static Future<void> saveTermOptions(
    List<CourseTermOption> options, {
    String? username,
  }) async {
    await _updateIndex(username, (key, index) async {
      index['termOptions'] = options.map((o) => o.toJson()).toList();
      await CacheStore.write(key, index, secure: true);
    });
  }

  static Future<CourseSnapshot> fetchTerm(
    CasClient client, {
    required String xnm,
    required String xqm,
    JwglAuth? auth,
  }) => _termRequest(
    client,
    auth ?? JwglAuth.instance,
    (api) => api.fetchTerm(xnm, xqm),
    (snapshot, account) => saveTermCache(snapshot, username: account),
  );

  static Future<List<CourseTermOption>> refreshTermOptions(
    CasClient client, {
    JwglAuth? auth,
  }) => _termRequest(
    client,
    auth ?? JwglAuth.instance,
    (api) => api.fetchTermOptions(),
    (options, account) => saveTermOptions(options, username: account),
  );

  static Future<T> _termRequest<T>(
    CasClient client,
    JwglAuth auth,
    Future<T> Function(CourseApi api) fetch,
    Future<void> Function(T result, String account) persist,
  ) async {
    final account = client.studentId ?? '';
    final generation = _generation;
    final managed = identical(auth.client, client);
    final authGeneration = auth.generation;
    var activeClient = client;
    var active = true;
    bool valid() =>
        active &&
        generation == _generation &&
        activeClient.studentId == account &&
        (!managed ||
            (auth.generation == authGeneration &&
                identical(auth.client, activeClient)));

    Future<T> request() async {
      try {
        return await fetch(CourseApi(client));
      } on AppException catch (error) {
        if (!error.needsRelogin || !managed || !valid()) rethrow;
        if (!await auth.reauthenticate()) rethrow;
        final renewed = auth.client;
        if (renewed == null) rethrow;
        activeClient = renewed;
        if (!valid()) rethrow;
        return fetch(CourseApi(renewed));
      }
    }

    final result = await request().timeout(
      const Duration(seconds: 20),
      onTimeout: () {
        active = false;
        throw const AppException(AppFailure.network, '课表请求超时，请重试');
      },
    );
    if (valid()) await persist(result, account);
    return result;
  }

  /// 退出登录时清掉缓存的课表，避免换账号后串数据。
  static Future<void> clear({String? username}) async {
    _generation++;
    _inFlight = Expando<Future<CourseSnapshot>>();
    final account = await _account(username);
    await _writes[account];
    final key = _accountKey(account);
    final index = (await CacheStore.read(key, secure: true))?.data;
    if (index is Map) {
      for (final value in {
        index['active'],
        index['previous'],
        ..._termKeys(index),
      }) {
        if (value is String) await CacheStore.remove(value, secure: true);
      }
    }
    await CacheStore.remove(key, secure: true);
    await CacheStore.remove('usst_course_snapshot_v2', secure: true);
    changes.value++;
  }

  static Future<CourseSnapshot> refresh(CasClient client, {JwglAuth? auth}) =>
      _refresh(client, auth ?? JwglAuth.instance);

  static Future<CourseSnapshot> _refresh(CasClient client, JwglAuth auth) {
    final pending = _inFlight[client];
    if (pending != null) return pending;
    final generation = _generation;
    final account = client.studentId ?? '';
    final sequence = (_requests[account] ?? 0) + 1;
    _requests[account] = sequence;
    final managed = identical(auth.client, client);
    final authGeneration = auth.generation;
    var active = true;
    var activeClient = client;
    bool isCurrent() =>
        active &&
        generation == _generation &&
        _requests[account] == sequence &&
        activeClient.studentId == account &&
        (!managed ||
            (auth.generation == authGeneration &&
                identical(auth.client, activeClient)));
    var api = CourseApi(client);
    late final Future<CourseSnapshot> request;
    Future<CourseSnapshot> fetch() async {
      try {
        return await api.fetchCurrent(includeExtras: false);
      } on AppException catch (error) {
        if (!error.needsRelogin || !managed || !isCurrent()) rethrow;
        if (!await auth.reauthenticate()) rethrow;
        final renewed = auth.client;
        if (renewed == null) rethrow;
        activeClient = renewed;
        if (!isCurrent()) rethrow;
        // Renewed clients share this request and its remaining network budget.
        _inFlight[renewed] = request;
        api = CourseApi(renewed);
        return api.fetchCurrent(includeExtras: false);
      }
    }

    // Only primary fetch, recovery and its single retry share this deadline;
    // local cache IO and successful metadata enrichment remain independent.
    request = fetch()
        .timeout(
          const Duration(seconds: 20),
          onTimeout: () {
            active = false;
            throw const AppException(AppFailure.network, '课表请求超时，已保留本地课表，请重试');
          },
        )
        .then((snapshot) async {
          if (isCurrent()) {
            final cached = await loadCache(username: account);
            if (!isCurrent()) return snapshot;
            final sameTerm =
                cached != null &&
                cached.xnm == snapshot.xnm &&
                cached.xqm == snapshot.xqm;
            snapshot = snapshot.copyWith(
              studentName: snapshot.studentName.isEmpty
                  ? cached?.studentName
                  : null,
              collegeName: snapshot.collegeName.isEmpty
                  ? cached?.collegeName
                  : null,
              className: snapshot.className.isEmpty ? cached?.className : null,
              majorName: snapshot.majorName.isEmpty ? cached?.majorName : null,
              currentWeek:
                  snapshot.currentWeek ??
                  (sameTerm ? cached.currentWeek : null),
            );
            await save(snapshot, username: account);
            if (isCurrent()) {
              unawaited(
                api
                    .enrich(snapshot)
                    .then((enriched) async {
                      if (isCurrent() && !identical(snapshot, enriched)) {
                        await save(enriched, username: account);
                      }
                    })
                    .catchError((Object e) {
                      // 有意的局部降级：后台补齐当前周/学院失败不影响已落盘课表
                      debugPrint('[course] 后台补齐课表元信息失败: ${e.runtimeType}');
                    }),
              );
            }
          }
          return snapshot;
        })
        .whenComplete(() {
          if (identical(_inFlight[client], request)) _inFlight[client] = null;
          if (identical(_inFlight[activeClient], request)) {
            _inFlight[activeClient] = null;
          }
        });
    _inFlight[client] = request;
    return request;
  }
}
