import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/app_exception.dart';
import 'package:project_usst/data/cache_store.dart';
import 'package:project_usst/data/desktop_window_prefs.dart';
import 'package:project_usst/data/ext/ext_models.dart';
import 'package:project_usst/data/ext/ext_native_ui_models.dart';
import 'package:project_usst/data/ext/ext_store.dart';
import 'package:project_usst/data/geo/radar_location.dart';
import 'package:project_usst/data/lms/radar_target.dart';
import 'package:project_usst/data/jwc/course_api.dart';
import 'package:project_usst/data/jwc/course_repository.dart';
import 'package:project_usst/data/jwc/school_schedule_store.dart';
import 'package:project_usst/data/models.dart';
import 'package:project_usst/data/notice_source.dart';
import 'package:project_usst/services/ext/ext_bridge.dart';
import 'package:project_usst/services/ext/ext_host.dart';

ExtPackage _makePkg({
  Set<ExtPermission> permissions = const <ExtPermission>{},
  Set<String> allowedHosts = const <String>{},
}) {
  return ExtPackage(
    schemaVersion: kExtSchemaVersion,
    id: 'com.litang.ext.bridge',
    name: 'Bridge Test',
    version: '1.0.0',
    minHostApi: kExtHostApiVersion,
    keyId: 'test',
    description: '',
    permissions: permissions,
    allowedHosts: allowedHosts,
    workerHtml: '<html></html>',
    uiHtml: '<html></html>',
    rawEnvelopeJson: '{}',
    sha256Fingerprint: '0' * 64,
  );
}

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('ext_bridge_test_');
    ExtStore.directoryOverride = () async => tempDir;
  });

  tearDown(() async {
    await ExtHost.instance.debugReset();
    ExtStore.directoryOverride = null;
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  test('未声明权限时拒绝所有受控能力调用', () async {
    final bridge = ExtBridge();
    final pkg = _makePkg(permissions: const <ExtPermission>{});

    for (final call in <(String, Map<String, dynamic>)>[
      ('net.fetch', <String, dynamic>{'url': 'https://api.example.com/a'}),
      ('storage.get', <String, dynamic>{'key': 'k'}),
      ('notify.show', <String, dynamic>{'title': 't', 'body': 'b'}),
      ('location.getCurrent', const <String, dynamic>{}),
      ('scanner.scanQr', const <String, dynamic>{}),
    ]) {
      final res = await bridge.handleCall(
        pkg,
        ExtEndpointSource.ui,
        call.$1,
        call.$2,
      );
      expect(res['ok'], isFalse, reason: '${call.$1} 应该被拦截');
      expect(res['code'], 'permission_denied');
    }
  });

  test('已移除 net.request 专用代理与 host.info.deviceId', () async {
    final bridge = ExtBridge();
    final pkg = _makePkg();
    final netRes = await bridge.handleCall(
      pkg,
      ExtEndpointSource.worker,
      'net.request',
      const <String, dynamic>{'scope': 'tronclass', 'path': '/api/x'},
    );
    expect(netRes['ok'], isFalse);
    expect(netRes['code'], 'unknown_method');

    final infoRes = await bridge.handleCall(
      pkg,
      ExtEndpointSource.worker,
      'host.info',
      const <String, dynamic>{},
    );
    expect(infoRes['ok'], isTrue);
    final data = infoRes['data'] as Map<String, dynamic>;
    expect(data.containsKey('deviceId'), isFalse);
  });

  test('scanner.scanQr 仅限 UI 端调用，worker 端拒绝', () async {
    final bridge = ExtBridge(scanQrOverride: () async => 'qr_data');
    final pkg = _makePkg(
      permissions: const <ExtPermission>{ExtPermission.scanner},
    );

    final fromWorker = await bridge.handleCall(
      pkg,
      ExtEndpointSource.worker,
      'scanner.scanQr',
      const <String, dynamic>{},
    );
    expect(fromWorker['ok'], isFalse);
    expect(fromWorker['code'], 'ui_required');

    final fromUi = await bridge.handleCall(
      pkg,
      ExtEndpointSource.ui,
      'scanner.scanQr',
      const <String, dynamic>{},
    );
    expect(fromUi['ok'], isTrue);
    expect(fromUi['data'], 'qr_data');
  });

  test('宿主桥接实时检查高敏权限（fail-closed），定位允许后可撤销', () async {
    final host = ExtHost.instance;
    final record = await ExtStore.instance.install(
      jsonEncode({
        'schemaVersion': kExtSchemaVersion,
        'minHostApi': kExtHostApiVersion,
        'id': 'demo.bridge',
        'name': '授权测试',
        'version': '1',
        'uiHtml': '<html></html>',
        'permissions': [
          'auth:sso',
          'web:auth',
          'net:fetch',
          'location',
          'data:courseHistory',
        ],
      }),
    );
    host.records.value = [record];
    for (final method in [
      'auth.exchangeSso',
      'web.openAuthFlow',
      'net.fetch',
      'location.getCurrent',
    ]) {
      final result = await host.bridge.handleCall(
        record.package,
        ExtEndpointSource.ui,
        method,
        const <String, dynamic>{},
      );
      expect(result['code'], 'permission_denied');
    }
    // 未提供授权判定回调时高敏权限默认 fail-closed 拒绝
    final failClosedBridge = ExtBridge(
      locationOverride: (_) async => const RadarLocationResult.ok(
        DeviceLocation(latitude: 31.29, longitude: 121.55, accuracy: 10),
      ),
    );
    final closedRes = await failClosedBridge.handleCall(
      record.package,
      ExtEndpointSource.worker,
      'location.getCurrent',
      const <String, dynamic>{'prompt': false},
    );
    expect(closedRes['ok'], isFalse);
    expect(closedRes['code'], 'permission_denied');

    final bridge = ExtBridge(
      isPermissionGrantedOverride: host.isPermissionGranted,
      locationOverride: (_) async => const RadarLocationResult.ok(
        DeviceLocation(latitude: 31.29, longitude: 121.55, accuracy: 10),
      ),
    );
    for (final granted in [true, false]) {
      await host.setHighRiskPermission(
        record.id,
        ExtPermission.location,
        granted,
      );
      final result = await bridge.handleCall(
        record.package,
        ExtEndpointSource.worker,
        'location.getCurrent',
        const <String, dynamic>{'prompt': false},
      );
      expect(result['ok'], granted);
      expect(
        host.isPermissionGranted(record.id, ExtPermission.authSso),
        isFalse,
      );
    }
  });

  test('location.getCurrent 正常返回坐标', () async {
    final bridge = ExtBridge(
      isPermissionGrantedOverride: (_, _) => true,
      locationOverride: (prompt) async => const RadarLocationResult.ok(
        DeviceLocation(latitude: 31.29, longitude: 121.55, accuracy: 10),
      ),
    );
    final pkg = _makePkg(
      permissions: const <ExtPermission>{ExtPermission.location},
    );
    final res = await bridge.handleCall(
      pkg,
      ExtEndpointSource.worker,
      'location.getCurrent',
      const <String, dynamic>{'prompt': false},
    );
    expect(res['ok'], isTrue);
    expect((res['data'] as Map)['latitude'], 31.29);
  });

  test('timer.set / timer.clear 仅限 worker 端且自动裁剪间隔', () async {
    int? setInterval;
    var cleared = false;
    final bridge = ExtBridge(
      timerSetOverride: (id, sec) async => setInterval = sec,
      timerClearOverride: (id) async => cleared = true,
    );
    final pkg = _makePkg();

    final fromUi = await bridge.handleCall(
      pkg,
      ExtEndpointSource.ui,
      'timer.set',
      const <String, dynamic>{'intervalSeconds': 20},
    );
    expect(fromUi['ok'], isFalse);
    expect(fromUi['code'], 'worker_required');

    final clampedLow = await bridge.handleCall(
      pkg,
      ExtEndpointSource.worker,
      'timer.set',
      const <String, dynamic>{'intervalSeconds': 1},
    );
    expect(clampedLow['ok'], isTrue);
    expect(clampedLow['data'], 5);
    expect(setInterval, 5);

    final clearRes = await bridge.handleCall(
      pkg,
      ExtEndpointSource.worker,
      'timer.clear',
      const <String, dynamic>{},
    );
    expect(clearRes['ok'], isTrue);
    expect(cleared, isTrue);
  });

  test('ExtHost.isAllowedPluginUri 放行扩展虚拟源与 about:blank，拦截外链', () {
    final origin = ExtHost.pluginOrigin('com.litang.ext.rollcall');
    expect(ExtHost.isAllowedPluginUri(origin, origin), isTrue);
    expect(ExtHost.isAllowedPluginUri(WebUri('about:blank'), origin), isTrue);
    expect(
      ExtHost.isAllowedPluginUri(WebUri('https://example.com'), origin),
      isFalse,
    );
    expect(ExtHost.isAllowedPluginUri(null, origin), isFalse);
  });

  test('scanner.scanQr 在 Windows 桌面端返回 unsupported_platform', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final bridge = ExtBridge(scanQrOverride: () async => 'qr_data');
    final pkg = _makePkg(
      permissions: const <ExtPermission>{ExtPermission.scanner},
    );
    final res = await bridge.handleCall(
      pkg,
      ExtEndpointSource.ui,
      'scanner.scanQr',
      const <String, dynamic>{},
    );
    expect(res['ok'], isFalse);
    expect(res['code'], 'unsupported_platform');
  });

  test('DesktopWindowPrefs 持久化最小化到托盘偏好', () async {
    CacheStore.directoryOverride = () async => tempDir;
    CacheStore.clearMemory();
    DesktopWindowPrefs.instance.debugReset();
    addTearDown(() {
      CacheStore.directoryOverride = null;
      CacheStore.clearMemory();
      DesktopWindowPrefs.instance.debugReset();
    });

    await DesktopWindowPrefs.instance.ensureLoaded();
    expect(DesktopWindowPrefs.instance.minimizeToTray.value, isFalse);

    await DesktopWindowPrefs.instance.setMinimizeToTray(true);
    expect(DesktopWindowPrefs.instance.minimizeToTray.value, isTrue);

    DesktopWindowPrefs.instance.debugReset();
    CacheStore.clearMemory();
    await DesktopWindowPrefs.instance.ensureLoaded();
    expect(DesktopWindowPrefs.instance.minimizeToTray.value, isTrue);
  });

  test('buildSandboxedHtml 同时注入 CSP 与内联 SDK 并等待桥接就绪', () {
    final pkg = _makePkg();
    final sdk = ExtBridge.buildSdkScript(pkg, ExtEndpointSource.worker);
    final html = ExtBridge.buildSandboxedHtml(
      '<html><head><title>x</title></head><body></body></html>',
      sdkScript: sdk,
    );
    expect(html, contains('http-equiv="Content-Security-Policy"'));
    expect(html, contains('img-src data: blob:;'));
    expect(html, contains('media-src data: blob:;'));
    expect(html, contains("object-src 'none';"));
    expect(html, contains("frame-src 'none';"));
    expect(html, contains("base-uri 'none';"));
    expect(html, contains("form-action 'none';"));
    expect(html, contains('window.LitangBridge'));
    expect(html, contains('waitForFlutterBridge'));
    expect(html, contains('flutterInAppWebViewPlatformReady'));
    expect(html, isNot(contains('registerHook')));
  });

  test('ExtPackage 解析 navSlot 与 allowedHosts 并拒绝非法配置', () {
    final pkg = ExtPackage.fromPayloadMap(
      <String, dynamic>{
        'schemaVersion': kExtSchemaVersion,
        'id': 'com.litang.ext.sample',
        'name': '示例扩展',
        'version': '1.0.0',
        'minHostApi': kExtHostApiVersion,
        'permissions': <String>['net:public', 'data:courses', 'browser:open'],
        'allowedHosts': <String>['Api.Example.Com'],
        'navSlot': <String, dynamic>{
          'slot': 'nav.slot3',
          'label': '示例扩展',
          'icon': 'rate_review',
        },
        'uiHtml': '<html><body>ok</body></html>',
      },
      keyId: 'primary-2026',
      rawEnvelopeJson: '{}',
      sha256Fingerprint: 'a' * 64,
    );
    expect(pkg.allowedHosts, contains('api.example.com'));
    expect(pkg.navSlot?.slot, kExtNavSlot3);
    expect(pkg.navSlot?.label, '示例扩展');
    expect(pkg.navSlot?.icon, 'rate_review');

    expect(
      () => ExtPackage.fromPayloadMap(
        <String, dynamic>{
          'schemaVersion': kExtSchemaVersion,
          'id': 'com.litang.ext.bad',
          'name': 'Bad',
          'version': '1.0.0',
          'allowedHosts': <String>['127.0.0.1'],
          'uiHtml': '<html></html>',
        },
        keyId: 'primary-2026',
        rawEnvelopeJson: '{}',
        sha256Fingerprint: 'a' * 64,
      ),
      throwsA(isA<ExtException>()),
    );

    expect(
      () => ExtPackage.fromPayloadMap(
        <String, dynamic>{
          'schemaVersion': kExtSchemaVersion,
          'id': 'com.litang.ext.badslot',
          'name': 'BadSlot',
          'version': '1.0.0',
          'navSlot': <String, dynamic>{
            'slot': 'nav.slot99',
            'label': 'X',
            'icon': 'rate_review',
          },
          'uiHtml': '<html></html>',
        },
        keyId: 'primary-2026',
        rawEnvelopeJson: '{}',
        sha256Fingerprint: 'a' * 64,
      ),
      throwsA(isA<ExtException>()),
    );
  });

  test('net.publicGet / data.* / browser.open 权限与最小身份披露校验', () async {
    Uri? openedUri;
    var openedExternal = false;
    final bridge = ExtBridge(
      isPermissionGrantedOverride: (_, _) => true,
      hostInfoOverride: () async => <String, dynamic>{
        'apiVersion': kExtHostApiVersion,
        'schemaVersion': kExtSchemaVersion,
        'loggedIn': true,
        'studentId': '20240001',
      },
      publicGetOverride: (uri) async => (status: 200, body: '{"items":[]}'),
      calendarOverride: () async => <String, dynamic>{
        'academicYear': '2026-2027',
        'currentWeek': 3,
      },
      noticesOverride: () async => NoticeFeed(
        fetchedAt: DateTime(2026, 12, 1),
        notices: <Notice>[
          Notice(
            dept: '教务处',
            title: '选课通知',
            kind: '教学',
            scope: 'school',
            publishedAt: DateTime(2026, 12, 1),
          ),
        ],
      ),
      coursesOverride:
          ({
            required syncIfMissing,
            required forceSync,
            required includeHistory,
          }) async => <String, dynamic>{
            'loggedIn': true,
            'studentId': '20240001',
            'enrolled': null,
            'grades': includeHistory
                ? <Map<String, dynamic>>[
                    <String, dynamic>{'name': '高数'},
                  ]
                : const <Object>[],
          },
      openBrowserOverride: (uri, {required title, required external}) async {
        openedUri = uri;
        openedExternal = external;
      },
    );

    final deniedPkg = _makePkg(permissions: const <ExtPermission>{});
    for (final call in <(String, Map<String, dynamic>)>[
      (
        'net.publicGet',
        <String, dynamic>{'url': 'https://api.example.com/feed.json'},
      ),
      ('data.profile', const <String, dynamic>{}),
      ('data.calendar', const <String, dynamic>{}),
      ('data.places', const <String, dynamic>{}),
      ('data.notices', const <String, dynamic>{}),
      ('data.courses', const <String, dynamic>{}),
      ('browser.open', <String, dynamic>{'url': 'https://example.com/form'}),
    ]) {
      final res = await bridge.handleCall(
        deniedPkg,
        ExtEndpointSource.ui,
        call.$1,
        call.$2,
      );
      expect(res['ok'], isFalse, reason: '${call.$1} 应该被拒绝');
      expect(res['code'], 'permission_denied');
    }

    // 未声明 data:profile 时 host.info.studentId 为空串
    final anonInfo = await bridge.handleCall(
      deniedPkg,
      ExtEndpointSource.worker,
      'host.info',
      const <String, dynamic>{},
    );
    expect(anonInfo['ok'], isTrue);
    expect((anonInfo['data'] as Map)['studentId'], '');

    final allowedPkg = ExtPackage(
      schemaVersion: kExtSchemaVersion,
      id: 'com.litang.ext.sample',
      name: '示例扩展',
      version: '1.0.0',
      minHostApi: kExtHostApiVersion,
      keyId: 'test',
      description: '',
      permissions: const <ExtPermission>{
        ExtPermission.netPublic,
        ExtPermission.dataProfile,
        ExtPermission.dataCalendar,
        ExtPermission.dataPlaces,
        ExtPermission.dataNotices,
        ExtPermission.dataCourses,
        ExtPermission.browserOpen,
      },
      allowedHosts: const <String>{'api.example.com'},
      uiHtml: '<html></html>',
      workerHtml: null,
      rawEnvelopeJson: '{}',
      sha256Fingerprint: '0' * 64,
    );

    final okGet = await bridge.handleCall(
      allowedPkg,
      ExtEndpointSource.ui,
      'net.publicGet',
      const <String, dynamic>{'url': 'https://api.example.com/feed.json'},
    );
    expect(okGet['ok'], isTrue);

    final badHost = await bridge.handleCall(
      allowedPkg,
      ExtEndpointSource.ui,
      'net.publicGet',
      const <String, dynamic>{'url': 'https://evil.example.com/feed.json'},
    );
    expect(badHost['ok'], isFalse);
    expect(badHost['code'], 'host_denied');

    final okProfile = await bridge.handleCall(
      allowedPkg,
      ExtEndpointSource.ui,
      'data.profile',
      const <String, dynamic>{},
    );
    expect(okProfile['ok'], isTrue);
    expect((okProfile['data'] as Map)['studentId'], '20240001');

    final okCal = await bridge.handleCall(
      allowedPkg,
      ExtEndpointSource.ui,
      'data.calendar',
      const <String, dynamic>{},
    );
    expect(okCal['ok'], isTrue);
    expect((okCal['data'] as Map)['currentWeek'], 3);

    final okPlaces = await bridge.handleCall(
      allowedPkg,
      ExtEndpointSource.ui,
      'data.places',
      const <String, dynamic>{'query': '教学楼', 'limit': 10},
    );
    expect(okPlaces['ok'], isTrue);
    expect(((okPlaces['data'] as Map)['items'] as List), isNotEmpty);

    final okNotices = await bridge.handleCall(
      allowedPkg,
      ExtEndpointSource.ui,
      'data.notices',
      const <String, dynamic>{'query': '选课', 'limit': 5},
    );
    expect(okNotices['ok'], isTrue);
    expect((okNotices['data'] as Map)['total'], 1);

    final okCourses = await bridge.handleCall(
      allowedPkg,
      ExtEndpointSource.ui,
      'data.courses',
      const <String, dynamic>{'syncIfMissing': true},
    );
    expect(okCourses['ok'], isTrue);
    expect((okCourses['data'] as Map)['studentId'], '20240001');
    expect((okCourses['data'] as Map)['grades'], isEmpty);

    // 缺少 data:courseHistory 权限时 includeHistory: true 被拦截
    final deniedHistory = await bridge.handleCall(
      allowedPkg,
      ExtEndpointSource.ui,
      'data.courses',
      const <String, dynamic>{'includeHistory': true},
    );
    expect(deniedHistory['ok'], isFalse);
    expect(deniedHistory['code'], 'permission_denied');

    final historyPkg = ExtPackage(
      schemaVersion: kExtSchemaVersion,
      id: 'com.litang.ext.hist',
      name: '历史扩展',
      version: '1.0.0',
      minHostApi: kExtHostApiVersion,
      keyId: 'test',
      description: '',
      permissions: const <ExtPermission>{
        ExtPermission.dataCourses,
        ExtPermission.dataCourseHistory,
      },
      uiHtml: '<html></html>',
      workerHtml: null,
      rawEnvelopeJson: '{}',
      sha256Fingerprint: '0' * 64,
    );
    final okHistory = await bridge.handleCall(
      historyPkg,
      ExtEndpointSource.ui,
      'data.courses',
      const <String, dynamic>{'includeHistory': true},
    );
    expect(okHistory['ok'], isTrue);
    expect((okHistory['data'] as Map)['studentId'], '');
    expect(((okHistory['data'] as Map)['grades'] as List), hasLength(1));

    final workerOpen = await bridge.handleCall(
      allowedPkg,
      ExtEndpointSource.worker,
      'browser.open',
      const <String, dynamic>{'url': 'https://my.feishu.cn/form'},
    );
    expect(workerOpen['ok'], isFalse);
    expect(workerOpen['code'], 'ui_required');

    final uiOpen = await bridge.handleCall(
      allowedPkg,
      ExtEndpointSource.ui,
      'browser.open',
      const <String, dynamic>{
        'url': 'https://my.feishu.cn/form',
        'external': true,
      },
    );
    expect(uiOpen['ok'], isTrue);
    expect(openedUri.toString(), 'https://my.feishu.cn/form');
    expect(openedExternal, isTrue);
  });

  test('Host API v3 ui.* 方法鉴权、大小限制、槽位校验与前台交互守卫', () async {
    String? renderedSlot;
    ExtNativePageSpec? renderedPage;
    String? openedDetailTitle;
    String? openedSheetTitle;
    var detailClosed = false;
    var sheetClosed = false;
    var nativeActive = false;
    final toasts = <String>[];
    Uri? browserUri;

    final bridge = ExtBridge(
      uiRenderOverride: (id, slot, page) async {
        renderedSlot = slot;
        renderedPage = page;
      },
      uiOpenDetailOverride: (id, detail) async {
        openedDetailTitle = detail.title;
      },
      uiCloseDetailOverride: (id) async => detailClosed = true,
      uiOpenSheetOverride: (id, sheet) async {
        openedSheetTitle = sheet.title;
      },
      uiCloseSheetOverride: (id) async => sheetClosed = true,
      isNativeUiActiveOverride: (_) => nativeActive,
      toastForPluginOverride: (_, msg) => toasts.add(msg),
      openBrowserForPluginOverride:
          (_, uri, {required title, required external}) async {
            browserUri = uri;
          },
    );

    final webPkg = _makePkg();
    final notNative = await bridge.handleCall(
      webPkg,
      ExtEndpointSource.worker,
      'ui.render',
      <String, dynamic>{
        'page': <String, dynamic>{'title': 'x', 'blocks': const <Object>[]},
      },
    );
    expect(notNative['ok'], isFalse);
    expect(notNative['code'], 'native_ui_required');

    final nativePkg = ExtPackage(
      schemaVersion: kExtSchemaVersion,
      id: 'com.litang.ext.native',
      name: 'Native',
      version: '2.0.0',
      minHostApi: kExtHostApiVersion,
      keyId: 'test',
      description: '',
      permissions: const <ExtPermission>{ExtPermission.browserOpen},
      uiMode: ExtUiMode.native,
      cardSlots: const <String>{kExtCardSlotLifeBottom},
      workerHtml: '<html></html>',
      uiHtml: null,
      rawEnvelopeJson: '{}',
      sha256Fingerprint: '1' * 64,
    );

    final fromUi = await bridge.handleCall(
      nativePkg,
      ExtEndpointSource.ui,
      'ui.render',
      <String, dynamic>{
        'page': <String, dynamic>{'title': 'x', 'blocks': const <Object>[]},
      },
    );
    expect(fromUi['ok'], isFalse);
    expect(fromUi['code'], 'worker_required');

    final badSlot = await bridge.handleCall(
      nativePkg,
      ExtEndpointSource.worker,
      'ui.render',
      <String, dynamic>{
        'slot': kExtCardSlotProfile,
        'page': <String, dynamic>{'title': 'x', 'blocks': const <Object>[]},
      },
    );
    expect(badSlot['ok'], isFalse);
    expect(badSlot['code'], 'slot_denied');

    final okRender = await bridge.handleCall(
      nativePkg,
      ExtEndpointSource.worker,
      'ui.render',
      <String, dynamic>{
        'slot': kExtCardSlotLifeBottom,
        'page': <String, dynamic>{
          'title': '卡片标题',
          'blocks': <Map<String, dynamic>>[
            <String, dynamic>{'type': 'status_card', 'title': '运行正常'},
          ],
        },
      },
    );
    expect(okRender['ok'], isTrue);
    expect(renderedSlot, kExtCardSlotLifeBottom);
    expect(renderedPage?.title, '卡片标题');
    expect(renderedPage?.blocks, hasLength(1));

    final hugeRes = await bridge.handleCall(
      nativePkg,
      ExtEndpointSource.worker,
      'ui.render',
      <String, dynamic>{
        'page': <String, dynamic>{
          'title': 'x' * (kExtNativeMaxPayloadBytes + 100),
          'blocks': const <Object>[],
        },
      },
    );
    expect(hugeRes['ok'], isFalse);
    expect(hugeRes['code'], 'payload_too_large');

    expect(
      (await bridge.handleCall(
        nativePkg,
        ExtEndpointSource.worker,
        'ui.openDetail',
        <String, dynamic>{
          'detail': <String, dynamic>{
            'title': '详情页',
            'blocks': const <Object>[],
          },
        },
      ))['ok'],
      isTrue,
    );
    expect(openedDetailTitle, '详情页');

    expect(
      (await bridge.handleCall(
        nativePkg,
        ExtEndpointSource.worker,
        'ui.closeDetail',
        const <String, dynamic>{},
      ))['ok'],
      isTrue,
    );
    expect(detailClosed, isTrue);

    expect(
      (await bridge.handleCall(
        nativePkg,
        ExtEndpointSource.worker,
        'ui.openSheet',
        <String, dynamic>{
          'sheet': <String, dynamic>{'title': '浮层', 'blocks': const <Object>[]},
        },
      ))['ok'],
      isTrue,
    );
    expect(openedSheetTitle, '浮层');

    expect(
      (await bridge.handleCall(
        nativePkg,
        ExtEndpointSource.worker,
        'ui.closeSheet',
        const <String, dynamic>{},
      ))['ok'],
      isTrue,
    );
    expect(sheetClosed, isTrue);

    // 后台不可见时禁止 browser.open，且静默忽略 toast.show
    nativeActive = false;
    final inactiveOpen = await bridge.handleCall(
      nativePkg,
      ExtEndpointSource.worker,
      'browser.open',
      const <String, dynamic>{'url': 'https://my.feishu.cn/form'},
    );
    expect(inactiveOpen['ok'], isFalse);
    expect(inactiveOpen['code'], 'ui_inactive');

    await bridge.handleCall(
      nativePkg,
      ExtEndpointSource.worker,
      'toast.show',
      const <String, dynamic>{'message': '后台忽略'},
    );
    expect(toasts, isEmpty);

    // 前台可见时允许 worker 调用 browser.open 与 toast.show
    nativeActive = true;
    final activeOpen = await bridge.handleCall(
      nativePkg,
      ExtEndpointSource.worker,
      'browser.open',
      const <String, dynamic>{'url': 'https://my.feishu.cn/form'},
    );
    expect(activeOpen['ok'], isTrue);
    expect(browserUri.toString(), 'https://my.feishu.cn/form');

    await bridge.handleCall(
      nativePkg,
      ExtEndpointSource.worker,
      'toast.show',
      const <String, dynamic>{'message': '前台提示'},
    );
    expect(toasts, <String>['前台提示']);
  });

  test('ui.openMain 仅限原生扩展 Worker 调用', () async {
    String? openedPluginId;
    final bridge = ExtBridge(
      uiOpenMainOverride: (id) async => openedPluginId = id,
    );
    final webPkg = _makePkg();
    final nativePkg = ExtPackage(
      schemaVersion: kExtSchemaVersion,
      id: 'com.litang.ext.native',
      name: 'Native',
      version: '2.2.0',
      minHostApi: kExtHostApiVersion,
      keyId: 'test',
      description: '',
      permissions: const <ExtPermission>{},
      uiMode: ExtUiMode.native,
      cardSlots: const <String>{kExtCardSlotProfile},
      workerHtml: '<html></html>',
      uiHtml: null,
      rawEnvelopeJson: '{}',
      sha256Fingerprint: '1' * 64,
    );

    expect(
      (await bridge.handleCall(
        webPkg,
        ExtEndpointSource.worker,
        'ui.openMain',
        const <String, dynamic>{},
      ))['code'],
      'native_ui_required',
    );
    expect(
      (await bridge.handleCall(
        nativePkg,
        ExtEndpointSource.ui,
        'ui.openMain',
        const <String, dynamic>{},
      ))['code'],
      'worker_required',
    );
    final ok = await bridge.handleCall(
      nativePkg,
      ExtEndpointSource.worker,
      'ui.openMain',
      const <String, dynamic>{},
    );
    expect(ok['ok'], isTrue);
    expect(openedPluginId, 'com.litang.ext.native');
  });

  test('ExtBridge.handleCall 清洗底层异常并对齐错误码与中文文案', () async {
    final pkg = _makePkg(
      permissions: const <ExtPermission>{
        ExtPermission.netFetch,
        ExtPermission.netPublic,
      },
      allowedHosts: const <String>{'example.com'},
    );

    final authBridge = ExtBridge(
      isPermissionGrantedOverride: (_, _) => true,
      netFetchOverride: (method, uri, headers, body, followRedirects) async {
        throw const AppException(AppFailure.auth, '登录已失效，请重新登录后重试');
      },
    );
    final authRes = await authBridge.handleCall(
      pkg,
      ExtEndpointSource.worker,
      'net.fetch',
      const <String, dynamic>{'url': 'https://example.com/api/x'},
    );
    expect(authRes['ok'], isFalse);
    expect(authRes['code'], 'auth_required');
    expect(authRes['error'], '登录已失效，请重新登录后重试');

    final timeoutBridge = ExtBridge(
      publicGetOverride: (uri) async {
        throw DioException.connectionTimeout(
          timeout: const Duration(seconds: 5),
          requestOptions: RequestOptions(path: uri.toString()),
        );
      },
    );
    final timeoutRes = await timeoutBridge.handleCall(
      ExtPackage(
        schemaVersion: kExtSchemaVersion,
        id: 'com.litang.ext.pub',
        name: 'Pub',
        version: '1.0.0',
        minHostApi: kExtHostApiVersion,
        keyId: 'test',
        description: '',
        permissions: const <ExtPermission>{ExtPermission.netPublic},
        allowedHosts: const <String>{'example.com'},
        workerHtml: '<html></html>',
        uiHtml: null,
        rawEnvelopeJson: '{}',
        sha256Fingerprint: '1' * 64,
      ),
      ExtEndpointSource.worker,
      'net.publicGet',
      const <String, dynamic>{'url': 'https://example.com/a.json'},
    );
    expect(timeoutRes['ok'], isFalse);
    expect(timeoutRes['code'], 'network_error');
    expect(timeoutRes['error'], '请求超时，请检查网络后重试');

    final parseBridge = ExtBridge(
      isPermissionGrantedOverride: (_, _) => true,
      netFetchOverride: (method, uri, headers, body, followRedirects) async {
        throw const FormatException('Unexpected character');
      },
    );
    final parseRes = await parseBridge.handleCall(
      pkg,
      ExtEndpointSource.worker,
      'net.fetch',
      const <String, dynamic>{'url': 'https://example.com/api/x'},
    );
    expect(parseRes['ok'], isFalse);
    expect(parseRes['code'], 'parse_error');
    expect(parseRes['error'], '返回数据格式异常，请稍后重试');

    final unknownBridge = ExtBridge(
      isPermissionGrantedOverride: (_, _) => true,
      netFetchOverride: (method, uri, headers, body, followRedirects) async {
        throw StateError('secret_stack_hint');
      },
    );
    final unknownRes = await unknownBridge.handleCall(
      pkg,
      ExtEndpointSource.worker,
      'net.fetch',
      const <String, dynamic>{'url': 'https://example.com/api/x'},
    );
    expect(unknownRes['ok'], isFalse);
    expect(unknownRes['code'], 'internal_error');
    expect(unknownRes['error'], '操作失败，请稍后重试');
    expect(unknownRes['error'].toString(), isNot(contains('StateError')));
    expect(
      unknownRes['error'].toString(),
      isNot(contains('secret_stack_hint')),
    );
  });

  test('Host API v4 net.fetch / auth.exchangeSso / web.openAuthFlow / ui.openWebPage 校验与分发', () async {
    final pkg = ExtPackage.fromPayloadMap(
      <String, dynamic>{
        'schemaVersion': kExtSchemaVersion,
        'id': 'com.litang.ext.v4bridge',
        'name': 'v8桥接测试',
        'version': '1.0.0',
        'minHostApi': kExtHostApiVersion,
        'uiMode': 'native',
        'permissions': <String>['net:fetch', 'auth:sso', 'web:auth', 'storage'],
        'allowedHosts': <String>['api.example.com'],
        'workerHtml': '<html><body>worker</body></html>',
        'uiHtml': '<html><body>ui</body></html>',
      },
      keyId: 'primary-2026',
      rawEnvelopeJson: '{}',
      sha256Fingerprint: 'c' * 64,
    );

    var nativeActive = false;
    String? openedWebTitle;
    final bridge = ExtBridge(
      isPermissionGrantedOverride: (_, _) => true,
      isNativeUiActiveOverride: (_) => nativeActive,
      netFetchOverride: (method, uri, headers, body, followRedirects) async {
        expect(method, 'POST');
        expect(uri.toString(), 'https://api.example.com/v1/test');
        expect(headers.containsKey('host'), isFalse);
        expect(headers['X-Custom'], '1');
        expect(followRedirects, isFalse);
        return (
          status: 302,
          headers: <String, List<String>>{
            'location': <String>['https://api.example.com/next'],
          },
          body: '{"ok":true}',
        );
      },
      ssoExchangeOverride: (authorizeUri, callbackPrefix, allowedHosts) async {
        expect(authorizeUri.host, 'ids6.usst.edu.cn');
        expect(callbackPrefix, 'https://api.example.com/cb');
        return (
          matched: true,
          callbackUrl: 'https://api.example.com/cb?code=xyz',
          needsWebAuth: false,
          reason: null,
        );
      },
      webAuthForPluginOverride:
          (
            id,
            uri, {
            required callbackPrefix,
            required allowedHosts,
            required title,
          }) async {
            expect(id, pkg.id);
            expect(title, '授权登录');
            return 'https://api.example.com/cb?code=web123';
          },
      uiOpenWebPageOverride: (id, title) async {
        openedWebTitle = '$id:$title';
      },
    );

    // 1. net.fetch 拦截未声明域名
    final deniedFetch = await bridge.handleCall(
      pkg,
      ExtEndpointSource.worker,
      'net.fetch',
      const <String, dynamic>{'url': 'https://evil.example.com/a'},
    );
    expect(deniedFetch['ok'], isFalse);
    expect(deniedFetch['code'], 'host_denied');

    // 2. net.fetch 放行声明域名并透传 header / followRedirects
    final okFetch = await bridge.handleCall(
      pkg,
      ExtEndpointSource.worker,
      'net.fetch',
      const <String, dynamic>{
        'url': 'https://api.example.com/v1/test',
        'method': 'POST',
        'headers': <String, String>{'Host': 'spoof', 'X-Custom': '1'},
        'followRedirects': false,
        'body': <String, String>{'a': 'b'},
      },
    );
    expect(okFetch['ok'], isTrue);
    expect(okFetch['data']['status'], 302);
    expect(okFetch['data']['headers']['location'], <String>[
      'https://api.example.com/next',
    ]);

    // 3. auth.exchangeSso 放行 usst.edu.cn + allowedHosts 回调
    final ssoRes = await bridge.handleCall(
      pkg,
      ExtEndpointSource.worker,
      'auth.exchangeSso',
      const <String, dynamic>{
        'authorizeUrl':
            'https://ids6.usst.edu.cn/authserver/oauth2.0/authorize',
        'callbackPrefix': 'https://api.example.com/cb',
      },
    );
    expect(ssoRes['ok'], isTrue);
    expect(ssoRes['data']['matched'], isTrue);
    expect(
      ssoRes['data']['callbackUrl'],
      'https://api.example.com/cb?code=xyz',
    );

    // 4. web.openAuthFlow 仅在可见时放行
    final inactiveAuth = await bridge.handleCall(
      pkg,
      ExtEndpointSource.worker,
      'web.openAuthFlow',
      const <String, dynamic>{
        'url': 'https://ids6.usst.edu.cn/authserver/login',
        'callbackPrefix': 'https://api.example.com/cb',
      },
    );
    expect(inactiveAuth['ok'], isFalse);
    expect(inactiveAuth['code'], 'ui_inactive');

    nativeActive = true;
    final activeAuth = await bridge.handleCall(
      pkg,
      ExtEndpointSource.worker,
      'web.openAuthFlow',
      const <String, dynamic>{
        'url': 'https://ids6.usst.edu.cn/authserver/login',
        'callbackPrefix': 'https://api.example.com/cb',
        'title': '授权登录',
      },
    );
    expect(activeAuth['ok'], isTrue);
    expect(
      activeAuth['data']['callbackUrl'],
      'https://api.example.com/cb?code=web123',
    );

    // 5. ui.openWebPage 打开内嵌网页二级页
    final webOpen = await bridge.handleCall(
      pkg,
      ExtEndpointSource.worker,
      'ui.openWebPage',
      const <String, dynamic>{'title': '平面图'},
    );
    expect(webOpen['ok'], isTrue);
    expect(openedWebTitle, '${pkg.id}:平面图');
  });

  test('clearNativeSheet / clearNativeDetail 仅在用户关闭时派发 ui.unmount', () async {
    final events = <(String, String, Map<String, dynamic>)>[];
    ExtHost.instance.debugEventObserver = (pluginId, event, data) {
      events.add((pluginId, event, data));
    };

    const pluginId = 'com.litang.ext.unmount';
    final pkg = ExtPackage.fromPayloadMap(
      <String, dynamic>{
        'schemaVersion': kExtSchemaVersion,
        'id': pluginId,
        'name': '关闭事件测试',
        'version': '1.0.0',
        'minHostApi': kExtHostApiVersion,
        'uiMode': 'native',
        'workerHtml': '<html></html>',
      },
      keyId: 'test',
      rawEnvelopeJson: '{}',
      sha256Fingerprint: '0' * 64,
    );

    await ExtHost.instance.bridge.handleCall(
      pkg,
      ExtEndpointSource.worker,
      'ui.openSheet',
      const <String, dynamic>{
        'sheet': <String, dynamic>{
          'id': 's1',
          'title': '浮层',
          'blocks': <Object>[],
        },
      },
    );
    ExtHost.instance.clearNativeSheet(pluginId, notifyWorker: true);

    await ExtHost.instance.bridge.handleCall(
      pkg,
      ExtEndpointSource.worker,
      'ui.openDetail',
      const <String, dynamic>{
        'detail': <String, dynamic>{
          'id': 'd1',
          'title': '详情',
          'blocks': <Object>[],
        },
      },
    );
    ExtHost.instance.clearNativeDetail(pluginId, notifyWorker: true);

    expect(
      events.where((e) => e.$2 == 'ui.unmount').map((e) => e.$3['slot']),
      equals(<Object?>['sheet', 'detail']),
    );

    // Worker 主动 ui.closeSheet 后，组件 dispose 再调 clearNativeSheet(notifyWorker: true) 不重复通知
    events.clear();
    await ExtHost.instance.bridge.handleCall(
      pkg,
      ExtEndpointSource.worker,
      'ui.openSheet',
      const <String, dynamic>{
        'sheet': <String, dynamic>{
          'id': 's2',
          'title': '浮层2',
          'blocks': <Object>[],
        },
      },
    );
    await ExtHost.instance.bridge.handleCall(
      pkg,
      ExtEndpointSource.worker,
      'ui.closeSheet',
      const <String, dynamic>{},
    );
    ExtHost.instance.clearNativeSheet(pluginId, notifyWorker: true);
    expect(events.where((e) => e.$2 == 'ui.unmount'), isEmpty);
  });

  test('net.fetch 与 net.publicGet 逐跳校验重定向白名单并剥离跨域敏感头', () async {
    final requests = <RequestOptions>[];
    final dio = Dio()
      ..httpClientAdapter = _RedirectAdapter((req) async {
        requests.add(req);
        final path = req.uri.path;
        if (path == '/hop-to-allowed') {
          return ResponseBody.fromString(
            '',
            302,
            headers: const <String, List<String>>{
              'location': <String>['https://cdn.example.com/final'],
            },
          );
        }
        if (path == '/hop-to-evil') {
          return ResponseBody.fromString(
            '',
            302,
            headers: const <String, List<String>>{
              'location': <String>['https://evil.example.com/steal'],
            },
          );
        }
        if (path == '/hop-to-http') {
          return ResponseBody.fromString(
            '',
            302,
            headers: const <String, List<String>>{
              'location': <String>['http://cdn.example.com/downgrade'],
            },
          );
        }
        if (path.startsWith('/loop/')) {
          final step = int.parse(path.split('/').last);
          return ResponseBody.fromString(
            '',
            302,
            headers: <String, List<String>>{
              'location': <String>['/loop/${step + 1}'],
            },
          );
        }
        return ResponseBody.fromString('ok:$path', 200);
      });

    final bridge = ExtBridge(
      isPermissionGrantedOverride: (_, _) => true,
      httpClient: dio,
    );
    final pkg = _makePkg(
      permissions: const <ExtPermission>{
        ExtPermission.netFetch,
        ExtPermission.netPublic,
      },
      allowedHosts: const <String>{'api.example.com', 'cdn.example.com'},
    );

    // 1. 跨白名单域重定向放行，并剥离 Authorization / Cookie
    final crossOk = await bridge.handleCall(
      pkg,
      ExtEndpointSource.worker,
      'net.fetch',
      const <String, dynamic>{
        'url': 'https://api.example.com/hop-to-allowed',
        'method': 'POST',
        'headers': <String, String>{
          'Authorization': 'Bearer secret',
          'Cookie': 'sid=1',
          'X-Trace': 'keep',
        },
        'body': <String, String>{'a': '1'},
      },
    );
    expect(crossOk['ok'], isTrue);
    expect(crossOk['data']['status'], 200);
    expect(crossOk['data']['body'], 'ok:/final');
    expect(requests.length, 2);
    expect(requests[1].method, 'GET');
    expect(requests[1].headers.containsKey('Authorization'), isFalse);
    expect(requests[1].headers.containsKey('Cookie'), isFalse);
    expect(requests[1].headers['X-Trace'], 'keep');

    // 2. 重定向到未声明域名拦截
    final evilRes = await bridge.handleCall(
      pkg,
      ExtEndpointSource.worker,
      'net.fetch',
      const <String, dynamic>{'url': 'https://api.example.com/hop-to-evil'},
    );
    expect(evilRes['ok'], isFalse);
    expect(evilRes['code'], 'host_denied');

    // 3. net.publicGet 重定向降级到 http:// 拦截
    final httpRes = await bridge.handleCall(
      pkg,
      ExtEndpointSource.worker,
      'net.publicGet',
      const <String, dynamic>{'url': 'https://api.example.com/hop-to-http'},
    );
    expect(httpRes['ok'], isFalse);
    expect(httpRes['code'], 'invalid_url');

    // 4. 超过 5 次重定向拦截
    final loopRes = await bridge.handleCall(
      pkg,
      ExtEndpointSource.worker,
      'net.fetch',
      const <String, dynamic>{'url': 'https://api.example.com/loop/0'},
    );
    expect(loopRes['ok'], isFalse);
    expect(loopRes['code'], 'too_many_redirects');
  });

  test('storage 对敏感键强制加密落盘（绝不写入明文 kv.json）且 exchangeSso 返回 reason', () async {
    final storeDir = Directory.systemTemp.createTempSync('ext_bridge_sec_');
    addTearDown(() async {
      ExtStore.directoryOverride = null;
      ExtStore.secureStorageOverride = null;
      if (storeDir.existsSync()) storeDir.deleteSync(recursive: true);
    });
    final secureMem = <String, String>{};
    ExtStore.directoryOverride = () async => storeDir;
    ExtStore.secureStorageOverride = secureMem;

    final bridge = ExtBridge(
      isPermissionGrantedOverride: (_, _) => true,
      ssoExchangeOverride: (authUri, prefix, hosts) async => (
        matched: false,
        callbackUrl: null,
        needsWebAuth: true,
        reason: 'captcha_required',
      ),
    );
    final pkg = _makePkg(
      permissions: const <ExtPermission>{
        ExtPermission.storage,
        ExtPermission.authSso,
      },
      allowedHosts: const <String>{'api.example.com'},
    );

    for (final k in <String>['tc_session_v1', 'user_cookie', 'access_token']) {
      final setRes = await bridge.handleCall(
        pkg,
        ExtEndpointSource.worker,
        'storage.set',
        <String, dynamic>{
          'key': k,
          'value': <String, String>{'secret': 'abc'},
          'accountScoped': true,
        },
      );
      expect(setRes['ok'], isTrue);
    }

    final plainFile = File('${storeDir.path}/kv/${pkg.id}.json');
    expect(plainFile.existsSync(), isFalse);
    expect(secureMem.values.join(), contains('tc_session_v1'));
    expect(secureMem.values.join(), contains('user_cookie'));
    expect(secureMem.values.join(), contains('access_token'));

    final ssoRes = await bridge.handleCall(
      pkg,
      ExtEndpointSource.worker,
      'auth.exchangeSso',
      const <String, dynamic>{
        'authorizeUrl': 'https://ids6.usst.edu.cn/authserver/login',
        'callbackPrefix': 'https://api.example.com/cb',
      },
    );
    expect(ssoRes['ok'], isTrue);
    expect((ssoRes['data'] as Map)['reason'], 'captcha_required');
  });

  test('net.fetch 对 GET 首跳保留重试，对 PUT 与重定向后续跳设置 skipRetry', () async {
    final recorded = <({String method, String path, bool skipRetry})>[];
    final dio = Dio()
      ..httpClientAdapter = _RedirectAdapter((req) async {
        recorded.add((
          method: req.method,
          path: req.uri.path,
          skipRetry: req.extra['skipRetry'] == true,
        ));
        if (req.uri.path == '/redir') {
          return ResponseBody.fromString(
            '',
            302,
            headers: const <String, List<String>>{
              'location': <String>['https://api.example.com/final'],
            },
          );
        }
        return ResponseBody.fromString('ok', 200);
      });
    final bridge = ExtBridge(
      isPermissionGrantedOverride: (_, _) => true,
      httpClient: dio,
    );
    final pkg = _makePkg(
      permissions: const <ExtPermission>{ExtPermission.netFetch},
      allowedHosts: const <String>{'api.example.com'},
    );

    await bridge.handleCall(
      pkg,
      ExtEndpointSource.worker,
      'net.fetch',
      const <String, dynamic>{
        'url': 'https://api.example.com/get-no-redir',
        'method': 'GET',
        'followRedirects': false,
      },
    );
    await bridge.handleCall(
      pkg,
      ExtEndpointSource.worker,
      'net.fetch',
      const <String, dynamic>{
        'url': 'https://api.example.com/put-no-redir',
        'method': 'PUT',
        'followRedirects': false,
        'body': '{}',
      },
    );
    await bridge.handleCall(
      pkg,
      ExtEndpointSource.worker,
      'net.fetch',
      const <String, dynamic>{
        'url': 'https://api.example.com/redir',
        'method': 'GET',
        'followRedirects': true,
      },
    );

    expect(recorded, <({String method, String path, bool skipRetry})>[
      (method: 'GET', path: '/get-no-redir', skipRetry: false),
      (method: 'PUT', path: '/put-no-redir', skipRetry: true),
      (method: 'GET', path: '/redir', skipRetry: false),
      (method: 'GET', path: '/final', skipRetry: true),
    ]);
  });
  test('data.courses 补充排课字段并保留既有课程字段', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const secureChannel = MethodChannel(
      'plugins.it_nomads.com/flutter_secure_storage',
    );
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    // 本地账号按会话 JSON 返回，缓存读写均通过仓库的默认账号解析路径。
    messenger.setMockMethodCallHandler(secureChannel, (call) async {
      return call.method == 'read'
          ? '{"username":"ext_bridge_course_test"}'
          : null;
    });
    CacheStore.directoryOverride = () async => tempDir;
    CacheStore.clearMemory();
    SchoolScheduleRepository.instance.resetForTesting();
    addTearDown(() {
      messenger.setMockMethodCallHandler(secureChannel, null);
      CacheStore.directoryOverride = null;
      CacheStore.clearMemory();
      SchoolScheduleRepository.instance.resetForTesting();
    });

    await CourseRepository.save(
      CourseSnapshot(
        termLabel: '2026-2027 第一学期',
        xnm: '2026',
        xqm: '3',
        updatedAt: DateTime(2026, 12, 8),
        courses: const <Course>[
          Course(
            name: '高等数学',
            teacher: ' 张老师 ',
            courseCode: 'MATH101',
            courseKind: '必修',
            credit: 4.5,
            room: ' 综合楼 101 ',
            day: 6,
            start: 9,
            span: 3,
            weeks: <int>[1, 3, 5],
            weeksText: ' 1-5周(单) ',
          ),
          Course(name: '体育', day: 0, start: 0, span: 1, room: '   '),
          Course(
            name: '实验',
            day: 2,
            start: 4,
            span: 2,
            room: '',
            weeks: <int>[],
            weeksText: '   ',
          ),
        ],
      ),
    );

    // 提前确认默认账号能读到缓存，避免桥接返回空课表时才触发类型转换错误。
    final cached = await CourseRepository.loadCache();
    expect(cached, isNotNull);
    expect(cached!.courses, hasLength(3));

    final res = await ExtBridge().handleCall(
      _makePkg(permissions: const <ExtPermission>{ExtPermission.dataCourses}),
      ExtEndpointSource.worker,
      'data.courses',
      const <String, dynamic>{},
    );
    expect(res['ok'], isTrue);
    final data = res['data'] as Map<String, dynamic>;
    expect(data['enrolled'], isNotNull);
    final enrolled = data['enrolled'] as Map<String, dynamic>;
    expect(enrolled['termLabel'], '2026-2027 第一学期');
    expect(enrolled['courses'], <Map<String, dynamic>>[
      <String, dynamic>{
        'name': '高等数学',
        'teacher': '张老师',
        'courseCode': 'MATH101',
        'courseKind': '必修',
        'credit': 4.5,
        'room': '综合楼 101',
        'day': 6,
        'start': 9,
        'span': 3,
        'weeks': <int>[1, 3, 5],
        'weeksText': '1-5周(单)',
      },
      <String, dynamic>{
        'name': '体育',
        'teacher': '',
        'courseCode': '',
        'courseKind': '',
        'credit': null,
        'room': '',
        'day': 0,
        'start': 0,
        'span': 1,
        'weeks': null,
        'weeksText': '',
      },
      <String, dynamic>{
        'name': '实验',
        'teacher': '',
        'courseCode': '',
        'courseKind': '',
        'credit': null,
        'room': '',
        'day': 2,
        'start': 4,
        'span': 2,
        'weeks': <int>[],
        'weeksText': '',
      },
    ]);
  });

  test('net.fetch 支持 base64 二进制有界流式读取、截断、超时与非法 responseType 拒绝', () async {
    final pkg = _makePkg(
      permissions: const <ExtPermission>{ExtPermission.netFetch},
      allowedHosts: const <String>{
        'assets.cdn.example.edu.cn',
        '*.cdn.example.edu.cn',
      },
    );

    // 1) 非法 responseType 拒绝
    final invalidRes =
        await ExtBridge(isPermissionGrantedOverride: (_, _) => true).handleCall(
          pkg,
          ExtEndpointSource.worker,
          'net.fetch',
          const <String, dynamic>{
            'url': 'https://assets.cdn.example.edu.cn/test.bin',
            'responseType': 'blob',
          },
        );
    expect(invalidRes['ok'], isFalse);
    expect(invalidRes['code'], 'invalid_args');

    // 2) 恰好等于 maxBytes 时 truncated 必须为 false
    final exactDio = Dio()
      ..httpClientAdapter = _RedirectAdapter((options) async {
        final controller = StreamController<Uint8List>();
        controller.add(Uint8List.fromList(<int>[1, 2, 3, 4, 5, 6]));
        unawaited(controller.close());
        return ResponseBody(controller.stream, 200);
      });
    final exactRes =
        await ExtBridge(
          isPermissionGrantedOverride: (_, _) => true,
          httpClient: exactDio,
        ).handleCall(
          pkg,
          ExtEndpointSource.worker,
          'net.fetch',
          const <String, dynamic>{
            'url': 'https://node1.cdn.example.edu.cn/exact.bin',
            'responseType': 'base64',
            'maxBytes': 6,
            'timeoutMs': 2000,
          },
        );
    expect(exactRes['ok'], isTrue);
    final exactData = exactRes['data'] as Map<String, dynamic>;
    expect(exactData['truncated'], isFalse);
    expect(exactData['bytesRead'], 6);

    // 3) allowPartial=false（默认）超出 maxBytes 时返回 response_too_large
    final overDio = Dio()
      ..httpClientAdapter = _RedirectAdapter((options) async {
        final controller = StreamController<Uint8List>();
        controller.add(Uint8List.fromList(<int>[1, 2, 3, 4, 5, 6, 7]));
        unawaited(controller.close());
        return ResponseBody(controller.stream, 200);
      });
    final overRes =
        await ExtBridge(
          isPermissionGrantedOverride: (_, _) => true,
          httpClient: overDio,
        ).handleCall(
          pkg,
          ExtEndpointSource.worker,
          'net.fetch',
          const <String, dynamic>{
            'url': 'https://node1.cdn.example.edu.cn/over.bin',
            'responseType': 'base64',
            'maxBytes': 6,
          },
        );
    expect(overRes['ok'], isFalse);
    expect(overRes['code'], 'response_too_large');

    // 4) allowPartial=true 超出 maxBytes 时截断并提前关闭流
    var streamCanceled = false;
    final maxBytesDio = Dio()
      ..httpClientAdapter = _RedirectAdapter((options) async {
        final controller = StreamController<Uint8List>(
          onCancel: () {
            streamCanceled = true;
          },
        );
        controller.add(Uint8List.fromList(<int>[1, 2, 3, 4]));
        controller.add(Uint8List.fromList(<int>[5, 6, 7, 8]));
        controller.add(Uint8List.fromList(<int>[9, 10, 11, 12]));
        return ResponseBody(
          controller.stream,
          200,
          headers: <String, List<String>>{
            'content-type': <String>['application/octet-stream'],
          },
        );
      });
    final maxRes =
        await ExtBridge(
          isPermissionGrantedOverride: (_, _) => true,
          httpClient: maxBytesDio,
        ).handleCall(
          pkg,
          ExtEndpointSource.worker,
          'net.fetch',
          const <String, dynamic>{
            'url': 'https://node1.cdn.example.edu.cn/chunk.bin',
            'responseType': 'base64',
            'maxBytes': 6,
            'timeoutMs': 2000,
            'allowPartial': true,
          },
        );
    expect(maxRes['ok'], isTrue);
    final maxData = maxRes['data'] as Map<String, dynamic>;
    expect(maxData['status'], 200);
    expect(maxData['truncated'], isTrue);
    expect(maxData['bytesRead'], 6);
    expect(base64Decode(maxData['bodyBase64'] as String), <int>[
      1,
      2,
      3,
      4,
      5,
      6,
    ]);
    expect(streamCanceled, isTrue);

    // 5) 慢流超过 timeoutMs：allowPartial=false 返回 network_error；allowPartial=true 返回已收到字节
    final slowDio = Dio()
      ..httpClientAdapter = _RedirectAdapter((options) async {
        final controller = StreamController<Uint8List>();
        controller.add(Uint8List.fromList(<int>[0x01, 0x02, 0x03]));
        return ResponseBody(controller.stream, 200);
      });
    final slowFailRes =
        await ExtBridge(
          isPermissionGrantedOverride: (_, _) => true,
          httpClient: slowDio,
        ).handleCall(
          pkg,
          ExtEndpointSource.worker,
          'net.fetch',
          const <String, dynamic>{
            'url': 'https://node1.cdn.example.edu.cn/slow.bin',
            'responseType': 'base64',
            'maxBytes': 1024,
            'timeoutMs': 500,
          },
        );
    expect(slowFailRes['ok'], isFalse);
    expect(slowFailRes['code'], 'network_error');

    final slowRes =
        await ExtBridge(
          isPermissionGrantedOverride: (_, _) => true,
          httpClient: slowDio,
        ).handleCall(
          pkg,
          ExtEndpointSource.worker,
          'net.fetch',
          const <String, dynamic>{
            'url': 'https://node1.cdn.example.edu.cn/slow.bin',
            'responseType': 'base64',
            'maxBytes': 1024,
            'timeoutMs': 500,
            'allowPartial': true,
          },
        );
    expect(slowRes['ok'], isTrue);
    final slowData = slowRes['data'] as Map<String, dynamic>;
    expect(slowData['truncated'], isTrue);
    expect(slowData['bytesRead'], 3);
    expect(base64Decode(slowData['bodyBase64'] as String), <int>[
      0x01,
      0x02,
      0x03,
    ]);

    // 6) 重定向到白名单外域名被拦截
    final redirectDio = Dio()
      ..httpClientAdapter = _RedirectAdapter((options) async {
        return ResponseBody(
          const Stream<Uint8List>.empty(),
          302,
          headers: <String, List<String>>{
            'location': <String>['https://evil.example.com/chunk.bin'],
          },
        );
      });
    final redirRes =
        await ExtBridge(
          isPermissionGrantedOverride: (_, _) => true,
          httpClient: redirectDio,
        ).handleCall(
          pkg,
          ExtEndpointSource.worker,
          'net.fetch',
          const <String, dynamic>{
            'url': 'https://node1.cdn.example.edu.cn/redir.bin',
            'responseType': 'base64',
            'maxBytes': 1024,
          },
        );
    expect(redirRes['ok'], isFalse);
    expect(redirRes['code'], 'host_denied');
  });

  test('net.fetch 等待响应头超时会触发 cancelFuture，且并发请求互不影响', () async {
    final pkg = _makePkg(
      permissions: const <ExtPermission>{ExtPermission.netFetch},
      allowedHosts: const <String>{'*.cdn.example.edu.cn'},
    );
    var slowCancelled = false;
    final dio = Dio()
      ..httpClientAdapter = _RedirectAdapter(
        (options) async {
          if (options.uri.path == '/hang') {
            await Future<void>.delayed(const Duration(seconds: 10));
            return ResponseBody(const Stream<Uint8List>.empty(), 200);
          }
          final controller = StreamController<Uint8List>();
          controller.add(Uint8List.fromList(<int>[42, 43]));
          unawaited(controller.close());
          return ResponseBody(controller.stream, 200);
        },
        onCancelled: (options) {
          if (options.uri.path == '/hang') {
            slowCancelled = true;
          }
        },
      );

    final bridge = ExtBridge(
      isPermissionGrantedOverride: (_, _) => true,
      httpClient: dio,
    );
    final results = await Future.wait<Map<String, dynamic>>(
      <Future<Map<String, dynamic>>>[
        bridge.handleCall(
          pkg,
          ExtEndpointSource.worker,
          'net.fetch',
          const <String, dynamic>{
            'url': 'https://node1.cdn.example.edu.cn/hang',
            'responseType': 'base64',
            'timeoutMs': 500,
          },
        ),
        bridge.handleCall(
          pkg,
          ExtEndpointSource.worker,
          'net.fetch',
          const <String, dynamic>{
            'url': 'https://node1.cdn.example.edu.cn/ok',
            'responseType': 'base64',
            'timeoutMs': 2000,
          },
        ),
      ],
    );

    expect(results[0]['ok'], isFalse);
    expect(results[0]['code'], 'network_error');
    expect(slowCancelled, isTrue);

    expect(results[1]['ok'], isTrue);
    final okData = results[1]['data'] as Map<String, dynamic>;
    expect(base64Decode(okData['bodyBase64'] as String), <int>[42, 43]);
  });

  test('buildArchiveCsp 放行同源静态资源/WASM/Web Worker 且禁用 eval 与外网', () {
    final csp = ExtBridge.buildArchiveCsp();
    expect(csp, contains("default-src 'none'"));
    expect(
      csp,
      contains("script-src 'self' 'unsafe-inline' 'wasm-unsafe-eval'"),
    );
    expect(csp, contains("font-src 'self' data: blob:"));
    expect(csp, contains("connect-src 'self' data: blob:"));
    expect(csp, contains("worker-src 'self' blob:"));
    expect(csp, isNot(contains("'unsafe-eval'")));

    final scoped = ExtBridge.buildArchiveCsp(
      selfSource: 'http://127.0.0.1:9999/tok/com.litang.a/ui/',
    );
    expect(
      scoped,
      contains('script-src http://127.0.0.1:9999/tok/com.litang.a/ui/'),
    );
    expect(
      scoped,
      contains('connect-src http://127.0.0.1:9999/tok/com.litang.a/ui/'),
    );
  });

  test('assets.list 枚举包内静态文件、支持前缀分页并拒绝越界前缀', () async {
    final bridge = ExtBridge();
    final jsonPkg = _makePkg();
    final emptyRes = await bridge.handleCall(
      jsonPkg,
      ExtEndpointSource.ui,
      'assets.list',
      const <String, dynamic>{},
    );
    expect(emptyRes['ok'], isTrue);
    expect((emptyRes['data'] as Map)['total'], 0);

    final archivePkg = ExtPackage(
      schemaVersion: kExtSchemaVersion,
      id: 'com.litang.ext.assets',
      name: 'Assets Test',
      version: '1.0.0',
      minHostApi: kExtHostApiVersion,
      description: '',
      permissions: const <ExtPermission>{},
      workerHtml: null,
      uiHtml: '<html></html>',
      rawEnvelopeJson: '{}',
      sha256Fingerprint: '0' * 64,
      format: ExtPackageFormat.archive,
      uiEntryPath: 'ui.html',
      assetEntries: const <ExtAssetEntry>[
        ExtAssetEntry(
          path: 'assets/covers/001.webp',
          size: 1200,
          mimeType: 'image/webp',
        ),
        ExtAssetEntry(
          path: 'assets/covers/002.webp',
          size: 2400,
          mimeType: 'image/webp',
        ),
        ExtAssetEntry(
          path: 'manifest.json',
          size: 300,
          mimeType: 'application/json; charset=utf-8',
        ),
        ExtAssetEntry(
          path: 'vendor/canvas.js',
          size: 50000,
          mimeType: 'application/javascript; charset=utf-8',
        ),
      ],
    );

    final allRes = await bridge.handleCall(
      archivePkg,
      ExtEndpointSource.ui,
      'assets.list',
      const <String, dynamic>{},
    );
    expect(allRes['ok'], isTrue);
    final allData = allRes['data'] as Map<String, dynamic>;
    expect(allData['total'], 3); // 自动排除 manifest.json

    final prefixRes = await bridge.handleCall(
      archivePkg,
      ExtEndpointSource.ui,
      'assets.list',
      const <String, dynamic>{
        'prefix': './assets/covers/',
        'offset': 1,
        'limit': 1,
      },
    );
    expect(prefixRes['ok'], isTrue);
    final prefixData = prefixRes['data'] as Map<String, dynamic>;
    expect(prefixData['total'], 2);
    final items = prefixData['items'] as List;
    expect(items, hasLength(1));
    expect((items.single as Map)['path'], 'assets/covers/002.webp');

    final badPrefix = await bridge.handleCall(
      archivePkg,
      ExtEndpointSource.ui,
      'assets.list',
      const <String, dynamic>{'prefix': '../etc'},
    );
    expect(badPrefix['ok'], isFalse);
    expect(badPrefix['code'], 'invalid_args');

    // 大规模资源清单二分上界与深分页正确性（含 manifest.json 跨越与无匹配前缀）
    final largeEntries = <ExtAssetEntry>[
      for (var i = 0; i < 600; i++)
        ExtAssetEntry(
          path: 'assets/a_${i.toString().padLeft(4, '0')}.png',
          size: i,
          mimeType: 'image/png',
        ),
      for (var i = 0; i < 2000; i++)
        ExtAssetEntry(
          path: 'assets/b_${i.toString().padLeft(4, '0')}.webp',
          size: i,
          mimeType: 'image/webp',
        ),
      const ExtAssetEntry(
        path: 'manifest.json',
        size: 100,
        mimeType: 'application/json; charset=utf-8',
      ),
      for (var i = 0; i < 300; i++)
        ExtAssetEntry(
          path: 'vendor/lib_${i.toString().padLeft(3, '0')}.js',
          size: i,
          mimeType: 'application/javascript; charset=utf-8',
        ),
    ];
    final largePkg = ExtPackage(
      schemaVersion: kExtSchemaVersion,
      id: 'com.litang.ext.largeassets',
      name: 'Large Assets',
      version: '1.0.0',
      minHostApi: kExtHostApiVersion,
      description: '',
      permissions: const <ExtPermission>{},
      workerHtml: null,
      uiHtml: '<html></html>',
      rawEnvelopeJson: '{}',
      sha256Fingerprint: '0' * 64,
      format: ExtPackageFormat.archive,
      uiEntryPath: 'ui.html',
      assetEntries: largeEntries,
    );

    final deepPage = await bridge.handleCall(
      largePkg,
      ExtEndpointSource.ui,
      'assets.list',
      const <String, dynamic>{
        'prefix': 'assets/b_',
        'offset': 1995,
        'limit': 10,
      },
    );
    expect(deepPage['ok'], isTrue);
    final deepData = deepPage['data'] as Map<String, dynamic>;
    expect(deepData['total'], 2000);
    final deepItems = (deepData['items'] as List).cast<Map<String, dynamic>>();
    expect(deepItems, hasLength(5));
    expect(deepItems.first['path'], 'assets/b_1995.webp');
    expect(deepItems.last['path'], 'assets/b_1999.webp');

    // 无匹配前缀返回空集
    final missPrefix = await bridge.handleCall(
      largePkg,
      ExtEndpointSource.ui,
      'assets.list',
      const <String, dynamic>{'prefix': 'assets/z_'},
    );
    expect(missPrefix['ok'], isTrue);
    expect((missPrefix['data'] as Map)['total'], 0);
    expect((missPrefix['data'] as Map)['items'], isEmpty);

    // 跨 manifest.json 的全量分页 offset 跳过不出错
    final crossManifest = await bridge.handleCall(
      largePkg,
      ExtEndpointSource.ui,
      'assets.list',
      const <String, dynamic>{'offset': 2598, 'limit': 5},
    );
    expect(crossManifest['ok'], isTrue);
    final crossData = crossManifest['data'] as Map<String, dynamic>;
    expect(crossData['total'], 2900);
    final crossPaths = (crossData['items'] as List)
        .map((e) => (e as Map)['path'] as String)
        .toList();
    expect(crossPaths, <String>[
      'assets/b_1998.webp',
      'assets/b_1999.webp',
      'vendor/lib_000.js',
      'vendor/lib_001.js',
      'vendor/lib_002.js',
    ]);

    // 恰好落在 manifest.json 原位置之后的 offset 也跳过 manifest.json
    final afterManifest = await bridge.handleCall(
      largePkg,
      ExtEndpointSource.ui,
      'assets.list',
      const <String, dynamic>{'offset': 2600, 'limit': 2},
    );
    expect(afterManifest['ok'], isTrue);
    final afterPaths = ((afterManifest['data'] as Map)['items'] as List)
        .map((e) => (e as Map)['path'] as String)
        .toList();
    expect(afterPaths, <String>['vendor/lib_000.js', 'vendor/lib_001.js']);
  });

  test(
    'buildSandboxedHtml 跳过注释中的伪造 <head>，validateExtNativePayloadSize 防循环与非有限值',
    () {
      final html = ExtBridge.buildSandboxedHtml(
        '<!-- <head>fake</head> --><html><head><title>x</title></head><body></body></html>',
      );
      final commentEnd = html.indexOf('-->');
      final cspPos = html.indexOf('Content-Security-Policy');
      expect(cspPos, greaterThan(commentEnd));

      final cyclic = <Object?>[];
      cyclic.add(cyclic);
      expect(() => validateExtNativePayloadSize(cyclic), throwsFormatException);
      expect(
        () => validateExtNativePayloadSize(<String, dynamic>{'v': double.nan}),
        throwsA(isA<JsonUnsupportedObjectError>()),
      );
      expect(
        () => validateExtNativePayloadSize(<Object, dynamic>{1: 'bad'}),
        throwsA(isA<JsonUnsupportedObjectError>()),
      );
    },
  );
}

class _RedirectAdapter implements HttpClientAdapter {
  _RedirectAdapter(this.handler, {this.onCancelled});

  final Future<ResponseBody> Function(RequestOptions options) handler;
  final void Function(RequestOptions options)? onCancelled;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    if (cancelFuture == null) return handler(options);
    final completer = Completer<ResponseBody>();
    unawaited(
      handler(options).then(
        (body) {
          if (!completer.isCompleted) completer.complete(body);
        },
        onError: (Object err, StackTrace st) {
          if (!completer.isCompleted) completer.completeError(err, st);
        },
      ),
    );
    unawaited(
      cancelFuture.then((_) {
        onCancelled?.call(options);
        if (!completer.isCompleted) {
          completer.completeError(
            DioException.requestCancelled(
              requestOptions: options,
              reason: 'cancelled',
            ),
          );
        }
      }),
    );
    return completer.future;
  }

  @override
  void close({bool force = false}) {}
}
