import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/cache_store.dart';
import 'package:project_usst/data/calendar/schedule_export.dart';
import 'package:project_usst/data/ext/ext_models.dart';
import 'package:project_usst/data/ext/ext_store.dart';
import 'package:project_usst/data/jwc/course_repository.dart';
import 'package:project_usst/data/jwc/jwgl_schedule.dart';
import 'package:project_usst/services/ext/ext_bridge.dart';
import 'package:project_usst/services/ext/ext_host.dart';
import 'package:project_usst/services/schedule_export_service.dart';

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('schedule_export_svc_');
    CacheStore.directoryOverride = () async => tempDir;
    ExtStore.directoryOverride = () async => tempDir;
    ScheduleExportService.instance.debugReset();
  });

  tearDown(() async {
    ScheduleExportService.instance.debugReset();
    await ExtHost.instance.debugReset();
    CacheStore.directoryOverride = null;
    ExtStore.directoryOverride = null;
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  ScheduleCollectionSnapshot makeSnapshot(
    String courseTitle, {
    bool includeDeadline = false,
    String ddlTitle = '第五章作业',
  }) {
    final events = <ScheduleExportEvent>[
      ScheduleExportEvent(
        uid: 'litang-course-1@litang.local',
        kind: ExportEventKind.course,
        title: courseTitle,
        start: DateTime(2026, 9, 7, 8, 0),
        end: DateTime(2026, 9, 7, 9, 25),
        reminderMinutes: const <int>[15],
      ),
      if (includeDeadline)
        ScheduleExportEvent(
          uid: 'litang-ddl-tron-1@litang.local',
          kind: ExportEventKind.deadline,
          title: '[DDL] $ddlTitle',
          start: DateTime(2026, 10, 15, 23, 29),
          end: DateTime(2026, 10, 15, 23, 59),
          reminderMinutes: const <int>[120, 1440],
        ),
    ];
    final bundle = ScheduleExportBundle(
      termId: '2026-2027-1',
      termLabel: '2026-2027 第1学期',
      generatedAt: DateTime(2026, 10, 10, 9, 0),
      courseCount: 1,
      examCount: 0,
      deadlineCount: includeDeadline ? 1 : 0,
      events: events,
    );
    return ScheduleCollectionSnapshot(
      loggedIn: true,
      bundle: bundle,
      term: null,
      enrolled: null,
      exams: const [],
      tronTodos: const [],
      submittedTronTodoIds: const <int>{},
      chaoxingWorks: const [],
    );
  }

  test('系统日历按分组独立静默同步与去重，且无权限时不写日历', () async {
    final service = ScheduleExportService.instance;
    service.accountOverride = () async => '20260001';
    service.systemCalendarSupportedOverride = true;
    var permGranted = true;
    var currentTitle = '高等数学';
    var includeDeadline = true;
    final calls =
        <
          ({
            ScheduleExportGroup group,
            int calendarId,
            bool restoreMissing,
            int count,
          })
        >[];

    service.checkPermissionOverride = () async =>
        (granted: permGranted, permanentlyDenied: false);
    service.collectOverride = ({bool syncIfMissing = false}) async =>
        makeSnapshot(currentTitle, includeDeadline: includeDeadline);
    service.syncChannelOverride =
        ({
          required bundle,
          required group,
          required calendarId,
          required previousSnapshots,
          required restoreMissing,
        }) async {
          calls.add((
            group: group,
            calendarId: calendarId,
            restoreMissing: restoreMissing,
            count: bundle.events.length,
          ));
          return CalendarSyncResult(
            inserted: bundle.events.length,
            updated: 0,
            deleted: 0,
            matchedRecords: <String, ({int? eventId, String syncId})>{
              for (var i = 0; i < bundle.events.length; i++)
                bundle.events[i].uid: (eventId: 100 + i, syncId: 'sync-$i'),
            },
          );
        };

    await service.selectTargetCalendar(
      ScheduleExportGroup.academic,
      const DeviceCalendarAccount(
        id: 7,
        displayName: '课表日历',
        accountName: 'user@gmail.com',
        accountType: 'com.google',
      ),
    );
    await service.selectTargetCalendar(
      ScheduleExportGroup.deadline,
      const DeviceCalendarAccount(
        id: 8,
        displayName: '作业日历',
        accountName: 'user@gmail.com',
        accountType: 'com.google',
      ),
    );

    // 仅开启作业 DDL 自动同步，课表与考试关闭
    await service.setAutoSyncEnabled(ScheduleExportGroup.deadline, true);
    await service.triggerSilentSyncIfEnabled();
    expect(calls.length, 1);
    expect(calls.first.group, ScheduleExportGroup.deadline);
    expect(calls.first.calendarId, 8);
    expect(calls.first.restoreMissing, isFalse);

    // 仅修改课程标题，不触发作业 DDL 或课表的静默同步
    currentTitle = '高等数学（调整）';
    await service.triggerSilentSyncIfEnabled();
    expect(calls.length, 1);

    // 作业全部完成归零时，仍应触发一次空列表同步以清除残留的最后一条 DDL
    includeDeadline = false;
    await service.triggerSilentSyncIfEnabled();
    expect(calls.length, 2);
    expect(calls.last.group, ScheduleExportGroup.deadline);
    expect(calls.last.count, 0);

    // 权限撤销后，即使数据变化也不抛异常或调用写通道
    permGranted = false;
    includeDeadline = true;
    await service.triggerSilentSyncIfEnabled();
    expect(calls.length, 2);
  });

  test('旧版 v1 偏好平滑迁移、清除按分组隔离，且静默同步保留手动删除记录', () async {
    final migrated = ScheduleSyncPrefs.fromJson(<String, dynamic>{
      'calendarId': 12,
      'calendarName': 'Google 主日历',
      'autoSyncEnabled': true,
      'lastSyncedAt': '2026-10-10T09:00:00.000',
      'lastSyncedHash': 'legacy-hash',
    });
    expect(migrated.academic.calendarId, 12);
    expect(migrated.deadline.calendarId, 12);
    expect(migrated.academic.autoSyncEnabled, isTrue);
    expect(migrated.deadline.autoSyncEnabled, isTrue);
    expect(migrated.academic.lastSyncedHash, isEmpty);
    expect(migrated.deadline.lastSyncedHash, isEmpty);

    final service = ScheduleExportService.instance;
    service.useMemoryPrefsForTest = true;
    service.accountOverride = () async => '20260002';
    service.systemCalendarSupportedOverride = true;
    service.checkPermissionOverride = () async =>
        (granted: true, permanentlyDenied: false);

    final cal = const DeviceCalendarAccount(
      id: 12,
      displayName: 'Google 主日历',
      accountName: 'u@gmail.com',
      accountType: 'com.google',
    );
    await service.selectTargetCalendar(ScheduleExportGroup.academic, cal);
    await service.selectTargetCalendar(ScheduleExportGroup.deadline, cal);

    var snap = makeSnapshot('大学物理', includeDeadline: true);
    service.syncChannelOverride =
        ({
          required bundle,
          required group,
          required calendarId,
          required previousSnapshots,
          required restoreMissing,
        }) async {
          if (!restoreMissing &&
              group == ScheduleExportGroup.academic &&
              previousSnapshots.containsKey('litang-course-1@litang.local')) {
            return const CalendarSyncResult(
              inserted: 0,
              updated: 0,
              deleted: 0,
              skippedDeleted: 1,
              skippedDeletedUids: <String>['litang-course-1@litang.local'],
            );
          }
          return CalendarSyncResult(
            inserted: bundle.events.length,
            updated: 0,
            deleted: 0,
            matchedRecords: <String, ({int? eventId, String syncId})>{
              for (final e in bundle.events)
                e.uid: (eventId: e.uid.hashCode & 0x7fff, syncId: 's-${e.uid}'),
            },
          );
        };

    // 手动同步两个分组
    await service.syncToSystemCalendar(
      snap.bundle,
      group: ScheduleExportGroup.academic,
      calendarId: 12,
      calendarName: cal.displayName,
    );
    await service.syncToSystemCalendar(
      snap.bundle,
      group: ScheduleExportGroup.deadline,
      calendarId: 12,
      calendarName: cal.displayName,
    );
    expect(
      service.prefs.value.academic.syncedRecords.containsKey(
        'litang-course-1@litang.local',
      ),
      isTrue,
    );

    // 静默同步若返回 skippedDeletedUids，应保留原有 syncedRecords 以便后续继续尊重删除
    final silentRes = await service.syncToSystemCalendar(
      snap.bundle,
      group: ScheduleExportGroup.academic,
      calendarId: 12,
      calendarName: cal.displayName,
      restoreMissing: false,
    );
    expect(silentRes.skippedDeleted, 1);
    expect(
      service.prefs.value.academic.syncedRecords.containsKey(
        'litang-course-1@litang.local',
      ),
      isTrue,
    );

    // 仅清除课表与考试，作业 DDL 的同步记录不受影响
    ScheduleExportGroup? clearedGroup;
    service.clearChannelOverride =
        ({
          required group,
          required calendarId,
          required knownEventIds,
          required knownSyncIds,
        }) async {
          clearedGroup = group;
          return 1;
        };
    final deleted = await service.clearSyncedEvents(
      group: ScheduleExportGroup.academic,
      calendarId: 12,
    );
    expect(deleted, 1);
    expect(clearedGroup, ScheduleExportGroup.academic);
    expect(service.prefs.value.academic.syncedRecords, isEmpty);
    expect(service.prefs.value.deadline.syncedRecords, isNotEmpty);

    // 显式批量应用提醒仅透传对应分组
    ScheduleExportGroup? appliedGroup;
    service.applyRemindersChannelOverride =
        ({
          required bundle,
          required group,
          required calendarId,
          required knownRecords,
        }) async {
          appliedGroup = group;
          return bundle.events.length;
        };
    final updatedCount = await service.applyRemindersToSystemCalendar(
      snap.bundle,
      group: ScheduleExportGroup.deadline,
    );
    expect(updatedCount, 1);
    expect(appliedGroup, ScheduleExportGroup.deadline);
  });

  test('数据变更防抖后触发 onScheduleUpdated 与 ExtHost.notifyScheduleUpdated', () async {
    final service = ScheduleExportService.instance;
    service.accountOverride = () async => '20260001';
    service.silentSyncDebounceOverride = const Duration(milliseconds: 20);

    final reasons = <String>[];
    final extEvents = <(String, String, Map<String, dynamic>)>[];
    ExtHost.instance.debugEventObserver = (id, event, data) {
      extEvents.add((id, event, data));
    };

    final syncPkg = ExtPackage(
      schemaVersion: kExtSchemaVersion,
      id: 'com.example.sync',
      name: '日历同步',
      version: '1.0.0',
      minHostApi: kExtHostApiVersion,
      description: '',
      permissions: const <ExtPermission>{ExtPermission.dataSchedule},
      uiMode: ExtUiMode.native,
      workerHtml: '<html></html>',
      uiHtml: null,
      rawEnvelopeJson: '{}',
      sha256Fingerprint: 'a' * 64,
    );
    final otherPkg = ExtPackage(
      schemaVersion: kExtSchemaVersion,
      id: 'com.example.other',
      name: '无日程权限插件',
      version: '1.0.0',
      minHostApi: kExtHostApiVersion,
      description: '',
      permissions: const <ExtPermission>{ExtPermission.dataCalendar},
      uiMode: ExtUiMode.native,
      workerHtml: '<html></html>',
      uiHtml: null,
      rawEnvelopeJson: '{}',
      sha256Fingerprint: 'b' * 64,
    );

    ExtHost.instance.records.value = <ExtRecord>[
      ExtRecord(
        package: syncPkg,
        enabled: true,
        installedAt: DateTime(2026, 10, 1),
      ),
      ExtRecord(
        package: otherPkg,
        enabled: true,
        installedAt: DateTime(2026, 10, 1),
      ),
    ];

    service.onScheduleUpdated = (reason) {
      reasons.add(reason);
      ExtHost.instance.notifyScheduleUpdated(reason: reason);
    };
    await service.ensureLoadedAndListen();

    CourseRepository.changes.value++;
    await Future<void>.delayed(const Duration(milliseconds: 60));

    expect(reasons, <String>['courses']);
    expect(extEvents.length, 1);
    expect(extEvents.first.$1, 'com.example.sync');
    expect(extEvents.first.$2, 'schedule.updated');
    expect(extEvents.first.$3['reason'], 'courses');
    expect(
      ExtHost.instance.scheduleSyncRecords().map((r) => r.id).toList(),
      <String>['com.example.sync'],
    );
  });

  test(
    'Host API v10: data.calendar 返回 periods，data.schedule 校验权限并支持分组过滤',
    () async {
      final service = ScheduleExportService.instance;
      service.collectOverride = ({bool syncIfMissing = false}) async =>
          makeSnapshot('线性代数', includeDeadline: true);

      final bridge = ExtBridge();
      final noPermPkg = ExtPackage(
        schemaVersion: kExtSchemaVersion,
        id: 'com.example.noperm',
        name: 'NoPerm',
        version: '1.0.0',
        minHostApi: kExtHostApiVersion,
        description: '',
        permissions: const <ExtPermission>{ExtPermission.dataCalendar},
        workerHtml: '<html></html>',
        uiHtml: null,
        rawEnvelopeJson: '{}',
        sha256Fingerprint: 'c' * 64,
      );
      final permPkg = ExtPackage(
        schemaVersion: kExtSchemaVersion,
        id: 'com.example.withperm',
        name: 'WithPerm',
        version: '1.0.0',
        minHostApi: kExtHostApiVersion,
        description: '',
        permissions: const <ExtPermission>{
          ExtPermission.dataCalendar,
          ExtPermission.dataSchedule,
        },
        workerHtml: '<html></html>',
        uiHtml: null,
        rawEnvelopeJson: '{}',
        sha256Fingerprint: 'd' * 64,
      );

      final calRes = await bridge.handleCall(
        noPermPkg,
        ExtEndpointSource.worker,
        'data.calendar',
        const <String, dynamic>{},
      );
      expect(calRes['ok'], isTrue);
      final periods =
          (calRes['data'] as Map<String, dynamic>)['periods'] as List;
      expect(periods.length, JwglSchedule.periodCount);
      expect((periods.first as Map)['start'], '08:00');

      final deniedRes = await bridge.handleCall(
        noPermPkg,
        ExtEndpointSource.worker,
        'data.schedule',
        const <String, dynamic>{},
      );
      expect(deniedRes['ok'], isFalse);
      expect(deniedRes['code'], 'permission_denied');

      final okRes = await bridge.handleCall(
        permPkg,
        ExtEndpointSource.worker,
        'data.schedule',
        const <String, dynamic>{},
      );
      expect(okRes['ok'], isTrue);
      final data = okRes['data'] as Map<String, dynamic>;
      expect(data.containsKey('studentId'), isFalse);
      final summary = data['summary'] as Map;
      expect(summary['courseCount'], 1);
      expect(summary['deadlineCount'], 1);
      expect(summary['academicHash'], isNotEmpty);
      expect(summary['deadlineHash'], isNotEmpty);
      final events = data['events'] as List;
      expect(events.length, 2);
      expect((events.first as Map)['group'], 'academic');

      final ddlOnlyRes = await bridge.handleCall(
        permPkg,
        ExtEndpointSource.worker,
        'data.schedule',
        const <String, dynamic>{
          'groups': <String>['deadline'],
        },
      );
      expect(ddlOnlyRes['ok'], isTrue);
      final ddlEvents =
          (ddlOnlyRes['data'] as Map<String, dynamic>)['events'] as List;
      expect(ddlEvents.length, 1);
      expect((ddlEvents.first as Map)['group'], 'deadline');
    },
  );

  test('并发触发不同分组静默同步时排队补跑，不跳过后到达分组', () async {
    final service = ScheduleExportService.instance;
    service.accountOverride = () async => '20260002';
    service.systemCalendarSupportedOverride = true;
    var permGranted = false;
    service.checkPermissionOverride = () async =>
        (granted: permGranted, permanentlyDenied: false);

    await service.selectTargetCalendar(
      ScheduleExportGroup.academic,
      const DeviceCalendarAccount(
        id: 11,
        displayName: '课表日历',
        accountName: 'local',
        accountType: 'LOCAL',
      ),
    );
    await service.selectTargetCalendar(
      ScheduleExportGroup.deadline,
      const DeviceCalendarAccount(
        id: 22,
        displayName: '作业日历',
        accountName: 'local',
        accountType: 'LOCAL',
      ),
    );
    await service.setAutoSyncEnabled(ScheduleExportGroup.academic, true);
    await service.setAutoSyncEnabled(ScheduleExportGroup.deadline, true);
    // 等待开关自带的初始静默检查在无权限态快速结束
    await service.triggerSilentSyncIfEnabled();

    permGranted = true;
    service.collectOverride = ({bool syncIfMissing = false}) async =>
        makeSnapshot('高等数学', includeDeadline: true);

    final academicEntered = Completer<void>();
    final academicGate = Completer<void>();
    final syncedGroups = <ScheduleExportGroup>[];
    service.syncChannelOverride =
        ({
          required bundle,
          required group,
          required calendarId,
          required previousSnapshots,
          required restoreMissing,
        }) async {
          syncedGroups.add(group);
          if (group == ScheduleExportGroup.academic) {
            if (!academicEntered.isCompleted) academicEntered.complete();
            await academicGate.future;
          }
          return CalendarSyncResult(
            inserted: bundle.events.length,
            updated: 0,
            deleted: 0,
            matchedRecords: <String, ({int? eventId, String syncId})>{
              for (var i = 0; i < bundle.events.length; i++)
                bundle.events[i].uid: (eventId: 200 + i, syncId: 'sync-$i'),
            },
          );
        };

    final first = service.triggerSilentSyncIfEnabled(
      onlyGroup: ScheduleExportGroup.academic,
    );
    await academicEntered.future;
    // academic 尚在执行中，此时触发 deadline 组静默同步
    final second = service.triggerSilentSyncIfEnabled(
      onlyGroup: ScheduleExportGroup.deadline,
    );
    academicGate.complete();
    await Future.wait<void>(<Future<void>>[first, second]);

    expect(syncedGroups, <ScheduleExportGroup>[
      ScheduleExportGroup.academic,
      ScheduleExportGroup.deadline,
    ]);
  });
}
