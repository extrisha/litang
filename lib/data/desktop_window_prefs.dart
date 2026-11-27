import 'package:flutter/foundation.dart';

import 'cache_store.dart';

/// Windows 桌面窗口行为偏好（关闭窗口时是否最小化到系统托盘）。
class DesktopWindowPrefs {
  DesktopWindowPrefs._();

  static final DesktopWindowPrefs instance = DesktopWindowPrefs._();

  static const String storageKey = 'usst_desktop_window_prefs_v1';

  final ValueNotifier<bool> minimizeToTray = ValueNotifier<bool>(false);

  Future<void>? _loading;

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
      if (data is Map) {
        minimizeToTray.value = data['minimizeToTray'] == true;
      }
    } catch (e) {
      debugPrint('[window] 读取桌面窗口偏好失败: ${e.runtimeType}');
    }
  }

  Future<void> setMinimizeToTray(bool enabled) async {
    minimizeToTray.value = enabled;
    try {
      await CacheStore.write(storageKey, <String, dynamic>{
        'minimizeToTray': enabled,
      });
    } catch (e) {
      debugPrint('[window] 保存桌面窗口偏好失败: ${e.runtimeType}');
    }
  }

  @visibleForTesting
  void debugReset() {
    _loading = null;
    minimizeToTray.value = false;
  }
}
