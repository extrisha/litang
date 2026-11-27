import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';

import '../data/cache_store.dart';
import '../data/widget_appearance.dart';
import 'weather_service.dart';
import 'widget_sync_service.dart';

/// 小组件设置页读取到的当前外观与天气抓取状态。
class WidgetSettingsSnapshot {
  const WidgetSettingsSnapshot({
    required this.appearance,
    this.weatherSyncedAt,
    this.weatherError,
    this.weatherSource,
  });

  final WidgetAppearance appearance;
  final int? weatherSyncedAt;
  final String? weatherError;
  final String? weatherSource;
}

/// 桌面小组件设置的持久化与原生同步（`CacheStore` 本地兜底 + `HomeWidget` 双端读写）。
class WidgetSettingsStore {
  WidgetSettingsStore._();

  static const String _cacheKey = 'widget_appearance_v1';

  static Future<WidgetAppearance?> _loadLocal() async {
    try {
      final entry = await CacheStore.read(_cacheKey);
      return WidgetAppearance.decode(entry?.data);
    } catch (error) {
      debugPrint('[widget] 读取本地外观缓存失败: $error');
      return null;
    }
  }

  static Future<void> _saveLocal(WidgetAppearance appearance) async {
    try {
      await CacheStore.write(_cacheKey, appearance.encode());
    } catch (error) {
      debugPrint('[widget] 缓存外观失败: $error');
    }
  }

  static Future<WidgetSettingsSnapshot> load() async {
    var appearance = await _loadLocal() ?? WidgetAppearance.defaults;
    int? weatherSyncedAt;
    String? weatherError;
    String? weatherSource;
    if (WidgetSyncService.isSupported) {
      try {
        final rawStyle = await HomeWidget.getWidgetData<String>('widget_style');
        final rawAlpha = await HomeWidget.getWidgetData<int>('widget_alpha');
        final rawMode =
            await HomeWidget.getWidgetData<String>(
              'widget_view_mode_default',
            ) ??
            await HomeWidget.getWidgetData<String>('widget_view_mode');
        final rawUpcoming = await HomeWidget.getWidgetData<int>(
          'widget_upcoming_minutes',
        );
        final rawTheme = await HomeWidget.getWidgetData<String>('widget_theme');
        weatherSyncedAt = await HomeWidget.getWidgetData<int>(
          'weather_synced_at',
        );
        weatherError = await HomeWidget.getWidgetData<String>(
          'weather_last_error',
        );
        weatherSource = await HomeWidget.getWidgetData<String>(
          'weather_source',
        );

        final hasWidgetData =
            rawStyle != null ||
            rawAlpha != null ||
            rawMode != null ||
            rawUpcoming != null ||
            rawTheme != null;
        if (hasWidgetData) {
          appearance = WidgetAppearance.fromPrefs(
            rawStyle,
            rawAlpha,
            rawViewMode: rawMode,
            rawUpcoming: rawUpcoming,
            rawTheme: rawTheme,
          );
          await _saveLocal(appearance);
        }
      } catch (error) {
        debugPrint('[widget] 读取小组件数据失败: $error');
      }
    }
    return WidgetSettingsSnapshot(
      appearance: appearance,
      weatherSyncedAt: weatherSyncedAt,
      weatherError: weatherError,
      weatherSource: weatherSource,
    );
  }

  static Future<void> save(
    WidgetAppearance next, {
    required WidgetAppearance previous,
  }) async {
    await _saveLocal(next);
    if (!WidgetSyncService.isSupported) return;
    try {
      await HomeWidget.saveWidgetData<String>('widget_style', next.style.name);
      await HomeWidget.saveWidgetData<int>('widget_alpha', next.effectiveAlpha);
      final mode = next.viewMode == WidgetViewMode.todo ? 'todo' : 'schedule';
      // 「默认显示」和「当前显示」分离：改主题/透明度不动桌面已切换状态
      await HomeWidget.saveWidgetData<String>('widget_view_mode_default', mode);
      if (next.viewMode != previous.viewMode) {
        await HomeWidget.saveWidgetData<String>('widget_view_mode', mode);
      }
      await HomeWidget.saveWidgetData<int>(
        'widget_upcoming_minutes',
        next.effectiveUpcoming,
      );
      await HomeWidget.saveWidgetData<String>('widget_theme', next.theme.name);
      await WidgetSyncService.notifyAndroidWidgets();
    } catch (error) {
      debugPrint('[widget] 同步小组件失败: $error');
    }
  }

  /// 直接抓取最新天气并写回共享存储、通知 4×2 / 4×1 小组件重绘；
  /// 失败时保留原有 `weather_synced_at`，只更新最近一次错误原因。
  static Future<({int? syncedAt, String? error, String? source})>
  refreshWeatherStatus({
    Future<({WeatherSummary summary, String? error})> Function()? fetcher,
  }) async {
    int? prevSyncedAt;
    String? prevSource;
    if (WidgetSyncService.isSupported) {
      try {
        prevSyncedAt = await HomeWidget.getWidgetData<int>('weather_synced_at');
        prevSource = await HomeWidget.getWidgetData<String>('weather_source');
      } catch (error) {
        debugPrint('[widget] 读取上次天气状态失败: $error');
      }
    }

    ({WeatherSummary summary, String? error}) fetched;
    try {
      fetched =
          await (fetcher?.call() ??
                  WeatherService.instance.fetchTodayStatus(forceRefresh: true))
              .timeout(const Duration(seconds: 10));
    } catch (error) {
      fetched = (summary: WeatherSummary.fallback(), error: '$error');
    }

    if (fetched.error == null && !fetched.summary.isFallback) {
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      if (WidgetSyncService.isSupported) {
        try {
          await WidgetSyncService.writeWeatherSummary(
            fetched.summary,
            syncedAtMs: nowMs,
          );
          await WidgetSyncService.notifyAndroidWidgets();
        } catch (error) {
          debugPrint('[widget] 写入天气状态失败: $error');
        }
      }
      return (syncedAt: nowMs, error: null, source: '中国天气网');
    }

    final reason = (fetched.error != null && fetched.error!.isNotEmpty)
        ? fetched.error!
        : '天气抓取失败，请稍后重试';
    if (WidgetSyncService.isSupported) {
      try {
        await HomeWidget.saveWidgetData<String>('weather_last_error', reason);
      } catch (error) {
        debugPrint('[widget] 写入天气错误失败: $error');
      }
    }
    return (syncedAt: prevSyncedAt, error: reason, source: prevSource);
  }
}
