import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../data/app_exception.dart';
import '../../data/auth/jwgl_auth.dart';
import '../../data/ext/ext_models.dart';
import '../../data/ext/ext_native_ui_models.dart';
import '../../data/ext/ext_store.dart';
import '../../data/geo/radar_location.dart';
import '../../data/http/api_client.dart';
import '../../data/jwc/classroom_api.dart';
import '../../data/jwc/course_repository.dart';
import '../../data/jwc/grade_repository.dart';
import '../../data/jwc/school_schedule_store.dart';
import '../../data/lms/device_id.dart';
import '../../data/lms/tronclass_auth.dart';
import 'ext_notifications.dart';

/// 调用来源：无头后台 Worker 或可见 UI 界面。
enum ExtEndpointSource { worker, ui }

typedef ExtTronclassRequestFn = Future<({int status, String body})> Function(
  String method,
  Uri uri,
  Object? body,
);

typedef ExtLocationFn = Future<RadarLocationResult> Function(bool prompt);

typedef ExtNotifyFn = Future<void> Function(
  String pluginId,
  String tag,
  String title,
  String body,
);

typedef ExtCancelNotifyFn = Future<void> Function(String pluginId);
typedef ExtScanQrFn = Future<String?> Function();
typedef ExtToastFn = void Function(String message);
typedef ExtClipboardFn = Future<void> Function(String text);
typedef ExtBusPostFn = Future<void> Function(
  String pluginId,
  ExtEndpointSource source,
  String channel,
  Object? payload,
);
typedef ExtHostInfoFn = Future<Map<String, dynamic>> Function();
typedef ExtTimerSetFn = Future<void> Function(
  String pluginId,
  int intervalSeconds,
);
typedef ExtTimerClearFn = Future<void> Function(String pluginId);
typedef ExtPublicGetFn = Future<({int status, String body})> Function(Uri uri);
typedef ExtCoursesFn = Future<Map<String, dynamic>> Function({
  required bool syncIfMissing,
  required bool forceSync,
});
typedef ExtOpenBrowserFn = Future<void> Function(
  Uri uri, {
  required String title,
  required bool external,
});
typedef ExtUiRenderFn = Future<void> Function(
  String pluginId,
  String slot,
  ExtNativePageSpec page,
);
typedef ExtUiOpenDetailFn = Future<void> Function(
  String pluginId,
  ExtNativeDetailSpec detail,
);
typedef ExtUiCloseDetailFn = Future<void> Function(String pluginId);
typedef ExtUiOpenSheetFn = Future<void> Function(
  String pluginId,
  ExtNativeSheetSpec sheet,
);
typedef ExtUiCloseSheetFn = Future<void> Function(String pluginId);
typedef ExtUiOpenMainFn = Future<void> Function(String pluginId);
typedef ExtIsNativeUiActiveFn = bool Function(String pluginId);
typedef ExtToastForPluginFn = void Function(String pluginId, String message);
typedef ExtOpenBrowserForPluginFn = Future<void> Function(
  String pluginId,
  Uri uri, {
  required String title,
  required bool external,
});

/// `LitangBridge` v1 能力网关与 HTML 沙箱注入器。
///
/// 安全约束：
/// - 注入严格 CSP，禁止插件内联页面直接发起任何网络请求或外链导航；
/// - 所有原生能力按 `manifest.permissions` 逐项鉴权；
/// - `net.request` 仅代理声明域名的 `/api/...` 接口，剥离 Cookie 且绝不透传密码/TGT。
class ExtBridge {
  ExtBridge({
    ExtStore? store,
    this.tronclassRequestOverride,
    this.locationOverride,
    this.notifyOverride,
    this.cancelNotifyOverride,
    this.scanQrOverride,
    this.toastOverride,
    this.clipboardOverride,
    this.busPostOverride,
    this.hostInfoOverride,
    this.timerSetOverride,
    this.timerClearOverride,
    this.publicGetOverride,
    this.coursesOverride,
    this.openBrowserOverride,
    this.uiRenderOverride,
    this.uiOpenDetailOverride,
    this.uiCloseDetailOverride,
    this.uiOpenSheetOverride,
    this.uiCloseSheetOverride,
    this.uiOpenMainOverride,
    this.isNativeUiActiveOverride,
    this.toastForPluginOverride,
    this.openBrowserForPluginOverride,
  }) : _store = store ?? ExtStore.instance;

