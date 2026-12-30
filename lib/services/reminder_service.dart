import 'dart:async';
import 'dart:convert';

import '../data/task_deadline.dart';
import '../data/bounded_requests.dart';

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:path_provider/path_provider.dart';
import 'package:timezone/timezone.dart' as tz;

import 'local_notification_hub.dart';

import '../data/auth/cas_client.dart';
import '../data/auth/jwgl_auth.dart';
import '../data/calendar/calendar_service.dart';
import '../data/chaoxing/chaoxing_auth.dart';
import '../data/chaoxing/chaoxing_cache.dart';
import '../data/chaoxing/chaoxing_client.dart';
import '../data/life_cache.dart';
import '../data/lms/homework_api.dart';
import '../data/lms/todo_api.dart';
import '../data/lms/tronclass_auth.dart';

/// 作业 DDL 与教务考试日程的本地提醒。
///
/// 三个来源：
///   - 一网畅学 `/api/todos`：作业前 1 天 / 前 2 小时；
///   - 学习通作业列表：只有「剩余 91 小时 40 分钟」这种相对文本，
///     按拉取时刻换算成绝对时间；
///   - 教务考试安排：考试前 1 天 / 前 1 小时。
///
/// 通知 id 由 key 稳定哈希得到，重复同步只会覆盖、不会堆叠；已提交、已结束
/// 或已消失的条目会把旧提醒取消掉。
class ReminderService {
  ReminderService._();

  static final ReminderService instance = ReminderService._();

  static const String _channelId = 'litang_deadline';
  static const String _channelName = '作业截止提醒';
  static const String _channelDesc = '作业快截止时提醒';

  static const String _examChannelId = 'litang_exam';
  static const String _examChannelName = '考试日程提醒';
  static const String _examChannelDesc = '考试前 1 天与前 1 小时提醒';

  static const String _tronPrefix = 'tron:';
  static const String _cxPrefix = 'cx:';
  static const String _examPrefix = 'exam:';

  static const List<Duration> _offsets = <Duration>[
    Duration(days: 1),
    Duration(hours: 2),
  ];

  static const List<Duration> _examOffsets = <Duration>[
    Duration(days: 1),
    Duration(hours: 1),
  ];

  FlutterLocalNotificationsPlugin get _plugin =>
      LocalNotificationHub.instance.plugin;

  Set<String>? _scheduledKeys;
  Future<void>? _queue;
  Future<void>? _bgSyncInFlight;

  @visibleForTesting
  static Future<Directory> Function()? directoryOverride;

  @visibleForTesting
  void resetForTesting() {
    _scheduledKeys = null;
    _queue = null;
    _bgSyncInFlight = null;
    pendingTarget.value = null;
    directoryOverride = null;
  }

  Future<T> _serialized<T>(Future<T> Function() action) {
    final previous = _queue;
    final next = previous == null
        ? action()
        : previous.then((_) => action(), onError: (Object _) => action());
    late final Future<void> tail;
    tail = next.then<void>((_) {}, onError: (Object _) {}).whenComplete(() {
      if (identical(_queue, tail)) _queue = null;
    });
    _queue = tail;
    return next;
  }

  // ---------------------------------------------------------------- 初始化

  Future<bool> _ensureReady() {
    LocalNotificationHub.instance.registerTapHandler(_handleTap);
    return LocalNotificationHub.instance.ensureReady(requestExactAlarms: true);
  }

  /// 冷启动时提前注册通知点击回调，避免因 6 小时同步节流而漏接启动 payload。
  Future<void> ensureTapHandlerReady() async {
    LocalNotificationHub.instance.registerTapHandler(_handleTap);
    if (!LocalNotificationHub.isSupported) return;
    await LocalNotificationHub.instance.ensureReady(requestExactAlarms: false);
  }

  /// 用户点了通知：主界面监听这个，跳转到对应作业详情。
  static final ValueNotifier<Map<String, dynamic>?> pendingTarget =
      ValueNotifier<Map<String, dynamic>?>(null);

  static const String _offPrefix = 'off:';

  static String _offKey(String key) => '$_offPrefix$key';

  void _handleTap(String? payload) {
    if (payload == null || payload.isEmpty) return;
    try {
      final map = jsonDecode(payload);
      if (map is Map<String, dynamic>) {
        pendingTarget.value = map;
      }
    } catch (_) {
      // 老格式的 payload（key|时间）忽略即可
    }
  }

  Map<String, dynamic> _todoPayload(LmsTodo todo) => <String, dynamic>{
    'kind': 'tron',
    'id': todo.id,
    'courseId': todo.courseId,
    'title': todo.title,
    'courseName': todo.courseName,
    'type': todo.type,
  };

