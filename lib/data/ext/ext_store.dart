import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

import '../cache_store.dart';
import 'ext_models.dart';
import 'ext_verifier.dart';

/// 已安装 `.ltplug` 扩展与插件隔离 KV 存储的本地持久化管理器。
///
/// 目录结构（`<appSupport>/ext/`）：
/// - `<id>.ltplug`：原始扩展包
/// - `state.json`：启停状态、安装时间与高敏权限授权
/// - `kv/<id>.json`：插件隔离的全局/账号 KV 数据
class ExtStore {
  ExtStore._();

  static final ExtStore instance = ExtStore._();

  static const String _secureKeyPrefix = 'ext_secure_kv_v1_';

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
  Future<void>? _stateQueue;

  @visibleForTesting
  void debugReset() {
    _stateQueue = null;
    _kvQueues.clear();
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
    await tmp.rename(file.path);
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
            await tmp.rename(target.path);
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
        await tmp.rename(seededFile.path);
      }
    });
  }

  /// 加载结构有效的扩展，仅恢复当前仍声明的授权。
  Future<List<ExtRecord>> loadAll() {
    return _serializeState(() async {
      final base = await _baseDir();
      final stateMap = await _readStateMap(base);
      final entities = await base.list().toList();
      final records = <ExtRecord>[];

      for (final entity in entities) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.last;
        if (!name.endsWith('.ltplug')) continue;
        try {
          final raw = await entity.readAsString();
          final pkg = ExtVerifier.verifyAndParse(raw);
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

  /// 安装（或覆盖升级）`.ltplug` 扩展包，返回版本校验与覆盖结果。
  ///
  /// - 同一扩展 ID 不同版本：直接覆盖并保留原启停状态；
  /// - 同一版本且 SHA-256 指纹完全一致：仅按需更新授权并返回 [ExtInstallOutcome.unchanged]；
  /// - 同一版本但内容指纹不同：直接覆盖并标记为 [ExtInstallOutcome.reinstalled]。
  Future<ExtInstallResult> installWithResult(
    String rawJson, {
    Set<ExtPermission>? grantedHighRiskPermissions,
  }) {
    final pkg = ExtVerifier.verifyAndParse(rawJson);
    return _serializeState(() async {
      final base = await _baseDir();
      final target = File(
        '${base.path}${Platform.pathSeparator}${pkg.id}.ltplug',
      );
      final stateMap = await _readStateMap(base);
      final previous = stateMap[pkg.id];

      ExtPackage? existing;
      if (await target.exists()) {
        try {
          existing = ExtVerifier.verifyAndParse(await target.readAsString());
          if (existing.id != pkg.id) existing = null;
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
        final cmp = compareExtVersions(pkg.version, existing.version);
        if (cmp > 0) {
          outcome = ExtInstallOutcome.upgraded;
        } else if (cmp < 0) {
          outcome = ExtInstallOutcome.downgraded;
        } else if (pkg.sha256Fingerprint == existing.sha256Fingerprint) {
          outcome = ExtInstallOutcome.unchanged;
        } else {
          outcome = ExtInstallOutcome.reinstalled;
        }
      }

      // 无签名覆盖安装时，降级、同版本替换或新增域名均需重新确认高敏权限。
      final requireRegrant =
          existing != null &&
          pkg.sha256Fingerprint != existing.sha256Fingerprint &&
          (outcome == ExtInstallOutcome.downgraded ||
              outcome == ExtInstallOutcome.reinstalled ||
              !existing.allowedHosts.containsAll(pkg.allowedHosts));
      final retained = requireRegrant
          ? const <ExtPermission>{}
          : existing?.highRiskPermissions.intersection(
              previous?.grantedHighRiskPermissions ?? const <ExtPermission>{},
            );
      final grants = Set<ExtPermission>.unmodifiable(
        pkg.highRiskPermissions.intersection(
          grantedHighRiskPermissions ?? retained ?? const <ExtPermission>{},
        ),
      );

      final unchanged = outcome == ExtInstallOutcome.unchanged;
      if (!unchanged) {
        final tmp = File('${target.path}.tmp');
        await tmp.writeAsString(rawJson, flush: true);
        await tmp.rename(target.path);
      }
      final record = ExtRecord(
        package: pkg,
        enabled: previous?.enabled ?? true,
        installedAt: unchanged
            ? previous?.installedAt ?? (await target.stat()).modified
            : DateTime.now(),
        grantedHighRiskPermissions: grants,
      );
      if (!unchanged ||
          !setEquals(previous?.grantedHighRiskPermissions, grants)) {
        stateMap[pkg.id] = _PersistedState(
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

  /// 安装（或覆盖升级）`.ltplug` 扩展包，升级时保留原启停状态。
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
      final pkg = ExtVerifier.verifyAndParse(await file.readAsString());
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

  /// 卸载扩展并清理其隔离存储数据。
  Future<void> uninstall(String id) async {
    await _serializeState(() async {
      final base = await _baseDir();
      final file = File('${base.path}${Platform.pathSeparator}$id.ltplug');
      if (await file.exists()) {
        await file.delete();
      }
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
    final file = await _kvFile(id);
    if (!await file.exists()) {
      return <String, Map<String, dynamic>>{
        'global': <String, dynamic>{},
        'account': <String, dynamic>{},
      };
    }
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) {
        return <String, Map<String, dynamic>>{
          'global': <String, dynamic>{},
          'account': <String, dynamic>{},
        };
      }
      Map<String, dynamic> pick(String bucket) {
        final raw = decoded[bucket];
        if (raw is Map) {
          return raw.map((k, v) => MapEntry(k.toString(), v));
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

  Future<void> _writeKvMap(
    String id,
    Map<String, Map<String, dynamic>> map,
  ) async {
    final file = await _kvFile(id);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(map), flush: true);
    if (await file.exists()) {
      await file.delete();
    }
    await tmp.rename(file.path);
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
        if (await file.exists()) {
          await file.delete();
        }
        await _deleteSecureKv(id);
        return;
      }
      if (await file.exists()) {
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
