import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import '../data/app_exception.dart';
import '../data/attachment_cache.dart';
import '../data/auth/jwgl_auth.dart';
import '../data/auth/session_store.dart';
import '../data/cache_store.dart';
import '../data/calendar/academic_calendar.dart';
import '../data/calendar/calendar_service.dart';
import '../data/calendar/schedule_export.dart';
import '../data/chaoxing/chaoxing_cache.dart';
import '../data/chaoxing/chaoxing_client.dart';
import '../data/download_prefs.dart';
import '../data/jwc/course_api.dart';
import '../data/jwc/course_repository.dart';
import '../data/jwc/exam_repository.dart';
import '../data/life_cache.dart';
import '../data/lms/todo_api.dart';
import '../data/models.dart';

/// 设备上的可写系统日历账户。
@immutable
class DeviceCalendarAccount {
  const DeviceCalendarAccount({
    required this.id,
    required this.displayName,
    required this.accountName,
    required this.accountType,
    this.isPrimary = false,
    this.isLitangLocal = false,
  });

  final int id;
  final String displayName;
  final String accountName;
  final String accountType;
  final bool isPrimary;
  final bool isLitangLocal;

  bool get isGoogle => accountType.toLowerCase().contains('google');

  String get subtitle {
    if (isLitangLocal) return '本机独立日历（不与其它日程混排）';
    if (isGoogle) {
      return accountName.isNotEmpty
          ? 'Google 账号 · $accountName（自动云端同步）'
          : 'Google 账号日历（自动云端同步）';
    }
    return accountName.isNotEmpty ? accountName : '系统日历';
  }

  static DeviceCalendarAccount? fromMap(Map<Object?, Object?> raw) {
    final id = (raw['id'] as num?)?.toInt();
    if (id == null || id <= 0) return null;
    final displayName = '${raw['displayName'] ?? ''}'.trim();
    final accountName = '${raw['accountName'] ?? ''}'.trim();
    final accountType = '${raw['accountType'] ?? ''}'.trim();
    return DeviceCalendarAccount(
      id: id,
      displayName: displayName.isEmpty ? '日历 #$id' : displayName,
      accountName: accountName,
      accountType: accountType,
      isPrimary: raw['isPrimary'] == true,
      isLitangLocal:
          raw['isLitangLocal'] == true ||
          (accountType == 'LOCAL' && accountName == '理堂'),
    );
  }
}

/// 系统日历增量同步结果。
@immutable
class CalendarSyncResult {
  const CalendarSyncResult({
    required this.inserted,
    required this.updated,
    required this.deleted,
    this.skippedDeleted = 0,
    this.skippedDeletedUids = const <String>[],
    this.matchedRecords = const <String, ({int? eventId, String syncId})>{},
  });

  final int inserted;
  final int updated;
  final int deleted;
  final int skippedDeleted;
  final List<String> skippedDeletedUids;
  final Map<String, ({int? eventId, String syncId})> matchedRecords;

  int get totalChanged => inserted + updated + deleted;

  String get summaryText {
    if (totalChanged == 0) {
      if (skippedDeleted > 0) {
        return '系统日历已是最新（保留 $skippedDeleted 条手动删除）';
      }
      return '系统日历已是最新，无需更新';
    }
    final parts = <String>[
      if (inserted > 0) '新增 $inserted 条',
      if (updated > 0) '更新 $updated 条',
      if (deleted > 0) '移除 $deleted 条',
    ];
    return '已同步至系统日历（${parts.join('，')}）';
  }
}

/// `.ics` 导出结果。
@immutable
class IcsExportResult {
  const IcsExportResult({
    required this.filePath,
    required this.fileName,
    this.exportedToDownloads = false,
    this.cancelled = false,
  });

  final String filePath;
  final String fileName;
  final bool exportedToDownloads;
  final bool cancelled;
}

/// 单条已同步日程的本地源快照与系统日历 ID 映射（用于字段级 diff、身份兜底与尊重外部删除）。
@immutable
class SyncedEventRecord {
  const SyncedEventRecord({
    this.eventId,
    this.syncId = '',
    required this.title,
    required this.startMillis,
    required this.endMillis,
    required this.allDay,
    required this.location,
    required this.description,
    required this.rrule,
  });

  factory SyncedEventRecord.fromEvent(
    ScheduleExportEvent event, {
    int? eventId,
    String syncId = '',
  }) {
    return SyncedEventRecord(
      eventId: eventId,
      syncId: syncId,
      title: event.title,
      startMillis: event.start.millisecondsSinceEpoch,
      endMillis: event.end.millisecondsSinceEpoch,
      allDay: event.allDay,
      location: event.location,
      description: event.description,
      rrule: event.rrule ?? '',
    );
  }

  final int? eventId;
  final String syncId;
  final String title;
  final int startMillis;
  final int endMillis;
  final bool allDay;
  final String location;
  final String description;
  final String rrule;

  Map<String, dynamic> toJson() => <String, dynamic>{
    if (eventId != null && eventId! > 0) 'eventId': eventId,
    if (syncId.isNotEmpty) 'syncId': syncId,
    'title': title,
    'startMillis': startMillis,
    'endMillis': endMillis,
    'allDay': allDay,
    'location': location,
    'description': description,
    'rrule': rrule,
  };

