import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Windows 桌面端动态字体加载器（不进 Android APK，零影响移动端包体）。
///
/// 从可执行文件同级 `data/fonts/` 目录加载 Google Noto Sans SC 静态字体，
/// 补齐 Regular / Medium / Bold 字重，解决 Windows 下 Skia 灰度渲染发虚的问题。
class DesktopFontLoader {
  DesktopFontLoader._();

  static const String familyName = 'LitangDesktopSans';
  static String? loadedFamily;

  static Future<void> loadIfAvailable() async {
    if (kIsWeb || !Platform.isWindows) return;
    try {
      final exeDir = File(Platform.resolvedExecutable).parent.path;
      final fontDir = Directory(
        '$exeDir${Platform.pathSeparator}data${Platform.pathSeparator}fonts',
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

      final allBytes = await Future.wait<Uint8List>(
        files.map((file) => file.readAsBytes()),
      );
      final loader = FontLoader(familyName);
      for (final bytes in allBytes) {
        loader.addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
      }
      await loader.load();
      loadedFamily = familyName;
    } catch (e) {
      debugPrint('[font] 加载桌面字体失败，回退系统字体: $e');
    }
  }
}