  final ExtStore _store;
  final ExtTronclassRequestFn? tronclassRequestOverride;
  final ExtLocationFn? locationOverride;
  final ExtNotifyFn? notifyOverride;
  final ExtCancelNotifyFn? cancelNotifyOverride;
  final ExtScanQrFn? scanQrOverride;
  final ExtToastFn? toastOverride;
  final ExtClipboardFn? clipboardOverride;
  final ExtBusPostFn? busPostOverride;
  final ExtHostInfoFn? hostInfoOverride;
  final ExtTimerSetFn? timerSetOverride;
  final ExtTimerClearFn? timerClearOverride;
  final ExtPublicGetFn? publicGetOverride;
  final ExtCoursesFn? coursesOverride;
  final ExtOpenBrowserFn? openBrowserOverride;
  final ExtUiRenderFn? uiRenderOverride;
  final ExtUiOpenDetailFn? uiOpenDetailOverride;
  final ExtUiCloseDetailFn? uiCloseDetailOverride;
  final ExtUiOpenSheetFn? uiOpenSheetOverride;
  final ExtUiCloseSheetFn? uiCloseSheetOverride;
  final ExtUiOpenMainFn? uiOpenMainOverride;
  final ExtIsNativeUiActiveFn? isNativeUiActiveOverride;
  final ExtToastForPluginFn? toastForPluginOverride;
  final ExtOpenBrowserForPluginFn? openBrowserForPluginOverride;

  static const String pluginCsp =
      "default-src 'none'; script-src 'unsafe-inline'; "
      "style-src 'unsafe-inline'; img-src data:; connect-src 'none';";

  static const Set<String> _allowedHttpMethods = <String>{
    'GET',
    'POST',
    'PUT',
    'DELETE',
  };

  /// 为插件 HTML 注入严格的 CSP 头，阻断直连网络与外部资源加载；
  /// 可选内联 `LitangBridge` SDK，确保在 `initialUserScripts` 延迟生效的平台上也能同步就绪。
  static String buildSandboxedHtml(String rawHtml, {String? sdkScript}) {
    const meta =
        '<meta http-equiv="Content-Security-Policy" content="$pluginCsp">';
    final sdkTag = (sdkScript != null && sdkScript.trim().isNotEmpty)
        ? '\n<script>\n$sdkScript\n</script>'
        : '';
    final injection = '\n$meta$sdkTag';
    final headOpen = RegExp(r'<head[^>]*>', caseSensitive: false);
    final match = headOpen.firstMatch(rawHtml);
    if (match != null) {
      return rawHtml.replaceRange(match.end, match.end, injection);
    }
    return '<head>$meta$sdkTag</head>\n$rawHtml';
  }