  static SyncedEventRecord? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final startMillis = (raw['startMillis'] as num?)?.toInt();
    final endMillis = (raw['endMillis'] as num?)?.toInt();
    if (startMillis == null || endMillis == null) return null;
    final rawId = (raw['eventId'] as num?)?.toInt();
    return SyncedEventRecord(
      eventId: (rawId != null && rawId > 0) ? rawId : null,
      syncId: '${raw['syncId'] ?? ''}'.trim(),
      title: '${raw['title'] ?? ''}',
      startMillis: startMillis,
      endMillis: endMillis,
      allDay: raw['allDay'] == true,
      location: '${raw['location'] ?? ''}',
      description: '${raw['description'] ?? ''}',
      rrule: '${raw['rrule'] ?? ''}',
    );
  }
}

/// 单个日程分组（课表与考试 / 作业 DDL）的系统日历绑定与同步配置。
@immutable
class ScheduleGroupSyncPrefs {
  const ScheduleGroupSyncPrefs({
    this.calendarId,
    this.calendarName = '',
    this.autoSyncEnabled = false,
    this.lastSyncedAt,
    this.lastSyncedHash = '',
    this.syncedRecords = const <String, SyncedEventRecord>{},
  });

  final int? calendarId;
  final String calendarName;
  final bool autoSyncEnabled;
  final DateTime? lastSyncedAt;
  final String lastSyncedHash;
  final Map<String, SyncedEventRecord> syncedRecords;

  bool get hasCalendar => calendarId != null && calendarId! > 0;

  /// 是否曾同步过日程（用于当作业 DDL 归零时仍触发清理日历中最后一条残留待办）。
  bool get hasSyncedHistory => lastSyncedAt != null || syncedRecords.isNotEmpty;

  ScheduleGroupSyncPrefs copyWith({
    int? calendarId,
    bool clearCalendar = false,
    String? calendarName,
    bool? autoSyncEnabled,
    DateTime? lastSyncedAt,
    bool clearLastSyncedAt = false,
    String? lastSyncedHash,
    Map<String, SyncedEventRecord>? syncedRecords,
  }) {
    return ScheduleGroupSyncPrefs(
      calendarId: clearCalendar ? null : (calendarId ?? this.calendarId),
      calendarName: clearCalendar ? '' : (calendarName ?? this.calendarName),
      autoSyncEnabled: autoSyncEnabled ?? this.autoSyncEnabled,
      lastSyncedAt: clearLastSyncedAt
          ? null
          : (lastSyncedAt ?? this.lastSyncedAt),
      lastSyncedHash: lastSyncedHash ?? this.lastSyncedHash,
      syncedRecords: syncedRecords ?? this.syncedRecords,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'calendarId': calendarId,
    'calendarName': calendarName,
    'autoSyncEnabled': autoSyncEnabled,
    'lastSyncedAt': lastSyncedAt?.toIso8601String(),
    'lastSyncedHash': lastSyncedHash,
    'syncedRecords': <String, dynamic>{
      for (final entry in syncedRecords.entries)
        entry.key: entry.value.toJson(),
    },
  };

  static ScheduleGroupSyncPrefs fromJson(Object? raw) {
    if (raw is! Map) return const ScheduleGroupSyncPrefs();
    final parsedRecords = <String, SyncedEventRecord>{};
    final rawRecords = raw['syncedRecords'];
    if (rawRecords is Map) {
      for (final entry in rawRecords.entries) {
        final uid = '${entry.key}'.trim();
        if (uid.isEmpty) continue;
        final rec = SyncedEventRecord.fromJson(entry.value);
        if (rec != null) parsedRecords[uid] = rec;
      }
    }
    return ScheduleGroupSyncPrefs(
      calendarId: (raw['calendarId'] as num?)?.toInt(),
      calendarName: '${raw['calendarName'] ?? ''}'.trim(),
      autoSyncEnabled: raw['autoSyncEnabled'] == true,
      lastSyncedAt: DateTime.tryParse('${raw['lastSyncedAt'] ?? ''}'),
      lastSyncedHash: '${raw['lastSyncedHash'] ?? ''}'.trim(),
      syncedRecords: Map<String, SyncedEventRecord>.unmodifiable(parsedRecords),
    );
  }
}

/// 当前账号的系统日历同步与提醒配置（v2：按「课表与考试」/「作业 DDL」独立管理，兼容 v1 自动迁移）。
@immutable
class ScheduleSyncPrefs {
  const ScheduleSyncPrefs({
    this.academic = const ScheduleGroupSyncPrefs(),
    this.deadline = const ScheduleGroupSyncPrefs(),
    this.reminders = ScheduleReminderPrefs.defaults,
  });

  final ScheduleGroupSyncPrefs academic;
  final ScheduleGroupSyncPrefs deadline;
  final ScheduleReminderPrefs reminders;

  ScheduleGroupSyncPrefs group(ScheduleExportGroup g) => switch (g) {
    ScheduleExportGroup.academic => academic,
    ScheduleExportGroup.deadline => deadline,
  };

  bool get anyAutoSyncEnabled =>
      (academic.autoSyncEnabled && academic.hasCalendar) ||
      (deadline.autoSyncEnabled && deadline.hasCalendar);

  ScheduleSyncPrefs copyWith({
    ScheduleGroupSyncPrefs? academic,
    ScheduleGroupSyncPrefs? deadline,
    ScheduleReminderPrefs? reminders,
  }) {
    return ScheduleSyncPrefs(
      academic: academic ?? this.academic,
      deadline: deadline ?? this.deadline,
      reminders: reminders ?? this.reminders,
    );
  }

  ScheduleSyncPrefs copyWithGroup(
    ScheduleExportGroup g,
    ScheduleGroupSyncPrefs next,
  ) => switch (g) {
    ScheduleExportGroup.academic => copyWith(academic: next),
    ScheduleExportGroup.deadline => copyWith(deadline: next),
  };

  Map<String, dynamic> toJson() => <String, dynamic>{
    'version': 2,
    'academic': academic.toJson(),
    'deadline': deadline.toJson(),
    'reminders': reminders.toJson(),
  };

