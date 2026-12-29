import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

import '../../services/ext/ext_asset_server.dart';
import '../cache_store.dart';
import 'ext_asset_resolver.dart';
import 'ext_models.dart';
import 'ext_verifier.dart';

/// 已安装 `.ltplug` 扩展与插件隔离 KV 存储的本地持久化管理器。
///
/// 目录结构（`<appSupport>/ext/`）：
/// - `<id>.ltplug`：原始扩展包（JSON 信封或 ZIP 多文件归档）
/// - `unpacked/<id>/`：ZIP 扩展解压后的只读静态资源目录（附 `.litang_sha256` 标记）
/// - `state.json`：启停状态、安装时间与高敏权限授权
/// - `kv/<id>.json`：插件隔离的全局/账号 KV 数据
class ExtStore {
  ExtStore._();

  static final ExtStore instance = ExtStore._();

  static const String _secureKeyPrefix = 'ext_secure_kv_v1_';
  static const String _unpackedShaMarker = '.litang_sha256';
  static const String _unpackedIndexFile = '.litang_index.json';
  static const int _unpackedIndexVersion = 1;
  static const int _maxUnpackedIndexBytes = 2 * 1024 * 1024;
  static const int _maxShaMarkerBytes = 256;

  /// 随应用内置并在首次启动自动预装的扩展清单。
  static const List<({String id, String assetPath})> bundledExtensions =
      <({String id, String assetPath})>[
        (
          id: 'com.litang.theme.catppuccin',
          assetPath: 'assets/extensions/com.litang.theme.catppuccin.ltplug',
        ),
      ];

  @visibleForTesting
  static Future<Directory> Function()? directoryOverride;

  @visibleForTesting
  static Future<List<({String id, String rawJson})>> Function()?
  bundledExtensionsLoaderOverride;

  @visibleForTesting
  static Map<String, String>? secureStorageOverride;

  static const FlutterSecureStorage _secureStorage = kDefaultSecureStorage;

  final Map<String, Future<void>> _kvQueues = <String, Future<void>>{};
  final Map<String, Map<String, Map<String, dynamic>>> _kvMemoryCache =
      <String, Map<String, Map<String, dynamic>>>{};
  Future<void>? _stateQueue;

  @visibleForTesting
  void debugReset() {
    _stateQueue = null;
    _kvQueues.clear();
    _kvMemoryCache.clear();
    ExtAssetResolver.clearCache();
    ExtAssetServer.clearStaticCache();
  }

  /// 通过 `.bak` 原子交换替换目标文件，避免先删后改名在崩溃/文件锁时丢失原文件。
  Future<void> _replaceFileAtomically(File tmp, File target) async {
    final bak = File('${target.path}.bak');
    var movedOld = false;
    try {
      if (await bak.exists()) {
        try {
          await bak.delete();
        } catch (_) {}
      }
      if (await target.exists()) {
        await target.rename(bak.path);
        movedOld = true;
      }
      await tmp.rename(target.path);
      if (movedOld && await bak.exists()) {
        try {
          await bak.delete();
        } catch (_) {}
      }
    } catch (_) {
      if (movedOld && !await target.exists() && await bak.exists()) {
        try {
          await bak.rename(target.path);
        } catch (_) {}
      }
      rethrow;
    }
  }

