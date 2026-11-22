import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:path_provider/path_provider.dart';

/// 全局 WebView 运行时环境管理（主要服务于 Windows WebView2）。
///
/// Windows 上 `CookieManager` 必须绑定到同一个 [WebViewEnvironment]，
/// 才能让教务免密 Cookie 注入、内嵌网页会话与退出登录清缓存共享状态。
class AppWebViewEnv {
  AppWebViewEnv._();

  static WebViewEnvironment? _env;
  static Future<bool>? _initializing;
  static bool _runtimeMissing = false;

  /// 测试环境跳过真实平台通道调用。
  @visibleForTesting
  static bool skipPlatformInitForTest = false;

  static bool get isSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.windows);

  static bool get isWindows =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  static bool get runtimeMissing => _runtimeMissing;

  static WebViewEnvironment? get environment => _env;

  static CookieManager cookieManager() =>
      CookieManager.instance(webViewEnvironment: _env);

  static Future<bool> ensureInitialized() {
    if (skipPlatformInitForTest) return Future<bool>.value(true);
    if (!isSupported) return Future<bool>.value(false);
    if (!isWindows) return Future<bool>.value(true);
    if (_env != null) return Future<bool>.value(true);
    if (_runtimeMissing) return Future<bool>.value(false);
    return _initializing ??= _initWindows().whenComplete(() {
      _initializing = null;
    });
  }

  static Future<bool> _initWindows() async {
    try {
      final version = await WebViewEnvironment.getAvailableVersion();
      if (version == null || version.trim().isEmpty) {
        _runtimeMissing = true;
        return false;
      }
      final supportDir = await getApplicationSupportDirectory();
      final userDataDir = Directory(
        '${supportDir.path}${Platform.pathSeparator}webview2',
      );
      if (!await userDataDir.exists()) {
        await userDataDir.create(recursive: true);
      }
      _env = await WebViewEnvironment.create(
        settings: WebViewEnvironmentSettings(userDataFolder: userDataDir.path),
      );
      _runtimeMissing = false;
      return true;
    } catch (e) {
      debugPrint('[webview] Windows WebView2 初始化失败: $e');
      _runtimeMissing = true;
      return false;
    }
  }

  @visibleForTesting
  static void debugReset() {
    _env = null;
    _initializing = null;
    _runtimeMissing = false;
    skipPlatformInitForTest = false;
  }
}