  static ScheduleSyncPrefs fromJson(Object? raw) {
    if (raw is! Map) return const ScheduleSyncPrefs();
    final version = (raw['version'] as num?)?.toInt() ?? 1;
    if (version >= 2 ||
        raw.containsKey('academic') ||
        raw.containsKey('deadline')) {
      return ScheduleSyncPrefs(
        academic: ScheduleGroupSyncPrefs.fromJson(raw['academic']),
        deadline: ScheduleGroupSyncPrefs.fromJson(raw['deadline']),
        reminders: ScheduleReminderPrefs.fromJson(raw['reminders']),
      );
    }

    // v1 平滑迁移：两个分组继承旧目标日历与开关，清空旧哈希以便首次增量对齐并无重复认领历史事件。
    final legacyCalendarId = (raw['calendarId'] as num?)?.toInt();
    final legacyCalendarName = '${raw['calendarName'] ?? ''}'.trim();
    final legacyAutoSync = raw['autoSyncEnabled'] == true;
    final legacyLastSyncedAt = DateTime.tryParse(
      '${raw['lastSyncedAt'] ?? ''}',
    );
    final migratedGroup = ScheduleGroupSyncPrefs(
      calendarId: legacyCalendarId,
      calendarName: legacyCalendarName,
      autoSyncEnabled: legacyAutoSync,
      lastSyncedAt: legacyLastSyncedAt,
      lastSyncedHash: '',
    );
    return ScheduleSyncPrefs(
      academic: migratedGroup,
      deadline: migratedGroup,
      reminders: ScheduleReminderPrefs.defaults,
    );
  }
}

/// 聚合后的完整日程快照（供本体导出和 Host API v10 `data.schedule` 共用）。
class ScheduleCollectionSnapshot {
  const ScheduleCollectionSnapshot({
    required this.loggedIn,
    required this.bundle,
    required this.term,
    required this.enrolled,
    required this.exams,
    required this.tronTodos,
    required this.submittedTronTodoIds,
    required this.chaoxingWorks,
  });

  final bool loggedIn;
  final ScheduleExportBundle bundle;
  final AcademicTerm? term;
  final CourseSnapshot? enrolled;
  final List<LmsExam> exams;
  final List<LmsTodo> tronTodos;
  final Set<int> submittedTronTodoIds;
  final List<ChaoxingWork> chaoxingWorks;
}

/// 统一日程导出与系统日历静默同步服务。
class ScheduleExportService {
  ScheduleExportService._();

  static final ScheduleExportService instance = ScheduleExportService._();

  static const MethodChannel _channel = MethodChannel('litang/calendar');

  static const Duration _silentSyncDebounce = Duration(seconds: 3);

  /// 仅 Android 原生支持通过 `CalendarContract` 直写系统日历。
  static bool get isSystemCalendarSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  final ValueNotifier<ScheduleSyncPrefs> prefs =
      ValueNotifier<ScheduleSyncPrefs>(const ScheduleSyncPrefs());

  bool _listening = false;
  String _loadedAccount = '';
  Timer? _debounceTimer;
  String _pendingReason = 'update';
  Future<void>? _silentSyncInFlight;
  final Set<ScheduleExportGroup> _pendingSilentSyncGroups =
      <ScheduleExportGroup>{};

  /// 当课表/考试/作业数据更新时触发的可选外部回调（供 `ExtHost` 派发 `schedule.updated`）。
  void Function(String reason)? onScheduleUpdated;

  @visibleForTesting
  Future<String> Function()? accountOverride;

  @visibleForTesting
  Future<ScheduleCollectionSnapshot> Function({bool syncIfMissing})?
  collectOverride;

  @visibleForTesting
  Future<({bool granted, bool permanentlyDenied})> Function()?
  checkPermissionOverride;

  @visibleForTesting
  Future<({bool granted, bool permanentlyDenied})> Function()?
  requestPermissionOverride;

  @visibleForTesting
  Future<List<DeviceCalendarAccount>> Function()? listCalendarsOverride;

  @visibleForTesting
  Future<DeviceCalendarAccount?> Function()? createLocalCalendarOverride;

  @visibleForTesting
  Future<CalendarSyncResult> Function({
    required ScheduleExportBundle bundle,
    required ScheduleExportGroup group,
    required int calendarId,
    required Map<String, SyncedEventRecord> previousSnapshots,
    required bool restoreMissing,
  })?
  syncChannelOverride;

  @visibleForTesting
  Future<int> Function({
    required ScheduleExportGroup group,
    required int calendarId,
    required List<int> knownEventIds,
    required List<String> knownSyncIds,
  })?
  clearChannelOverride;

  @visibleForTesting
  Future<int> Function({
    required ScheduleExportBundle bundle,
    required ScheduleExportGroup group,
    required int calendarId,
    required Map<String, SyncedEventRecord> knownRecords,
  })?
  applyRemindersChannelOverride;

  @visibleForTesting
  bool? systemCalendarSupportedOverride;

  @visibleForTesting
  Duration silentSyncDebounceOverride = _silentSyncDebounce;

  @visibleForTesting
  bool useMemoryPrefsForTest = false;

  final Map<String, ScheduleSyncPrefs> _memoryPrefs =
      <String, ScheduleSyncPrefs>{};

  /// 当前实例所在平台是否支持直写系统日历（支持测试覆盖）。
  bool get supportsSystemCalendar =>
      systemCalendarSupportedOverride ?? isSystemCalendarSupported;

  bool get _effectiveSystemCalendarSupported => supportsSystemCalendar;

