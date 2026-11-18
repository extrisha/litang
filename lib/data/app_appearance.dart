import 'package:flutter/foundation.dart';

import 'cache_store.dart';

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

/// 界面字体：只给「字体族优先级」，**不内置字体文件**。
///
/// 各平台预装的中文字体不同，写死一个族名在没有它的设备上会静默回退，反而
/// 出现同一页混用两种字体。所以这里给的是一串按平台排好的候选
/// （ontFamilyFallback）：设备上有哪个就用哪个，都没有再回到系统默认。
enum AppFontStyle {
  /// 系统默认：不做任何覆盖，各平台用自己的字体。
  system('系统默认', null),

  /// 黑体 / 无衬线
  sans('黑体', <String>[
    'PingFang SC',
    'HarmonyOS Sans SC',
    'MiSans',
    'Noto Sans SC',
    'Noto Sans CJK SC',
    'Source Han Sans SC',
    'Microsoft YaHei',
  ]),

  /// 宋体 / 衬线
  serif('宋体', <String>[
    'Songti SC',
    'Noto Serif SC',
    'Noto Serif CJK SC',
    'Source Han Serif SC',
    'SimSun',
    'serif',
  ]);

  const AppFontStyle(this.label, this.fallback);

  final String label;

  /// 候选字体族；`null` 表示不覆盖。
  final List<String>? fallback;

  static AppFontStyle fromName(String? name) {
    for (final f in AppFontStyle.values) {
      if (f.name == name) return f;
    }
    return AppFontStyle.system;
  }
}

/// 主题模式的全局入口（和 `InternalMode` 同一套写法：ValueNotifier + 幂等加载）。
///
/// 默认跟随系统（`AppearanceMode.system`）；用户在「设置 → 深色模式」可手动覆盖。
class AppAppearance {
  AppAppearance._();

  static final AppAppearance instance = AppAppearance._();

  static const String storageKey = 'usst_appearance_v1';

  final ValueNotifier<AppearanceMode> mode = ValueNotifier<AppearanceMode>(
    AppearanceMode.system,
  );

  final ValueNotifier<AppFontStyle> font = ValueNotifier<AppFontStyle>(
    AppFontStyle.system,
  );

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
      if (data is Map && data['mode'] is String) {
        mode.value = AppearanceMode.fromName(data['mode'] as String);
      }
      if (data is Map && data['font'] is String) {
        font.value = AppFontStyle.fromName(data['font'] as String);
      }
    } catch (_) {
      // 读失败就用默认值（跟随系统），不影响正常使用
    }
  }

  Future<void> setMode(AppearanceMode next) async {
    mode.value = next;
    await _save();
  }

  Future<void> setFont(AppFontStyle next) async {
    font.value = next;
    await _save();
  }

  Future<void> _save() async {
    try {
      await CacheStore.write(storageKey, <String, dynamic>{
        'mode': mode.value.name,
        'font': font.value.name,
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
    font.value = AppFontStyle.system;
  }
}