  Map<String, dynamic> _workPayload(ChaoxingWork work) => <String, dynamic>{
    'kind': 'cx',
    'workId': work.workId,
    'title': work.title,
    'courseName': work.courseName,
    'statusText': work.statusText,
    'deadline': work.deadline,
    'deadlineAt': work.dueAt?.toIso8601String(),
    'fetchedAt': work.fetchedAt?.toIso8601String(),
    'expired': work.expired,
    'taskUrl': work.taskUrl,
  };

  /// 为单场教务考试生成跨进程稳定的提醒 key。
  static String examKey(LmsExam exam) {
    final raw = '${exam.courseName}|${exam.examName}|${exam.timeText}';
    var hash = 0x811c9dc5;
    for (final unit in raw.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0x7fffffff;
    }
    return '$_examPrefix${hash.toRadixString(16)}';
  }

  Map<String, dynamic> _examPayload(LmsExam exam) => <String, dynamic>{
    'kind': 'exam',
    ...exam.toCacheJson(),
  };

  // ------------------------------------------------------------ 一网畅学作业

  /// [submittedActivityIds] 是「我已经交过的活动 id」，这些不再提醒。
  /// 查「我已经交过哪些作业」：按课程拉提交记录，取 activity_id。
  Future<Set<int>> fetchSubmittedIds(
    CasClient client,
    List<LmsTodo> todos,
  ) async {
    final ids = <int>{};
    try {
      final courseIds = todos
          .map((t) => t.courseId)
          .where((id) => id > 0)
          .toSet();
      await mapWithConcurrency(courseIds, (courseId) async {
        try {
          final list = await HomeworkApi(client).fetchSubmissions(courseId);
          ids.addAll(list.map((s) => s.activityId));
        } catch (_) {
          /* 单门课失败不跳过其他课程。 */
        }
      });
    } catch (_) {
      // 查不到就当不知道，宁可多提醒一次
    }
    return ids;
  }

  /// 启动时在后台静默同步一次（登录 → 拉作业 → 排提醒）。
  ///
  /// 只要 App 被打开过就会排上，不依赖用户切到「生活」页；
  /// 6 小时内重复启动不会重复跑，避免每次开 App 都打一堆请求。
  Future<void> syncInBackground({bool force = false}) {
    if (!LocalNotificationHub.isSupported) return Future<void>.value();
    return _bgSyncInFlight ??= _runSyncInBackground(force: force)
        .whenComplete(() => _bgSyncInFlight = null);
  }

  Future<void> _runSyncInBackground({required bool force}) async {
    if (!force && await _syncedRecently()) return;
    try {
      final jwgl = JwglAuth.instance;
      if (!jwgl.isLoggedIn) {
        await jwgl.restore();
      }
      if (jwgl.client == null) return;
      await TronclassAuth.instance.ensureLoggedIn();
      final client = jwgl.client;
      if (client == null) return;

      // 一网畅学作业
      final todos = await LmsApi(client).fetchTodos();
      final submitted = await fetchSubmittedIds(client, todos);
      await syncHomework(todos: todos, submittedActivityIds: submitted);
      try {
        await LifeCache.writeSubmittedTodoIds(
          submitted,
          username: jwgl.savedUsername,
        );
        await LifeCache.writeTodos(todos, username: jwgl.savedUsername);
      } catch (e) {
        debugPrint('[reminders] 缓存后台待办失败: ${e.runtimeType}');
      }

      // 教务考试日程：失败不影响作业提醒
      try {
        final calTermId = CalendarService.instance.termId;
        final termId = calTermId.isNotEmpty
            ? calTermId
            : CalendarService.fallbackTermId();
        final exams = await LmsApi(client).fetchExams(termId: termId);
        await syncExams(exams);
        await LifeCache.writeExams(
          exams,
          username: jwgl.savedUsername,
          termId: termId,
        );
      } catch (e) {
        debugPrint('[reminders] 后台同步考试提醒失败: ${e.runtimeType}');
      }

      // 学习通作业：只有登录过才拉，失败不影响上面的结果
      try {
        final cx = ChaoxingAuth.instance;
        if (!cx.isLoggedIn) {
          await cx.restore();
        }
        if (await cx.ensureSession()) {
          final cxClient = cx.client;
          if (cxClient != null) {
            final courses = await cxClient.fetchCourses();
            final works = await cxClient.fetchWorks(courses);
            await syncChaoxingWorks(works);
            try {
              final cxAccount = jwgl.savedUsername;
              if (cxAccount.isNotEmpty) {
                await ChaoxingCache.writeWorks(cxAccount, works);
              }
            } catch (e) {
              debugPrint('[reminders] 缓存后台学习通作业失败: ${e.runtimeType}');
            }
          }
        }
      } catch (_) {
        // 学习通那侧失败就算了
      }

      await _markSynced();
    } catch (_) {
      // 后台同步失败不能影响 App
    }
  }

