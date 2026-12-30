import 'dart:collection';
import 'dart:io';

import 'ext_models.dart';

/// 扩展多文件归档包的静态资源路径解析、MIME 推断与安全边界校验工具。
///
/// 内置按 `(unpackedRootPath, sha256Fingerprint)` 隔离的有界 LRU 缓存，
/// 将并发加载曲绘/字体/脚本及原生列表滚动期间的重复文件系统 syscall 降至接近 0。
class ExtAssetResolver {
  ExtAssetResolver._();

  static const int _maxCanonicalRootCache = 32;
  static const int _maxResolvedFileCache = 1024;

  static final LinkedHashMap<String, String> _canonicalRootCache =
      LinkedHashMap<String, String>();
  static final LinkedHashMap<String, File> _resolvedFileCache =
      LinkedHashMap<String, File>();

  static const Map<String, String> _mimeByExtension = <String, String>{
    '.html': 'text/html; charset=utf-8',
    '.htm': 'text/html; charset=utf-8',
    '.js': 'application/javascript; charset=utf-8',
    '.mjs': 'application/javascript; charset=utf-8',
    '.cjs': 'application/javascript; charset=utf-8',
    '.css': 'text/css; charset=utf-8',
    '.json': 'application/json; charset=utf-8',
    '.map': 'application/json; charset=utf-8',
    '.wasm': 'application/wasm',
    '.png': 'image/png',
    '.webp': 'image/webp',
    '.jpg': 'image/jpeg',
    '.jpeg': 'image/jpeg',
    '.gif': 'image/gif',
    '.svg': 'image/svg+xml',
    '.ico': 'image/x-icon',
    '.avif': 'image/avif',
    '.woff': 'font/woff',
    '.woff2': 'font/woff2',
    '.ttf': 'font/ttf',
    '.otf': 'font/otf',
    '.mp3': 'audio/mpeg',
    '.wav': 'audio/wav',
    '.ogg': 'audio/ogg',
    '.m4a': 'audio/mp4',
    '.flac': 'audio/flac',
    '.mp4': 'video/mp4',
    '.webm': 'video/webm',
    '.txt': 'text/plain; charset=utf-8',
    '.md': 'text/markdown; charset=utf-8',
    '.xml': 'application/xml; charset=utf-8',
    '.csv': 'text/csv; charset=utf-8',
  };

  /// 原生声明式图片积木允许加载的位图后缀白名单（拒绝 SVG）。
  static const Set<String> _nativeImageExtensions = <String>{
    '.png',
    '.webp',
    '.jpg',
    '.jpeg',
    '.gif',
  };

  static String _normalizeRootKey(String rootPath) {
    var s = rootPath.replaceAll('\\', '/');
    while (s.length > 1 && s.endsWith('/')) {
      s = s.substring(0, s.length - 1);
    }
    return Platform.isWindows ? s.toLowerCase() : s;
  }

  /// 清空路径解析缓存（在扩展卸载、覆盖升级或测试重置时调用）。
  static void clearCache({String? rootPath}) {
    if (rootPath == null) {
      _canonicalRootCache.clear();
      _resolvedFileCache.clear();
      return;
    }
    final normKey = _normalizeRootKey(rootPath);
    _canonicalRootCache.remove(normKey);
    final prefix = '$normKey|';
    _resolvedFileCache.removeWhere((k, _) => k.startsWith(prefix));
  }

  /// 精准驱逐单个文件的路径缓存（用于读盘遇 `FileSystemException` 时自愈）。
  static void evictFile(ExtPackage pkg, String relativePath) {
    final rootPath = pkg.unpackedRootPath;
    if (rootPath == null || rootPath.isEmpty) return;
    final normalized = tryNormalizeExtAssetPath(relativePath);
    if (normalized == null) return;
    final cacheKey =
        '${_normalizeRootKey(rootPath)}|${pkg.sha256Fingerprint}|$normalized';
    _resolvedFileCache.remove(cacheKey);
  }

  /// 校验规范化后的目标路径是否严格位于规范根目录内。
  static bool isWithinCanonicalDirectory(
    String canonicalRoot,
    String canonicalTarget,
  ) {
    final sep = Platform.pathSeparator;
    final prefix = canonicalRoot.endsWith(sep)
        ? canonicalRoot
        : '$canonicalRoot$sep';
    if (Platform.isWindows) {
      return canonicalTarget.toLowerCase().startsWith(prefix.toLowerCase());
    }
    return canonicalTarget.startsWith(prefix);
  }

  /// 根据文件相对路径推断标准 MIME 类型。
  static String mimeTypeForPath(String relativePath) {
    final trimmed = relativePath.trim();
    final dot = trimmed.lastIndexOf('.');
    if (dot < 0 || dot == trimmed.length - 1) {
      return 'application/octet-stream';
    }
    final ext = trimmed.substring(dot).toLowerCase();
    return _mimeByExtension[ext] ?? 'application/octet-stream';
  }

