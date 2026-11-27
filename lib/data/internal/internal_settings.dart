import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../cache_store.dart';

/// 内部测试配置（仅保留地图实地采样与定位诊断开关）。
///
/// 普通用户走不到这里：只有「我的 → 设置 → 连按版本号 5 次」才打开。
@immutable
class InternalSettings {
  const InternalSettings({this.enabled = false, this.mapSurvey = false});

  /// 内部测试总开关。
  final bool enabled;

  /// 是否在校园地图开启实地采样工具（录制路线、标注入口/台阶、路网叠加、长按校准）。
  final bool mapSurvey;

  /// 地图采样工具是否实际生效（需先打开内部测试总开关）。
  bool get mapSurveyEnabled => enabled && mapSurvey;

  InternalSettings copyWith({bool? enabled, bool? mapSurvey}) {
    return InternalSettings(
      enabled: enabled ?? this.enabled,
      mapSurvey: mapSurvey ?? this.mapSurvey,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'enabled': enabled,
    'mapSurvey': mapSurvey,
  };

  static InternalSettings fromJson(Map<String, dynamic> json) {
    return InternalSettings(
      enabled: json['enabled'] == true,
      mapSurvey: json['mapSurvey'] == true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is InternalSettings &&
      other.enabled == enabled &&
      other.mapSurvey == mapSurvey;

  @override
  int get hashCode => Object.hash(enabled, mapSurvey);
}

/// 内部测试开关与配置的全局入口。
class InternalMode {
  InternalMode._();

  static final InternalMode instance = InternalMode._();

  static const String storageKey = 'usst_internal_mode_v1';

  /// 配置变化后通知 UI / 地图页。
  final ValueNotifier<InternalSettings> settings =
      ValueNotifier<InternalSettings>(const InternalSettings());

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
      final entry = await CacheStore.read(storageKey, secure: true);
      final data = entry?.data;
      if (data is Map) {
        settings.value = InternalSettings.fromJson(
          data.map((key, value) => MapEntry('$key', value)),
        );
      }
    } catch (e) {
      // 读失败就用默认值（内部测试关闭），不影响正常使用
      debugPrint('[internal] 读取内部测试配置失败: ${e.runtimeType}');
    }
  }

  Future<void> save(InternalSettings value) async {
    settings.value = value;
    try {
      await CacheStore.write(storageKey, value.toJson(), secure: true);
    } catch (e) {
      // 存不下来只影响下次启动，本次会话仍然生效
      debugPrint('[internal] 保存内部测试配置失败: ${e.runtimeType}');
    }
  }

  Future<void> update(InternalSettings Function(InternalSettings) change) =>
      save(change(settings.value));

  Future<void> setEnabled(bool enabled) => update(
    (value) => enabled
        ? value.copyWith(enabled: true)
        : value.copyWith(enabled: false, mapSurvey: false),
  );

  /// 单测用：直接改内存值，不落盘。
  @visibleForTesting
  void debugSet(InternalSettings value) {
    settings.value = value;
  }

  @visibleForTesting
  void debugReset() {
    _loading = null;
    settings.value = const InternalSettings();
  }

  /// 导出当前配置的 JSON。
  String exportJson() =>
      const JsonEncoder.withIndent('  ').convert(settings.value.toJson());
}