  Future<void> syncHomework({
    required List<LmsTodo> todos,
    Set<int> submittedActivityIds = const <int>{},
  }) => _serialized(() async {
    if (!await _ensureReady()) return;
    try {
      final now = tz.TZDateTime.now(tz.local);
      final wallClock = DateTime.now();
      final keys = Set<String>.of(await _loadKeys());
      final fresh = <String>{};

      for (final todo in todos) {
        if (submittedActivityIds.contains(todo.id)) continue;
        final deadline = todo.deadline;
        if (deadline == null || !deadline.isAfter(wallClock)) continue;
        final key = '$_tronPrefix${todo.id}';
        // 用户在作业详情页手动关掉的，跳过（也就不会排新的）
        if (keys.contains(_offKey(key))) continue;
        fresh.add(key);
        await _schedule(
          key: key,
          deadline: deadline,
          title: '作业快截止了',
          body: '${todo.courseName}\n${todo.title}',
          now: now,
          extraPayload: _todoPayload(todo),
        );
      }

      await _reconcile(keys, fresh, _tronPrefix);
    } catch (_) {
      // 提醒失败不能影响页面
    }
  });

  // -------------------------------------------------------------- 学习通作业

  /// 使用抓取时已固定的绝对截止时间，缓存和重启不推迟提醒。
  Future<void> syncChaoxingWorks(List<ChaoxingWork> works) =>
      _serialized(() async {
        if (!await _ensureReady()) return;
        try {
          final now = tz.TZDateTime.now(tz.local);
          final wallClock = DateTime.now();
          final keys = Set<String>.of(await _loadKeys());
          final fresh = <String>{};

          for (final work in works) {
            // 已交 / 已批阅 / 已截止都不提醒
            if (work.finished || work.expired) continue;
            final deadline = work.dueAt;
            if (deadline == null || !deadline.isAfter(wallClock)) continue;
            final key = '$_cxPrefix${work.workId}';
            if (keys.contains(_offKey(key))) continue;
            fresh.add(key);
            await _schedule(
              key: key,
              deadline: deadline,
              title: '学习通作业快截止了',
              body: '${work.courseName}\n${work.title}',
              now: now,
              extraPayload: _workPayload(work),
            );
          }

          await _reconcile(keys, fresh, _cxPrefix);
        } catch (_) {
          // 忽略
        }
      });

  // -------------------------------------------------------------- 教务考试

  String _examBody(LmsExam exam) {
    final place = exam.roomWithSeat;
    final detail = place.isEmpty ? exam.timeText : '${exam.timeText} · $place';
    return '${exam.courseName}\n$detail';
  }

  /// 同步教务考试本地提醒（考前 1 天与前 1 小时）。
  Future<void> syncExams(List<LmsExam> exams) => _serialized(() async {
    if (!await _ensureReady()) return;
    try {
      final now = tz.TZDateTime.now(tz.local);
      final wallClock = DateTime.now();
      final keys = Set<String>.of(await _loadKeys());
      final fresh = <String>{};

      for (final exam in exams) {
        if (exam.timePending || !exam.hasClockTime) continue;
        final startAt = exam.startAt;
        if (startAt == null || !startAt.isAfter(wallClock)) continue;
        final key = examKey(exam);
        if (keys.contains(_offKey(key))) continue;
        fresh.add(key);
        await _schedule(
          key: key,
          deadline: startAt,
          title: '考试提醒',
          body: _examBody(exam),
          now: now,
          offsets: _examOffsets,
          details: _examDetails(),
          extraPayload: _examPayload(exam),
        );
      }

      await _reconcile(keys, fresh, _examPrefix);
    } catch (e) {
      debugPrint('[reminders] 同步考试提醒失败: ${e.runtimeType}');
    }
  });

  /// 单独排一场考试的提醒（详情弹窗打开开关时用）。
  Future<void> scheduleExamOne(LmsExam exam) => _serialized(() async {
    if (!await _ensureReady()) return;
    if (exam.timePending || !exam.hasClockTime) return;
    final startAt = exam.startAt;
    if (startAt == null || !startAt.isAfter(DateTime.now())) return;
    final key = examKey(exam);
    await _schedule(
      key: key,
      deadline: startAt,
      title: '考试提醒',
      body: _examBody(exam),
      now: tz.TZDateTime.now(tz.local),
      offsets: _examOffsets,
      details: _examDetails(),
      extraPayload: _examPayload(exam),
    );
    final keys = Set<String>.of(await _loadKeys())
      ..remove(_offKey(key))
      ..add(key);
    await _saveKeys(keys);
  });

