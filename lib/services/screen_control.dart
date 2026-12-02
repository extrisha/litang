import 'package:flutter/foundation.dart'
    show
        TargetPlatform,
        debugPrint,
        defaultTargetPlatform,
        kIsWeb,
        visibleForTesting;
import 'package:screen_brightness/screen_brightness.dart';

/// 屏幕亮度控制（基于多端通用插件 `screen_brightness`，仅 Android / iOS 移动端启用，桌面端守卫跳过）。
///
/// 使用串行收敛队列消除快速进出页面时的异步竞态：无论中间触发多少次开关，
/// 最终必定收敛到最后一次期望的状态。
class ScreenControl {
  ScreenControl._();

  static bool _desiredMax = false;
  static final Set<Object> _maxHolders = <Object>{};
  static Future<void>? _drainFuture;
  static int _generation = 0;

  @visibleForTesting
  static Future<void> Function(bool maxBrightness)? debugOverride;

  @visibleForTesting
  static void resetForTesting() {
    _generation++;
    _desiredMax = false;
    _maxHolders.clear();
    _drainFuture = null;
    debugOverride = null;
  }

  static bool get isSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  static Future<void> setMaxBrightnessFor(Object token, bool enabled) {
    if (enabled) {
      _maxHolders.add(token);
    } else {
      _maxHolders.remove(token);
    }
    return setMaxBrightness(_maxHolders.isNotEmpty);
  }

  static Future<void> setMaxBrightness(bool enabled) {
    _desiredMax = enabled;
    final inflight = _drainFuture;
    if (inflight != null) return inflight;
    final gen = _generation;
    late final Future<void> future;
    future = _drain(gen).whenComplete(() {
      if (identical(_drainFuture, future)) {
        _drainFuture = null;
      }
    });
    _drainFuture = future;
    return future;
  }

  static Future<void> _drain(int gen) async {
    while (gen == _generation) {
      final target = _desiredMax;
      await _apply(target);
      if (gen != _generation || target == _desiredMax) break;
    }
  }

  static Future<void> _apply(bool maxBrightness) async {
    final override = debugOverride;
    if (override != null) {
      await override(maxBrightness);
      return;
    }
    if (!isSupported) return;
    try {
      if (maxBrightness) {
        await ScreenBrightness.instance.setApplicationScreenBrightness(1.0);
      } else {
        await ScreenBrightness.instance.resetApplicationScreenBrightness();
      }
    } catch (e) {
      // 忽略外接显示器不支持调节、平台未实现或测试环境异常，不影响出码
      debugPrint('[screen] 亮度调节已忽略: ${e.runtimeType}');
    }
  }
}