  static String _prefsKeyFor(String account) {
    final hash = sha256.convert(utf8.encode(account.trim())).toString();
    return 'schedule_sync_prefs_v1_$hash';
  }

  Future<String> _resolveAccount() async {
    if (accountOverride != null) return (await accountOverride!()).trim();
    final active = JwglAuth.instance.activeAccount.trim();
    if (active.isNotEmpty) return active;
    try {
      return (await SessionStore().loadUsername()).trim();
    } catch (e) {
      debugPrint('[schedule_sync] 读取本地学号失败: ${e.runtimeType}');
      return '';
    }
  }

  /// 冷启动挂载监听器并加载当前账号的静默同步偏好。
  Future<void> ensureLoadedAndListen() async {
    if (!_listening) {
      _listening = true;
      CourseRepository.changes.addListener(_onCoursesChanged);
      ExamRepository.changes.addListener(_onExamsChanged);
      LifeCache.todoChanges.addListener(_onTodosChanged);
      ChaoxingCache.workChanges.addListener(_onWorksChanged);
      CalendarService.instance.notifier.addListener(_onCalendarChanged);
      JwglAuth.instance.addListener(_onAuthChanged);
    }
    await reloadPrefs();
  }

  Future<void> reloadPrefs() async {
    final account = await _resolveAccount();
    _loadedAccount = account;
    if (account.isEmpty) {
      prefs.value = const ScheduleSyncPrefs();
      return;
    }
    if (useMemoryPrefsForTest) {
      prefs.value = _memoryPrefs[account] ?? const ScheduleSyncPrefs();
      return;
    }
    try {
      final entry = await CacheStore.read(_prefsKeyFor(account));
      prefs.value = ScheduleSyncPrefs.fromJson(entry?.data);
    } catch (e) {
      debugPrint('[schedule_sync] 读取同步偏好失败: ${e.runtimeType}');
      prefs.value = const ScheduleSyncPrefs();
    }
  }

  Future<void> _savePrefs(ScheduleSyncPrefs next, {String? account}) async {
    prefs.value = next;
    final user = (account ?? await _resolveAccount()).trim();
    if (user.isEmpty) return;
    _loadedAccount = user;
    if (useMemoryPrefsForTest) {
      _memoryPrefs[user] = next;
      return;
    }
    try {
      await CacheStore.write(_prefsKeyFor(user), next.toJson());
    } catch (e) {
      debugPrint('[schedule_sync] 保存同步偏好失败: ${e.runtimeType}');
    }
  }

  void _onCoursesChanged() => _scheduleSilentSync('courses');
  void _onExamsChanged() => _scheduleSilentSync('exams');
  void _onTodosChanged() => _scheduleSilentSync('todos');
  void _onWorksChanged() => _scheduleSilentSync('works');
  void _onCalendarChanged() => _scheduleSilentSync('calendar');

  void _onAuthChanged() {
    final current = JwglAuth.instance.activeAccount.trim();
    if (current != _loadedAccount) {
      _debounceTimer?.cancel();
      _debounceTimer = null;
      unawaited(reloadPrefs());
    }
  }

  void _scheduleSilentSync(String reason) {
    _pendingReason = reason;
    _debounceTimer?.cancel();
    _debounceTimer = Timer(silentSyncDebounceOverride, () {
      _debounceTimer = null;
      final r = _pendingReason;
      try {
        onScheduleUpdated?.call(r);
      } catch (e) {
        debugPrint('[schedule_sync] 通知扩展日程更新失败: ${e.runtimeType}');
      }
      unawaited(triggerSilentSyncIfEnabled());
    });
  }

  /// 供单元测试或外部在刷新后直接触发一次静默同步检查。
  ///
  /// 按分组排队补跑：若某一分组正在同步时触发了另一分组或全量同步，
  /// 不会复用旧 Future 而跳过新分组，而是在当前批次结束后继续排空队列。
  Future<void> triggerSilentSyncIfEnabled({ScheduleExportGroup? onlyGroup}) {
    if (!_effectiveSystemCalendarSupported) return Future<void>.value();
    final current = prefs.value;
    final candidates = onlyGroup != null
        ? <ScheduleExportGroup>[onlyGroup]
        : ScheduleExportGroup.values;
    var enqueued = false;
    for (final group in candidates) {
      final gp = current.group(group);
      if (gp.autoSyncEnabled && gp.hasCalendar) {
        _pendingSilentSyncGroups.add(group);
        enqueued = true;
      }
    }
    if (!enqueued) {
      return _silentSyncInFlight ?? Future<void>.value();
    }
    return _silentSyncInFlight ??= _drainSilentSyncQueue();
  }

  Future<void> _drainSilentSyncQueue() async {
    try {
      while (_pendingSilentSyncGroups.isNotEmpty) {
        final batch = _pendingSilentSyncGroups.toList(growable: false);
        _pendingSilentSyncGroups.clear();
        await _runSilentSync(groups: batch);
      }
    } finally {
      _silentSyncInFlight = null;
    }
  }