  // ------------------------------------------------------ 单条开关 / 手动排

  /// 这个作业是否开着提醒（默认开）。
  Future<bool> isReminderEnabled(String key) async {
    final keys = await _loadKeys();
    return !keys.contains(_offKey(key));
  }

  /// 打开 / 关掉某个作业的提醒。
  Future<void> setReminderEnabled(String key, bool enabled) =>
      _serialized(() async {
        final keys = Set<String>.of(await _loadKeys());
        if (enabled) {
          keys.remove(_offKey(key));
        } else {
          if (LocalNotificationHub.isSupported && await _ensureReady()) {
            await _cancelKey(key);
          }
          keys.add(_offKey(key));
        }
        await _saveKeys(keys);
      });

  /// 单独排一个一网畅学作业（详情页打开开关时用，不影响其它作业）。
  Future<void> scheduleHomeworkOne(LmsTodo todo) => _serialized(() async {
    if (!await _ensureReady()) return;
    final deadline = todo.deadline;
    if (deadline == null || !deadline.isAfter(DateTime.now())) return;
    final key = '$_tronPrefix${todo.id}';
    await _schedule(
      key: key,
      deadline: deadline,
      title: '作业快截止了',
      body: '${todo.courseName}\n${todo.title}',
      now: tz.TZDateTime.now(tz.local),
      extraPayload: _todoPayload(todo),
    );
    final keys = Set<String>.of(await _loadKeys())
      ..remove(_offKey(key))
      ..add(key);
    await _saveKeys(keys);
  });

  /// 单独排一个学习通作业。
  Future<void> scheduleChaoxingOne(ChaoxingWork work) => _serialized(() async {
    if (!await _ensureReady()) return;
    final deadline = work.dueAt;
    if (deadline == null || !deadline.isAfter(DateTime.now())) return;
    final key = '$_cxPrefix${work.workId}';
    await _schedule(
      key: key,
      deadline: deadline,
      title: '学习通作业快截止了',
      body: '${work.courseName}\n${work.title}',
      now: tz.TZDateTime.now(tz.local),
      extraPayload: _workPayload(work),
    );
    final keys = Set<String>.of(await _loadKeys())
      ..remove(_offKey(key))
      ..add(key);
    await _saveKeys(keys);
  });

  /// 退出或切换账号时清空已排程的作业提醒与同步时间戳。
  Future<void> clearAll() => _serialized(() async {
    final keys = Set<String>.of(await _loadKeys());
    if (LocalNotificationHub.isSupported && await _ensureReady()) {
      for (final key in keys) {
        if (key.startsWith(_tronPrefix) ||
            key.startsWith(_cxPrefix) ||
            key.startsWith(_examPrefix)) {
          await _cancelKey(key);
        }
      }
    }
    _scheduledKeys = <String>{};
    pendingTarget.value = null;
    try {
      final stateFile = await _stateFile();
      if (stateFile != null && await stateFile.exists()) {
        await stateFile.delete();
      }
    } catch (_) {}
    try {
      final stampFile = await _syncStampFile();
      if (stampFile != null && await stampFile.exists()) {
        await stampFile.delete();
      }
    } catch (_) {}
  });

  // ------------------------------------------------------------------ 内部

  /// 把某一来源里「这次不在列表里」的旧提醒取消掉，再记下新的 key 集合。
  Future<void> _reconcile(
    Set<String> keys,
    Set<String> fresh,
    String prefix,
  ) async {
    for (final key
        in keys
            .where((k) => k.startsWith(prefix) && !fresh.contains(k))
            .toList()) {
      await _cancelKey(key);
      keys.remove(key);
    }
    keys.addAll(fresh);
    await _saveKeys(keys);
  }

