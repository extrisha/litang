import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

import '../data/app_exception.dart';
import '../data/http/api_client.dart';

/// 更新包类型。
enum UpdatePackageKind { apk, windowsSetup, windowsPortable }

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
    this.packageKind = UpdatePackageKind.apk,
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

  /// 当前平台命中的更新包类型。
  final UpdatePackageKind packageKind;

  UpdateInfo withMandatory(bool value) => UpdateInfo(
    version: version,
    versionCode: versionCode,
    notes: notes,
    githubUrl: githubUrl,
    giteeUrl: giteeUrl,
    sha256: sha256,
    minVersionCode: minVersionCode,
    mandatory: value,
    packageKind: packageKind,
  );

  static int? _asPositiveInt(Object? raw) {
    if (raw is num && raw.isFinite) {
      final value = raw.toInt();
      return value > 0 ? value : null;
    }
    return null;
  }

  static int _asNonNegativeInt(Object? raw) {
    if (raw is num && raw.isFinite) {
      final value = raw.toInt();
      return value >= 0 ? value : 0;
    }
    return 0;
  }

  static UpdateInfo? fromJson(
    Map<String, dynamic> json, {
    TargetPlatform? platform,
    bool? windowsInstalled,
  }) {
    final target = platform ?? defaultTargetPlatform;
    if (target == TargetPlatform.windows) {
      return _fromWindowsJson(
        json,
        installed: windowsInstalled ?? UpdateService.isWindowsInstalled(),
      );
    }
    final version = (json['version'] ?? '').toString().trim();
    final code = _asPositiveInt(json['versionCode']);
    if (version.isEmpty || code == null) return null;
    return UpdateInfo(
      version: version,
      versionCode: code,
      notes: (json['notes'] ?? '').toString(),
      githubUrl: (json['apk_github'] ?? '').toString(),
      giteeUrl: (json['apk_gitee'] ?? '').toString(),
      sha256: (json['sha256'] ?? '').toString().toLowerCase(),
      minVersionCode: _asNonNegativeInt(json['minVersionCode']),
      packageKind: UpdatePackageKind.apk,
    );
  }

  static UpdateInfo? _fromWindowsJson(
    Map<String, dynamic> json, {
    required bool installed,
  }) {
    final rawWin = json['windows'];
    if (rawWin is! Map) return null;
    final win = Map<String, dynamic>.from(rawWin);
    final version = (win['version'] ?? json['version'] ?? '').toString().trim();
    final code =
        _asPositiveInt(win['versionCode']) ??
        _asPositiveInt(json['versionCode']);
    if (version.isEmpty || code == null) return null;

    final setupGithub = (win['setup_github'] ?? '').toString().trim();
    final setupCdn = (win['setup_cdn'] ?? '').toString().trim();
    final setupSha = (win['setup_sha256'] ?? '')
        .toString()
        .trim()
        .toLowerCase();
    final hasSetup =
        (setupGithub.isNotEmpty || setupCdn.isNotEmpty) && setupSha.isNotEmpty;

    final portableGithub = (win['portable_github'] ?? '').toString().trim();
    final portableCdn = (win['portable_cdn'] ?? '').toString().trim();
    final portableSha = (win['portable_sha256'] ?? '')
        .toString()
        .trim()
        .toLowerCase();
    final hasPortable =
        (portableGithub.isNotEmpty || portableCdn.isNotEmpty) &&
        portableSha.isNotEmpty;

    if (!hasSetup && !hasPortable) return null;

    final useSetup = installed ? hasSetup : !hasPortable;
    final notes = (win['notes'] ?? json['notes'] ?? '').toString();
    final minCode = _asNonNegativeInt(win['minVersionCode']);

    return UpdateInfo(
      version: version,
      versionCode: code,
      notes: notes,
      githubUrl: useSetup ? setupGithub : portableGithub,
      giteeUrl: useSetup ? setupCdn : portableCdn,
      sha256: useSetup ? setupSha : portableSha,
      minVersionCode: minCode,
      packageKind: useSetup
          ? UpdatePackageKind.windowsSetup
          : UpdatePackageKind.windowsPortable,
    );
  }
}

/// 自动更新：CDN/镜像优先（国内快），GitHub 兜底。
class UpdateService {
  UpdateService._();

