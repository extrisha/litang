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

  ScheduleCollectionSnapshot makeSnapshot(String title) {
    final bundle = ScheduleExportBundle(
      termId: '2026-2027-1',
      termLabel: '2026-2027 第1学期',
      generatedAt: DateTime(2026, 10, 10, 9, 0),
      courseCount: 1,
      examCount: 0,
      deadlineCount: 0,
      events: <ScheduleExportEvent>[
        ScheduleExportEvent(
          uid: 'litang-course-1@litang.local',
          kind: ExportEventKind.course,
          title: title,
          start: DateTime(2026, 9, 7, 8, 0),
          end: DateTime(2026, 9, 7, 9, 25),
        ),
      ],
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

  test('系统日历静默同步按内容哈希去重，且无权限时不写日历', () async {
    final service = ScheduleExportService.instance;
    service.accountOverride = () async => '20260001';
    service.systemCalendarSupportedOverride = true;
    var permGranted = true;
    var currentTitle = '高等数学';
    var syncCalls = 0;

    service.checkPermissionOverride = () async =>
        (granted: permGranted, permanentlyDenied: false);
    service.collectOverride = ({bool syncIfMissing = false}) async =>
        makeSnapshot(currentTitle);
    service.syncChannelOverride = (bundle, calendarId) async {
      syncCalls++;
      return const CalendarSyncResult(inserted: 1, updated: 0, deleted: 0);
    };

    await service.selectTargetCalendar(
      const DeviceCalendarAccount(
        id: 7,
        displayName: '理堂日程',
        accountName: '理堂',
        accountType: 'LOCAL',
        isLitangLocal: true,
      ),
    );
    await service.setAutoSyncEnabled(true);
    // setAutoSyncEnabled(true) 会立即触发一次静默同步；直接 await 确认完成后再测去重
    await service.triggerSilentSyncIfEnabled();
    expect(syncCalls, 1);

    // 内容哈希未变，再次触发不应调用原生写通道
    await service.triggerSilentSyncIfEnabled();
    expect(syncCalls, 1);

    // 内容变化后，应再次触发增量同步
    currentTitle = '高等数学（调整）';
    await service.triggerSilentSyncIfEnabled();
    expect(syncCalls, 2);

    // 权限撤销后，即使内容变化也不应抛异常或调用写通道
    permGranted = false;
    currentTitle = '高等数学（第三次）';
    await service.triggerSilentSyncIfEnabled();
    expect(syncCalls, 2);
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
    'Host API v10: data.calendar 返回 periods，data.schedule 校验权限并返回脱敏日程',
    () async {
      final service = ScheduleExportService.instance;
      service.collectOverride = ({bool syncIfMissing = false}) async =>
          makeSnapshot('线性代数');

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
      expect((data['summary'] as Map)['courseCount'], 1);
      final events = data['events'] as List;
      expect(events.length, 1);
      expect((events.first as Map)['title'], '线性代数');
      expect((data['periods'] as List).length, JwglSchedule.periodCount);
    },
  );
}
