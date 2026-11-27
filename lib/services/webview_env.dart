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
  static String? _userDataDirPath;

  static const String _pendingClearMarker = '.pending_clear';

  /// 测试环境跳过真实平台通道调用。
  @visibleForTesting
  static bool skipPlatformInitForTest = false;

  /// 测试环境替换应用支持目录。
  @visibleForTesting
  static Future<Directory> Function()? supportDirectoryOverride;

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
    return _initializing ??= _initWindows().whenComplete(() {
      _initializing = null;
    });
  }

  static Future<String> _resolveUserDataDirPath() async {
    final cached = _userDataDirPath;
    if (cached != null && cached.isNotEmpty) return cached;
    final supportDir =
        await (supportDirectoryOverride?.call() ??
            getApplicationSupportDirectory());
    final resolved = '${supportDir.path}${Platform.pathSeparator}webview2';
    _userDataDirPath = resolved;
    return resolved;
  }

  static Future<bool> _initWindows() async {
    try {
      final version = await WebViewEnvironment.getAvailableVersion();
      if (version == null || version.trim().isEmpty) {
        _runtimeMissing = true;
        return false;
      }
      _runtimeMissing = false;
      final userDataDir = Directory(await _resolveUserDataDirPath());
      final marker = File(
        '${userDataDir.path}${Platform.pathSeparator}$_pendingClearMarker',
      );
      if (await marker.exists()) {
        try {
          if (await userDataDir.exists()) {
            await userDataDir.delete(recursive: true);
          }
        } catch (e) {
          debugPrint('[webview] 清理历史 WebView2 目录失败: $e');
        }
      }
      if (!await userDataDir.exists()) {
        await userDataDir.create(recursive: true);
      }
      _env = await WebViewEnvironment.create(
        settings: WebViewEnvironmentSettings(userDataFolder: userDataDir.path),
      );
      return true;
    } catch (e) {
      debugPrint('[webview] Windows WebView2 初始化失败: $e');
      return false;
    }
  }

  /// Windows 退出登录时清理 WebView2 的 localStorage / sessionStorage 与磁盘缓存。
  ///
  /// 若当前进程仍持有文件锁，则写入待清理标记，在下次初始化 [WebViewEnvironment] 前整目录重建。
  static Future<void> clearWindowsBrowsingData() async {
    if (skipPlatformInitForTest || !isWindows) return;
    final String dirPath;
    try {
      dirPath = await _resolveUserDataDirPath();
    } catch (e) {
      debugPrint('[webview] 解析 WebView2 目录失败: $e');
      return;
    }
    if (dirPath.isEmpty) return;

    final userDataDir = Directory(dirPath);
    if (!await userDataDir.exists()) return;

    var needsDeferredClear = false;
    for (final relative in const <String>[
      'EBWebView\\Default\\Local Storage',
      'EBWebView\\Default\\Session Storage',
      'EBWebView\\Default\\IndexedDB',
      'EBWebView\\Default\\Cache',
    ]) {
      final target = Directory('$dirPath${Platform.pathSeparator}$relative');
      if (!await target.exists()) continue;
      try {
        await target.delete(recursive: true);
      } catch (_) {
        needsDeferredClear = true;
      }
    }

    if (needsDeferredClear) {
      try {
        await File('$dirPath${Platform.pathSeparator}$_pendingClearMarker')
            .writeAsString(DateTime.now().toIso8601String(), flush: true);
      } catch (e) {
        debugPrint('[webview] 写入延迟清理标记失败: $e');
      }
    }
  }

  @visibleForTesting
  static void debugReset() {
    _env = null;
    _initializing = null;
    _runtimeMissing = false;
    _userDataDirPath = null;
    skipPlatformInitForTest = false;
    supportDirectoryOverride = null;
  }
}
