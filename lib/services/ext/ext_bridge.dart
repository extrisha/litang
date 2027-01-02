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
import '../../data/calendar/schedule_export.dart';
import '../../data/campus_places.dart';
import '../../data/ext/ext_models.dart';
import '../../data/ext/ext_native_ui_models.dart';
import '../../data/ext/ext_store.dart';
import '../../data/geo/radar_location.dart';
import '../../data/http/api_client.dart';
import '../../data/jwc/classroom_api.dart';
import '../../data/jwc/course_repository.dart';
import '../../data/jwc/grade_repository.dart';
import '../../data/jwc/jwgl_schedule.dart';
import '../../data/jwc/school_schedule_store.dart';
import '../../data/notice_source.dart';
import '../schedule_export_service.dart';
import 'ext_notifications.dart';
import 'ext_sso_helper.dart';

part 'ext_bridge_data.dart';
part 'ext_bridge_net.dart';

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
typedef ExtScanQrForPluginFn = Future<String?> Function(String pluginId);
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
typedef ExtScheduleFn = Future<Map<String, dynamic>> Function({
  required bool syncIfMissing,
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
    this.scanQrForPluginOverride,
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
    this.scheduleOverride,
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
  final ExtScanQrForPluginFn? scanQrForPluginOverride;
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
  final ExtScheduleFn? scheduleOverride;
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

  /// 校验公网只读 GET 地址：仅允许 HTTPS 且域名在 `manifest.allowedHosts` 白名单内。
  static Uri validatePublicGetUri(String rawUrl, Set<String> allowedHosts) =>
      _validatePublicGetUri(rawUrl, allowedHosts);

  /// 校验外部打开的网页地址：仅允许合法 HTTPS 链接且禁止携带 userInfo。
  static Uri validateHttpsUri(String rawUrl) => _validateHttpsUri(rawUrl);

  static const String pluginCsp =
      "default-src 'none'; script-src 'unsafe-inline'; "
      "style-src 'unsafe-inline'; img-src data: blob:; media-src data: blob:; "
      "connect-src 'none'; object-src 'none'; frame-src 'none'; "
      "base-uri 'none'; form-action 'none';";

  /// 多文件 ZIP 扩展沙箱 CSP（现代前端 + 图形渲染档）：
  /// 放行当前插件同源静态脚本/ESM/样式/图片/字体/音视频/本地 fetch、WASM 与 Web Worker，
  /// 继续禁止 `eval()`、外链与一切跨源网络直连。
  static String buildArchiveCsp({String selfSource = "'self'"}) =>
      "default-src 'none'; "
      "script-src $selfSource 'unsafe-inline' 'wasm-unsafe-eval'; "
      "style-src $selfSource 'unsafe-inline'; "
      "img-src $selfSource data: blob:; "
      "font-src $selfSource data: blob:; "
      "media-src $selfSource data: blob:; "
      "connect-src $selfSource data: blob:; "
      "worker-src $selfSource blob:; "
      "object-src 'none'; frame-src 'none'; "
      "base-uri $selfSource; form-action 'none';";

  static final RegExp _headOrCommentPattern = RegExp(
    r'<!--[\s\S]*?-->|<head\b[^>]*>',
    caseSensitive: false,
  );

  /// 为插件 HTML 注入严格的 CSP 头，阻断直连网络与外部资源加载；
  /// 可选内联 `LitangBridge` SDK，确保在 `initialUserScripts` 延迟生效的平台上也能同步就绪。
  ///
  /// 跳过 HTML 注释 `<!-- ... -->` 避免伪造注释中的 `<head>` 劫持注入位置。
  static String buildSandboxedHtml(
    String rawHtml, {
    String? sdkScript,
    String? csp,
  }) {
    final effectiveCsp = (csp != null && csp.trim().isNotEmpty)
        ? csp.trim()
        : pluginCsp;
    final meta =
        '<meta http-equiv="Content-Security-Policy" content="$effectiveCsp">';
    final sdkTag = (sdkScript != null && sdkScript.trim().isNotEmpty)
        ? '\n<script>\n$sdkScript\n</script>'
        : '';
    final injection = '\n$meta$sdkTag';
    for (final match in _headOrCommentPattern.allMatches(rawHtml)) {
      final token = match.group(0)!;
      if (token.startsWith('<!--')) continue;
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
    if (!set || set.size === 0) return false;
    set.forEach(function(fn) {
      try { fn(data); } catch (_) {}
    });
    return true;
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

      case 'assets.list':
        return _handleAssetsList(pkg, params);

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

      case 'data.schedule':
        _requirePermission(pkg, ExtPermission.dataSchedule);
        return _handleDataSchedule(params);

      case 'browser.open':
        _requirePermission(pkg, ExtPermission.browserOpen);
        _requireForegroundUi(pkg, source, '网页跳转仅可在扩展可见界面中调用');
        return _handleBrowserOpen(pkg, params);

      case 'storage.get':
        _requirePermission(pkg, ExtPermission.storage);
        final args = _parseStorageArgs(params);
        return _store.readKv(
          pkg.id,
          args.key,
          accountScoped: args.accountScoped,
          secure: args.secure,
        );

      case 'storage.set':
        _requirePermission(pkg, ExtPermission.storage);
        final args = _parseStorageArgs(params);
        await _store.writeKv(
          pkg.id,
          args.key,
          params['value'],
          accountScoped: args.accountScoped,
          secure: args.secure,
        );
        if (args.secure) {
          await _store.removeKv(
            pkg.id,
            args.key,
            accountScoped: args.accountScoped,
            secure: false,
          );
        }
        return true;

      case 'storage.remove':
        _requirePermission(pkg, ExtPermission.storage);
        final args = _parseStorageArgs(params);
        await _store.removeKv(
          pkg.id,
          args.key,
          accountScoped: args.accountScoped,
          secure: args.secure,
        );
        if (args.secure) {
          await _store.removeKv(
            pkg.id,
            args.key,
            accountScoped: args.accountScoped,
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
        final pluginHandler = scanQrForPluginOverride;
        if (pluginHandler != null) {
          return pluginHandler(pkg.id);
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

  Map<String, dynamic> _handleAssetsList(
    ExtPackage pkg,
    Map<String, dynamic> params,
  ) {
    final rawPrefix = '${params['prefix'] ?? ''}'.trim();
    var normalizedPrefix = '';
    if (rawPrefix.isNotEmpty) {
      final hasTrailingSlash =
          rawPrefix.endsWith('/') || rawPrefix.endsWith('\\');
      final trimmed = hasTrailingSlash
          ? rawPrefix.substring(0, rawPrefix.length - 1)
          : rawPrefix;
      final normalized = tryNormalizeExtAssetPath(trimmed, allowEmpty: true);
      if (normalized == null) {
        throw const _BridgeDeniedException('invalid_args', '非法的资源路径前缀');
      }
      normalizedPrefix = normalized.isEmpty
          ? ''
          : (hasTrailingSlash ? '$normalized/' : normalized);
    }

    if (!pkg.isArchive || pkg.assetEntries.isEmpty) {
      return const <String, dynamic>{
        'total': 0,
        'items': <Map<String, dynamic>>[],
      };
    }

    final offset = ((params['offset'] as num?)?.toInt() ?? 0).clamp(
      0,
      kExtMaxArchiveFiles,
    );
    final limit = ((params['limit'] as num?)?.toInt() ?? 500).clamp(
      1,
      kExtMaxArchiveFiles,
    );

    final all = pkg.assetEntries;
    int startIdx = 0;
    int endIdx = all.length;
    if (normalizedPrefix.isNotEmpty) {
      // `pkg.assetEntries` 已按 path 升序排列，用两次二分定位 [startIdx, endIdx) 区间。
      var lo = 0;
      var hi = all.length;
      while (lo < hi) {
        final mid = (lo + hi) >>> 1;
        if (all[mid].path.compareTo(normalizedPrefix) < 0) {
          lo = mid + 1;
        } else {
          hi = mid;
        }
      }
      startIdx = lo;

      lo = startIdx;
      hi = all.length;
      while (lo < hi) {
        final mid = (lo + hi) >>> 1;
        if (all[mid].path.startsWith(normalizedPrefix)) {
          lo = mid + 1;
        } else {
          hi = mid;
        }
      }
      endIdx = lo;
    }

    // 计算区间内排除 `manifest.json` 后的总数并按 O(log N + limit) 直接定位分页起点。
    final manifestIdx = _findManifestIndex(all, startIdx, endIdx);
    final total = (endIdx - startIdx) - (manifestIdx >= 0 ? 1 : 0);
    final items = <Map<String, dynamic>>[];
    if (offset < total) {
      var i = startIdx + offset;
      if (manifestIdx >= 0 && manifestIdx <= i) {
        i++;
      }
      for (; i < endIdx && items.length < limit; i++) {
        if (i == manifestIdx) continue;
        final entry = all[i];
        items.add(<String, dynamic>{
          'path': entry.path,
          'size': entry.size,
          'mimeType': entry.mimeType,
        });
      }
    }
    return <String, dynamic>{'total': total, 'items': items};
  }

  static int _findManifestIndex(List<ExtAssetEntry> list, int lo, int hi) {
    var left = lo;
    var right = hi - 1;
    while (left <= right) {
      final mid = (left + right) >>> 1;
      final cmp = list[mid].path.compareTo('manifest.json');
      if (cmp == 0) return mid;
      if (cmp < 0) {
        left = mid + 1;
      } else {
        right = mid - 1;
      }
    }
    return -1;
  }

  ({String key, bool accountScoped, bool secure}) _parseStorageArgs(
    Map<String, dynamic> params,
  ) {
    final key = '${params['key'] ?? ''}'.trim();
    if (key.isEmpty) {
      throw const _BridgeDeniedException('invalid_args', '缺少 key 参数');
    }
    return (
      key: key,
      accountScoped: params['accountScoped'] == true,
      secure: params['secure'] == true || isSensitiveStorageKey(key),
    );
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

  Future<Map<String, dynamic>> _handleExchangeSso(
    ExtPackage pkg,
    Map<String, dynamic> params,
  ) async {
    final authorizeUri = _validateHttpsUri('${params['authorizeUrl'] ?? ''}');
    final authHost = authorizeUri.host.toLowerCase();
    if (!ExtSsoHelper.isUsstHost(authHost) &&
        !ExtPackage.isHostAllowed(authHost, pkg.allowedHosts)) {
      throw _BridgeDeniedException('host_denied', '域名未在允许列表中：$authHost');
    }
    final callbackPrefix = '${params['callbackPrefix'] ?? ''}'.trim();
    _validatePublicGetUri(callbackPrefix, pkg.allowedHosts);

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
    final uri = _validateHttpsUri('${params['url'] ?? ''}');
    final authHost = uri.host.toLowerCase();
    if (!ExtSsoHelper.isUsstHost(authHost) &&
        !ExtPackage.isHostAllowed(authHost, pkg.allowedHosts)) {
      throw _BridgeDeniedException('host_denied', '域名未在允许列表中：$authHost');
    }
    final callbackPrefix = '${params['callbackPrefix'] ?? ''}'.trim();
    _validatePublicGetUri(callbackPrefix, pkg.allowedHosts);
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

  Future<bool> _handleBrowserOpen(
    ExtPackage pkg,
    Map<String, dynamic> params,
  ) async {
    final uri = _validateHttpsUri('${params['url'] ?? ''}');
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