  /// 支持 Android `.apk` 与 Windows 安装器 / 便携包。
  static bool get isSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.windows);

  /// 单测里替换临时目录用。
  @visibleForTesting
  static Future<Directory> Function()? tempDirectoryOverride;

  /// 单测里覆盖 Windows 安装版判定（默认检测可执行文件同级 `.installed` 标记）。
  @visibleForTesting
  static bool? windowsInstalledOverride;

  /// 单测里覆盖外部进程拉起。
  @visibleForTesting
  static Future<void> Function(String executable, List<String> arguments)?
  processStarterOverride;

  /// 单测里覆盖当前可执行文件路径（用于验证自动检测安装目录）。
  @visibleForTesting
  static String? windowsExecutablePathOverride;

  /// 单测里覆盖 Windows 提权安装启动器。
  @visibleForTesting
  static Future<String?> Function(String path, String args)?
  elevatedLauncherOverride;

  /// 单测里覆盖进程退出。
  @visibleForTesting
  static void Function(int code)? exitOverride;

  /// 单测里覆盖下载用 Dio 实例。
  @visibleForTesting
  static Dio Function()? downloadDioFactoryOverride;

  static const MethodChannel _windowChannel = MethodChannel('litang/window');

  /// 返回当前 Windows 客户端所在目录，供更新器传入 `/DIR=...` 自动覆盖原路径。
  static String? currentWindowsInstallDir() {
    final override = windowsExecutablePathOverride;
    if (override != null && override.trim().isNotEmpty) {
      return File(override).parent.path;
    }
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.windows) {
      return null;
    }
    try {
      return File(Platform.resolvedExecutable).parent.path;
    } catch (_) {
      return null;
    }
  }

  static String _trimTrailingSeparators(String path) {
    var dir = path.trim();
    while (dir.length > 1 && (dir.endsWith(r'\') || dir.endsWith('/'))) {
      if (dir.length == 3 &&
          dir[1] == ':' &&
          RegExp(r'^[A-Za-z]$').hasMatch(dir[0])) {
        break;
      }
      dir = dir.substring(0, dir.length - 1);
    }
    return dir;
  }

  /// 生成 Windows 安装器命令行参数；若能识别当前 `litang.exe` 目录则自动附带 `/DIR=...`。
  static List<String> windowsSetupArgs({String? installDir}) {
    final dir = _trimTrailingSeparators(installDir ?? '');
    return <String>[
      '/SILENT',
      '/CLOSEAPPLICATIONS',
      '/RESTARTAPPLICATIONS',
      if (dir.isNotEmpty) '/DIR=$dir',
    ];
  }

  /// 将参数列表拼装为 `ShellExecuteExW` 可安全解析的命令行字符串。
  static String formatWindowsArgs(List<String> args) => args
      .map((arg) {
        if (!arg.contains(RegExp(r'[\s"]'))) return arg;
        final buf = StringBuffer('"');
        var backslashes = 0;
        for (var i = 0; i < arg.length; i++) {
          final ch = arg[i];
          if (ch == r'\') {
            backslashes++;
          } else if (ch == '"') {
            buf.write(r'\' * (backslashes * 2 + 1));
            buf.write('"');
            backslashes = 0;
          } else {
            if (backslashes > 0) {
              buf.write(r'\' * backslashes);
              backslashes = 0;
            }
            buf.write(ch);
          }
        }
        if (backslashes > 0) {
          buf.write(r'\' * (backslashes * 2));
        }
        buf.write('"');
        return buf.toString();
      })
      .join(' ');

  /// 判断当前 Windows 客户端是否由安装器安装（用于选择静默覆盖更新或便携包更新）。
  static bool isWindowsInstalled() {
    if (windowsInstalledOverride != null) return windowsInstalledOverride!;
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.windows) {
      return false;
    }
    try {
      final exeDir = currentWindowsInstallDir();
      if (exeDir == null || exeDir.isEmpty) return false;
      return File('$exeDir${Platform.pathSeparator}.installed').existsSync();
    } catch (_) {
      return false;
    }
  }

  static Future<Directory?> _existingTempDir() async {
    try {
      final dir =
          await (tempDirectoryOverride?.call() ?? getTemporaryDirectory());
      return await dir.exists() ? dir : null;
    } catch (_) {
      return null;
    }
  }

  static bool _isCachedInstaller(String name) =>
      name.startsWith('litang-') &&
      (name.endsWith('.apk') || name.endsWith('.exe') || name.endsWith('.zip'));

  /// 统计临时目录里残留安装包体积（字节）。
  static Future<int> cachedApkSize() async {
    final dir = await _existingTempDir();
    if (dir == null) return 0;
    var total = 0;
    try {
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.last;
        if (!_isCachedInstaller(name)) continue;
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
        if (!_isCachedInstaller(name)) continue;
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

  /// 带状态的检查：多返回一个 `failed`，表示根本没能判断（镜像源均不可达或解析异常）。
  static Future<({UpdateInfo? info, bool failed})> checkWithStatus() async {
    final fetched =
        await _fetchManifest(pagesManifest) ??
        await _fetchManifest(giteeManifest) ??
        await _fetchManifest(githubManifest);
    if (fetched == null) {
      // 镜像均没拿到合法清单：是网络/解析问题，不是「没有新版本」
      return (info: null, failed: true);
    }
    final info = UpdateInfo.fromJson(fetched);
    if (info == null) {
      // 清单合法但当前平台暂未发布新版本
      return (info: null, failed: false);
    }
    final current = await _currentVersionCode();
    if (current <= 0) return (info: null, failed: true);
    if (info.versionCode <= current) return (info: null, failed: false);
    if (candidateUrls(info).isEmpty) {
      // 清单存在但没有可用 HTTPS 下载地址，等价于「无法提供更新」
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

  static Future<Map<String, dynamic>?> _fetchManifest(String url) async {
    try {
      final response = await _dio.get<String>(
        url,
        options: Options(
          headers: <String, String>{'User-Agent': 'Litang-Updater'},
          responseType: ResponseType.plain,
        ),
      );
      if (response.statusCode != 200 || response.data == null) return null;
      final decoded = jsonDecode(response.data!);
      if (decoded is! Map<String, dynamic>) return null;
      return decoded;
    } catch (_) {
      return null;
    }
  }

  /// 下载安装包，返回本地路径。默认 CDN/镜像优先，失败自动切 GitHub。
  static Future<String> download(
    UpdateInfo info, {
    void Function(double progress)? onProgress,
    CancelToken? cancelToken,
  }) async {
    final urls = candidateUrls(info);
    Object? lastError;
    for (var i = 0; i < urls.length; i++) {
      if (cancelToken?.isCancelled ?? false) {
        throw const UpdateCancelledException();
      }
      try {
        final path = await _downloadOne(
          urls[i],
          info.version,
          info.sha256,
          info.packageKind,
          onProgress,
          allowFallback: i < urls.length - 1,
          cancelToken: cancelToken,
        );
        return path;
      } on UpdateCancelledException {
        rethrow;
      } catch (e) {
        if (e is DioException && e.type == DioExceptionType.cancel) {
          throw const UpdateCancelledException();
        }
        lastError = e;
      }
    }
    debugPrint('[update] 下载失败: $lastError');
    if (lastError is AppException && lastError.failure == AppFailure.parse) {
      throw lastError;
    }
    throw AppException(
      AppFailure.network,
      urls.isEmpty ? '没有可用的下载地址，请改用手动下载' : '安装包下载失败，请检查网络或改用手动下载',
      lastError,
    );
  }

  /// 候选下载地址（按顺序试）。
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

  static String _fileNameFor(String safeVersion, UpdatePackageKind kind) {
    switch (kind) {
      case UpdatePackageKind.apk:
        return 'litang-$safeVersion.apk';
      case UpdatePackageKind.windowsSetup:
        return 'litang-$safeVersion-setup.exe';
      case UpdatePackageKind.windowsPortable:
        return 'litang-$safeVersion-portable.zip';
    }
  }

  static Future<String> _downloadOne(
    String url,
    String version,
    String expectedSha256,
    UpdatePackageKind kind,
    void Function(double)? onProgress, {
    bool allowFallback = false,
    CancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      throw const UpdateCancelledException();
    }
    final cleanExpected = expectedSha256.trim().toLowerCase();
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(cleanExpected)) {
      throw const AppException(
        AppFailure.parse,
        '安装包校验失败：预期校验值缺失或格式异常，请改用手动下载',
      );
    }

    // 下载单独一个客户端：30s 连接、300s 接收；大包重下代价太大，
    // 用 `skipRetry` 关掉 ApiClient 的幂等重试
    final downloadDio =
        downloadDioFactoryOverride?.call() ??
        ApiClient.scoped(
          connectTimeout: const Duration(seconds: 30),
          receiveTimeout: const Duration(seconds: 300),
        );
    File? partialFile;
    IOSink? sink;
    try {
      final response = await downloadDio.get<ResponseBody>(
        url,
        cancelToken: cancelToken,
        options: Options(
          headers: <String, String>{'User-Agent': 'Litang-Updater'},
          responseType: ResponseType.stream,
          extra: <String, dynamic>{'skipRetry': true},
        ),
      );
      if ((response.statusCode ?? 0) != 200 || response.data == null) {
        throw AppException(
          AppFailure.server,
          '安装包下载失败（HTTP ${response.statusCode ?? 0}），请稍后重试或改用手动下载',
        );
      }
      final dir =
          await (tempDirectoryOverride?.call() ?? getTemporaryDirectory());
      // 防范路径穿越 (Path Traversal)
      final safeVersion = version.replaceAll(RegExp(r'[^0-9A-Za-z_.-]'), '_');
      final file = File(
        '${dir.path}${Platform.pathSeparator}${_fileNameFor(safeVersion, kind)}',
      );
      partialFile = file;
      final activeSink = file.openWrite();
      sink = activeSink;
      var received = 0;
      final total = response.data!.contentLength;
      final watch = Stopwatch()..start();
      await for (final chunk in response.data!.stream) {
        if (cancelToken?.isCancelled ?? false) {
          throw const UpdateCancelledException();
        }
        activeSink.add(chunk);
        received += chunk.length;
        if (total > 0) {
          onProgress?.call(received / total);
        }
        // 下载 5 秒后如果速度低于 120KB/s，放弃当前源，切下一个源
        if (allowFallback && watch.elapsed.inSeconds >= 5) {
          final seconds = watch.elapsedMilliseconds / 1000;
          if (seconds > 0 && received / seconds < 120 * 1024) {
            await activeSink.close();
            sink = null;
            try {
              await file.delete();
            } catch (_) {
              // ignore
            }
            throw _SlowDownload();
          }
        }
      }
      await activeSink.close();
      sink = null;

      // 强制完整性核验：流式计算防 OOM 崩溃
      final digest = (await sha256.bind(file.openRead()).first)
          .toString()
          .toLowerCase();
      if (digest != cleanExpected) {
        try {
          await file.delete();
        } catch (_) {}
        throw const AppException(AppFailure.parse, '安装包校验失败，请重试或改用手动下载');
      }

      return file.path;
    } catch (e) {
      await sink?.close();
      try {
        if (partialFile != null && await partialFile.exists()) {
          await partialFile.delete();
        }
      } catch (_) {}
      if (e is UpdateCancelledException ||
          (e is DioException && e.type == DioExceptionType.cancel)) {
        throw const UpdateCancelledException();
      }
      rethrow;
    } finally {
      downloadDio.close();
    }
  }

  /// 执行安装或打开更新包目录。
  static Future<void> install(
    String path, {
    UpdatePackageKind kind = UpdatePackageKind.apk,
  }) async {
    switch (kind) {
      case UpdatePackageKind.apk:
        final result = await OpenFilex.open(path);
        if (result.type != ResultType.done) {
          debugPrint('[update] 打开系统安装器失败: ${result.type} ${result.message}');
          throw AppException(
            AppFailure.unknown,
            '未能打开系统安装器（${result.message}），请手动安装或重试',
          );
        }
      case UpdatePackageKind.windowsSetup:
        final args = windowsSetupArgs(installDir: currentWindowsInstallDir());
        if (processStarterOverride != null) {
          await processStarterOverride!(path, args);
        } else {
          final formatted = formatWindowsArgs(args);
          final status = elevatedLauncherOverride != null
              ? await elevatedLauncherOverride!(path, formatted)
              : await _windowChannel.invokeMethod<String>(
                  'launchElevated',
                  <String, String>{'path': path, 'args': formatted},
                );
          if (status == 'cancelled') {
            throw const AppException(AppFailure.unknown, '已取消管理员授权，未能启动安装程序');
          }
          if (status != 'ok') {
            debugPrint('[update] 启动安装程序失败: $status');
            throw const AppException(AppFailure.unknown, '未能启动安装程序，请改用手动下载');
          }
        }
        if (exitOverride == null) {
          try {
            await _windowChannel.invokeMethod<void>('saveWindowState');
          } catch (_) {}
        }
        (exitOverride ?? exit)(0);
      case UpdatePackageKind.windowsPortable:
        final args = <String>['/select,$path'];
        if (processStarterOverride != null) {
          await processStarterOverride!('explorer.exe', args);
        } else {
          await Process.start(
            'explorer.exe',
            args,
            mode: ProcessStartMode.detached,
          );
        }
    }
  }
}

class _SlowDownload implements Exception {}

/// 用户主动取消更新下载。
class UpdateCancelledException implements Exception {
  const UpdateCancelledException();
}