  /// 生成注入到 `AT_DOCUMENT_START` 的 `window.LitangBridge` SDK 脚本。
  static String buildSdkScript(ExtPackage package, ExtEndpointSource source) {
    final pkgId = jsonEncode(package.id);
    final srcName = jsonEncode(source.name);
    return '''
(function() {
  if (window.LitangBridge) return;
  const listeners = new Map();
  const hooks = new Map();

  function waitForFlutterBridge() {
    if (window.flutter_inappwebview &&
        typeof window.flutter_inappwebview.callHandler === 'function') {
      return Promise.resolve(window.flutter_inappwebview);
    }
    return new Promise(function(resolve, reject) {
      let settled = false;
      let timer = null;
      let deadline = null;
      function finish(ok) {
        if (settled) return;
        settled = true;
        window.removeEventListener('flutterInAppWebViewPlatformReady', onReady);
        if (timer) clearInterval(timer);
        if (deadline) clearTimeout(deadline);
        if (ok && window.flutter_inappwebview &&
            typeof window.flutter_inappwebview.callHandler === 'function') {
          resolve(window.flutter_inappwebview);
        } else {
          reject(new Error('宿主桥接未就绪'));
        }
      }
      function onReady() {
        if (window.flutter_inappwebview &&
            typeof window.flutter_inappwebview.callHandler === 'function') {
          finish(true);
        }
      }
      window.addEventListener('flutterInAppWebViewPlatformReady', onReady);
      timer = setInterval(onReady, 40);
      deadline = setTimeout(function() { finish(false); }, 5000);
    });
  }

  window.__litangDispatch = function(event, data) {
    const set = listeners.get(event);
    if (!set) return;
    set.forEach(function(fn) {
      try { fn(data); } catch (_) {}
    });
  };

  window.__litangInvokeHook = async function(callId, hookName, payload) {
    const fn = hooks.get(hookName);
    if (!fn) {
      try {
        const bridge = await waitForFlutterBridge();
        await bridge.callHandler('litangHookResult', {
          callId: callId,
          ok: false,
          data: null,
          error: 'hook not registered'
        });
      } catch (_) {}
      return;
    }
    try {
      const data = await fn(payload);
      const bridge = await waitForFlutterBridge();
      await bridge.callHandler('litangHookResult', {
        callId: callId,
        ok: true,
        data: data === undefined ? null : data
      });
    } catch (err) {
      try {
        const bridge = await waitForFlutterBridge();
        await bridge.callHandler('litangHookResult', {
          callId: callId,
          ok: false,
          data: null,
          error: String(err && err.message ? err.message : err)
        });
      } catch (_) {}
    }
  };

  window.LitangBridge = Object.freeze({
    apiVersion: $kExtHostApiVersion,
    pluginId: $pkgId,
    source: $srcName,
    call: async function(method, params) {
      const bridge = await waitForFlutterBridge();
      const res = await bridge.callHandler(
        'litangBridge',
        { method: String(method || ''), params: params || {} }
      );
      if (!res || res.ok !== true) {
        const err = new Error(res && res.error ? res.error : '调用失败');
        err.code = res && res.code ? res.code : 'bridge_error';
        throw err;
      }
      return res.data;
    },
    on: function(event, fn) {
      if (typeof fn !== 'function') return function() {};
      let set = listeners.get(event);
      if (!set) {
        set = new Set();
        listeners.set(event, set);
      }
      set.add(fn);
      return function() { set.delete(fn); };
    },
    off: function(event, fn) {
      const set = listeners.get(event);
      if (set) set.delete(fn);
    },
    registerHook: function(name, fn) {
      if (typeof fn === 'function') {
        hooks.set(String(name), fn);
      }
    }
  });
})();
''';
  }

  /// 处理来自插件 WebView 的一次 Bridge 调用。
  Future<Map<String, dynamic>> handleCall(
    ExtPackage pkg,
    ExtEndpointSource source,
    String method,
    Map<String, dynamic> params,
  ) async {
    try {
      final data = await _dispatch(pkg, source, method, params);
      return <String, dynamic>{'ok': true, 'data': data};
    } on _BridgeDeniedException catch (e) {
      return <String, dynamic>{'ok': false, 'code': e.code, 'error': e.message};
    } on AppException catch (e) {
      final code = switch (e.failure) {
        AppFailure.auth => 'auth_required',
        AppFailure.network => 'network_error',
        AppFailure.parse => 'parse_error',
        AppFailure.server => 'server_error',
        AppFailure.unknown => 'internal_error',
      };
      return <String, dynamic>{'ok': false, 'code': code, 'error': e.message};
    } on DioException catch (e) {
      debugPrint('[ext.bridge] $method 网络异常: ${e.type}');
      return <String, dynamic>{
        'ok': false,
        'code': 'network_error',
        'error': _describeDioError(e),
      };
    } on FormatException catch (e) {
      debugPrint('[ext.bridge] $method 格式异常: ${e.message}');
      return <String, dynamic>{
        'ok': false,
        'code': 'parse_error',
        'error': '返回数据格式异常，请稍后重试',
      };
    } catch (e) {
      debugPrint('[ext.bridge] $method 调用异常: ${e.runtimeType}');
      return <String, dynamic>{
        'ok': false,
        'code': 'internal_error',
        'error': '操作失败，请稍后重试',
      };
    }
  }

