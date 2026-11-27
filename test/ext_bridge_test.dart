import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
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
import 'package:project_usst/services/ext/ext_bridge.dart';
import 'package:project_usst/services/ext/ext_host.dart';

ExtPackage _makePkg({
  Set<ExtPermission> permissions = const <ExtPermission>{},
}) {
  return ExtPackage(
    schemaVersion: 1,
    id: 'com.litang.ext.bridge',
    name: 'Bridge Test',
    version: '1.0.0',
    minHostApi: 1,
    keyId: 'test',
    description: '',
    permissions: permissions,
    hooks: const <String>{'rollcall.resolveLocation'},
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
      (
        'net.request',
        <String, dynamic>{'scope': 'tronclass', 'path': '/api/x'},
      ),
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

  test('net.request 严格校验作用域、方法与 /api/ 路径白名单', () async {
    Uri? capturedUri;
    String? capturedMethod;
    final bridge = ExtBridge(
      tronclassRequestOverride: (method, uri, body) async {
        capturedMethod = method;
        capturedUri = uri;
        return (status: 200, body: '{"ok":true}');
      },
    );
    final pkg = _makePkg(
      permissions: const <ExtPermission>{ExtPermission.netTronclass},
    );

    final ok = await bridge.handleCall(
      pkg,
      ExtEndpointSource.worker,
      'net.request',
      <String, dynamic>{
        'scope': 'tronclass',
        'method': 'get',
        'path': '/api/radar/rollcalls?api_version=1.1.0',
      },
    );
    expect(ok['ok'], isTrue);
    expect(capturedMethod, 'GET');
    expect(
      capturedUri.toString(),
      'https://1906.usst.edu.cn/api/radar/rollcalls?api_version=1.1.0',
    );

    for (final bad in <Map<String, dynamic>>[
      <String, dynamic>{'scope': 'jwgl', 'path': '/api/x'},
      <String, dynamic>{'scope': 'tronclass', 'path': '/user/index'},
      <String, dynamic>{'scope': 'tronclass', 'path': '/api/../login'},
      <String, dynamic>{'scope': 'tronclass', 'path': 'https://evil.com/api/x'},
      <String, dynamic>{
        'scope': 'tronclass',
        'method': 'TRACE',
        'path': '/api/x',
      },
    ]) {
      final res = await bridge.handleCall(
        pkg,
        ExtEndpointSource.worker,
        'net.request',
        bad,
      );
      expect(res['ok'], isFalse, reason: '非法请求 $bad 应该被拦截');
    }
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

  test('location.getCurrent 正常返回坐标', () async {
    final bridge = ExtBridge(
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

  test('ExtHost.invokeHook 未装匹配扩展时 0ms 直接返回 null', () async {
    final result = await ExtHost.instance.invokeHook(
      'rollcall.resolveLocation',
      const <String, dynamic>{'rollcallId': '1'},
    );
    expect(result, isNull);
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
    expect(html, contains('window.LitangBridge'));
    expect(html, contains('waitForFlutterBridge'));
    expect(html, contains('flutterInAppWebViewPlatformReady'));
  });

  test('ExtPackage 解析 navSlot 与 allowedHosts 并拒绝非法配置', () {
    final pkg = ExtPackage.fromPayloadMap(
      <String, dynamic>{
        'schemaVersion': 1,
        'id': 'com.litang.ext.forum',
        'name': '理评',
        'version': '1.0.0',
        'minHostApi': 2,
        'permissions': <String>['net:public', 'data:courses', 'browser:open'],
        'allowedHosts': <String>['Forum.Sawayaka516.Top'],
        'navSlot': <String, dynamic>{
          'slot': 'nav.slot3',
          'label': '理评',
          'icon': 'rate_review',
        },
        'uiHtml': '<html><body>ok</body></html>',
      },
      keyId: 'primary-2026',
      rawEnvelopeJson: '{}',
      sha256Fingerprint: 'a' * 64,
    );
    expect(pkg.allowedHosts, contains('forum.sawayaka516.top'));
    expect(pkg.navSlot?.slot, kExtNavSlot3);
    expect(pkg.navSlot?.label, '理评');
    expect(pkg.navSlot?.icon, 'rate_review');

    expect(
      () => ExtPackage.fromPayloadMap(
        <String, dynamic>{
          'schemaVersion': 1,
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
          'schemaVersion': 1,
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

  test('net.publicGet / data.courses / browser.open 权限与白名单校验', () async {
    Uri? openedUri;
    var openedExternal = false;
    final bridge = ExtBridge(
      publicGetOverride: (uri) async => (status: 200, body: '{"items":[]}'),
      coursesOverride: ({required syncIfMissing, required forceSync}) async =>
          <String, dynamic>{
            'loggedIn': true,
            'studentId': '20240001',
            'enrolled': null,
            'grades': const <Object>[],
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
        <String, dynamic>{'url': 'https://forum.sawayaka516.top/forum.json'},
      ),
      ('data.courses', const <String, dynamic>{}),
      ('browser.open', <String, dynamic>{'url': 'https://my.feishu.cn/form'}),
    ]) {
      final res = await bridge.handleCall(
        deniedPkg,
        ExtEndpointSource.ui,
        call.$1,
        call.$2,
      );
      expect(res['ok'], isFalse);
      expect(res['code'], 'permission_denied');
    }

    final allowedPkg = ExtPackage(
      schemaVersion: 1,
      id: 'com.litang.ext.forum',
      name: '理评',
      version: '1.0.0',
      minHostApi: 2,
      keyId: 'test',
      description: '',
      permissions: const <ExtPermission>{
        ExtPermission.netPublic,
        ExtPermission.dataCourses,
        ExtPermission.browserOpen,
      },
      hooks: const <String>{},
      allowedHosts: const <String>{'forum.sawayaka516.top'},
      uiHtml: '<html></html>',
      workerHtml: null,
      rawEnvelopeJson: '{}',
      sha256Fingerprint: '0' * 64,
    );

    final okGet = await bridge.handleCall(
      allowedPkg,
      ExtEndpointSource.ui,
      'net.publicGet',
      const <String, dynamic>{
        'url': 'https://forum.sawayaka516.top/forum.json',
      },
    );
    expect(okGet['ok'], isTrue);

    final badHost = await bridge.handleCall(
      allowedPkg,
      ExtEndpointSource.ui,
      'net.publicGet',
      const <String, dynamic>{'url': 'https://evil.example.com/forum.json'},
    );
    expect(badHost['ok'], isFalse);
    expect(badHost['code'], 'host_denied');

    final okCourses = await bridge.handleCall(
      allowedPkg,
      ExtEndpointSource.ui,
      'data.courses',
      const <String, dynamic>{'syncIfMissing': true},
    );
    expect(okCourses['ok'], isTrue);
    expect((okCourses['data'] as Map)['studentId'], '20240001');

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
      schemaVersion: 1,
      id: 'com.litang.ext.native',
      name: 'Native',
      version: '2.0.0',
      minHostApi: 3,
      keyId: 'test',
      description: '',
      permissions: const <ExtPermission>{ExtPermission.browserOpen},
      hooks: const <String>{},
      uiMode: ExtUiMode.native,
      cardSlots: const <String>{kExtCardSlotLife},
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
        'slot': kExtCardSlotLife,
        'page': <String, dynamic>{
          'title': '卡片标题',
          'blocks': <Map<String, dynamic>>[
            <String, dynamic>{'type': 'status_card', 'title': '运行正常'},
          ],
        },
      },
    );
    expect(okRender['ok'], isTrue);
    expect(renderedSlot, kExtCardSlotLife);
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
      schemaVersion: 1,
      id: 'com.litang.ext.native',
      name: 'Native',
      version: '2.2.0',
      minHostApi: 3,
      keyId: 'test',
      description: '',
      permissions: const <ExtPermission>{},
      hooks: const <String>{},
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
        ExtPermission.netTronclass,
        ExtPermission.netPublic,
      },
    );

    final authBridge = ExtBridge(
      tronclassRequestOverride: (method, uri, body) async {
        throw const AppException(AppFailure.auth, '一网畅学登录已失效，请回到「我的」重新登录');
      },
    );
    final authRes = await authBridge.handleCall(
      pkg,
      ExtEndpointSource.worker,
      'net.request',
      const <String, dynamic>{'scope': 'tronclass', 'path': '/api/x'},
    );
    expect(authRes['ok'], isFalse);
    expect(authRes['code'], 'auth_required');
    expect(authRes['error'], '一网畅学登录已失效，请回到「我的」重新登录');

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
        schemaVersion: 1,
        id: 'com.litang.ext.pub',
        name: 'Pub',
        version: '1.0.0',
        minHostApi: 2,
        keyId: 'test',
        description: '',
        permissions: const <ExtPermission>{ExtPermission.netPublic},
        hooks: const <String>{},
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
      tronclassRequestOverride: (method, uri, body) async {
        throw const FormatException('Unexpected character');
      },
    );
    final parseRes = await parseBridge.handleCall(
      pkg,
      ExtEndpointSource.worker,
      'net.request',
      const <String, dynamic>{'scope': 'tronclass', 'path': '/api/x'},
    );
    expect(parseRes['ok'], isFalse);
    expect(parseRes['code'], 'parse_error');
    expect(parseRes['error'], '返回数据格式异常，请稍后重试');

    final unknownBridge = ExtBridge(
      tronclassRequestOverride: (method, uri, body) async {
        throw StateError('secret_stack_hint');
      },
    );
    final unknownRes = await unknownBridge.handleCall(
      pkg,
      ExtEndpointSource.worker,
      'net.request',
      const <String, dynamic>{'scope': 'tronclass', 'path': '/api/x'},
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
}
