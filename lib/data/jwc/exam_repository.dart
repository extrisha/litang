import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../services/reminder_service.dart';
import '../app_exception.dart';
import '../auth/cas_client.dart';
import '../auth/jwgl_auth.dart';
import '../auth/session_store.dart';
import '../life_cache.dart';
import '../lms/todo_api.dart';

/// 教务考试安排的跨页共享仓库。
///
/// 校园页与课表页共用同一份按账号 + 学期缓存的数据源：
/// 任意一侧刷新都会写回 [LifeCache] 并递增 [changes]，让另一侧无需重复请求即可同步。
class ExamRepository {
  ExamRepository._();

  static final ValueNotifier<int> changes = ValueNotifier<int>(0);
  static const Duration ttl = LifeCache.ttl;

  static final Expando<Map<String, Future<List<LmsExam>>>> _inFlight =
      Expando<Map<String, Future<List<LmsExam>>>>();

  static Future<String> _account(String? username) async =>
      username ??
      (JwglAuth.instance.savedUsername.isNotEmpty
          ? JwglAuth.instance.savedUsername
          : await SessionStore().loadUsername());

  static Future<List<LmsExam>?> loadCache({
    required String termId,
    String? username,
  }) async {
    final account = await _account(username);
    if (account.isEmpty) return null;
    return LifeCache.readExams(username: account, termId: termId);
  }

  static Future<({List<LmsExam> items, DateTime savedAt})?> loadCacheEntry({
    required String termId,
    String? username,
  }) async {
    final account = await _account(username);
    if (account.isEmpty) return null;
    return LifeCache.readExamsEntry(username: account, termId: termId);
  }

  static Future<List<LmsExam>> refresh(
    CasClient client, {
    required String termId,
    String? xnm,
    String? xqm,
    JwglAuth? auth,
    bool allowReauth = true,
    bool syncReminders = true,
  }) {
    final key = '$termId|${xnm ?? ''}|${xqm ?? ''}';
    final map = _inFlight[client] ??= <String, Future<List<LmsExam>>>{};
    final existing = map[key];
    if (existing != null) return existing;

    final targetAuth = auth ?? JwglAuth.instance;
    final managed = identical(targetAuth.client, client);
    final authGen = targetAuth.generation;
    var activeClient = client;

    Future<List<LmsExam>> run() async {
      List<LmsExam> list;
      try {
        list = await LmsApi(activeClient)
            .fetchExams(termId: termId, xnm: xnm, xqm: xqm);
      } on AppException catch (error) {
        if (!error.needsRelogin ||
            !allowReauth ||
            !managed ||
            targetAuth.generation != authGen ||
            !identical(targetAuth.client, activeClient)) {
          rethrow;
        }
        if (!await targetAuth.reauthenticate()) {
          rethrow;
        }
        final renewed = targetAuth.client;
        if (renewed == null) {
          rethrow;
        }
        activeClient = renewed;
        list = await LmsApi(renewed)
            .fetchExams(termId: termId, xnm: xnm, xqm: xqm);
      }

      final account = activeClient.studentId ?? await _account(null);
      if (account.isNotEmpty) {
        await LifeCache.writeExams(list, username: account, termId: termId);
      }
      changes.value++;
      if (syncReminders) {
        unawaited(ReminderService.instance.syncExams(list));
      }
      return list;
    }

    late final Future<List<LmsExam>> future;
    future = run().whenComplete(() {
      if (identical(map[key], future)) {
        map.remove(key);
      }
    });
    map[key] = future;
    return future;
  }

  static void notifyChanged() => changes.value++;
}