  static String _describeDioError(DioException e) {
    return switch (e.type) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout => '请求超时，请检查网络后重试',
      _ => '网络连接失败，请检查网络后重试',
    };
  }

  void _requirePermission(ExtPackage pkg, ExtPermission permission) {
    if (!pkg.hasPermission(permission)) {
      throw _BridgeDeniedException(
        'permission_denied',
        '扩展未声明权限：${permission.code}',
      );
    }
  }

  Future<Object?> _dispatch(
    ExtPackage pkg,
    ExtEndpointSource source,
    String method,
    Map<String, dynamic> params,
  ) async {
    switch (method) {
      case 'host.info':
        return _hostInfo();

      case 'net.request':
        _requirePermission(pkg, ExtPermission.netTronclass);
        return _handleNetRequest(params);

      case 'net.publicGet':
        _requirePermission(pkg, ExtPermission.netPublic);
        return _handlePublicGet(pkg, params);

      case 'data.courses':
        _requirePermission(pkg, ExtPermission.dataCourses);
        return _handleDataCourses(params);

      case 'browser.open':
        _requirePermission(pkg, ExtPermission.browserOpen);
        if (source != ExtEndpointSource.ui) {
          if (!pkg.isNativeUi) {
            throw const _BridgeDeniedException(
              'ui_required',
              '网页跳转仅可在扩展可见界面中调用',
            );
          }
          if (!(isNativeUiActiveOverride?.call(pkg.id) ?? false)) {
            throw const _BridgeDeniedException(
              'ui_inactive',
              '仅可在扩展界面前台可见时打开网页',
            );
          }
        }
        return _handleBrowserOpen(pkg, params);

      case 'storage.get':
        _requirePermission(pkg, ExtPermission.storage);
        final key = '${params['key'] ?? ''}'.trim();
        if (key.isEmpty) {
          throw const _BridgeDeniedException('invalid_args', '缺少 key 参数');
        }
        return _store.readKv(
          pkg.id,
          key,
          accountScoped: params['accountScoped'] == true,
        );

      case 'storage.set':
        _requirePermission(pkg, ExtPermission.storage);
        final key = '${params['key'] ?? ''}'.trim();
        if (key.isEmpty) {
          throw const _BridgeDeniedException('invalid_args', '缺少 key 参数');
        }
        await _store.writeKv(
          pkg.id,
          key,
          params['value'],
          accountScoped: params['accountScoped'] == true,
        );
        return true;

      case 'storage.remove':
        _requirePermission(pkg, ExtPermission.storage);
        final key = '${params['key'] ?? ''}'.trim();
        if (key.isEmpty) {
          throw const _BridgeDeniedException('invalid_args', '缺少 key 参数');
        }
        await _store.removeKv(
          pkg.id,
          key,
          accountScoped: params['accountScoped'] == true,
        );
        return true;

      case 'storage.clear':
        _requirePermission(pkg, ExtPermission.storage);
        await _store.clearKv(
          pkg.id,
          accountScopedOnly: params['accountScopedOnly'] == true,
        );
        return true;

      case 'notify.show':
        _requirePermission(pkg, ExtPermission.notify);
        final tag = '${params['tag'] ?? 'default'}'.trim();
        final title = '${params['title'] ?? pkg.name}'.trim();
        final body = '${params['body'] ?? ''}'.trim();
        if (notifyOverride != null) {
          await notifyOverride!(pkg.id, tag, title, body);
        } else {
          await ExtNotifications.instance.show(
            pluginId: pkg.id,
            tag: tag,
            title: title,
            body: body,
          );
        }
        return true;

      case 'notify.cancelAll':
        _requirePermission(pkg, ExtPermission.notify);
        if (cancelNotifyOverride != null) {
          await cancelNotifyOverride!(pkg.id);
        } else {
          await ExtNotifications.instance.cancelForPlugin(pkg.id);
        }
        return true;

      case 'location.getCurrent':
        _requirePermission(pkg, ExtPermission.location);
        final prompt = params['prompt'] == true;
        final result =
            await (locationOverride?.call(prompt) ??
                RadarLocationService.instance.locate(prompt: prompt));
        if (!result.ok || result.location == null) {
          return <String, dynamic>{
            'ok': false,
            'failure': result.failure?.name,
            'message': result.message ?? '定位失败',
          };
        }
        final loc = result.location!;
        return <String, dynamic>{
          'ok': true,
          'latitude': loc.latitude,
          'longitude': loc.longitude,
          'accuracy': loc.accuracy,
          'timestamp': loc.timestamp?.toIso8601String(),
        };

      case 'scanner.scanQr':
        _requirePermission(pkg, ExtPermission.scanner);
        if (source != ExtEndpointSource.ui) {
          throw const _BridgeDeniedException('ui_required', '扫码能力仅可在扩展可见界面中调用');
        }
        final isMobileScannerSupported =
            !kIsWeb &&
            (defaultTargetPlatform == TargetPlatform.android ||
                defaultTargetPlatform == TargetPlatform.iOS);
        if (!isMobileScannerSupported) {
          throw const _BridgeDeniedException(
            'unsupported_platform',
            '当前平台暂不支持摄像头扫码',
          );
        }
        final handler = scanQrOverride;
        if (handler == null) {
          throw const _BridgeDeniedException('unavailable', '当前上下文不支持调起扫码');
        }
        return handler();

      case 'bus.post':
        final channel = '${params['channel'] ?? ''}'.trim();
        if (channel.isEmpty) {
          throw const _BridgeDeniedException('invalid_args', '缺少 channel 参数');
        }
        final poster = busPostOverride;
        if (poster != null) {
          await poster(pkg.id, source, channel, params['payload']);
        }
        return true;

      case 'clipboard.copy':
        final text = '${params['text'] ?? ''}';
        if (clipboardOverride != null) {
          await clipboardOverride!(text);
        } else {
          await Clipboard.setData(ClipboardData(text: text));
        }
        return true;

      case 'toast.show':
        final message = '${params['message'] ?? ''}'.trim();
        if (message.isNotEmpty) {
          if (source == ExtEndpointSource.worker &&
              pkg.isNativeUi &&
              !(isNativeUiActiveOverride?.call(pkg.id) ?? false)) {
            return true;
          }
          if (toastForPluginOverride != null) {
            toastForPluginOverride!(pkg.id, message);
          } else {
            toastOverride?.call(message);
          }
        }
        return true;

      case 'ui.render':
        _requireNativeWorker(pkg, source);
        _validateNativePayload(params);
        final rawSlot = '${params['slot'] ?? ''}'.trim();
        final slot = rawSlot.isEmpty ? kExtNativeMainSlot : rawSlot;
        if (slot != kExtNativeMainSlot && !pkg.cardSlots.contains(slot)) {
          throw _BridgeDeniedException('slot_denied', '扩展未声明卡片槽位：$slot');
        }
        final page = ExtNativePageSpec.fromJson(params['page']);
        if (uiRenderOverride != null) {
          await uiRenderOverride!(pkg.id, slot, page);
        }
        return true;

      case 'ui.openDetail':
        _requireNativeWorker(pkg, source);
        _validateNativePayload(params);
        final detail = ExtNativeDetailSpec.fromJson(params['detail']);
        if (uiOpenDetailOverride != null) {
          await uiOpenDetailOverride!(pkg.id, detail);
        }
        return true;

      case 'ui.closeDetail':
        _requireNativeWorker(pkg, source);
        if (uiCloseDetailOverride != null) {
          await uiCloseDetailOverride!(pkg.id);
        }
        return true;

      case 'ui.openSheet':
        _requireNativeWorker(pkg, source);
        _validateNativePayload(params);
        final sheet = ExtNativeSheetSpec.fromJson(params['sheet']);
        if (uiOpenSheetOverride != null) {
          await uiOpenSheetOverride!(pkg.id, sheet);
        }
        return true;

      case 'ui.closeSheet':
        _requireNativeWorker(pkg, source);
        if (uiCloseSheetOverride != null) {
          await uiCloseSheetOverride!(pkg.id);
        }
        return true;

      case 'ui.openMain':
        _requireNativeWorker(pkg, source);
        if (uiOpenMainOverride != null) {
          await uiOpenMainOverride!(pkg.id);
        }
        return true;

      case 'timer.set':
        if (source != ExtEndpointSource.worker) {
          throw const _BridgeDeniedException(
            'worker_required',
            '定时器仅可在扩展后台脚本中使用',
          );
        }
        final rawSec = (params['intervalSeconds'] as num?)?.toInt();
        if (rawSec == null) {
          throw const _BridgeDeniedException(
            'invalid_args',
            '缺少 intervalSeconds 参数',
          );
        }
        final clamped = rawSec.clamp(5, 3600);
        if (timerSetOverride != null) {
          await timerSetOverride!(pkg.id, clamped);
        }
        return clamped;

      case 'timer.clear':
        if (source != ExtEndpointSource.worker) {
          throw const _BridgeDeniedException(
            'worker_required',
            '定时器仅可在扩展后台脚本中使用',
          );
        }
        if (timerClearOverride != null) {
          await timerClearOverride!(pkg.id);
        }
        return true;

      default:
        throw _BridgeDeniedException('unknown_method', '不支持的方法：$method');
    }
  }

  Future<Map<String, dynamic>> _hostInfo() async {
    if (hostInfoOverride != null) {
      return hostInfoOverride!();
    }
    var appVersion = '';
    try {
      final info = await PackageInfo.fromPlatform();
      appVersion = '${info.version}+${info.buildNumber}';
    } catch (_) {
      appVersion = '';
    }
    String deviceId = '';
    try {
      deviceId = await TronDeviceId.get();
    } catch (_) {
      deviceId = '';
    }
    return <String, dynamic>{
      'apiVersion': kExtHostApiVersion,
      'platform': defaultTargetPlatform.name,
      'appVersion': appVersion,
      'loggedIn': JwglAuth.instance.isLoggedIn,
      'studentId': JwglAuth.instance.activeAccount,
      'deviceId': deviceId,
    };
  }

  Future<Map<String, dynamic>> _handleNetRequest(
    Map<String, dynamic> params,
  ) async {
    final scope = '${params['scope'] ?? ''}'.trim();
    if (scope != 'tronclass') {
      throw _BridgeDeniedException('invalid_scope', '不允许的网络作用域：$scope');
    }

    final method = '${params['method'] ?? 'GET'}'.trim().toUpperCase();
    if (!_allowedHttpMethods.contains(method)) {
      throw _BridgeDeniedException('invalid_method', '不支持的请求方法：$method');
    }

    final rawPath = '${params['path'] ?? ''}'.trim();
    final uri = validateTronclassApiPath(rawPath);

    final override = tronclassRequestOverride;
    if (override != null) {
      final res = await override(method, uri, params['body']);
      return <String, dynamic>{'status': res.status, 'body': res.body};
    }

    if (!JwglAuth.instance.isLoggedIn) {
      await JwglAuth.instance.restore().catchError((Object _) => false);
    }

    if (!JwglAuth.instance.isLoggedIn) {
      throw const _BridgeDeniedException(
        'auth_required',
        '请先登录一网畅学，可回到「我的」登录后重试',
      );
    }

    final ok = await TronclassAuth.instance.ensureLoggedIn();
    final client = TronclassAuth.instance.client;
    if (!ok || client == null) {
      throw const _BridgeDeniedException(
        'auth_required',
        '一网畅学登录已失效，请回到「我的」重新登录',
      );
    }

    final resp = method == 'GET'
        ? await client.getApi(uri)
        : await client.sendJson(
            uri,
            method: method,
            data: _normalizeBody(params['body']),
          );
    return <String, dynamic>{
      'status': resp.statusCode ?? 0,
      'body': resp.data ?? '',
    };
  }

  static Map<String, dynamic> _normalizeBody(Object? body) {
    if (body is Map) {
      return body.map((k, v) => MapEntry(k.toString(), v));
    }
    return const <String, dynamic>{};
  }

  /// 严格校验一网畅学代理路径，防止 SSRF / 路径穿越 / 注入。
  static Uri validateTronclassApiPath(String rawPath) {
    if (rawPath.isEmpty ||
        !rawPath.startsWith('/api/') ||
        rawPath.contains('..') ||
        rawPath.contains('\\') ||
        RegExp(r'\s').hasMatch(rawPath)) {
      throw const _BridgeDeniedException(
        'invalid_path',
        '仅允许访问 /api/ 下的合法相对路径',
      );
    }
    final Uri uri;
    try {
      uri = Uri.parse('https://${TronclassAuth.host}$rawPath');
    } catch (_) {
      throw const _BridgeDeniedException('invalid_path', '请求路径解析失败');
    }
    if (uri.scheme != 'https' ||
        uri.host != TronclassAuth.host ||
        !uri.path.startsWith('/api/')) {
      throw const _BridgeDeniedException('invalid_path', '目标地址超出允许范围');
    }
    return uri;
  }

  /// 校验公网只读 GET 地址：仅允许 HTTPS 且域名在 `manifest.allowedHosts` 白名单内。
  static Uri validatePublicGetUri(String rawUrl, Set<String> allowedHosts) {
    final uri = validateHttpsUri(rawUrl);
    final host = uri.host.toLowerCase();
    if (!allowedHosts.contains(host)) {
      throw _BridgeDeniedException('host_denied', '域名未在允许列表中：$host');
    }
    return uri;
  }

  /// 校验外部打开的网页地址：仅允许合法 HTTPS 链接且禁止携带 userInfo。
  static Uri validateHttpsUri(String rawUrl) {
    final trimmed = rawUrl.trim();
    final uri = Uri.tryParse(trimmed);
    if (uri == null ||
        uri.scheme.toLowerCase() != 'https' ||
        uri.host.trim().isEmpty ||
        uri.userInfo.isNotEmpty) {
      throw const _BridgeDeniedException('invalid_url', '仅允许合法的 HTTPS 链接');
    }
    return uri;
  }

  Future<Map<String, dynamic>> _handlePublicGet(
    ExtPackage pkg,
    Map<String, dynamic> params,
  ) async {
    final uri = validatePublicGetUri(
      '${params['url'] ?? ''}',
      pkg.allowedHosts,
    );
    final override = publicGetOverride;
    if (override != null) {
      final res = await override(uri);
      return <String, dynamic>{'status': res.status, 'body': res.body};
    }
    final resp = await ApiClient.dio.get<String>(
      uri.toString(),
      options: Options(
        responseType: ResponseType.plain,
        validateStatus: (_) => true,
      ),
    );
    return <String, dynamic>{
      'status': resp.statusCode ?? 0,
      'body': resp.data ?? '',
    };
  }

  Future<Map<String, dynamic>> _handleDataCourses(
    Map<String, dynamic> params,
  ) async {
    final syncIfMissing = params['syncIfMissing'] == true;
    final forceSync = params['forceSync'] == true;
    final override = coursesOverride;
    if (override != null) {
      return override(syncIfMissing: syncIfMissing, forceSync: forceSync);
    }

    final studentId = JwglAuth.instance.activeAccount.trim();
    if (!SchoolScheduleRepository.instance.hasData) {
      await SchoolScheduleRepository.instance.loadCachedOnly().catchError(
        (Object _) {},
      );
    }

    var enrolled = await CourseRepository.loadCache(
      username: studentId.isEmpty ? null : studentId,
    ).catchError((Object _) => null);
    var grades = await GradeRepository.loadCache().catchError(
      (Object _) => null,
    );

    if ((forceSync ||
            (syncIfMissing && (enrolled == null || grades == null))) &&
        studentId.isNotEmpty) {
      var client = JwglAuth.instance.client;
      if (client == null) {
        await JwglAuth.instance.restore().catchError((Object _) => false);
        client = JwglAuth.instance.client;
      }
      if (client != null) {
        if (forceSync || enrolled == null) {
          try {
            enrolled = await CourseRepository.refresh(client);
          } catch (_) {}
        }
        if (forceSync || grades == null) {
          try {
            grades = await GradeRepository.refresh(client);
          } catch (_) {}
        }
      }
    }

    final schoolCourses = SchoolScheduleRepository.instance.courses;
    SchoolCourse? matchSchool(String name, String teacher) {
      final cleanName = name.trim().toLowerCase();
      final cleanTeacher = teacher.trim().toLowerCase();
      SchoolCourse? fallback;
      for (final sc in schoolCourses) {
        if (sc.courseName.trim().toLowerCase() != cleanName) continue;
        if (cleanTeacher.isNotEmpty &&
            sc.teacherName.trim().toLowerCase() == cleanTeacher) {
          return sc;
        }
        fallback ??= sc;
      }
      return fallback;
    }

    return <String, dynamic>{
      'loggedIn': JwglAuth.instance.isLoggedIn,
      'studentId': studentId,
      'enrolled': enrolled == null
          ? null
          : <String, dynamic>{
              'termLabel': enrolled.termLabel,
              'courses': <Map<String, dynamic>>[
                for (final c in enrolled.courses)
                  (() {
                    final teacher = (c.teacher ?? '').trim();
                    final sc =
                        (c.courseCode.isEmpty ||
                            c.courseKind.isEmpty ||
                            c.credit == null)
                        ? matchSchool(c.name, teacher)
                        : null;
                    return <String, dynamic>{
                      'name': c.name,
                      'teacher': teacher,
                      'courseCode': c.courseCode.isNotEmpty
                          ? c.courseCode
                          : (sc?.courseCode ?? ''),
                      'courseKind': c.courseKind.isNotEmpty
                          ? c.courseKind
                          : (sc?.courseType ?? ''),
                      'credit': c.credit ?? double.tryParse(sc?.credit ?? ''),
                    };
                  })(),
              ],
            },
      'grades': <Map<String, dynamic>>[
        if (grades != null)
          for (final g in grades.grades)
            <String, dynamic>{
              'name': g.name,
              'teacher': g.teacher,
              'code': g.code,
              'courseKind': g.courseKind,
              'credit': g.credit,
              'termLabel': g.termLabel,
            },
      ],
    };
  }

  Future<bool> _handleBrowserOpen(
    ExtPackage pkg,
    Map<String, dynamic> params,
  ) async {
    final uri = validateHttpsUri('${params['url'] ?? ''}');
    final title = '${params['title'] ?? pkg.name}'.trim();
    final effectiveTitle = title.isEmpty ? pkg.name : title;
    final external = params['external'] == true;
    final pluginHandler = openBrowserForPluginOverride;
    if (pluginHandler != null) {
      await pluginHandler(
        pkg.id,
        uri,
        title: effectiveTitle,
        external: external,
      );
      return true;
    }
    final handler = openBrowserOverride;
    if (handler == null) {
      throw const _BridgeDeniedException('unavailable', '当前上下文不支持打开网页');
    }
    await handler(uri, title: effectiveTitle, external: external);
    return true;
  }

  void _requireNativeWorker(ExtPackage pkg, ExtEndpointSource source) {
    if (!pkg.isNativeUi) {
      throw const _BridgeDeniedException(
        'native_ui_required',
        '该扩展未启用原生声明式界面模式（uiMode: "native"）',
      );
    }
    if (source != ExtEndpointSource.worker) {
      throw const _BridgeDeniedException(
        'worker_required',
        '原生界面描述仅可由扩展后台 Worker 下发',
      );
    }
  }

  void _validateNativePayload(Map<String, dynamic> params) {
    try {
      validateExtNativePayloadSize(params);
    } on ExtNativePayloadTooLargeException catch (e) {
      throw _BridgeDeniedException('payload_too_large', e.toString());
    }
  }
}

class _BridgeDeniedException implements Exception {
  const _BridgeDeniedException(this.code, this.message);

  final String code;
  final String message;
}
