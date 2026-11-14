/// 构建标识。
///
/// 打包脚本会注入 `--dart-define=BUILD_STAMP=<ISO 时间>`，所以同一版本号
/// （比如反复打 `+70`）也能一眼分出"我装的到底是哪一次构建"——之前就踩过：
/// 改完代码忘了重新打包，装上旧包却以为是新 UI。
///
/// 直接用 `flutter run` 或 IDE 调试时没有注入，这里为空串，界面自动隐藏。
class BuildInfo {
  BuildInfo._();

  /// ISO8601 构建时间，例如 `2026-11-14T19:19:57.000Z`
  static const String stamp = String.fromEnvironment('BUILD_STAMP');

  static bool get hasStamp => stamp.isNotEmpty;

  /// 展示用：把 ISO 时间转成设备本地时区的 `2026-11-14 19:21`
  static String get label {
    if (stamp.isEmpty) return '';
    final parsed = DateTime.tryParse(stamp);
    if (parsed == null) return stamp;
    final t = parsed.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)} '
        '${two(t.hour)}:${two(t.minute)}';
  }
}
