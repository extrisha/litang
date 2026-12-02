import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'cache_store.dart';

/// 首次启动「隐私声明与使用须知」同意状态的本地持久化。
///
/// 存储在长驻前缀 `usst_legal_consent` 下，清理临时缓存时不会被误删。
class LegalConsent {
  LegalConsent._();

  static final LegalConsent instance = LegalConsent._();

  static const String storageKey = 'usst_legal_consent_v1';
  static const int currentVersion = 1;

  final ValueNotifier<bool> accepted = ValueNotifier<bool>(false);

  Future<void>? _loading;
  bool _loaded = false;

  bool get isLoaded => _loaded;

  /// 仅在已从磁盘完成读取且尚未同意当前版本时才弹窗，避免未初始化测试场景误弹。
  bool get shouldPrompt => _loaded && !accepted.value;

  @visibleForTesting
  VoidCallback? exitAppOverride;

  /// 幂等读取本地同意记录。
  Future<void> ensureLoaded() {
    if (_loading != null) return _loading!;
    final future = _load();
    _loading = future;
    return future;
  }

  Future<void> _load() async {
    try {
      final entry = await CacheStore.read(storageKey);
      final data = entry?.data;
      accepted.value =
          data is Map &&
          data['accepted'] == true &&
          data['version'] == currentVersion;
    } catch (e) {
      debugPrint('[legal] 读取声明同意状态失败: $e');
      accepted.value = false;
    } finally {
      _loaded = true;
    }
  }

  /// 记录用户已阅读并同意当前版本声明。
  Future<void> accept() async {
    _loaded = true;
    accepted.value = true;
    try {
      await CacheStore.write(storageKey, <String, dynamic>{
        'accepted': true,
        'version': currentVersion,
        'acceptedAt': DateTime.now().toIso8601String(),
      });
    } catch (e) {
      debugPrint('[legal] 保存声明同意状态失败: $e');
    }
  }

  /// 用户拒绝同意时退出应用。
  void exitApp() {
    final override = exitAppOverride;
    if (override != null) {
      override();
      return;
    }
    if (!kIsWeb &&
        (Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
      exit(0);
    }
    SystemNavigator.pop();
  }

  @visibleForTesting
  void debugReset({bool loaded = false, bool accepted = false}) {
    _loading = null;
    _loaded = loaded;
    this.accepted.value = accepted;
    exitAppOverride = null;
  }
}
