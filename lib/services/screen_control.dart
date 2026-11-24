import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/services.dart';

/// 屏幕亮度与防截屏控制（仅 Android 生效，Windows/其他端安全跳过）。
class ScreenControl {
  ScreenControl._();

  static const MethodChannel _channel = MethodChannel('litang/screen');

  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<void> setMaxBrightness() async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('setMaxBrightness');
    } on PlatformException {
      // 忽略平台异常，不影响出码
    } on MissingPluginException {
      // 测试环境或未注册通道时静默跳过
    }
  }

  static Future<void> resetBrightness() async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('resetBrightness');
    } on PlatformException {
      // ignore
    } on MissingPluginException {
      // ignore
    }
  }

  static Future<void> setSecure(bool enabled) async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('setSecure', <String, Object>{
        'enabled': enabled,
      });
    } on PlatformException {
      // ignore
    } on MissingPluginException {
      // ignore
    }
  }
}