  Future<void> _runSilentSync({
    required List<ScheduleExportGroup> groups,
  }) async {
    try {
      final account = await _resolveAccount();
      if (account.isEmpty) return;
      if (account != _loadedAccount) {
        await reloadPrefs();
      }
      final current = prefs.value;
      final activeGroups = groups.where((g) {
        final gp = current.group(g);
        return gp.autoSyncEnabled && gp.hasCalendar;
      }).toList();
      if (activeGroups.isEmpty) return;

      final perm = await checkCalendarPermission();
      if (!perm.granted) return;

      final snapshot = await collectCurrentTerm();
      for (final group in activeGroups) {
        final gp = prefs.value.group(group);
        if (!gp.autoSyncEnabled || !gp.hasCalendar) continue;
        final groupBundle = snapshot.bundle.forGroup(group);
        if (groupBundle.isEmpty && !gp.hasSyncedHistory) continue;
        if (groupBundle.contentHash == gp.lastSyncedHash) continue;

        await syncToSystemCalendar(
          groupBundle,
          group: group,
          calendarId: gp.calendarId!,
          calendarName: gp.calendarName,
          updatePrefs: true,
          restoreMissing: false,
        );
        debugPrint(
          '[schedule_sync] 静默同步完成 (${group.name}): ${groupBundle.events.length} 条',
        );
      }
    } catch (e) {
      // 静默后台同步失败不打扰用户，保留日志排查
      debugPrint('[schedule_sync] 静默同步失败: ${e.runtimeType}');
    }
  }

  /// 汇总当前学期课表、教务考试与未完成作业 DDL（应用当前账号自定义提醒配置）。
  Future<ScheduleCollectionSnapshot> collectCurrentTerm({
    bool syncIfMissing = false,
  }) async {
    if (collectOverride != null) {
      return collectOverride!(syncIfMissing: syncIfMissing);
    }
    if (CalendarService.instance.calendar == null) {
      await CalendarService.instance.load(refreshRemote: false);
    }
    final cal = CalendarService.instance.calendar;
    final term = cal?.currentTerm;
    final account = await _resolveAccount();
    final loggedIn = JwglAuth.instance.isLoggedIn || account.isNotEmpty;

    CourseSnapshot? enrolled;
    if (account.isNotEmpty) {
      enrolled = await CourseRepository.loadCache(username: account)
          .catchError((Object _) => null);
      if (syncIfMissing && enrolled == null) {
        var client = JwglAuth.instance.client;
        if (client == null) {
          await JwglAuth.instance.restore().catchError((Object _) => false);
          client = JwglAuth.instance.client;
        }
        if (client != null) {
          try {
            enrolled = await CourseRepository.refresh(client);
          } catch (e) {
            debugPrint('[schedule_sync] 补拉课表失败: ${e.runtimeType}');
          }
        }
      }
    }

    final termId = (term?.id ?? '').isNotEmpty
        ? term!.id
        : CalendarService.fallbackTermId();
    final termLabel = (term?.label ?? '').isNotEmpty
        ? term!.label
        : (enrolled?.termLabel.isNotEmpty == true
              ? enrolled!.termLabel
              : termId);

    final exams = account.isEmpty
        ? const <LmsExam>[]
        : (await ExamRepository.loadCache(
                termId: termId,
                username: account,
              ).catchError((Object _) => null)) ??
              const <LmsExam>[];

    final tronTodos = account.isEmpty
        ? const <LmsTodo>[]
        : (await LifeCache.readTodos(username: account)
                  .catchError((Object _) => null)) ??
              const <LmsTodo>[];

    final submittedIds = account.isEmpty
        ? const <int>{}
        : await LifeCache.readSubmittedTodoIds(username: account)
              .catchError((Object _) => const <int>{});

    final cxCache = account.isEmpty
        ? null
        : await ChaoxingCache.read(account).catchError((Object _) => null);
    final chaoxingWorks = cxCache?.works ?? const <ChaoxingWork>[];

    if ((enrolled?.courses.isNotEmpty ?? false) && term == null) {
      throw const AppException(
        AppFailure.unknown,
        '缺少当前学期校历配置，无法计算上课日期，请联网刷新后再试',
      );
    }

    final bundle = buildScheduleExportBundle(
      termId: termId,
      termLabel: termLabel,
      term: term,
      courses: enrolled?.courses ?? const <Course>[],
      exams: exams,
      tronTodos: tronTodos,
      submittedTronTodoIds: submittedIds,
      chaoxingWorks: chaoxingWorks,
      reminders: prefs.value.reminders,
    );

    return ScheduleCollectionSnapshot(
      loggedIn: loggedIn,
      bundle: bundle,
      term: term,
      enrolled: enrolled,
      exams: exams,
      tronTodos: tronTodos,
      submittedTronTodoIds: submittedIds,
      chaoxingWorks: chaoxingWorks,
    );
  }

  /// 生成并导出 `.ics` 文件（支持按大类分组导出或全量导出）。
  Future<IcsExportResult> exportIcs(
    ScheduleExportBundle bundle, {
    ScheduleExportGroup? group,
  }) async {
    final targetBundle = group == null ? bundle : bundle.forGroup(group);
    if (targetBundle.isEmpty) {
      final emptyMsg = switch (group) {
        ScheduleExportGroup.academic => '当前学期暂无可导出的课程或考试',
        ScheduleExportGroup.deadline => '当前暂无未完成的作业 DDL',
        null => '当前学期暂无可导出的课程、考试或待办',
      };
      throw AppException(AppFailure.unknown, emptyMsg);
    }
    final calName = group == null
        ? '理堂日程 · ${targetBundle.termLabel}'
        : '理堂${group.label} · ${targetBundle.termLabel}';
    final content = IcsGenerator.generate(targetBundle, calendarName: calName);
    final safeTerm = AttachmentCache.safeFilename(
      targetBundle.termId.isEmpty ? 'schedule' : targetBundle.termId,
    );
    final prefix = switch (group) {
      ScheduleExportGroup.academic => '理堂课表与考试',
      ScheduleExportGroup.deadline => '理堂作业DDL',
      null => '理堂日程',
    };
    final fileName = '${prefix}_$safeTerm.ics';

    if (!kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.windows ||
            defaultTargetPlatform == TargetPlatform.macOS ||
            defaultTargetPlatform == TargetPlatform.linux)) {
      final location = await getSaveLocation(
        suggestedName: fileName,
        acceptedTypeGroups: const <XTypeGroup>[
          XTypeGroup(
            label: 'iCalendar 日历文件',
            extensions: <String>['ics'],
            mimeTypes: <String>['text/calendar'],
          ),
        ],
      );
      if (location == null) {
        return IcsExportResult(
          filePath: '',
          fileName: fileName,
          cancelled: true,
        );
      }
      var targetPath = location.path;
      if (!targetPath.toLowerCase().endsWith('.ics')) {
        targetPath = '$targetPath.ics';
      }
      try {
        await File(targetPath).writeAsString(content, encoding: utf8);
      } catch (e) {
        throw AppException(AppFailure.unknown, '保存 .ics 文件失败，请检查目标目录权限', e);
      }
      return IcsExportResult(
        filePath: targetPath,
        fileName: fileName,
        exportedToDownloads: false,
      );
    }

