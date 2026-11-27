import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Windows 桌面端动态字体加载器（不进 Android APK，零影响移动端包体）。
///
/// 从可执行文件同级 `data/fonts/` 目录加载 Google Noto Sans SC 静态字体，
/// 补齐 Regular (400) / SemiBold (600) / Bold (700) 字重（匹配全站最高频
/// `FontWeight.w600`），解决 Windows 下 Skia 灰度渲染发虚的问题。
class DesktopFontLoader {
  DesktopFontLoader._();

  static const String familyName = 'LitangDesktopSans';
  static String? loadedFamily;
  static Future<void>? _loading;

  @visibleForTesting
  static Directory? fontDirOverride;

  @visibleForTesting
  static void resetForTesting() {
    loadedFamily = null;
    _loading = null;
    fontDirOverride = null;
  }

  static Future<void> loadIfAvailable() {
    if (loadedFamily != null) return Future<void>.value();
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.windows) {
      return Future<void>.value();
    }
    return _loading ??= _load().whenComplete(() => _loading = null);
  }

  static Future<void> _load() async {
    try {
      final fontDir =
          fontDirOverride ??
          Directory(
            '${File(Platform.resolvedExecutable).parent.path}${Platform.pathSeparator}data${Platform.pathSeparator}fonts',
          );
      if (!await fontDir.exists()) return;
      final files =
          await fontDir
                .list(followLinks: false)
                .where(
                  (e) =>
                      e is File &&
                      (e.path.toLowerCase().endsWith('.otf') ||
                          e.path.toLowerCase().endsWith('.ttf')),
                )
                .cast<File>()
                .toList()
            ..sort((a, b) => a.path.compareTo(b.path));
      if (files.isEmpty) return;

      final rawBytes = await Future.wait<Uint8List>(
        files.map((file) => file.readAsBytes()),
      );
      final nonEmpty = rawBytes.where((b) => b.isNotEmpty).toList();
      if (nonEmpty.isEmpty) return;

      final loader = FontLoader(familyName);
      for (final bytes in nonEmpty) {
        loader.addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
      }
      await loader.load();
      loadedFamily = familyName;
    } catch (e) {
      debugPrint('[font] 加载桌面字体失败，回退系统字体: $e');
    }
  }
}