  Future<void> _schedule({
    required String key,
    required DateTime deadline,
    required String title,
    required String body,
    required tz.TZDateTime now,
    List<Duration> offsets = _offsets,
    NotificationDetails? details,
    Map<String, dynamic> extraPayload = const <String, dynamic>{},
  }) async {
    final effectiveDetails = details ?? _details();
    for (var slot = 0; slot < offsets.length; slot++) {
      final id = _idFor(key, slot);
      final fireAt = tz.TZDateTime.from(
        deadline.subtract(offsets[slot]),
        tz.local,
      );
      if (!fireAt.isAfter(now)) {
        // 这个提前量已经过了，清掉可能残留的旧计划
        try {
          await _plugin.cancel(id: id);
        } catch (_) {}
        continue;
      }
      final payload = jsonEncode(<String, dynamic>{
        'key': key,
        ...extraPayload,
      });
      try {
        await _plugin.zonedSchedule(
          id: id,
          scheduledDate: fireAt,
          notificationDetails: effectiveDetails,
          androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
          title: title,
          body: body,
          payload: payload,
        );
      } catch (_) {
        // 精确闹钟被系统禁用时降级成非精确
        try {
          await _plugin.zonedSchedule(
            id: id,
            scheduledDate: fireAt,
            notificationDetails: effectiveDetails,
            androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
            title: title,
            body: body,
            payload: payload,
          );
        } catch (_) {
          // 排不上就算了，下一次同步还会再试
        }
      }
    }
  }

  Future<void> _cancelKey(String key) async {
    final slots = _offsets.length > _examOffsets.length
        ? _offsets.length
        : _examOffsets.length;
    for (var slot = 0; slot < slots; slot++) {
      try {
        await _plugin.cancel(id: _idFor(key, slot));
      } catch (_) {}
    }
  }

  NotificationDetails _details() {
    return const NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: _channelDesc,
        importance: Importance.high,
        priority: Priority.high,
      ),
      iOS: DarwinNotificationDetails(),
      windows: WindowsNotificationDetails(),
    );
  }

  NotificationDetails _examDetails() {
    return const NotificationDetails(
      android: AndroidNotificationDetails(
        _examChannelId,
        _examChannelName,
        channelDescription: _examChannelDesc,
        importance: Importance.high,
        priority: Priority.high,
      ),
      iOS: DarwinNotificationDetails(),
      windows: WindowsNotificationDetails(),
    );
  }

  /// 通知 id 必须跨进程稳定，所以不用 String.hashCode（不保证跨运行一致）。
  static int _idFor(String key, int slot) {
    var hash = 0x811c9dc5;
    for (final unit in '$key#$slot'.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0x7fffffff;
    }
    return hash == 0 ? 1 : hash;
  }

  // -------------------------------------------------------------- 计划持久化

  Future<File?> _stateFile() async {
    try {
      final dir =
          await (directoryOverride?.call() ??
              getApplicationDocumentsDirectory());
      return File('${dir.path}/reminder_state.json');
    } catch (_) {
      return null;
    }
  }

  Future<Set<String>> _loadKeys() async {
    final cached = _scheduledKeys;
    if (cached != null) return cached;
    final keys = <String>{};
    try {
      final file = await _stateFile();
      if (file != null && await file.exists()) {
        final raw = jsonDecode(await file.readAsString());
        if (raw is List) keys.addAll(raw.whereType<String>());
      }
    } catch (_) {
      // 读不出来就当没有
    }
    _scheduledKeys = keys;
    return keys;
  }

  Future<void> _saveKeys(Set<String> keys) async {
    _scheduledKeys = keys;
    try {
      final file = await _stateFile();
      await file?.writeAsString(jsonEncode(keys.toList()));
    } catch (_) {
      // 存不下来只影响下次去重，不影响本次提醒
    }
  }

  /// 后台同步的最小间隔：太频繁启动没必要每次都打一遍接口。
  static const Duration _minSyncInterval = Duration(hours: 6);

  Future<File?> _syncStampFile() async {
    try {
      final dir =
          await (directoryOverride?.call() ??
              getApplicationDocumentsDirectory());
      return File('${dir.path}/reminder_synced_at.txt');
    } catch (_) {
      return null;
    }
  }

  Future<bool> _syncedRecently() async {
    try {
      final file = await _syncStampFile();
      if (file == null || !await file.exists()) return false;
      final at = DateTime.tryParse((await file.readAsString()).trim());
      if (at == null) return false;
      final diff = DateTime.now().difference(at);
      return !diff.isNegative && diff < _minSyncInterval;
    } catch (_) {
      return false;
    }
  }

  Future<void> _markSynced() async {
    try {
      final file = await _syncStampFile();
      await file?.writeAsString(DateTime.now().toIso8601String());
    } catch (_) {
      // 忽略
    }
  }

  // ------------------------------------------------------------------ 解析

  /// 解析学习通的「剩余 91 小时 40 分钟」这类文本。
  /// 认 天 / 小时 / 分钟，任意组合；认不出来返回 null。
  static Duration? parseRemaining(String raw) =>
      TaskDeadline.parseRemaining(raw);
}