    try {
      final tempDir = await getTemporaryDirectory();
      final tempFile = File(
        '${tempDir.path}${Platform.pathSeparator}$fileName',
      );
      await tempFile.writeAsString(content, encoding: utf8);
      final exported = await exportToSystemDownloads(
        sourcePath: tempFile.path,
        fileName: fileName,
      );
      return IcsExportResult(
        filePath: tempFile.path,
        fileName: fileName,
        exportedToDownloads: exported,
      );
    } catch (e) {
      throw AppException(AppFailure.unknown, '生成 .ics 文件失败，请稍后重试', e);
    }
  }

  /// 调用系统默认日历应用打开已导出的 `.ics` 文件。
  Future<OpenResult> openIcsFile(String path) =>
      OpenFilex.open(path, type: 'text/calendar');

  /// 检查系统日历读写权限（不弹系统框）。
  Future<({bool granted, bool permanentlyDenied})>
  checkCalendarPermission() async {
    if (checkPermissionOverride != null) return checkPermissionOverride!();
    if (!_effectiveSystemCalendarSupported) {
      return (granted: false, permanentlyDenied: false);
    }
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>(
        'checkPermission',
      );
      return (
        granted: raw?['granted'] == true,
        permanentlyDenied: raw?['permanentlyDenied'] == true,
      );
    } catch (e) {
      debugPrint('[schedule_sync] 检查日历权限失败: ${e.runtimeType}');
      return (granted: false, permanentlyDenied: false);
    }
  }

  /// 按需申请系统日历读写权限。
  Future<({bool granted, bool permanentlyDenied})>
  requestCalendarPermission() async {
    if (requestPermissionOverride != null) return requestPermissionOverride!();
    if (!_effectiveSystemCalendarSupported) {
      return (granted: false, permanentlyDenied: false);
    }
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>(
        'requestPermission',
      );
      return (
        granted: raw?['granted'] == true,
        permanentlyDenied: raw?['permanentlyDenied'] == true,
      );
    } catch (e) {
      debugPrint('[schedule_sync] 申请日历权限失败: ${e.runtimeType}');
      throw AppException(AppFailure.unknown, '申请系统日历权限失败，请重试', e);
    }
  }

  /// 列出本机可写的系统日历账户（含 Google 账号日历与本地日历）。
  Future<List<DeviceCalendarAccount>> listWritableCalendars() async {
    if (listCalendarsOverride != null) return listCalendarsOverride!();
    if (!_effectiveSystemCalendarSupported) {
      return const <DeviceCalendarAccount>[];
    }
    try {
      final raw = await _channel.invokeListMethod<Object?>('listCalendars');
      if (raw == null) return const <DeviceCalendarAccount>[];
      final out = <DeviceCalendarAccount>[];
      for (final item in raw) {
        if (item is Map) {
          final parsed = DeviceCalendarAccount.fromMap(item);
          if (parsed != null) out.add(parsed);
        }
      }
      return out;
    } on PlatformException catch (e) {
      throw AppException(
        AppFailure.unknown,
        e.message?.isNotEmpty == true ? e.message! : '读取系统日历列表失败',
        e,
      );
    }
  }

  /// 在本机创建独立的「理堂」本地日历账户（已存在时直接复用）。
  Future<DeviceCalendarAccount> createLocalLitangCalendar() async {
    if (createLocalCalendarOverride != null) {
      final created = await createLocalCalendarOverride!();
      if (created == null) {
        throw const AppException(AppFailure.unknown, '创建本地「理堂」日历失败');
      }
      return created;
    }
    if (!_effectiveSystemCalendarSupported) {
      throw const AppException(AppFailure.unknown, '当前平台暂不支持创建系统日历');
    }
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>(
        'createLocalCalendar',
      );
      final parsed = raw == null ? null : DeviceCalendarAccount.fromMap(raw);
      if (parsed == null) {
        throw const AppException(AppFailure.unknown, '创建本地「理堂」日历失败');
      }
      return parsed;
    } on PlatformException catch (e) {
      throw AppException(
        AppFailure.unknown,
        e.message?.isNotEmpty == true ? e.message! : '创建本地「理堂」日历失败',
        e,
      );
    }
  }

  /// 按大类分组幂等增量同步日程至指定系统日历。
  ///
  /// - [restoreMissing] 为 `false`（静默同步）时尊重用户在外部日历手动删除的事件，不再重建；
  ///   为 `true`（手动点「立即同步」）时会补回缺失事件。
  /// - 当「作业 DDL」待办归零但此前有同步记录时，允许下发空列表以自动清除残留的已完成 DDL。
  Future<CalendarSyncResult> syncToSystemCalendar(
    ScheduleExportBundle bundle, {
    required ScheduleExportGroup group,
    required int calendarId,
    required String calendarName,
    bool updatePrefs = true,
    bool restoreMissing = true,
  }) async {
    if (!_effectiveSystemCalendarSupported) {
      throw const AppException(AppFailure.unknown, '当前平台暂不支持直写系统日历');
    }
    final groupBundle = bundle.forGroup(group);
    final currentGroupPrefs = prefs.value.group(group);
    final sameCalendar = currentGroupPrefs.calendarId == calendarId;
    final previousRecords = sameCalendar
        ? currentGroupPrefs.syncedRecords
        : const <String, SyncedEventRecord>{};

    if (groupBundle.isEmpty && !currentGroupPrefs.hasSyncedHistory) {
      if (!restoreMissing) {
        return const CalendarSyncResult(inserted: 0, updated: 0, deleted: 0);
      }
      final emptyMsg = group == ScheduleExportGroup.academic
          ? '当前学期暂无可同步的课程或考试'
          : '当前暂无未完成的作业 DDL';
      throw AppException(AppFailure.unknown, emptyMsg);
    }

    final CalendarSyncResult result;
    if (syncChannelOverride != null) {
      result = await syncChannelOverride!(
        bundle: groupBundle,
        group: group,
        calendarId: calendarId,
        previousSnapshots: previousRecords,
        restoreMissing: restoreMissing,
      );
    } else {
      try {
        final raw = await _channel.invokeMapMethod<Object?, Object?>(
          'syncEvents',
          <String, dynamic>{
            'calendarId': calendarId,
            'group': group.name,
            'restoreMissing': restoreMissing,
            'events': <Map<String, dynamic>>[
              for (final e in groupBundle.events) e.toChannelJson(),
            ],
            'previousSnapshots': <String, dynamic>{
              for (final entry in previousRecords.entries)
                entry.key: entry.value.toJson(),
            },
          },
        );
        result = _parseSyncResult(raw);
      } on PlatformException catch (e) {
        throw AppException(
          AppFailure.unknown,
          e.message?.isNotEmpty == true ? e.message! : '同步系统日历失败，请重试',
          e,
        );
      }
    }

    if (updatePrefs) {
      final skippedSet = result.skippedDeletedUids.toSet();
      final nextRecords = <String, SyncedEventRecord>{};
      for (final ev in groupBundle.events) {
        if (skippedSet.contains(ev.uid)) {
          final prev = previousRecords[ev.uid];
          if (prev != null) nextRecords[ev.uid] = prev;
          continue;
        }
        final matched = result.matchedRecords[ev.uid];
        final prev = previousRecords[ev.uid];
        nextRecords[ev.uid] = SyncedEventRecord.fromEvent(
          ev,
          eventId: matched?.eventId ?? prev?.eventId,
          syncId: (matched != null && matched.syncId.isNotEmpty)
              ? matched.syncId
              : (prev?.syncId ?? ''),
        );
      }

      final nextGroup = prefs.value
          .group(group)
          .copyWith(
            calendarId: calendarId,
            calendarName: calendarName,
            lastSyncedAt: DateTime.now(),
            lastSyncedHash: groupBundle.contentHash,
            syncedRecords: Map<String, SyncedEventRecord>.unmodifiable(
              nextRecords,
            ),
          );
      await _savePrefs(prefs.value.copyWithGroup(group, nextGroup));
    }
    return result;
  }

  CalendarSyncResult _parseSyncResult(Map<Object?, Object?>? raw) {
    final matchedRecords = <String, ({int? eventId, String syncId})>{};
    final rawMatched = raw?['matchedRecords'];
    if (rawMatched is Map) {
      for (final entry in rawMatched.entries) {
        final uid = '${entry.key}'.trim();
        final val = entry.value;
        if (uid.isEmpty || val is! Map) continue;
        final eid = (val['eventId'] as num?)?.toInt();
        final sid = '${val['syncId'] ?? ''}'.trim();
        matchedRecords[uid] = (
          eventId: (eid != null && eid > 0) ? eid : null,
          syncId: sid,
        );
      }
    }
    final skippedUids = <String>[];
    final rawSkipped = raw?['skippedDeletedUids'];
    if (rawSkipped is List) {
      for (final item in rawSkipped) {
        final uid = '$item'.trim();
        if (uid.isNotEmpty) skippedUids.add(uid);
      }
    }
    return CalendarSyncResult(
      inserted: (raw?['inserted'] as num?)?.toInt() ?? 0,
      updated: (raw?['updated'] as num?)?.toInt() ?? 0,
      deleted: (raw?['deleted'] as num?)?.toInt() ?? 0,
      skippedDeleted: (raw?['skippedDeleted'] as num?)?.toInt() ?? 0,
      skippedDeletedUids: List<String>.unmodifiable(skippedUids),
      matchedRecords: Map<String, ({int? eventId, String syncId})>.unmodifiable(
        matchedRecords,
      ),
    );
  }

  /// 将当前提醒配置显式应用到指定分组已同步到系统日历的事件（不修改事件正文、时间与地点）。
  Future<int> applyRemindersToSystemCalendar(
    ScheduleExportBundle bundle, {
    required ScheduleExportGroup group,
  }) async {
    if (!_effectiveSystemCalendarSupported) {
      throw const AppException(AppFailure.unknown, '当前平台暂不支持修改系统日历提醒');
    }
    final gp = prefs.value.group(group);
    if (!gp.hasCalendar) {
      throw const AppException(AppFailure.unknown, '请先绑定目标系统日历');
    }
    final groupBundle = bundle.forGroup(group);
    if (groupBundle.isEmpty) return 0;

    if (applyRemindersChannelOverride != null) {
      return applyRemindersChannelOverride!(
        bundle: groupBundle,
        group: group,
        calendarId: gp.calendarId!,
        knownRecords: gp.syncedRecords,
      );
    }

    try {
      final targets = <Map<String, dynamic>>[
        for (final ev in groupBundle.events)
          <String, dynamic>{
            'uid': ev.uid,
            'syncTag': ev.syncTag,
            'kind': ev.kind.name,
            'reminderMinutes': ev.effectiveReminderMinutes,
            'useCalendarDefaultReminder':
                ev.useCalendarDefaultReminder ||
                ev.effectiveReminderMinutes.isEmpty,
            if (gp.syncedRecords[ev.uid]?.eventId != null)
              'knownEventId': gp.syncedRecords[ev.uid]!.eventId,
            if ((gp.syncedRecords[ev.uid]?.syncId ?? '').isNotEmpty)
              'knownSyncId': gp.syncedRecords[ev.uid]!.syncId,
          },
      ];
      return (await _channel.invokeMethod<int>(
            'applyReminders',
            <String, dynamic>{
              'calendarId': gp.calendarId!,
              'group': group.name,
              'targets': targets,
            },
          )) ??
          0;
    } on PlatformException catch (e) {
      throw AppException(
        AppFailure.unknown,
        e.message?.isNotEmpty == true ? e.message! : '更新已同步事件提醒失败，请重试',
        e,
      );
    }
  }

  /// 仅清除目标日历中由理堂导入且属于 [group] 的日程，绝不影响另一分类与用户的个人日程。
  Future<int> clearSyncedEvents({
    required ScheduleExportGroup group,
    required int calendarId,
  }) async {
    if (!_effectiveSystemCalendarSupported) {
      throw const AppException(AppFailure.unknown, '当前平台暂不支持清理系统日历');
    }
    final gp = prefs.value.group(group);
    final knownEventIds = <int>[
      for (final rec in gp.syncedRecords.values)
        if (rec.eventId != null && rec.eventId! > 0) rec.eventId!,
    ];
    final knownSyncIds = <String>[
      for (final rec in gp.syncedRecords.values)
        if (rec.syncId.isNotEmpty) rec.syncId,
    ];

    final int deleted;
    if (clearChannelOverride != null) {
      deleted = await clearChannelOverride!(
        group: group,
        calendarId: calendarId,
        knownEventIds: knownEventIds,
        knownSyncIds: knownSyncIds,
      );
    } else {
      try {
        deleted =
            (await _channel.invokeMethod<int>('clearEvents', <String, dynamic>{
              'calendarId': calendarId,
              'group': group.name,
              'knownEventIds': knownEventIds,
              'knownSyncIds': knownSyncIds,
            })) ??
            0;
      } on PlatformException catch (e) {
        throw AppException(
          AppFailure.unknown,
          e.message?.isNotEmpty == true ? e.message! : '清除已导入日程失败，请重试',
          e,
        );
      }
    }
    final nextGroup = gp.copyWith(
      lastSyncedHash: '',
      clearLastSyncedAt: true,
      syncedRecords: const <String, SyncedEventRecord>{},
    );
    await _savePrefs(prefs.value.copyWithGroup(group, nextGroup));
    return deleted;
  }

  /// 切换指定分组在数据刷新时的静默自动同步开关。
  Future<void> setAutoSyncEnabled(
    ScheduleExportGroup group,
    bool enabled,
  ) async {
    final nextGroup = prefs.value
        .group(group)
        .copyWith(autoSyncEnabled: enabled);
    await _savePrefs(prefs.value.copyWithGroup(group, nextGroup));
    if (enabled) {
      unawaited(triggerSilentSyncIfEnabled(onlyGroup: group));
    }
  }

  /// 切换指定分组绑定的目标日历账户（更换到不同日历时清空旧同步映射与哈希）。
  Future<void> selectTargetCalendar(
    ScheduleExportGroup group,
    DeviceCalendarAccount account,
  ) async {
    final prev = prefs.value.group(group);
    final changedCalendar = prev.calendarId != account.id;
    final nextGroup = prev.copyWith(
      calendarId: account.id,
      calendarName: account.displayName,
      lastSyncedHash: '',
      syncedRecords: changedCalendar
          ? const <String, SyncedEventRecord>{}
          : prev.syncedRecords,
    );
    await _savePrefs(prefs.value.copyWithGroup(group, nextGroup));
  }

  /// 更新单类日程（课程 / 考试 / 作业 DDL）的默认提醒配置（默认仅作用于后续新建事件）。
  Future<void> setReminderConfig(
    ExportEventKind kind,
    EventReminderConfig config,
  ) async {
    final nextReminders = prefs.value.reminders.copyWithKind(kind, config);
    await _savePrefs(prefs.value.copyWith(reminders: nextReminders));
  }

  @visibleForTesting
  void debugReset() {
    _debounceTimer?.cancel();
    _debounceTimer = null;
    _silentSyncInFlight = null;
    _pendingSilentSyncGroups.clear();
    _loadedAccount = '';
    prefs.value = const ScheduleSyncPrefs();
    onScheduleUpdated = null;
    accountOverride = null;
    collectOverride = null;
    checkPermissionOverride = null;
    requestPermissionOverride = null;
    listCalendarsOverride = null;
    createLocalCalendarOverride = null;
    syncChannelOverride = null;
    clearChannelOverride = null;
    applyRemindersChannelOverride = null;
    systemCalendarSupportedOverride = null;
    silentSyncDebounceOverride = _silentSyncDebounce;
    useMemoryPrefsForTest = false;
    _memoryPrefs.clear();
  }
}
