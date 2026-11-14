import 'package:flutter/material.dart';

import 'cache_store.dart';

/// 主题模式：跟随系统 / 强制浅色 / 强制深色。
enum AppearanceMode {
  system('跟随系统'),
  light('浅色'),
  dark('深色');

  const AppearanceMode(this.label);

  final String label;

  ThemeMode get themeMode => switch (this) {
    AppearanceMode.system => ThemeMode.system,
    AppearanceMode.light => ThemeMode.light,
    AppearanceMode.dark => ThemeMode.dark,
  };

  static AppearanceMode fromName(String? name) {
    for (final mode in AppearanceMode.values) {
      if (mode.name == name) return mode;
    }
    return AppearanceMode.light;
  }
}

/// 主题模式的全局入口（和 `InternalMode` 同一套写法：ValueNotifier + 幂等加载）。
///
/// **默认是浅色，不是跟随系统**：深色适配是一页一页迁移的（页面里大量
/// `AppColors` 常量还没换成 `context.palette`），默认跟随系统会让深色手机
/// 的用户一进来就看到半深半浅的界面。等页面迁移完再把默认值改成 system。
class AppAppearance {
  AppAppearance._();

  static final AppAppearance instance = AppAppearance._();

  static const String storageKey = 'usst_appearance_v1';

  final ValueNotifier<AppearanceMode> mode = ValueNotifier<AppearanceMode>(
    AppearanceMode.light,
  );

  Future<void>? _loading;

  ThemeMode get themeMode => mode.value.themeMode;

  /// 读一次配置；重复调用复用同一个 Future。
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
      if (data is Map && data['mode'] is String) {
        mode.value = AppearanceMode.fromName(data['mode'] as String);
      }
    } catch (_) {
      // 读失败就用默认值（浅色），不影响正常使用
    }
  }

  Future<void> setMode(AppearanceMode next) async {
    mode.value = next;
    try {
      await CacheStore.write(storageKey, <String, dynamic>{'mode': next.name});
    } catch (_) {
      // 存不下来只影响下次启动，本次会话仍然生效
    }
  }

  @visibleForTesting
  void debugSet(AppearanceMode next) => mode.value = next;

  @visibleForTesting
  void debugReset() {
    _loading = null;
    mode.value = AppearanceMode.light;
  }
}
