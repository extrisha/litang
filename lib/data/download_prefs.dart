import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'attachment_cache.dart';
import 'cache_store.dart';

/// 课件批量下载的目标位置。
enum DownloadDestination {
  appCache(title: '仅保存到理堂离线缓存', subtitle: '在理堂内秒开预览，可在「设置 → 清理下载」统一管理'),
  systemDownloads(
    title: '同时导出到系统下载目录',
    subtitle: '缓存的同时保存到系统 Download/理堂/<课程名>/，方便在文件管理器或微信中使用',
  );

  const DownloadDestination({required this.title, required this.subtitle});

  final String title;
  final String subtitle;
}

/// 课件下载位置偏好（首次批量下载询问后持久化，可在设置页随时修改）。
class DownloadPrefs {
  DownloadPrefs._();

  static final DownloadPrefs instance = DownloadPrefs._();

  static const String storageKey = 'usst_download_prefs_v1';

  /// 为 null 表示用户还没选过（首次批量下载时弹出询问）。
  final ValueNotifier<DownloadDestination?> destination =
      ValueNotifier<DownloadDestination?>(null);

  Future<void>? _loading;

  DownloadDestination get effectiveDestination =>
      destination.value ?? DownloadDestination.appCache;

  Future<void> ensureLoaded() {
    if (_loading != null) return _loading!;
    final future = _load();
    _loading = future;
    return future;
  }

  Future<void> _load() async {
    try {
      final entry = await CacheStore.read(storageKey);
      final raw = entry?.data;
      if (raw is Map && raw['destination'] is String) {
        destination.value = _fromName(raw['destination'] as String);
      } else if (raw is String) {
        destination.value = _fromName(raw);
      }
    } catch (e) {
      // 读不出来按未选择处理，下次下载再问一次
      debugPrint('[download] 读取下载位置偏好失败: $e');
    }
  }

  Future<void> setDestination(DownloadDestination value) async {
    destination.value = value;
    try {
      await CacheStore.write(storageKey, <String, dynamic>{
        'destination': value.name,
      });
    } catch (e) {
      // 落盘失败不影响本次会话生效
      debugPrint('[download] 保存下载位置偏好失败: $e');
    }
  }

  static DownloadDestination? _fromName(String name) {
    for (final value in DownloadDestination.values) {
      if (value.name == name) return value;
    }
    return null;
  }

  @visibleForTesting
  void debugReset() {
    _loading = null;
    destination.value = null;
  }
}

const MethodChannel _downloadsChannel = MethodChannel('litang/downloads');

@visibleForTesting
Future<bool> Function({
  required String sourcePath,
  String? courseName,
  required String fileName,
})?
exportToSystemDownloadsOverride;

@visibleForTesting
Future<bool> Function()? openSystemDownloadsFolderOverride;

/// 打开桌面端系统公共下载目录 `Download/理堂/`。
Future<bool> openSystemDownloadsFolder() async {
  if (openSystemDownloadsFolderOverride != null) {
    return openSystemDownloadsFolderOverride!();
  }
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.windows) {
    return false;
  }
  try {
    final base = await getDownloadsDirectory();
    if (base == null) return false;
    final dir = Directory('${base.path}${Platform.pathSeparator}理堂');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    await Process.start('explorer.exe', <String>[
      dir.path,
    ], mode: ProcessStartMode.detached);
    return true;
  } catch (e) {
    debugPrint('[download] 打开系统下载目录失败: $e');
    return false;
  }
}

/// 将已下载到离线缓存的文件导出到系统公共下载目录 `Download/理堂/<课程名>/`
/// （未传 [courseName] 时直接导出到 `Download/理堂/`）。
Future<bool> exportToSystemDownloads({
  required String sourcePath,
  String? courseName,
  required String fileName,
}) async {
  if (exportToSystemDownloadsOverride != null) {
    return exportToSystemDownloadsOverride!(
      sourcePath: sourcePath,
      courseName: courseName,
      fileName: fileName,
    );
  }
  final trimmedCourse = courseName?.trim() ?? '';
  final safeName = AttachmentCache.safeFilename(fileName);
  final subDir = trimmedCourse.isEmpty
      ? '理堂'
      : '理堂/${AttachmentCache.safeFilename(trimmedCourse)}';
  try {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      final ok = await _downloadsChannel.invokeMethod<bool>(
        'exportToDownloads',
        <String, String>{
          'sourcePath': sourcePath,
          'fileName': safeName,
          'subDir': subDir,
        },
      );
      return ok == true;
    }
    if (!kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.windows ||
            defaultTargetPlatform == TargetPlatform.macOS ||
            defaultTargetPlatform == TargetPlatform.linux)) {
      final base = await getDownloadsDirectory();
      if (base == null) return false;
      final dir = Directory('${base.path}${Platform.pathSeparator}$subDir');
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      final target = await _uniqueTargetFile(dir, safeName);
      await File(sourcePath).copy(target.path);
      return true;
    }
  } catch (e) {
    debugPrint('[download] 导出到系统下载目录失败: $e');
  }
  return false;
}

Future<File> _uniqueTargetFile(Directory dir, String fileName) async {
  var candidate = File('${dir.path}${Platform.pathSeparator}$fileName');
  if (!await candidate.exists()) return candidate;
  final dot = fileName.lastIndexOf('.');
  final hasExt = dot > 0 && dot < fileName.length - 1;
  final stem = hasExt ? fileName.substring(0, dot) : fileName;
  final ext = hasExt ? fileName.substring(dot) : '';
  for (var i = 1; i < 1000; i++) {
    candidate = File('${dir.path}${Platform.pathSeparator}$stem ($i)$ext');
    if (!await candidate.exists()) return candidate;
  }
  return File(
    '${dir.path}${Platform.pathSeparator}${stem}_${DateTime.now().millisecondsSinceEpoch}$ext',
  );
}
