import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../data/app_exception.dart';
import '../../data/auth/jwgl_auth.dart';
import '../../data/calendar/calendar_service.dart';
import '../../data/campus_places.dart';
import '../../data/ext/ext_models.dart';
import '../../data/ext/ext_native_ui_models.dart';
import '../../data/ext/ext_store.dart';
import '../../data/geo/radar_location.dart';
import '../../data/http/api_client.dart';
import '../../data/jwc/classroom_api.dart';
import '../../data/jwc/course_repository.dart';
import '../../data/jwc/grade_repository.dart';
import '../../data/jwc/school_schedule_store.dart';
import '../../data/notice_source.dart';
import 'ext_notifications.dart';
import 'ext_sso_helper.dart';

/// 调用来源：无头后台 Worker 或可见 UI 界面。
enum ExtEndpointSource { worker, ui }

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
typedef ExtCalendarFn = Future<Map<String, dynamic>> Function();
typedef ExtNoticesFn = Future<NoticeFeed?> Function();
typedef ExtCoursesFn = Future<Map<String, dynamic>> Function({
  required bool syncIfMissing,
  required bool forceSync,
  required bool includeHistory,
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
typedef ExtNetFetchFn =
    Future<({int status, Map<String, List<String>> headers, String body})>
    Function(
      String method,
      Uri uri,
      Map<String, String> headers,
      Object? body,
      bool followRedirects,
    );
typedef ExtNetFetchBinaryFn =
    Future<
      ({
        int status,
        Map<String, List<String>> headers,
        Uint8List bytes,
        bool truncated,
      })
    >
    Function(
      String method,
      Uri uri,
      Map<String, String> headers,
      Object? body,
      bool followRedirects,
      int maxBytes,
      int timeoutMs,
      bool allowPartial,
    );
typedef ExtSsoExchangeFn = Future<ExtSsoExchangeResult> Function(
  Uri authorizeUri,
  String callbackPrefix,
  Set<String> allowedHosts,
);
typedef ExtWebAuthFn = Future<String?> Function(
  Uri uri, {
  required String callbackPrefix,
  required Set<String> allowedHosts,
  required String title,
});
typedef ExtWebAuthForPluginFn = Future<String?> Function(
  String pluginId,
  Uri uri, {
  required String callbackPrefix,
  required Set<String> allowedHosts,
  required String title,
});
typedef ExtUiOpenWebPageFn = Future<void> Function(
  String pluginId,
  String title,
);
typedef ExtUiCloseWebPageFn = Future<void> Function(String pluginId);
typedef ExtUiConfirmFn = Future<bool> Function(
  String pluginId, {
  required String title,
  String? message,
  required String confirmLabel,
  required String cancelLabel,
  required ExtNativeTone tone,
});

/// `LitangBridge` v1 能力网关与 HTML 沙箱注入器。
///
/// 安全约束：
/// - 注入严格 CSP，禁止插件内联页面直接发起任何网络请求或外链导航；
/// - 所有原生能力按 `manifest.permissions` 逐项鉴权；
/// - `net.fetch` / `net.publicGet` 仅代理声明在 `allowedHosts` 白名单内的 HTTPS 域名，且绝不透传密码/TGT。
class ExtBridge {
  ExtBridge({
    ExtStore? store,
    Dio? httpClient,
    this.isPermissionGrantedOverride,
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
    this.calendarOverride,
    this.noticesOverride,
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
    this.netFetchOverride,
    this.netFetchBinaryOverride,
    this.ssoExchangeOverride,
    this.webAuthOverride,
    this.webAuthForPluginOverride,
    this.uiOpenWebPageOverride,
    this.uiCloseWebPageOverride,
    this.uiConfirmOverride,
  }) : _store = store ?? ExtStore.instance,
       _httpClient = httpClient ?? ApiClient.dio;

  final bool Function(String pluginId, ExtPermission permission)?
  isPermissionGrantedOverride;
  final ExtStore _store;
  final Dio _httpClient;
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
  final ExtCalendarFn? calendarOverride;
  final ExtNoticesFn? noticesOverride;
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
  final ExtNetFetchFn? netFetchOverride;
  final ExtNetFetchBinaryFn? netFetchBinaryOverride;
  final ExtSsoExchangeFn? ssoExchangeOverride;
  final ExtWebAuthFn? webAuthOverride;
  final ExtWebAuthForPluginFn? webAuthForPluginOverride;
  final ExtUiOpenWebPageFn? uiOpenWebPageOverride;
  final ExtUiCloseWebPageFn? uiCloseWebPageOverride;
  final ExtUiConfirmFn? uiConfirmOverride;

  static final RegExp _sensitiveStorageKeyPattern = RegExp(
    r'(cookie|session|token|auth|secret|credential|jwt|password|ticket)',
    caseSensitive: false,
  );

  /// 敏感键名一律强制走加密存储，避免明文落盘。
  static bool isSensitiveStorageKey(String key) =>
      _sensitiveStorageKeyPattern.hasMatch(key.trim());

  static const int _maxRedirects = 5;

  static const Set<String> _forbiddenFetchHeaders = <String>{
    'host',
    'content-length',
    'transfer-encoding',
    'connection',
  };

  static const Set<String> _sensitiveRedirectHeaders = <String>{
    'authorization',
    'cookie',
    'proxy-authorization',
  };

  static const String pluginCsp =
      "default-src 'none'; script-src 'unsafe-inline'; "
      "style-src 'unsafe-inline'; img-src data: blob:; media-src data: blob:; "
      "connect-src 'none'; object-src 'none'; frame-src 'none'; "
      "base-uri 'none'; form-action 'none';";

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
    if (permission.isHighRisk &&
        isPermissionGrantedOverride?.call(pkg.id, permission) != true) {
      throw _BridgeDeniedException(
        'permission_denied',
        '高敏权限未开启，请在扩展详情中授权：${permission.code}',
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
        return _hostInfo(pkg);

      case 'data.profile':
        _requirePermission(pkg, ExtPermission.dataProfile);
        return _handleDataProfile();

      case 'data.calendar':
        _requirePermission(pkg, ExtPermission.dataCalendar);
        return _handleDataCalendar();

      case 'data.places':
        _requirePermission(pkg, ExtPermission.dataPlaces);
        return _handleDataPlaces(params);

      case 'data.notices':
        _requirePermission(pkg, ExtPermission.dataNotices);
        return _handleDataNotices(params);

      case 'net.publicGet':
        _requirePermission(pkg, ExtPermission.netPublic);
        return _handlePublicGet(pkg, params);

      case 'net.fetch':
        _requirePermission(pkg, ExtPermission.netFetch);
        return _handleNetFetch(pkg, params);

      case 'auth.exchangeSso':
        _requirePermission(pkg, ExtPermission.authSso);
        return _handleExchangeSso(pkg, params);

      case 'web.openAuthFlow':
        _requirePermission(pkg, ExtPermission.webAuth);
        _requireForegroundUi(pkg, source, '网页授权仅可在扩展可见界面中调用');
        return _handleWebAuthFlow(pkg, params);

      case 'data.courses':
        _requirePermission(pkg, ExtPermission.dataCourses);
        return _handleDataCourses(pkg, params);

      case 'browser.open':
        _requirePermission(pkg, ExtPermission.browserOpen);
        _requireForegroundUi(pkg, source, '网页跳转仅可在扩展可见界面中调用');
        return _handleBrowserOpen(pkg, params);

      case 'storage.get':
        _requirePermission(pkg, ExtPermission.storage);
        final key = '${params['key'] ?? ''}'.trim();
        if (key.isEmpty) {
          throw const _BridgeDeniedException('invalid_args', '缺少 key 参数');
        }
        final accountScoped = params['accountScoped'] == true;
        final secure = params['secure'] == true || isSensitiveStorageKey(key);
        return _store.readKv(
          pkg.id,
          key,
          accountScoped: accountScoped,
          secure: secure,
        );

      case 'storage.set':
        _requirePermission(pkg, ExtPermission.storage);
        final key = '${params['key'] ?? ''}'.trim();
        if (key.isEmpty) {
          throw const _BridgeDeniedException('invalid_args', '缺少 key 参数');
        }
        final accountScoped = params['accountScoped'] == true;
        final secure = params['secure'] == true || isSensitiveStorageKey(key);
        await _store.writeKv(
          pkg.id,
          key,
          params['value'],
          accountScoped: accountScoped,
          secure: secure,
        );
        if (secure) {
          await _store.removeKv(
            pkg.id,
            key,
            accountScoped: accountScoped,
            secure: false,
          );
        }
        return true;

      case 'storage.remove':
        _requirePermission(pkg, ExtPermission.storage);
        final key = '${params['key'] ?? ''}'.trim();
        if (key.isEmpty) {
          throw const _BridgeDeniedException('invalid_args', '缺少 key 参数');
        }
        final accountScoped = params['accountScoped'] == true;
        final secure = params['secure'] == true || isSensitiveStorageKey(key);
        await _store.removeKv(
          pkg.id,
          key,
          accountScoped: accountScoped,
          secure: secure,
        );
        if (secure) {
          await _store.removeKv(
            pkg.id,
            key,
            accountScoped: accountScoped,
            secure: false,
          );
        }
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

      case 'ui.openWebPage':
        _requireNativeWorker(pkg, source);
        if (!pkg.hasWebUi) {
          throw const _BridgeDeniedException('web_ui_missing', '扩展未包含内嵌网页视图');
        }
        final webTitle = '${params['title'] ?? pkg.name}'.trim();
        if (uiOpenWebPageOverride != null) {
          await uiOpenWebPageOverride!(
            pkg.id,
            webTitle.isEmpty ? pkg.name : webTitle,
          );
        }
        return true;

      case 'ui.closeWebPage':
        _requireNativeWorker(pkg, source);
        if (uiCloseWebPageOverride != null) {
          await uiCloseWebPageOverride!(pkg.id);
        }
        return true;

      case 'ui.confirm':
        _requireForegroundUi(pkg, source, '确认弹窗仅可在扩展界面前台可见时调用');
        final rawTitle = '${params['title'] ?? ''}'.trim();
        final rawMsg = '${params['message'] ?? ''}'.trim();
        if (rawTitle.isEmpty && rawMsg.isEmpty) {
          throw const _BridgeDeniedException('invalid_args', '缺少确认弹窗标题或内容');
        }
        final rawConfirm = '${params['confirmLabel'] ?? ''}'.trim();
        final rawCancel = '${params['cancelLabel'] ?? ''}'.trim();
        final handler = uiConfirmOverride;
        if (handler == null) {
          throw const _BridgeDeniedException('unavailable', '当前上下文不支持确认弹窗');
        }
        final ok = await handler(
          pkg.id,
          title: rawTitle.isEmpty ? '确认' : rawTitle,
          message: rawMsg.isEmpty ? null : rawMsg,
          confirmLabel: rawConfirm.isEmpty ? '确认' : rawConfirm,
          cancelLabel: rawCancel.isEmpty ? '取消' : rawCancel,
          tone: ExtNativeTone.parse(
            params['tone'],
            fallback: ExtNativeTone.accent,
          ),
        );
        return <String, dynamic>{'confirmed': ok};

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

  bool _canReadProfile(ExtPackage pkg) =>
      pkg.hasPermission(ExtPermission.dataProfile);

  Future<Map<String, dynamic>> _hostInfo(ExtPackage pkg) async {
    final canProfile = _canReadProfile(pkg);
    if (hostInfoOverride != null) {
      final info = Map<String, dynamic>.from(await hostInfoOverride!());
      if (!canProfile) {
        info['studentId'] = '';
      }
      return info;
    }
    var appVersion = '';
    try {
      final info = await PackageInfo.fromPlatform();
      appVersion = '${info.version}+${info.buildNumber}';
    } catch (_) {
      appVersion = '';
    }
    return <String, dynamic>{
      'apiVersion': kExtHostApiVersion,
      'schemaVersion': kExtSchemaVersion,
      'platform': defaultTargetPlatform.name,
      'appVersion': appVersion,
      'loggedIn': JwglAuth.instance.isLoggedIn,
      'studentId': canProfile ? JwglAuth.instance.activeAccount : '',
    };
  }

  Future<Map<String, dynamic>> _handleDataProfile() async {
    if (hostInfoOverride != null) {
      final info = await hostInfoOverride!();
      return <String, dynamic>{
        'loggedIn': info['loggedIn'] == true,
        'studentId': '${info['studentId'] ?? ''}',
      };
    }
    return <String, dynamic>{
      'loggedIn': JwglAuth.instance.isLoggedIn,
      'studentId': JwglAuth.instance.activeAccount,
    };
  }

  Future<Map<String, dynamic>> _handleDataCalendar() async {
    final override = calendarOverride;
    if (override != null) return override();
    if (CalendarService.instance.calendar == null) {
      await CalendarService.instance.load(refreshRemote: false);
    }
    final cal = CalendarService.instance.calendar;
    final term = cal?.currentTerm;
    final vacation = term?.vacation;
    return <String, dynamic>{
      'academicYear': cal?.academicYear ?? '',
      'currentWeek': cal?.currentWeek,
      'term': term == null
          ? null
          : <String, dynamic>{
              'id': term.id,
              'label': term.label,
              'startDate': term.week1Monday.toIso8601String(),
              'endDate': term.endDate.toIso8601String(),
              'weeks': term.totalWeeks,
            },
      'vacation': vacation == null
          ? null
          : <String, dynamic>{
              'name': vacation.name,
              'startDate': vacation.start.toIso8601String(),
              'endDate': vacation.end.toIso8601String(),
            },
    };
  }

  Future<Map<String, dynamic>> _handleDataPlaces(
    Map<String, dynamic> params,
  ) async {
    final query = '${params['query'] ?? ''}'.trim().toLowerCase();
    final limit = ((params['limit'] as num?)?.toInt() ?? 100).clamp(1, 250);
    final matched = query.isEmpty
        ? kCampusPlaces
        : kCampusPlaces
              .where((p) => p.name.toLowerCase().contains(query))
              .toList(growable: false);
    final items = matched.take(limit).toList(growable: false);
    return <String, dynamic>{
      'total': matched.length,
      'items': <Map<String, dynamic>>[
        for (final p in items)
          <String, dynamic>{'name': p.name, 'x': p.anchor.dx, 'y': p.anchor.dy},
      ],
    };
  }

  Future<Map<String, dynamic>> _handleDataNotices(
    Map<String, dynamic> params,
  ) async {
    final feed =
        await (noticesOverride?.call() ?? RemoteNoticeSource.readCachedFeed());
    if (feed == null) {
      return <String, dynamic>{
        'total': 0,
        'updatedAt': null,
        'items': const <Map<String, dynamic>>[],
      };
    }
    final query = '${params['query'] ?? ''}'.trim().toLowerCase();
    final kind = '${params['kind'] ?? ''}'.trim();
    final offset = ((params['offset'] as num?)?.toInt() ?? 0).clamp(0, 100000);
    final limit = ((params['limit'] as num?)?.toInt() ?? 20).clamp(1, 50);
    final filtered = feed.notices
        .where((n) {
          if (kind.isNotEmpty && kind != '全部' && n.kind != kind) return false;
          if (query.isEmpty) return true;
          return n.title.toLowerCase().contains(query) ||
              n.dept.toLowerCase().contains(query) ||
              n.kind.toLowerCase().contains(query);
        })
        .toList(growable: false);
    final slice = filtered.skip(offset).take(limit);
    return <String, dynamic>{
      'total': filtered.length,
      'updatedAt': feed.fetchedAt?.toIso8601String(),
      'items': <Map<String, dynamic>>[
        for (final n in slice)
          <String, dynamic>{
            'title': n.title,
            'dept': n.dept,
            'kind': n.kind,
            'scope': n.scope,
            'date': n.publishedAt?.toIso8601String(),
            'url': n.url,
          },
      ],
    };
  }

  /// 校验公网只读 GET 地址：仅允许 HTTPS 且域名在 `manifest.allowedHosts` 白名单内。
  static Uri validatePublicGetUri(String rawUrl, Set<String> allowedHosts) {
    final uri = validateHttpsUri(rawUrl);
    final host = uri.host.toLowerCase();
    if (!ExtPackage.isHostAllowed(host, allowedHosts)) {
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
    final res = await _requestBinaryWithWhitelistedRedirects(
      pkg,
      method: 'GET',
      initialUri: uri,
      followRedirects: true,
      maxBytes: kExtMaxPackageBytes,
      timeoutMs: 15000,
      allowPartial: false,
    );
    return <String, dynamic>{
      'status': res.status,
      'body': utf8.decode(res.bytes, allowMalformed: true),
    };
  }

  void _requireForegroundUi(
    ExtPackage pkg,
    ExtEndpointSource source,
    String workerDeniedMsg,
  ) {
    if (source != ExtEndpointSource.ui) {
      if (!pkg.isNativeUi) {
        throw _BridgeDeniedException('ui_required', workerDeniedMsg);
      }
      if (!(isNativeUiActiveOverride?.call(pkg.id) ?? false)) {
        throw const _BridgeDeniedException('ui_inactive', '仅可在扩展界面前台可见时执行此操作');
      }
    }
  }

  Future<Map<String, dynamic>> _handleNetFetch(
    ExtPackage pkg,
    Map<String, dynamic> params,
  ) async {
    final uri = validatePublicGetUri(
      '${params['url'] ?? ''}',
      pkg.allowedHosts,
    );
    final method = '${params['method'] ?? 'GET'}'.trim().toUpperCase();
    if (!_allowedHttpMethods.contains(method)) {
      throw _BridgeDeniedException('invalid_method', '不支持的请求方法：$method');
    }
    final headers = <String, String>{};
    final rawHeaders = params['headers'];
    if (rawHeaders is Map) {
      for (final entry in rawHeaders.entries) {
        final key = entry.key.toString().trim();
        if (key.isEmpty || _forbiddenFetchHeaders.contains(key.toLowerCase())) {
          continue;
        }
        headers[key] = '${entry.value ?? ''}';
      }
    }
    final followRedirects = params['followRedirects'] != false;
    final body = params['body'];
    final rawResponseType = '${params['responseType'] ?? 'text'}'
        .trim()
        .toLowerCase();
    if (rawResponseType != 'text' && rawResponseType != 'base64') {
      throw _BridgeDeniedException(
        'invalid_args',
        '不支持的 responseType：$rawResponseType',
      );
    }

    final rawMaxBytes = (params['maxBytes'] as num?)?.toInt();
    final maxBytes = (rawMaxBytes ?? kExtMaxPackageBytes).clamp(
      1,
      kExtMaxFetchBinaryBytes,
    );
    final rawTimeout = (params['timeoutMs'] as num?)?.toInt();
    final timeoutMs = (rawTimeout ?? 10000).clamp(500, 15000);
    final allowPartial = params['allowPartial'] == true;

    if (rawResponseType == 'base64') {
      final binOverride = netFetchBinaryOverride;
      if (binOverride != null) {
        final res = await binOverride(
          method,
          uri,
          headers,
          body,
          followRedirects,
          maxBytes,
          timeoutMs,
          allowPartial,
        );
        return <String, dynamic>{
          'status': res.status,
          'headers': res.headers,
          'body': '',
          'bodyBase64': base64Encode(res.bytes),
          'bytesRead': res.bytes.length,
          'truncated': res.truncated,
        };
      }

      final res = await _requestBinaryWithWhitelistedRedirects(
        pkg,
        method: method,
        initialUri: uri,
        headers: headers,
        body: body,
        followRedirects: followRedirects,
        maxBytes: maxBytes,
        timeoutMs: timeoutMs,
        allowPartial: allowPartial,
      );
      return <String, dynamic>{
        'status': res.status,
        'headers': res.headers,
        'body': '',
        'bodyBase64': base64Encode(res.bytes),
        'bytesRead': res.bytes.length,
        'truncated': res.truncated,
      };
    }

    final override = netFetchOverride;
    if (override != null) {
      final res = await override(method, uri, headers, body, followRedirects);
      return <String, dynamic>{
        'status': res.status,
        'headers': res.headers,
        'body': res.body,
      };
    }

    final res = await _requestBinaryWithWhitelistedRedirects(
      pkg,
      method: method,
      initialUri: uri,
      headers: headers,
      body: body,
      followRedirects: followRedirects,
      maxBytes: kExtMaxPackageBytes,
      timeoutMs: timeoutMs,
      allowPartial: false,
    );
    return <String, dynamic>{
      'status': res.status,
      'headers': res.headers,
      'body': utf8.decode(res.bytes, allowMalformed: true),
    };
  }

  Future<
    ({
      int status,
      Map<String, List<String>> headers,
      Uint8List bytes,
      bool truncated,
    })
  >
  _requestBinaryWithWhitelistedRedirects(
    ExtPackage pkg, {
    required String method,
    required Uri initialUri,
    Map<String, String> headers = const <String, String>{},
    Object? body,
    required bool followRedirects,
    required int maxBytes,
    required int timeoutMs,
    required bool allowPartial,
  }) async {
    var currentMethod = method;
    var currentUri = initialUri;
    var currentHeaders = Map<String, String>.from(headers);
    var currentBody = currentMethod == 'GET' ? null : body;
    final cancelToken = CancelToken();
    final deadline = DateTime.now().add(Duration(milliseconds: timeoutMs));

    for (var hop = 0; hop <= _maxRedirects; hop++) {
      final remaining = deadline.difference(DateTime.now());
      if (remaining <= Duration.zero) {
        throw const AppException(AppFailure.network, '请求超时，请检查网络后重试');
      }

      final Response<ResponseBody> resp;
      final headerTimer = Timer(remaining, () {
        if (!cancelToken.isCancelled) {
          cancelToken.cancel('header_timeout');
        }
      });
      try {
        resp = await _httpClient.requestUri<ResponseBody>(
          currentUri,
          data: currentMethod == 'GET' ? null : currentBody,
          cancelToken: cancelToken,
          options: Options(
            method: currentMethod,
            headers: currentHeaders.isEmpty ? null : currentHeaders,
            followRedirects: false,
            receiveTimeout: remaining,
            extra: (hop > 0 || currentMethod != 'GET')
                ? const <String, dynamic>{'skipRetry': true}
                : null,
            responseType: ResponseType.stream,
            validateStatus: (_) => true,
          ),
        );
      } on DioException catch (e) {
        if (e.type == DioExceptionType.cancel) {
          throw const AppException(AppFailure.network, '请求超时，请检查网络后重试');
        }
        rethrow;
      } finally {
        headerTimer.cancel();
      }

      final code = resp.statusCode ?? 0;
      final location = resp.headers.value('location')?.trim();
      final isRedirect =
          code == 301 ||
          code == 302 ||
          code == 303 ||
          code == 307 ||
          code == 308;
      if (followRedirects &&
          isRedirect &&
          location != null &&
          location.isNotEmpty) {
        final sub = resp.data?.stream.listen((_) {}, onError: (_) {});
        await sub?.cancel();
        if (hop == _maxRedirects) {
          throw const _BridgeDeniedException('too_many_redirects', '重定向次数过多');
        }
        final nextUri = currentUri.resolve(location);
        validatePublicGetUri(nextUri.toString(), pkg.allowedHosts);
        if (nextUri.host.toLowerCase() != currentUri.host.toLowerCase() ||
            nextUri.port != currentUri.port) {
          currentHeaders.removeWhere(
            (k, _) => _sensitiveRedirectHeaders.contains(k.toLowerCase()),
          );
        }
        if (code == 303 ||
            ((code == 301 || code == 302) && currentMethod == 'POST')) {
          currentMethod = 'GET';
          currentBody = null;
        }
        currentUri = nextUri;
        continue;
      }

      final outHeaders = <String, List<String>>{};
      resp.headers.forEach((name, values) {
        outHeaders[name.toLowerCase()] = List<String>.from(values);
      });

      final stream = resp.data?.stream;
      if (stream == null) {
        return (
          status: code,
          headers: outHeaders,
          bytes: Uint8List(0),
          truncated: false,
        );
      }

      final builder = BytesBuilder(copy: false);
      final completer = Completer<({Uint8List bytes, bool truncated})>();
      StreamSubscription<Uint8List>? sub;
      Timer? timer;

      void finishWith(bool truncated) {
        if (completer.isCompleted) return;
        timer?.cancel();
        if (truncated && !cancelToken.isCancelled) {
          cancelToken.cancel('bounded_read_done');
        }
        completer.complete((bytes: builder.takeBytes(), truncated: truncated));
        if (sub != null) {
          unawaited(sub.cancel().catchError((Object _) {}));
        }
      }

      void failWith(Object error) {
        if (completer.isCompleted) return;
        timer?.cancel();
        if (!cancelToken.isCancelled) {
          cancelToken.cancel('bounded_read_failed');
        }
        completer.completeError(error);
        if (sub != null) {
          unawaited(sub.cancel().catchError((Object _) {}));
        }
      }

      final streamRemaining = deadline.difference(DateTime.now());
      if (streamRemaining <= Duration.zero) {
        finishWith(false);
        throw const AppException(AppFailure.network, '请求超时，请检查网络后重试');
      }

      timer = Timer(streamRemaining, () {
        if (completer.isCompleted) return;
        if (allowPartial && builder.length > 0) {
          finishWith(true);
        } else {
          failWith(const AppException(AppFailure.network, '请求超时，请检查网络后重试'));
        }
      });

      sub = stream.listen(
        (chunk) {
          if (completer.isCompleted) return;
          final room = maxBytes - builder.length;
          if (chunk.length > room) {
            if (!allowPartial) {
              failWith(
                const _BridgeDeniedException(
                  'response_too_large',
                  '响应内容超出体积上限',
                ),
              );
              return;
            }
            if (room > 0) {
              builder.add(Uint8List.sublistView(chunk, 0, room));
            }
            finishWith(true);
          } else {
            builder.add(chunk);
          }
        },
        onError: (Object err, StackTrace st) {
          if (completer.isCompleted) return;
          timer?.cancel();
          if (allowPartial &&
              builder.length > 0 &&
              err is DioException &&
              (err.type == DioExceptionType.receiveTimeout ||
                  err.type == DioExceptionType.cancel)) {
            finishWith(true);
            return;
          }
          completer.completeError(err, st);
        },
        onDone: () {
          finishWith(false);
        },
        cancelOnError: true,
      );

      final result = await completer.future;
      return (
        status: code,
        headers: outHeaders,
        bytes: result.bytes,
        truncated: result.truncated,
      );
    }

    throw const _BridgeDeniedException('too_many_redirects', '重定向次数过多');
  }

  Future<Map<String, dynamic>> _handleExchangeSso(
    ExtPackage pkg,
    Map<String, dynamic> params,
  ) async {
    final authorizeUri = validateHttpsUri('${params['authorizeUrl'] ?? ''}');
    final authHost = authorizeUri.host.toLowerCase();
    if (!ExtSsoHelper.isUsstHost(authHost) &&
        !ExtPackage.isHostAllowed(authHost, pkg.allowedHosts)) {
      throw _BridgeDeniedException('host_denied', '域名未在允许列表中：$authHost');
    }
    final callbackPrefix = '${params['callbackPrefix'] ?? ''}'.trim();
    validatePublicGetUri(callbackPrefix, pkg.allowedHosts);

    final res =
        await (ssoExchangeOverride?.call(
              authorizeUri,
              callbackPrefix,
              pkg.allowedHosts,
            ) ??
            ExtSsoHelper.exchangeSso(
              authorizeUri: authorizeUri,
              callbackPrefix: callbackPrefix,
              allowedHosts: pkg.allowedHosts,
            ));
    return <String, dynamic>{
      'matched': res.matched,
      'callbackUrl': res.callbackUrl,
      'needsWebAuth': res.needsWebAuth,
      'reason': res.reason,
    };
  }

  Future<Map<String, dynamic>> _handleWebAuthFlow(
    ExtPackage pkg,
    Map<String, dynamic> params,
  ) async {
    final uri = validateHttpsUri('${params['url'] ?? ''}');
    final authHost = uri.host.toLowerCase();
    if (!ExtSsoHelper.isUsstHost(authHost) &&
        !ExtPackage.isHostAllowed(authHost, pkg.allowedHosts)) {
      throw _BridgeDeniedException('host_denied', '域名未在允许列表中：$authHost');
    }
    final callbackPrefix = '${params['callbackPrefix'] ?? ''}'.trim();
    validatePublicGetUri(callbackPrefix, pkg.allowedHosts);
    final title = '${params['title'] ?? '网页授权'}'.trim();
    final safeTitle = title.isEmpty ? '网页授权' : title;

    final String? callbackUrl;
    if (webAuthForPluginOverride != null) {
      callbackUrl = await webAuthForPluginOverride!(
        pkg.id,
        uri,
        callbackPrefix: callbackPrefix,
        allowedHosts: pkg.allowedHosts,
        title: safeTitle,
      );
    } else if (webAuthOverride != null) {
      callbackUrl = await webAuthOverride!(
        uri,
        callbackPrefix: callbackPrefix,
        allowedHosts: pkg.allowedHosts,
        title: safeTitle,
      );
    } else {
      throw const _BridgeDeniedException('unavailable', '当前上下文不支持打开网页授权');
    }
    return <String, dynamic>{'callbackUrl': callbackUrl};
  }

  Future<Map<String, dynamic>> _handleDataCourses(
    ExtPackage pkg,
    Map<String, dynamic> params,
  ) async {
    final syncIfMissing = params['syncIfMissing'] == true;
    final forceSync = params['forceSync'] == true;
    final includeHistory = params['includeHistory'] == true;
    if (includeHistory) {
      _requirePermission(pkg, ExtPermission.dataCourseHistory);
    }
    final canProfile = _canReadProfile(pkg);
    final override = coursesOverride;
    if (override != null) {
      final result = Map<String, dynamic>.from(
        await override(
          syncIfMissing: syncIfMissing,
          forceSync: forceSync,
          includeHistory: includeHistory,
        ),
      );
      if (!canProfile) result['studentId'] = '';
      if (!includeHistory) result['grades'] = const <Map<String, dynamic>>[];
      return result;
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
    var grades = includeHistory
        ? await GradeRepository.loadCache().catchError((Object _) => null)
        : null;

    if ((forceSync ||
            (syncIfMissing &&
                (enrolled == null || (includeHistory && grades == null)))) &&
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
        if (includeHistory && (forceSync || grades == null)) {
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
      'studentId': canProfile ? studentId : '',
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
                      'room': c.room.trim(),
                      'day': c.day,
                      'start': c.start,
                      'span': c.span,
                      'weeks': c.weeks,
                      'weeksText': c.weeksText.trim(),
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
