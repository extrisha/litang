import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';

import 'cache_store.dart';

/// 默认皮肤标识（理堂原生上理红白 / 深灰红，100% 保持既有视觉）。
const String kDefaultSkinId = 'default';

/// 主题模式：跟随系统 / 强制浅色 / 强制深色。
enum AppearanceMode {
  system('跟随系统'),
  light('浅色'),
  dark('深色');

  const AppearanceMode(this.label);

  final String label;

  static AppearanceMode fromName(String? name) {
    for (final mode in AppearanceMode.values) {
      if (mode.name == name) return mode;
    }
    return AppearanceMode.system;
  }
}

/// 主题外观的全局入口（和 `InternalMode` 同一套写法：ValueNotifier + 幂等加载）。
///
/// 默认跟随系统（`AppearanceMode.system`），浅/深主题色默认上理红（`null`）；
/// 用户在「设置 → 外观」可手动覆盖。
class AppAppearance {
  AppAppearance._();

  static final AppAppearance instance = AppAppearance._();

  static const String storageKey = 'usst_appearance_v1';

  final ValueNotifier<AppearanceMode> mode = ValueNotifier<AppearanceMode>(
    AppearanceMode.system,
  );

  /// 浅色模式自定义主题色；`null` 表示默认上理红。
  final ValueNotifier<Color?> lightAccent = ValueNotifier<Color?>(null);

  /// 深色模式自定义主题色；`null` 表示默认上理红。
  final ValueNotifier<Color?> darkAccent = ValueNotifier<Color?>(null);

  /// 当前激活的界面皮肤标识（默认 `kDefaultSkinId`）。
  final ValueNotifier<String> skinId = ValueNotifier<String>(kDefaultSkinId);

  Future<void>? _loading;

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
      if (data is Map) {
        if (data['mode'] is String) {
          mode.value = AppearanceMode.fromName(data['mode'] as String);
        }
        final lightRaw = data['lightAccent'];
        if (lightRaw is int) {
          lightAccent.value = Color(lightRaw);
        }
        final darkRaw = data['darkAccent'];
        if (darkRaw is int) {
          darkAccent.value = Color(darkRaw);
        }
        final rawSkinId = data['skinId'];
        if (rawSkinId is String && rawSkinId.trim().isNotEmpty) {
          skinId.value = rawSkinId.trim();
        }
      }
    } catch (_) {
      // 读失败就用默认值（跟随系统 + 默认上理红），不影响正常使用
    }
  }

  Future<void> setMode(AppearanceMode next) async {
    mode.value = next;
    await _save();
  }

  Future<void> setLightAccent(Color? next) async {
    lightAccent.value = next;
    await _save();
  }

  Future<void> setDarkAccent(Color? next) async {
    darkAccent.value = next;
    await _save();
  }

  Future<void> setSkinId(String next) async {
    final normalized = next.trim().isEmpty ? kDefaultSkinId : next.trim();
    skinId.value = normalized;
    await _save();
  }

  Future<void> _save() async {
    try {
      await CacheStore.write(storageKey, <String, dynamic>{
        'mode': mode.value.name,
        'lightAccent': lightAccent.value?.toARGB32(),
        'darkAccent': darkAccent.value?.toARGB32(),
        'skinId': skinId.value,
      });
    } catch (_) {
      // 存不下来只影响下次启动，本次会话仍然生效
    }
  }

  @visibleForTesting
  void debugSet(AppearanceMode next) => mode.value = next;

  @visibleForTesting
  void debugReset() {
    _loading = null;
    mode.value = AppearanceMode.system;
    lightAccent.value = null;
    darkAccent.value = null;
    skinId.value = kDefaultSkinId;
  }
}
