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
  });

  final int inserted;
  final int updated;
  final int deleted;

  int get totalChanged => inserted + updated + deleted;

  String get summaryText {
    if (totalChanged == 0) return '系统日历已是最新，无需更新';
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

/// 当前账号的系统日历静默同步配置。
@immutable
class ScheduleSyncPrefs {
  const ScheduleSyncPrefs({
    this.calendarId,
    this.calendarName = '',
    this.autoSyncEnabled = false,
    this.lastSyncedAt,
    this.lastSyncedHash = '',
  });

  final int? calendarId;
  final String calendarName;
  final bool autoSyncEnabled;
  final DateTime? lastSyncedAt;
  final String lastSyncedHash;

  bool get hasCalendar => calendarId != null && calendarId! > 0;

  ScheduleSyncPrefs copyWith({
    int? calendarId,
    bool clearCalendar = false,
    String? calendarName,
    bool? autoSyncEnabled,
    DateTime? lastSyncedAt,
    bool clearLastSyncedAt = false,
    String? lastSyncedHash,
  }) {
    return ScheduleSyncPrefs(
      calendarId: clearCalendar ? null : (calendarId ?? this.calendarId),
      calendarName: clearCalendar ? '' : (calendarName ?? this.calendarName),
      autoSyncEnabled: autoSyncEnabled ?? this.autoSyncEnabled,
      lastSyncedAt: clearLastSyncedAt
          ? null
          : (lastSyncedAt ?? this.lastSyncedAt),
      lastSyncedHash: lastSyncedHash ?? this.lastSyncedHash,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'calendarId': calendarId,
    'calendarName': calendarName,
    'autoSyncEnabled': autoSyncEnabled,
    'lastSyncedAt': lastSyncedAt?.toIso8601String(),
    'lastSyncedHash': lastSyncedHash,
  };

  static ScheduleSyncPrefs fromJson(Object? raw) {
    if (raw is! Map) return const ScheduleSyncPrefs();
    return ScheduleSyncPrefs(
      calendarId: (raw['calendarId'] as num?)?.toInt(),
      calendarName: '${raw['calendarName'] ?? ''}'.trim(),
      autoSyncEnabled: raw['autoSyncEnabled'] == true,
      lastSyncedAt: DateTime.tryParse('${raw['lastSyncedAt'] ?? ''}'),
      lastSyncedHash: '${raw['lastSyncedHash'] ?? ''}'.trim(),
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
  Future<CalendarSyncResult> Function(
    ScheduleExportBundle bundle,
    int calendarId,
  )?
  syncChannelOverride;

  @visibleForTesting
  Future<int> Function(int calendarId)? clearChannelOverride;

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
  Future<void> triggerSilentSyncIfEnabled() {
    if (!_effectiveSystemCalendarSupported) return Future<void>.value();
    final current = prefs.value;
    if (!current.autoSyncEnabled || !current.hasCalendar) {
      return Future<void>.value();
    }
    return _silentSyncInFlight ??= _runSilentSync().whenComplete(() {
      _silentSyncInFlight = null;
    });
  }

  Future<void> _runSilentSync() async {
    try {
      final account = await _resolveAccount();
      if (account.isEmpty) return;
      if (account != _loadedAccount) {
        await reloadPrefs();
      }
      final current = prefs.value;
      if (!current.autoSyncEnabled || !current.hasCalendar) return;

      final perm = await checkCalendarPermission();
      if (!perm.granted) return;

      final snapshot = await collectCurrentTerm();
      if (snapshot.bundle.isEmpty) return;
      if (snapshot.bundle.contentHash == current.lastSyncedHash) {
        return;
      }

      await syncToSystemCalendar(
        snapshot.bundle,
        calendarId: current.calendarId!,
        calendarName: current.calendarName,
        updatePrefs: true,
      );
      debugPrint('[schedule_sync] 静默同步完成: ${snapshot.bundle.events.length} 条');
    } catch (e) {
      // 静默后台同步失败不打扰用户，保留日志排查
      debugPrint('[schedule_sync] 静默同步失败: ${e.runtimeType}');
    }
  }

  /// 汇总当前学期课表、教务考试与未完成作业 DDL。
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

  /// 生成并导出 `.ics` 文件（Android 写入 `Download/理堂/`，桌面端弹出「另存为」）。
  Future<IcsExportResult> exportIcs(ScheduleExportBundle bundle) async {
    if (bundle.isEmpty) {
      throw const AppException(AppFailure.unknown, '当前学期暂无可导出的课程、考试或待办');
    }
    final content = IcsGenerator.generate(bundle);
    final safeTerm = AttachmentCache.safeFilename(
      bundle.termId.isEmpty ? 'schedule' : bundle.termId,
    );
    final fileName = '理堂日程_$safeTerm.ics';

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

  /// 幂等增量同步日程至指定系统日历。
  Future<CalendarSyncResult> syncToSystemCalendar(
    ScheduleExportBundle bundle, {
    required int calendarId,
    required String calendarName,
    bool updatePrefs = true,
  }) async {
    if (!_effectiveSystemCalendarSupported) {
      throw const AppException(AppFailure.unknown, '当前平台暂不支持直写系统日历');
    }
    if (bundle.isEmpty) {
      throw const AppException(AppFailure.unknown, '当前学期暂无可同步的日程');
    }

    final CalendarSyncResult result;
    if (syncChannelOverride != null) {
      result = await syncChannelOverride!(bundle, calendarId);
    } else {
      try {
        final raw = await _channel.invokeMapMethod<Object?, Object?>(
          'syncEvents',
          <String, dynamic>{
            'calendarId': calendarId,
            'events': <Map<String, dynamic>>[
              for (final e in bundle.events) e.toChannelJson(),
            ],
          },
        );
        result = CalendarSyncResult(
          inserted: (raw?['inserted'] as num?)?.toInt() ?? 0,
          updated: (raw?['updated'] as num?)?.toInt() ?? 0,
          deleted: (raw?['deleted'] as num?)?.toInt() ?? 0,
        );
      } on PlatformException catch (e) {
        throw AppException(
          AppFailure.unknown,
          e.message?.isNotEmpty == true ? e.message! : '同步系统日历失败，请重试',
          e,
        );
      }
    }

    if (updatePrefs) {
      final next = prefs.value.copyWith(
        calendarId: calendarId,
        calendarName: calendarName,
        lastSyncedAt: DateTime.now(),
        lastSyncedHash: bundle.contentHash,
      );
      await _savePrefs(next);
    }
    return result;
  }

  /// 仅清除目标日历中由理堂导入的日程，绝不影响用户的其它日程。
  Future<int> clearSyncedEvents({required int calendarId}) async {
    if (!_effectiveSystemCalendarSupported) {
      throw const AppException(AppFailure.unknown, '当前平台暂不支持清理系统日历');
    }
    final int deleted;
    if (clearChannelOverride != null) {
      deleted = await clearChannelOverride!(calendarId);
    } else {
      try {
        deleted =
            (await _channel.invokeMethod<int>('clearEvents', <String, dynamic>{
              'calendarId': calendarId,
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
    await _savePrefs(
      prefs.value.copyWith(lastSyncedHash: '', clearLastSyncedAt: true),
    );
    return deleted;
  }

  /// 切换数据刷新时的静默自动同步开关。
  Future<void> setAutoSyncEnabled(bool enabled) async {
    await _savePrefs(prefs.value.copyWith(autoSyncEnabled: enabled));
    if (enabled) {
      unawaited(triggerSilentSyncIfEnabled());
    }
  }

  /// 切换绑定的目标日历账户（清空旧哈希以便立即重新增量对齐）。
  Future<void> selectTargetCalendar(DeviceCalendarAccount account) async {
    await _savePrefs(
      prefs.value.copyWith(
        calendarId: account.id,
        calendarName: account.displayName,
        lastSyncedHash: '',
      ),
    );
  }

  @visibleForTesting
  void debugReset() {
    _debounceTimer?.cancel();
    _debounceTimer = null;
    _silentSyncInFlight = null;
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
    systemCalendarSupportedOverride = null;
    silentSyncDebounceOverride = _silentSyncDebounce;
    useMemoryPrefsForTest = false;
    _memoryPrefs.clear();
  }
}
