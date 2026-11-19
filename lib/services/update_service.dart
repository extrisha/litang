import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

import '../data/http/api_client.dart';

/// 线上版本信息。
class UpdateInfo {
  const UpdateInfo({
    required this.version,
    required this.versionCode,
    required this.notes,
    required this.githubUrl,
    required this.giteeUrl,
    required this.sha256,
    this.minVersionCode = 0,
    this.mandatory = false,
  });

  final String version;
  final int versionCode;
  final String notes;
  final String githubUrl;
  final String giteeUrl;
  final String sha256;

  /// 云端要求的最低版本号：当前版本低于它就必须更新，弹窗不可关闭。
  /// 0 表示不强制。
  final int minVersionCode;

  /// 这次更新是不是强制的（由 [UpdateService.check] 结合本机版本算出来）。
  final bool mandatory;

  UpdateInfo withMandatory(bool value) => UpdateInfo(
    version: version,
    versionCode: versionCode,
    notes: notes,
    githubUrl: githubUrl,
    giteeUrl: giteeUrl,
    sha256: sha256,
    minVersionCode: minVersionCode,
    mandatory: value,
  );

  static UpdateInfo? fromJson(Map<String, dynamic> json) {
    final version = (json['version'] ?? '').toString().trim();
    final code = (json['versionCode'] as num?)?.toInt() ?? 0;
    if (version.isEmpty || code <= 0) return null;
    return UpdateInfo(
      version: version,
      versionCode: code,
      notes: (json['notes'] ?? '').toString(),
      githubUrl: (json['apk_github'] ?? '').toString(),
      giteeUrl: (json['apk_gitee'] ?? '').toString(),
      sha256: (json['sha256'] ?? '').toString().toLowerCase(),
      minVersionCode: (json['minVersionCode'] as num?)?.toInt() ?? 0,
    );
  }
}

/// 自动更新：Gitee 优先（国内快），GitHub 兜底。
class UpdateService {
  UpdateService._();

  /// 单测里替换临时目录用。
  @visibleForTesting
  static Future<Directory> Function()? tempDirectoryOverride;

  static Future<Directory?> _existingTempDir() async {
    try {
      final dir =
          await (tempDirectoryOverride?.call() ?? getTemporaryDirectory());
      return await dir.exists() ? dir : null;
    } catch (_) {
      return null;
    }
  }

  static bool _isCachedApk(String name) =>
      name.startsWith('litang-') && name.endsWith('.apk');