  /// 是否允许作为原生声明式 `image` 积木的本地图片格式。
  static bool isAllowedNativeImagePath(String relativePath) {
    final trimmed = relativePath.trim();
    final dot = trimmed.lastIndexOf('.');
    if (dot < 0) return false;
    return _nativeImageExtensions.contains(
      trimmed.substring(dot).toLowerCase(),
    );
  }

  static String? _canonicalRootOf(String rootPath) {
    final normKey = _normalizeRootKey(rootPath);
    final cached = _canonicalRootCache.remove(normKey);
    if (cached != null) {
      _canonicalRootCache[normKey] = cached;
      return cached;
    }
    final rootDir = Directory(rootPath);
    if (!rootDir.existsSync()) return null;
    try {
      final canonical = rootDir.resolveSymbolicLinksSync();
      if (_canonicalRootCache.length >= _maxCanonicalRootCache) {
        _canonicalRootCache.remove(_canonicalRootCache.keys.first);
      }
      _canonicalRootCache[normKey] = canonical;
      return canonical;
    } catch (_) {
      return null;
    }
  }

  /// 将请求路径安全解析到 `pkg.unpackedRootPath` 内的真实文件。
  ///
  /// 严格防御路径穿越、符号链接逃逸与内部隐藏文件读取。
  static File? resolvePackageFile(ExtPackage pkg, String relativePath) {
    final rootPath = pkg.unpackedRootPath;
    if (!pkg.isArchive || rootPath == null || rootPath.isEmpty) {
      return null;
    }
    final normalized = tryNormalizeExtAssetPath(relativePath);
    if (normalized == null) return null;

    // 若已持有完整资产索引，O(log N) 过滤不存在路径，零磁盘 syscall。
    if (pkg.assetEntries.isNotEmpty && !pkg.containsAssetPath(normalized)) {
      return null;
    }

    final normRootKey = _normalizeRootKey(rootPath);
    final cacheKey = '$normRootKey|${pkg.sha256Fingerprint}|$normalized';
    final cached = _resolvedFileCache.remove(cacheKey);
    if (cached != null) {
      _resolvedFileCache[cacheKey] = cached;
      return cached;
    }

    final canonicalRoot = _canonicalRootOf(rootPath);
    if (canonicalRoot == null) return null;

    final sep = Platform.pathSeparator;
    final candidatePath =
        '$rootPath$sep${sep == '/' ? normalized : normalized.replaceAll('/', sep)}';
    // 单次 lstat 合并存在性、非目录与非符号链接检查。
    if (FileSystemEntity.typeSync(candidatePath, followLinks: false) !=
        FileSystemEntityType.file) {
      return null;
    }

    try {
      final canonicalTarget = File(candidatePath).resolveSymbolicLinksSync();
      if (!isWithinCanonicalDirectory(canonicalRoot, canonicalTarget)) {
        return null;
      }
      final resolved = File(canonicalTarget);
      if (_resolvedFileCache.length >= _maxResolvedFileCache) {
        _resolvedFileCache.remove(_resolvedFileCache.keys.first);
      }
      _resolvedFileCache[cacheKey] = resolved;
      return resolved;
    } catch (_) {
      return null;
    }
  }

  /// 解析原生声明式 `image` 积木引用的包内本地位图文件。
  static File? resolveNativeImageFile(ExtPackage pkg, String relativePath) {
    final normalized = tryNormalizeExtAssetPath(relativePath);
    if (normalized == null || !isAllowedNativeImagePath(normalized)) {
      return null;
    }
    return resolvePackageFile(pkg, normalized);
  }

  /// 扫描已解压目录生成排序后的静态资源条目清单（排除内部 `.litang_*` 文件）。
  static List<ExtAssetEntry> scanUnpackedAssets(Directory rootDir) {
    if (!rootDir.existsSync()) return const <ExtAssetEntry>[];
    final canonicalRoot = rootDir.resolveSymbolicLinksSync();
    final entries = <ExtAssetEntry>[];

    void walk(Directory dir, String prefix) {
      for (final entity in dir.listSync(followLinks: false)) {
        if (entity is Link) continue;
        final name = _basename(entity.path);
        if (name.isEmpty || name.startsWith('.litang_')) continue;
        final rel = prefix.isEmpty ? name : '$prefix/$name';
        if (entity is Directory) {
          walk(entity, rel);
        } else if (entity is File) {
          final normalized = tryNormalizeExtAssetPath(rel);
          if (normalized == null) continue;
          try {
            final resolved = entity.resolveSymbolicLinksSync();
            if (!isWithinCanonicalDirectory(canonicalRoot, resolved)) continue;
            final stat = entity.statSync();
            entries.add(
              ExtAssetEntry(
                path: normalized,
                size: stat.size,
                mimeType: mimeTypeForPath(normalized),
              ),
            );
          } catch (_) {
            continue;
          }
        }
      }
    }

    walk(rootDir, '');
    entries.sort((a, b) => a.path.compareTo(b.path));
    return List<ExtAssetEntry>.unmodifiable(entries);
  }

  static String _basename(String path) {
    final normalized = path.replaceAll('\\', '/');
    final idx = normalized.lastIndexOf('/');
    return idx >= 0 ? normalized.substring(idx + 1) : normalized;
  }
}