  Future<Directory> _baseDir() async {
    final override = directoryOverride;
    final root = await (override?.call() ?? getApplicationSupportDirectory());
    final dir = Directory('${root.path}${Platform.pathSeparator}ext');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<Directory> _kvDir() async {
    final base = await _baseDir();
    final dir = Directory('${base.path}${Platform.pathSeparator}kv');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<Directory> _unpackedBaseDir(Directory base) async {
    final dir = Directory('${base.path}${Platform.pathSeparator}unpacked');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Directory _unpackedDirFor(Directory base, String id) => Directory(
    '${base.path}${Platform.pathSeparator}unpacked${Platform.pathSeparator}$id',
  );

  Future<void> _deleteDirectoryQuietly(Directory dir) async {
    if (!await dir.exists()) return;
    try {
      await dir.delete(recursive: true);
    } catch (_) {
      // 忽略 Windows 偶发短暂文件锁，下次启动清扫残留临时目录。
    }
  }

  Future<void> _cleanupStaleTempDirs(Directory base) async {
    final unpackedRoot = Directory(
      '${base.path}${Platform.pathSeparator}unpacked',
    );
    if (!await unpackedRoot.exists()) return;
    try {
      await for (final entity in unpackedRoot.list()) {
        if (entity is! Directory) continue;
        final name = entity.uri.pathSegments
            .where((s) => s.isNotEmpty)
            .lastOrNull;
        if (name != null &&
            (name.contains('.tmp-') || name.contains('.old-'))) {
          await _deleteDirectoryQuietly(entity);
        }
      }
    } catch (_) {}
  }

  Future<void> _writeUnpackedIndexAndMarker(
    Directory dir, {
    required String sha256Fingerprint,
    required int packageBytes,
    required int packageMtimeMs,
    required List<ExtAssetEntry> assets,
  }) async {
    final indexPayload = jsonEncode(<String, dynamic>{
      'v': _unpackedIndexVersion,
      'sha256': sha256Fingerprint,
      'packageBytes': packageBytes,
      'packageMtimeMs': packageMtimeMs,
      'assets': <List<Object>>[
        for (final a in assets) <Object>[a.path, a.size],
      ],
    });
    final indexFile = File(
      '${dir.path}${Platform.pathSeparator}$_unpackedIndexFile',
    );
    await indexFile.writeAsString(indexPayload, flush: true);
    final marker = File(
      '${dir.path}${Platform.pathSeparator}$_unpackedShaMarker',
    );
    await marker.writeAsString(sha256Fingerprint, flush: true);
  }

  Future<({String sha256, List<ExtAssetEntry> assets})?> _tryReadUnpackedIndex(
    Directory unpackedDir, {
    required int expectedBytes,
    required int expectedMtimeMs,
  }) async {
    final indexFile = File(
      '${unpackedDir.path}${Platform.pathSeparator}$_unpackedIndexFile',
    );
    final markerFile = File(
      '${unpackedDir.path}${Platform.pathSeparator}$_unpackedShaMarker',
    );
    if (!await indexFile.exists() || !await markerFile.exists()) return null;
    try {
      if (await indexFile.length() > _maxUnpackedIndexBytes ||
          await markerFile.length() > _maxShaMarkerBytes) {
        return null;
      }
      final decoded = jsonDecode(await indexFile.readAsString());
      if (decoded is! Map) return null;
      if (decoded['v'] != _unpackedIndexVersion) return null;
      if (decoded['packageBytes'] != expectedBytes ||
          decoded['packageMtimeMs'] != expectedMtimeMs) {
        return null;
      }
      final sha = '${decoded['sha256'] ?? ''}'.trim();
      final markerSha = (await markerFile.readAsString()).trim();
      if (sha.isEmpty || sha != markerSha) return null;
      final rawAssets = decoded['assets'];
      if (rawAssets is! List || rawAssets.length > kExtMaxArchiveFiles) {
        return null;
      }
      final assets = <ExtAssetEntry>[];
      final seenLower = <String>{};
      String? prevPath;
      var totalBytes = 0;
      for (final item in rawAssets) {
        if (item is! List || item.length != 2) return null;
        final rawPath = item[0];
        final rawSize = item[1];
        if (rawPath is! String || rawSize is! int || rawSize < 0) return null;
        final normalized = tryNormalizeExtAssetPath(rawPath);
        if (normalized == null) return null;
        // 严格校验升序与大小写唯一，保证下游二分查找与 `assets.list` 契约可靠。
        if (prevPath != null && prevPath.compareTo(normalized) >= 0) {
          return null;
        }
        if (!seenLower.add(normalized.toLowerCase())) return null;
        prevPath = normalized;
        totalBytes += rawSize;
        if (totalBytes > kExtMaxArchiveUnpackedBytes) return null;
        assets.add(
          ExtAssetEntry(
            path: normalized,
            size: rawSize,
            mimeType: ExtAssetResolver.mimeTypeForPath(normalized),
          ),
        );
      }
      return (sha256: sha, assets: List<ExtAssetEntry>.unmodifiable(assets));
    } catch (_) {
      return null;
    }
  }

  Future<ExtPackage> _extractArchiveFileAtomically(
    Directory base, {
    required String id,
    required File sourceFile,
    required int packageBytes,
    required int packageMtimeMs,
    String? precomputedSha256,
  }) async {
    final unpackedRoot = await _unpackedBaseDir(base);
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final tmpDir = Directory(
      '${unpackedRoot.path}${Platform.pathSeparator}$id.tmp-$stamp',
    );
    final targetDir = _unpackedDirFor(base, id);
    final oldDir = Directory(
      '${unpackedRoot.path}${Platform.pathSeparator}$id.old-$stamp',
    );

    try {
      final extractedPkg =
          await ExtVerifier.extractArchiveFileToDirectoryInIsolate(
            sourceFilePath: sourceFile.path,
            targetDirPath: tmpDir.path,
            precomputedSha256: precomputedSha256,
          );
      if (extractedPkg.id != id) {
        throw const ExtException.parse('扩展包 ID 不匹配');
      }
      await _writeUnpackedIndexAndMarker(
        tmpDir,
        sha256Fingerprint: extractedPkg.sha256Fingerprint,
        packageBytes: packageBytes,
        packageMtimeMs: packageMtimeMs,
        assets: extractedPkg.assetEntries,
      );

      if (await targetDir.exists()) {
        try {
          await targetDir.rename(oldDir.path);
        } catch (_) {
          await targetDir.delete(recursive: true);
        }
      }
      await tmpDir.rename(targetDir.path);
      ExtAssetResolver.clearCache(rootPath: targetDir.path);
      ExtAssetServer.clearStaticCache(rootPath: targetDir.path);
      await _deleteDirectoryQuietly(oldDir);
      return extractedPkg.copyWithUnpacked(unpackedRootPath: targetDir.path);
    } catch (_) {
      await _deleteDirectoryQuietly(tmpDir);
      rethrow;
    }
  }

  Future<bool> _fileHasZipMagic(File file) async {
    final raf = await file.open();
    try {
      final header = await raf.read(4);
      return ExtVerifier.isZipBytes(header);
    } finally {
      await raf.close();
    }
  }

  Future<ExtPackage> _loadPackageFromFile(
    Directory base,
    File file, {
    String? expectedId,
  }) async {
    final stat = await file.stat();
    final len = stat.size;
    if (await _fileHasZipMagic(file)) {
      if (len > kExtMaxArchiveBytes) {
        throw const ExtException.parse('多文件扩展包体积超出 64 MB 上限');
      }
      final mtimeMs = stat.modified.millisecondsSinceEpoch;
      final idGuess =
          expectedId ??
          (() {
            final name = file.uri.pathSegments.last;
            return name.endsWith('.ltplug')
                ? name.substring(0, name.length - '.ltplug'.length)
                : '';
          })();

      // 1. 极速路径：文件 size + mtime 命中 `.litang_index.json`，跳过全量 SHA-256 与 4000 文件扫描。
      if (idGuess.isNotEmpty) {
        final unpackedDir = _unpackedDirFor(base, idGuess);
        final cached = await _tryReadUnpackedIndex(
          unpackedDir,
          expectedBytes: len,
          expectedMtimeMs: mtimeMs,
        );
        if (cached != null) {
          try {
            final pkg = ExtVerifier.verifyUnpackedDirectoryFast(
              unpackedDir,
              sha256Fingerprint: cached.sha256,
              packageByteLength: len,
              cachedAssets: cached.assets,
            );
            if (expectedId == null || pkg.id == expectedId) {
              return pkg;
            }
          } catch (_) {
            // 索引或入口文件受损，降级到完整校验与自愈重建。
          }
        }
      }

      // 2. 回退路径：后台 Isolate 计算 SHA-256，校验既有解压目录并补写索引，或自动重建解压目录。
      final fingerprint = await ExtVerifier.computeFileSha256InIsolate(
        file.path,
      );
      if (idGuess.isNotEmpty) {
        final unpackedDir = _unpackedDirFor(base, idGuess);
        final marker = File(
          '${unpackedDir.path}${Platform.pathSeparator}$_unpackedShaMarker',
        );
        if (await marker.exists() &&
            await marker.length() <= _maxShaMarkerBytes) {
          try {
            final savedSha = (await marker.readAsString()).trim();
            if (savedSha == fingerprint) {
              final pkg = await ExtVerifier.verifyUnpackedDirectoryInIsolate(
                unpackedDir.path,
                sha256Fingerprint: fingerprint,
                packageByteLength: len,
              );
              if (expectedId == null || pkg.id == expectedId) {
                await _writeUnpackedIndexAndMarker(
                  unpackedDir,
                  sha256Fingerprint: fingerprint,
                  packageBytes: len,
                  packageMtimeMs: mtimeMs,
                  assets: pkg.assetEntries,
                );
                return pkg;
              }
            }
          } catch (_) {
            // 解压目录损坏或结构过期时，自动从原始 .ltplug 重建。
          }
        }
      }

      final preview = await ExtVerifier.inspectFileForPreview(
        file,
        precomputedSha256: fingerprint,
      );
      if (expectedId != null && preview.id != expectedId) {
        throw const ExtException.parse('扩展包 ID 不匹配');
      }
      return _extractArchiveFileAtomically(
        base,
        id: preview.id,
        sourceFile: file,
        packageBytes: len,
        packageMtimeMs: mtimeMs,
        precomputedSha256: fingerprint,
      );
    }

    if (len > kExtMaxPackageBytes) {
      throw const ExtException.parse('扩展包体积超出 2 MB 上限');
    }
    final raw = await file.readAsString();
    final pkg = ExtVerifier.verifyAndParse(raw);
    if (expectedId != null && pkg.id != expectedId) {
      throw const ExtException.parse('扩展包 ID 不匹配');
    }
    return pkg;
  }

  Future<T> _serializeState<T>(Future<T> Function() action) {
    final previous = _stateQueue;
    final next = previous == null
        ? Future<T>.sync(action)
        : previous.then((_) => action(), onError: (_) => action());
    late final Future<void> tail;
    tail = next.then<void>((_) {}, onError: (_) {}).whenComplete(() {
      if (identical(_stateQueue, tail)) _stateQueue = null;
    });
    _stateQueue = tail;
    return next;
  }

  Future<T> _serializeKv<T>(String id, Future<T> Function() action) {
    final prev = _kvQueues[id] ?? Future<void>.value();
    final next = prev.then((_) => action(), onError: (_) => action());
    _kvQueues[id] = next.then((_) {}, onError: (_) {});
    return next;
  }

  Future<Map<String, _PersistedState>> _readStateMap(Directory base) async {
    final file = File('${base.path}${Platform.pathSeparator}state.json');
    if (!await file.exists()) return <String, _PersistedState>{};
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return <String, _PersistedState>{};
      final out = <String, _PersistedState>{};
      for (final entry in decoded.entries) {
        final value = entry.value;
        if (value is! Map) continue;
        final enabled = value['enabled'] != false;
        final installedAt =
            DateTime.tryParse('${value['installedAt'] ?? ''}') ??
            DateTime.fromMillisecondsSinceEpoch(0);
        final codes = value['grantedHighRiskPermissions'];
        out[entry.key.toString()] = _PersistedState(
          grantedHighRiskPermissions: <ExtPermission>{
            if (codes is List)
              for (final p in ExtPermission.highRiskPermissions)
                if (codes.contains(p.code)) p,
          },
          enabled: enabled,
          installedAt: installedAt,
        );
      }
      return out;
    } catch (e) {
      debugPrint('[ext] 读取扩展状态失败: ${e.runtimeType}');
      return <String, _PersistedState>{};
    }
  }

  Future<void> _writeStateMap(
    Directory base,
    Map<String, _PersistedState> states,
  ) async {
    final file = File('${base.path}${Platform.pathSeparator}state.json');
    final tmp = File('${file.path}.tmp');
    final jsonMap = <String, dynamic>{
      for (final entry in states.entries)
        entry.key: <String, dynamic>{
          'enabled': entry.value.enabled,
          'grantedHighRiskPermissions': [
            for (final p in entry.value.grantedHighRiskPermissions) p.code,
          ],
          'installedAt': entry.value.installedAt.toIso8601String(),
        },
    };
    await tmp.writeAsString(jsonEncode(jsonMap), flush: true);
    await _replaceFileAtomically(tmp, file);
  }

  /// 首次启动预装内置扩展；用户已手动安装或卸载过的扩展不覆盖、不复活。
  Future<void> seedBundledExtensions() {
    final loaderOverride = bundledExtensionsLoaderOverride;
    if (loaderOverride == null && directoryOverride != null) {
      return Future<void>.value();
    }
    return _serializeState(() async {
      final base = await _baseDir();
      final seededFile = File(
        '${base.path}${Platform.pathSeparator}bundled_seeded.json',
      );
      final seeded = <String, String>{};
      if (await seededFile.exists()) {
        try {
          final decoded = jsonDecode(await seededFile.readAsString());
          if (decoded is Map) {
            for (final entry in decoded.entries) {
              seeded[entry.key.toString()] = '${entry.value ?? ''}';
            }
          }
        } catch (_) {
          // 标记文件损坏时按未预装处理，后面仅补写缺失的内置包
        }
      }

      final items = <({String id, String rawJson})>[];
      if (loaderOverride != null) {
        items.addAll(await loaderOverride());
      } else {
        for (final entry in bundledExtensions) {
          try {
            final rawJson = await rootBundle.loadString(entry.assetPath);
            items.add((id: entry.id, rawJson: rawJson));
          } catch (e) {
            debugPrint('[ext] 读取内置扩展失败 ${entry.id}: ${e.runtimeType}');
          }
        }
      }
      if (items.isEmpty) return;

      Map<String, _PersistedState>? stateMap;
      var stateChanged = false;
      var seededChanged = false;

      for (final item in items) {
        final target = File(
          '${base.path}${Platform.pathSeparator}${item.id}.ltplug',
        );
        final alreadySeededVersion = seeded[item.id];
        final targetExists = await target.exists();
        if (alreadySeededVersion != null && !targetExists) {
          // 用户已手动卸载删除的内置扩展不复活。
          continue;
        }
        try {
          final pkg = ExtVerifier.verifyAndParse(item.rawJson);
          if (pkg.id != item.id) continue;
          var shouldWrite = !targetExists;
          if (targetExists) {
            try {
              final existing = ExtVerifier.verifyAndParse(
                await target.readAsString(),
              );
              if (existing.id != pkg.id ||
                  compareExtVersions(pkg.version, existing.version) > 0) {
                shouldWrite = true;
              }
            } catch (_) {
              // 磁盘上旧版内置包已不兼容当前 schemaVersion，升级为内置新版。
              shouldWrite = true;
            }
          }
          if (shouldWrite) {
            final tmp = File('${target.path}.tmp');
            await tmp.writeAsString(item.rawJson, flush: true);
            await _replaceFileAtomically(tmp, target);
            stateMap ??= await _readStateMap(base);
            final prev = stateMap[pkg.id];
            stateMap[pkg.id] = _PersistedState(
              enabled: prev?.enabled ?? true,
              installedAt: prev?.installedAt ?? DateTime.now(),
              grantedHighRiskPermissions: const <ExtPermission>{},
            );
            stateChanged = true;
          }
          if (seeded[item.id] != pkg.version) {
            seeded[item.id] = pkg.version;
            seededChanged = true;
          }
        } catch (e) {
          debugPrint('[ext] 预装内置扩展失败 ${item.id}: ${e.runtimeType}');
        }
      }

      if (stateChanged && stateMap != null) {
        await _writeStateMap(base, stateMap);
      }
      if (seededChanged) {
        final tmp = File('${seededFile.path}.tmp');
        await tmp.writeAsString(jsonEncode(seeded), flush: true);
        await _replaceFileAtomically(tmp, seededFile);
      }
    });
  }

  Future<void> _recoverBackupPackages(Directory base) async {
    try {
      await for (final entity in base.list()) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.last;
        if (!name.endsWith('.ltplug.bak')) continue;
        final targetPath = entity.path.substring(
          0,
          entity.path.length - '.bak'.length,
        );
        final target = File(targetPath);
        if (!await target.exists()) {
          try {
            await entity.rename(target.path);
          } catch (_) {}
        } else {
          try {
            await entity.delete();
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  /// 加载结构有效的扩展，仅恢复当前仍声明的授权。
  Future<List<ExtRecord>> loadAll() {
    return _serializeState(() async {
      final base = await _baseDir();
      await _cleanupStaleTempDirs(base);
      await _recoverBackupPackages(base);
      final stateMap = await _readStateMap(base);
      final entities = await base.list().toList();
      final records = <ExtRecord>[];

      for (final entity in entities) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.last;
        if (!name.endsWith('.ltplug')) continue;
        final expectedId = name.substring(0, name.length - '.ltplug'.length);
        try {
          final pkg = await _loadPackageFromFile(
            base,
            entity,
            expectedId: expectedId,
          );
          if (name != '${pkg.id}.ltplug') continue;
          final saved = stateMap[pkg.id];
          records.add(
            ExtRecord(
              package: pkg,
              grantedHighRiskPermissions: Set.unmodifiable(
                pkg.highRiskPermissions.intersection(
                  saved?.grantedHighRiskPermissions ?? const <ExtPermission>{},
                ),
              ),
              enabled: saved?.enabled ?? true,
              installedAt: saved?.installedAt ?? (await entity.stat()).modified,
            ),
          );
        } catch (e) {
          debugPrint('[ext] 跳过无效的扩展 $name: $e');
        }
      }

      records.sort((a, b) => a.installedAt.compareTo(b.installedAt));
      return records;
    });
  }

  /// 从本地文件流式安装（或覆盖升级）`.ltplug`（大体积 ZIP 包免全量读入主线程内存）。
  ///
  /// 若调用方已完成预览校验（如 `ExtPage` 导入弹窗），可传入 [preverifiedPreview] 跳过重复哈希与预览解析。
  Future<ExtInstallResult> installFileWithResult(
    File sourceFile, {
    Set<ExtPermission>? grantedHighRiskPermissions,
    ExtPackage? preverifiedPreview,
  }) async {
    final parsedPkg =
        preverifiedPreview ??
        await ExtVerifier.inspectFileForPreview(sourceFile);
    return _installCore(
      parsedPkg: parsedPkg,
      writePackageToTmp: (tmpFile) async {
        await sourceFile.copy(tmpFile.path);
      },
      grantedHighRiskPermissions: grantedHighRiskPermissions,
    );
  }

  /// 安装（或覆盖升级）任意形态的 `.ltplug` 扩展包（单文件 JSON 或 ZIP 多文件归档）。
  Future<ExtInstallResult> installBytesWithResult(
    Uint8List rawBytes, {
    Set<ExtPermission>? grantedHighRiskPermissions,
    ExtPackage? preverifiedPreview,
  }) async {
    final parsedPkg =
        preverifiedPreview ?? ExtVerifier.verifyAndParseBytes(rawBytes);
    return _installCore(
      parsedPkg: parsedPkg,
      writePackageToTmp: (tmpFile) async {
        await tmpFile.writeAsBytes(rawBytes, flush: true);
      },
      grantedHighRiskPermissions: grantedHighRiskPermissions,
    );
  }

  Future<ExtInstallResult> _installCore({
    required ExtPackage parsedPkg,
    required Future<void> Function(File tmpFile) writePackageToTmp,
    Set<ExtPermission>? grantedHighRiskPermissions,
  }) {
    return _serializeState(() async {
      final base = await _baseDir();
      final target = File(
        '${base.path}${Platform.pathSeparator}${parsedPkg.id}.ltplug',
      );
      final stateMap = await _readStateMap(base);
      final previous = stateMap[parsedPkg.id];

      ExtPackage? existing;
      if (await target.exists()) {
        try {
          existing = await _loadPackageFromFile(
            base,
            target,
            expectedId: parsedPkg.id,
          );
          if (existing.id != parsedPkg.id) existing = null;
        } catch (_) {
          existing = null;
        }
      }

      late final ExtInstallOutcome outcome;
      String? previousVersion;
      if (existing == null) {
        outcome = ExtInstallOutcome.installed;
      } else {
        previousVersion = existing.version;
        final cmp = compareExtVersions(parsedPkg.version, existing.version);
        if (cmp > 0) {
          outcome = ExtInstallOutcome.upgraded;
        } else if (cmp < 0) {
          outcome = ExtInstallOutcome.downgraded;
        } else if (parsedPkg.sha256Fingerprint == existing.sha256Fingerprint) {
          outcome = ExtInstallOutcome.unchanged;
        } else {
          outcome = ExtInstallOutcome.reinstalled;
        }
      }

      // 无签名覆盖安装时，降级、同版本替换或新增域名均需重新确认高敏权限。
      final requireRegrant =
          existing != null &&
          parsedPkg.sha256Fingerprint != existing.sha256Fingerprint &&
          (outcome == ExtInstallOutcome.downgraded ||
              outcome == ExtInstallOutcome.reinstalled ||
              !existing.allowedHosts.containsAll(parsedPkg.allowedHosts));
      final retained = requireRegrant
          ? const <ExtPermission>{}
          : existing?.highRiskPermissions.intersection(
              previous?.grantedHighRiskPermissions ?? const <ExtPermission>{},
            );
      final grants = Set<ExtPermission>.unmodifiable(
        parsedPkg.highRiskPermissions.intersection(
          grantedHighRiskPermissions ?? retained ?? const <ExtPermission>{},
        ),
      );

      final unchanged = outcome == ExtInstallOutcome.unchanged;
      var effectivePkg = parsedPkg;
      if (!unchanged) {
        final tmp = File('${target.path}.tmp');
        try {
          await writePackageToTmp(tmp);
          if (parsedPkg.isArchive) {
            // 先在临时文件上完成流式解压与全量内容校验，再提交替换，保证失败可完全回滚。
            final tmpStat = await tmp.stat();
            final extracted = await _extractArchiveFileAtomically(
              base,
              id: parsedPkg.id,
              sourceFile: tmp,
              packageBytes: tmpStat.size,
              packageMtimeMs: tmpStat.modified.millisecondsSinceEpoch,
              precomputedSha256: parsedPkg.sha256Fingerprint,
            );
            await _replaceFileAtomically(tmp, target);
            final committedStat = await target.stat();
            final targetUnpackedDir = _unpackedDirFor(base, parsedPkg.id);
            if (committedStat.modified.millisecondsSinceEpoch !=
                    tmpStat.modified.millisecondsSinceEpoch ||
                committedStat.size != tmpStat.size) {
              await _writeUnpackedIndexAndMarker(
                targetUnpackedDir,
                sha256Fingerprint: extracted.sha256Fingerprint,
                packageBytes: committedStat.size,
                packageMtimeMs: committedStat.modified.millisecondsSinceEpoch,
                assets: extracted.assetEntries,
              );
            }
            effectivePkg = extracted;
          } else {
            await _replaceFileAtomically(tmp, target);
            // 从 ZIP 切换回单文件 JSON 扩展时清理遗留解压目录。
            final unpacked = _unpackedDirFor(base, parsedPkg.id);
            ExtAssetResolver.clearCache(rootPath: unpacked.path);
            ExtAssetServer.clearStaticCache(rootPath: unpacked.path);
            await _deleteDirectoryQuietly(unpacked);
          }
        } catch (_) {
          if (await tmp.exists()) {
            try {
              await tmp.delete();
            } catch (_) {}
          }
          rethrow;
        }
      } else if (parsedPkg.isArchive) {
        final targetStat = await target.stat();
        final unpackedDir = _unpackedDirFor(base, parsedPkg.id);
        final marker = File(
          '${unpackedDir.path}${Platform.pathSeparator}$_unpackedShaMarker',
        );
        if (!await marker.exists() ||
            await marker.length() > _maxShaMarkerBytes ||
            (await marker.readAsString()).trim() !=
                parsedPkg.sha256Fingerprint) {
          effectivePkg = await _extractArchiveFileAtomically(
            base,
            id: parsedPkg.id,
            sourceFile: target,
            packageBytes: targetStat.size,
            packageMtimeMs: targetStat.modified.millisecondsSinceEpoch,
            precomputedSha256: parsedPkg.sha256Fingerprint,
          );
        } else {
          effectivePkg = parsedPkg.copyWithUnpacked(
            unpackedRootPath: unpackedDir.path,
          );
        }
      }

      final record = ExtRecord(
        package: effectivePkg,
        enabled: previous?.enabled ?? true,
        installedAt: unchanged
            ? previous?.installedAt ?? (await target.stat()).modified
            : DateTime.now(),
        grantedHighRiskPermissions: grants,
      );
      if (!unchanged ||
          !setEquals(previous?.grantedHighRiskPermissions, grants)) {
        stateMap[effectivePkg.id] = _PersistedState(
          enabled: record.enabled,
          installedAt: record.installedAt,
          grantedHighRiskPermissions: grants,
        );
        await _writeStateMap(base, stateMap);
      }
      return ExtInstallResult(
        record: record,
        outcome: outcome,
        previousVersion: previousVersion,
      );
    });
  }

  /// 安装（或覆盖升级）任意形态的 `.ltplug` 扩展包，升级时保留原启停状态。
  Future<ExtRecord> installBytes(
    Uint8List rawBytes, {
    Set<ExtPermission>? grantedHighRiskPermissions,
  }) async {
    final result = await installBytesWithResult(
      rawBytes,
      grantedHighRiskPermissions: grantedHighRiskPermissions,
    );
    return result.record;
  }

  /// 安装（或覆盖升级）纯 JSON `.ltplug` 扩展包，返回版本校验与覆盖结果。
  ///
  /// - 同一扩展 ID 不同版本：直接覆盖并保留原启停状态；
  /// - 同一版本且 SHA-256 指纹完全一致：仅按需更新授权并返回 [ExtInstallOutcome.unchanged]；
  /// - 同一版本但内容指纹不同：直接覆盖并标记为 [ExtInstallOutcome.reinstalled]。
  Future<ExtInstallResult> installWithResult(
    String rawJson, {
    Set<ExtPermission>? grantedHighRiskPermissions,
  }) {
    return installBytesWithResult(
      Uint8List.fromList(utf8.encode(rawJson)),
      grantedHighRiskPermissions: grantedHighRiskPermissions,
    );
  }

  /// 安装（或覆盖升级）纯 JSON `.ltplug` 扩展包，升级时保留原启停状态。
  Future<ExtRecord> install(
    String rawJson, {
    Set<ExtPermission>? grantedHighRiskPermissions,
  }) async {
    final result = await installWithResult(
      rawJson,
      grantedHighRiskPermissions: grantedHighRiskPermissions,
    );
    return result.record;
  }

  /// 更新扩展启停状态。
  Future<void> setEnabled(String id, bool enabled) {
    return _serializeState(() async {
      final base = await _baseDir();
      final stateMap = await _readStateMap(base);
      final prev = stateMap[id];
      stateMap[id] = _PersistedState(
        enabled: enabled,
        installedAt: prev?.installedAt ?? DateTime.now(),
        grantedHighRiskPermissions:
            prev?.grantedHighRiskPermissions ?? const <ExtPermission>{},
      );
      await _writeStateMap(base, stateMap);
    });
  }

  Future<void> setHighRiskPermissions(String id, Set<ExtPermission> granted) {
    return _serializeState(() async {
      if (!ExtPackage.idPattern.hasMatch(id)) {
        throw const ExtException.parse('扩展包 ID 格式不合法');
      }
      final base = await _baseDir();
      final file = File('${base.path}${Platform.pathSeparator}$id.ltplug');
      final pkg = await _loadPackageFromFile(base, file, expectedId: id);
      if (pkg.id != id) throw const ExtException.parse('扩展包 ID 不匹配');
      final states = await _readStateMap(base);
      final prev = states[id];
      states[id] = _PersistedState(
        enabled: prev?.enabled ?? true,
        installedAt: prev?.installedAt ?? (await file.stat()).modified,
        grantedHighRiskPermissions: pkg.highRiskPermissions.intersection(
          granted,
        ),
      );
      await _writeStateMap(base, states);
    });
  }

  /// 卸载扩展并清理其解压资源与隔离存储数据。
  Future<void> uninstall(String id) async {
    await _serializeState(() async {
      final base = await _baseDir();
      final file = File('${base.path}${Platform.pathSeparator}$id.ltplug');
      if (await file.exists()) {
        await file.delete();
      }
      final unpacked = _unpackedDirFor(base, id);
      ExtAssetResolver.clearCache(rootPath: unpacked.path);
      ExtAssetServer.clearStaticCache(rootPath: unpacked.path);
      await _deleteDirectoryQuietly(unpacked);
      final stateMap = await _readStateMap(base);
      if (stateMap.remove(id) != null) {
        await _writeStateMap(base, stateMap);
      }
    });
    await clearKv(id);
  }

  Future<File> _kvFile(String id) async {
    final dir = await _kvDir();
    return File('${dir.path}${Platform.pathSeparator}$id.json');
  }

  Future<Map<String, Map<String, dynamic>>> _readKvMap(String id) async {
    final cached = _kvMemoryCache[id];
    if (cached != null) return cached;
    final file = await _kvFile(id);
    if (!await file.exists()) {
      final empty = <String, Map<String, dynamic>>{
        'global': <String, dynamic>{},
        'account': <String, dynamic>{},
      };
      _kvMemoryCache[id] = empty;
      return empty;
    }
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) {
        final empty = <String, Map<String, dynamic>>{
          'global': <String, dynamic>{},
          'account': <String, dynamic>{},
        };
        _kvMemoryCache[id] = empty;
        return empty;
      }
      Map<String, dynamic> pick(String bucket) {
        final raw = decoded[bucket];
        if (raw is Map) {
          return raw.map((k, v) => MapEntry(k.toString(), v));
        }
        return <String, dynamic>{};
      }

      final parsed = <String, Map<String, dynamic>>{
        'global': pick('global'),
        'account': pick('account'),
      };
      _kvMemoryCache[id] = parsed;
      return parsed;
    } catch (e) {
      debugPrint('[ext] 解析加密存储失败 ($id): ${e.runtimeType}');
      final empty = <String, Map<String, dynamic>>{
        'global': <String, dynamic>{},
        'account': <String, dynamic>{},
      };
      _kvMemoryCache[id] = empty;
      return empty;
    }
  }

  Future<void> _writeKvMap(
    String id,
    Map<String, Map<String, dynamic>> map,
  ) async {
    final file = await _kvFile(id);
    final tmp = File('${file.path}.tmp');
    try {
      await tmp.writeAsString(jsonEncode(map), flush: true);
      await _replaceFileAtomically(tmp, file);
      _kvMemoryCache[id] = map;
    } catch (_) {
      // 落盘失败时清除内存缓存，防止残留未持久化的脏数据。
      _kvMemoryCache.remove(id);
      if (await tmp.exists()) {
        try {
          await tmp.delete();
        } catch (_) {}
      }
      rethrow;
    }
  }

  String _secureKey(String id) => '$_secureKeyPrefix$id';

  Future<Map<String, Map<String, dynamic>>> _readSecureKvMap(String id) async {
    final key = _secureKey(id);
    String? raw;
    try {
      final override = secureStorageOverride;
      raw = override != null
          ? override[key]
          : await _secureStorage.read(key: key);
    } catch (e) {
      debugPrint('[ext] 读取加密存储失败 ($id): ${e.runtimeType}');
      raw = null;
    }
    if (raw == null || raw.isEmpty) {
      return <String, Map<String, dynamic>>{
        'global': <String, dynamic>{},
        'account': <String, dynamic>{},
      };
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return <String, Map<String, dynamic>>{
          'global': <String, dynamic>{},
          'account': <String, dynamic>{},
        };
      }
      Map<String, dynamic> pick(String bucket) {
        final item = decoded[bucket];
        if (item is Map) {
          return item.map((k, v) => MapEntry(k.toString(), v));
        }
        return <String, dynamic>{};
      }

      return <String, Map<String, dynamic>>{
        'global': pick('global'),
        'account': pick('account'),
      };
    } catch (e) {
      debugPrint('[ext] 解析加密存储失败 ($id): ${e.runtimeType}');
      return <String, Map<String, dynamic>>{
        'global': <String, dynamic>{},
        'account': <String, dynamic>{},
      };
    }
  }

  Future<void> _writeSecureKvMap(
    String id,
    Map<String, Map<String, dynamic>> map,
  ) async {
    final key = _secureKey(id);
    final encoded = jsonEncode(map);
    final override = secureStorageOverride;
    if (override != null) {
      override[key] = encoded;
      return;
    }
    await _secureStorage.write(key: key, value: encoded);
  }

  Future<void> _deleteSecureKv(String id) async {
    final key = _secureKey(id);
    final override = secureStorageOverride;
    if (override != null) {
      override.remove(key);
      return;
    }
    await _secureStorage.delete(key: key);
  }

  Future<Object?> readKv(
    String id,
    String key, {
    bool accountScoped = false,
    bool secure = false,
  }) {
    return _serializeKv(id, () async {
      final map = secure ? await _readSecureKvMap(id) : await _readKvMap(id);
      final bucket = accountScoped ? 'account' : 'global';
      return map[bucket]![key];
    });
  }

  Future<void> writeKv(
    String id,
    String key,
    Object? value, {
    bool accountScoped = false,
    bool secure = false,
  }) {
    return _serializeKv(id, () async {
      final map = secure ? await _readSecureKvMap(id) : await _readKvMap(id);
      final bucket = accountScoped ? 'account' : 'global';
      map[bucket]![key] = value;
      if (secure) {
        await _writeSecureKvMap(id, map);
      } else {
        await _writeKvMap(id, map);
      }
    });
  }

  Future<void> removeKv(
    String id,
    String key, {
    bool accountScoped = false,
    bool secure = false,
  }) {
    return _serializeKv(id, () async {
      final map = secure ? await _readSecureKvMap(id) : await _readKvMap(id);
      final bucket = accountScoped ? 'account' : 'global';
      if (map[bucket]!.containsKey(key)) {
        map[bucket]!.remove(key);
        if (secure) {
          await _writeSecureKvMap(id, map);
        } else {
          await _writeKvMap(id, map);
        }
      }
    });
  }

  Future<void> clearKv(String id, {bool accountScopedOnly = false}) {
    return _serializeKv(id, () async {
      final file = await _kvFile(id);
      if (!accountScopedOnly) {
        _kvMemoryCache.remove(id);
        if (await file.exists()) {
          await file.delete();
        }
        await _deleteSecureKv(id);
        return;
      }
      if (await file.exists() || _kvMemoryCache.containsKey(id)) {
        final map = await _readKvMap(id);
        if (map['account']!.isNotEmpty) {
          map['account']!.clear();
          await _writeKvMap(id, map);
        }
      }
      final secureMap = await _readSecureKvMap(id);
      if (secureMap['account']!.isNotEmpty) {
        secureMap['account']!.clear();
        await _writeSecureKvMap(id, secureMap);
      }
    });
  }

  /// 退出登录或切换教务账号时清理所有扩展的账号隔离存储。
  Future<void> clearAllAccountScopedKv() async {
    final ids = <String>{};
    final kvDir = await _kvDir();
    await for (final entity in kvDir.list()) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.last;
      if (name.endsWith('.json')) {
        ids.add(name.substring(0, name.length - '.json'.length));
      }
    }
    final base = await _baseDir();
    await for (final entity in base.list()) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.last;
      if (name.endsWith('.ltplug')) {
        ids.add(name.substring(0, name.length - '.ltplug'.length));
      }
    }
    final override = secureStorageOverride;
    if (override != null) {
      for (final k in override.keys) {
        if (k.startsWith(_secureKeyPrefix)) {
          ids.add(k.substring(_secureKeyPrefix.length));
        }
      }
    }
    for (final id in ids) {
      await clearKv(id, accountScopedOnly: true);
    }
  }
}

class _PersistedState {
  const _PersistedState({
    required this.enabled,
    required this.installedAt,
    required this.grantedHighRiskPermissions,
  });

  final Set<ExtPermission> grantedHighRiskPermissions;

  final bool enabled;
  final DateTime installedAt;
}