  /// 统计临时目录里残留安装包体积（字节）。
  static Future<int> cachedApkSize() async {
    final dir = await _existingTempDir();
    if (dir == null) return 0;
    var total = 0;
    try {
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.last;
        if (!_isCachedApk(name)) continue;
        try {
          total += (await entity.stat()).size;
        } catch (_) {}
      }
    } catch (_) {}
    return total;
  }

  /// 清理临时目录里残留的更新安装包。
  static Future<int> clearCachedApks() async {
    final dir = await _existingTempDir();
    if (dir == null) return 0;
    var deleted = 0;
    try {
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.last;
        if (!_isCachedApk(name)) continue;
        try {
          await entity.delete();
          deleted++;
        } catch (_) {}
      }
    } catch (_) {}
    return deleted;
  }

  static const String pagesManifest =
      'https://update.sawayaka516.top/update.json';
  static const String githubManifest =
      'https://raw.githubusercontent.com/extrisha/Sawayaka516/main/update.json';
  static const String giteeManifest =
      'https://gitee.com/extrisha/Sawayaka516/raw/main/update.json?download=1';

  /// 返回新版本；没有更新或检查失败返回 null。
  ///
  /// 注意：[check] 无法区分「确实没有更新」和「检查失败」，需要区分时用
  /// [checkWithStatus]——否则界面会把网络故障说成「已是最新版本」。
  static Future<UpdateInfo?> check() async => (await checkWithStatus()).info;

  /// 带状态的检查：多返回一个 `failed`，表示根本没能判断（两个源都拿不到清单）。
  static Future<({UpdateInfo? info, bool failed})> checkWithStatus() async {
    final info =
        await _fetchManifest(pagesManifest) ??
        await _fetchManifest(giteeManifest) ??
        await _fetchManifest(githubManifest);
    if (info == null) {
      // 两个镜像都没拿到清单：是网络/解析问题，不是「没有新版本」
      return (info: null, failed: true);
    }
    final current = await _currentVersionCode();
    if (info.versionCode <= current) return (info: null, failed: false);
    if (info.githubUrl.isEmpty && info.giteeUrl.isEmpty) {
      // 清单存在但下载地址都缺，等价于「无法提供更新」
      return (info: null, failed: true);
    }
    return (
      info: info.withMandatory(
        isMandatory(current: current, min: info.minVersionCode),
      ),
      failed: false,
    );
  }

  /// 是否必须更新：本机版本低于云端要求的最低版本。
  /// 纯函数，方便单测；min <= 0 一律不强制（默认行为）。
  static bool isMandatory({required int current, required int min}) =>
      min > 0 && current < min;

  /// 手动下载兜底：自动下载失败时让用户去浏览器拿安装包。
  static const String releasePage =
      'https://github.com/extrisha/Sawayaka516/releases/latest';

  static Future<int> _currentVersionCode() async {
    try {
      final info = await PackageInfo.fromPlatform();
      return int.tryParse(info.buildNumber) ?? 0;
    } catch (_) {
      return 0;
    }
  }

  static final Dio _dio = ApiClient.scoped(
    connectTimeout: const Duration(seconds: 10),
    receiveTimeout: const Duration(seconds: 10),
  );

  static Future<UpdateInfo?> _fetchManifest(String url) async {
    try {
      final response = await _dio.get<String>(
        url,
        options: Options(
          headers: <String, String>{'User-Agent': 'Litang-Updater'},
          responseType: ResponseType.plain,
        ),
      );
      if (response.statusCode != 200 || response.data == null) return null;
      final map = jsonDecode(response.data!) as Map<String, dynamic>;
      return UpdateInfo.fromJson(map);
    } catch (_) {
      return null;
    }
  }

  /// 下载 APK，返回本地路径。默认 Gitee 优先（国内更快），失败自动切 GitHub。
  static Future<String> download(
    UpdateInfo info, {
    void Function(double progress)? onProgress,
  }) async {
    final urls = candidateUrls(info);
    Object? lastError;
    for (var i = 0; i < urls.length; i++) {
      try {
        final path = await _downloadOne(
          urls[i],
          info.version,
          info.sha256,
          onProgress,
          allowFallback: i < urls.length - 1,
        );
        return path;
      } catch (e) {
        lastError = e;
      }
    }
    throw Exception('下载失败：${lastError ?? '没有可用的下载地址'}');
  }

  /// 候选下载地址（按顺序试）。
  ///
  /// 顺序是 **Gitee → Gitee 的 v 前缀备选 → GitHub**：
  /// 国内连 Gitee 更稳，GitHub 放最后兜底（海外或直连能通的场景）。
  ///
  /// Gitee 的地址里写死了 release tag，而 tag 有没有 `v` 前缀是靠人记的
  /// （历史上 v0.2.x / v0.3.0 带 v，0.4.x 不带），写错就是 404，
  /// 所以两种写法都排进去，谁通用谁。
  static List<String> candidateUrls(UpdateInfo info) {
    final out = <String>[];
    void add(String url) {
      final trimmed = url.trim();
      // 强制要求 HTTPS 下载链接，防止明文 HTTP 降级与中间人替换
      if (trimmed.isNotEmpty &&
          trimmed.startsWith('https://') &&
          !out.contains(trimmed)) {
        out.add(trimmed);
      }
    }

    add(info.giteeUrl);
    for (final url in _tagVariants(info.giteeUrl)) {
      add(url);
    }
    add(info.githubUrl);
    return out;
  }

  /// 把 `/download/<tag>/` 里的 tag 在「带 v」和「不带 v」之间来回换。
  static List<String> _tagVariants(String url) {
    if (url.isEmpty) return const <String>[];
    final match = RegExp(r'/download/([^/]+)/').firstMatch(url);
    if (match == null) return const <String>[];
    final tag = match.group(1)!;
    final alt = tag.startsWith('v') ? tag.substring(1) : 'v$tag';
    if (alt.isEmpty) return const <String>[];
    return <String>[url.replaceFirst(match.group(0)!, '/download/$alt/')];
  }

  static Future<String> _downloadOne(
    String url,
    String version,
    String expectedSha256,
    void Function(double)? onProgress, {
    bool allowFallback = false,
  }) async {
    // 下载单独一个客户端：30s 连接、300s 接收；APK 重下代价太大，
    // 用 `skipRetry` 关掉 ApiClient 的幂等重试
    final downloadDio = ApiClient.scoped(
      connectTimeout: const Duration(seconds: 30),
      receiveTimeout: const Duration(seconds: 300),
    );
    try {
      final response = await downloadDio.get<ResponseBody>(
        url,
        options: Options(
          headers: <String, String>{'User-Agent': 'Litang-Updater'},
          responseType: ResponseType.stream,
          extra: <String, dynamic>{'skipRetry': true},
        ),
      );
      if ((response.statusCode ?? 0) != 200 || response.data == null) {
        throw Exception('HTTP ${response.statusCode}');
      }
      final dir =
          await (tempDirectoryOverride?.call() ?? getTemporaryDirectory());
      // 防范路径穿越 (Path Traversal)
      final safeVersion = version.replaceAll(RegExp(r'[^0-9A-Za-z_.-]'), '_');
      final file = File('${dir.path}/litang-$safeVersion.apk');
      final sink = file.openWrite();
      var received = 0;
      final total = response.data!.contentLength;
      final watch = Stopwatch()..start();
      await for (final chunk in response.data!.stream) {
        sink.add(chunk);
        received += chunk.length;
        if (total > 0) {
          onProgress?.call(received / total);
        }
        // 下载 5 秒后如果速度低于 120KB/s，放弃当前源，切下一个源
        if (allowFallback && watch.elapsed.inSeconds >= 5) {
          final seconds = watch.elapsedMilliseconds / 1000;
          if (seconds > 0 && received / seconds < 120 * 1024) {
            await sink.close();
            try {
              await file.delete();
            } catch (_) {
              // ignore
            }
            throw _SlowDownload();
          }
        }
      }
      await sink.close();

      // 强制完整性核验：禁止空哈希跳过检查，流式计算防 OOM 崩溃
      final cleanExpected = expectedSha256.trim().toLowerCase();
      if (cleanExpected.isEmpty) {
        try {
          await file.delete();
        } catch (_) {}
        throw Exception('安装包校验失败：缺少预期 SHA-256');
      }

      final digest = (await sha256.bind(file.openRead()).first)
          .toString()
          .toLowerCase();
      if (digest != cleanExpected) {
        try {
          await file.delete();
        } catch (_) {}
        throw Exception('安装包校验失败');
      }

      return file.path;
    } finally {
      downloadDio.close();
    }
  }

  /// 调系统安装器。
  static Future<void> install(String path) async {
    await OpenFilex.open(path);
  }
}

class _SlowDownload implements Exception {}
