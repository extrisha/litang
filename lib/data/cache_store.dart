import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

/// 统一的加固型安全存储实例：开启 Android EncryptedSharedPreferences 与重置自愈，配置 iOS 首次解锁可用。
const FlutterSecureStorage kDefaultSecureStorage = FlutterSecureStorage(
  aOptions: AndroidOptions(
    encryptedSharedPreferences: true,
    resetOnError: true,
  ),
  iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
);

/// 一份缓存记录：数据 + 写入时间。
class CacheEntry {
  const CacheEntry({required this.data, required this.savedAt});

  final Object? data;
  final DateTime savedAt;

  Duration get age => DateTime.now().difference(savedAt);

  bool isFresh(Duration ttl) => age < ttl;

  bool isStale(Duration ttl) => !isFresh(ttl);
}

/// 统一的本地缓存。
///
/// 一个 key 对应一份 JSON，外面包一层 `{savedAt, data}`，
/// 这样调用方既能直接拿数据，也能判断"过期多久了"，做缓存优先 + 后台刷新。
///
/// 两种后端：
///   - 默认落到 `<应用目录>/cache/<key>.json`（课程名、列表这类非敏感数据）；
///   - `secure: true` 走 flutter_secure_storage（课表这类个人数据，Keystore 加密）。
///
/// 兼容旧缓存：以前的格式是"整个 JSON 就是数据、没有时间戳"，读取时会当成
/// `savedAt = 1970`（能用但一定算过期），下次写入自动升级成新格式。
class CacheStore {
  CacheStore._();

  static const FlutterSecureStorage _secure = kDefaultSecureStorage;
  static final RegExp _unsafeKeyCharacter = RegExp(r'[^0-9A-Za-z_.-]');

  /// 进程内一级缓存，避免反复读磁盘 / Keystore。
  static int maxMemoryEntries = 64;
  static final Map<String, CacheEntry> _memory = <String, CacheEntry>{};
  static final Map<String, Future<void>> _writes = {};
  static final Map<String, Object> _reads = {};

  static Future<void> _queue(String key, Future<void> Function() operation) {
    late final Future<void> future;
    future = (_writes[key] ?? Future<void>.value())
        .then((_) => operation(), onError: (Object _) => operation())
        .whenComplete(() {
          if (identical(_writes[key], future)) {
            _writes.remove(key);
          }
        });
    _writes[key] = future;
    return future;
  }

  static void _touchMemory(String mKey, CacheEntry entry) {
    _memory.remove(mKey);
    while (_memory.length >= maxMemoryEntries && _memory.isNotEmpty) {
      _memory.remove(_memory.keys.first);
    }
    _memory[mKey] = entry;
  }

  /// 单测里替换目录用。
  @visibleForTesting
  static Future<Directory> Function()? directoryOverride;

  static Directory? _cachedDir;
  static Future<Directory>? _dirFuture;

  static Future<Directory> _dir() async {
    final override = directoryOverride;
    if (override != null) {
      final base = await override();
      final dir = Directory('${base.path}/cache');
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      return dir;
    }
    final cached = _cachedDir;
    if (cached != null) return cached;
    return _dirFuture ??= () async {
      final base = await getApplicationDocumentsDirectory();
      final dir = Directory('${base.path}/cache');
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      _cachedDir = dir;
      return dir;
    }().whenComplete(() => _dirFuture = null);
  }

  static Future<Directory?> _existingDir() async {
    try {
      final override = directoryOverride;
      if (override == null && _cachedDir != null) return _cachedDir;
      final base = override != null
          ? await override()
          : await getApplicationDocumentsDirectory();
      final dir = Directory('${base.path}/cache');
      final exists = await dir.exists();
      if (exists && override == null) _cachedDir = dir;
      return exists ? dir : null;
    } catch (_) {
      return null;
    }
  }

  static String _safeKey(String key) =>
      key.replaceAll(_unsafeKeyCharacter, '_');

  static Future<File> _file(String key) async {
    final dir = await _dir();
    return File('${dir.path}/${_safeKey(key)}.json');
  }

  static String _memoryKey(String key, bool secure) =>
      '${secure ? 's' : 'f'}:$key';

  /// 读缓存。没有则返回 null。
  static Future<CacheEntry?> read(String key, {bool secure = false}) async {
    final mKey = _memoryKey(key, secure);
    final cached = _memory[mKey];
    if (cached != null) {
      _touchMemory(mKey, cached);
      return cached;
    }
    final token = Object();
    _reads[mKey] = token;
    try {
      while (_writes[mKey] != null) {
        try {
          await _writes[mKey];
        } catch (_) {
          // A failed durable write leaves the previous disk snapshot readable.
        }
      }
      final latest = _memory[mKey];
      if (latest != null) return latest;
      final raw = secure ? await _secure.read(key: key) : await _readFile(key);
      if (raw == null || raw.isEmpty) return null;
      final entry = decode(raw);
      if (entry != null && identical(_reads[mKey], token)) {
        _touchMemory(mKey, entry);
      }
      return entry;
    } catch (_) {
      return null;
    } finally {
      if (identical(_reads[mKey], token)) _reads.remove(mKey);
    }
  }

  /// 读原始字符串，不做 JSON 解析。
  ///
  /// 大对象（例如几 MB 的通知 feed）解析很吃 CPU，调用方可以拿原始字符串
  /// 丢进 `compute()` 到后台 isolate 解析，避免卡住 UI 线程。
  static Future<String?> readRaw(String key, {bool secure = false}) async {
    try {
      final mKey = _memoryKey(key, secure);
      while (_writes[mKey] != null) {
        try {
          await _writes[mKey];
        } catch (_) {
          // A failed durable write leaves the previous disk snapshot readable.
        }
      }
      return secure ? await _secure.read(key: key) : await _readFile(key);
    } catch (_) {
      return null;
    }
  }

  /// 写缓存。[data] 必须能 jsonEncode。
  static Future<void> write(
    String key,
    Object data, {
    bool secure = false,
    bool requirePersistence = false,
  }) async {
    final now = DateTime.now();
    final mKey = _memoryKey(key, secure);
    final entry = CacheEntry(data: data, savedAt: now);
    final raw = encode(data, now);
    _reads.remove(mKey);
    _touchMemory(mKey, entry);
    try {
      await _queue(
        mKey,
        () => _persistEncoded(key, raw, secure, requirePersistence),
      );
    } catch (_) {
      if (identical(_memory[mKey], entry)) _memory.remove(mKey);
      rethrow;
    }
  }

  /// Large payloads can be serialized in an isolate without decoding them again
  /// on the UI isolate. All writes for a key keep their original order.
  static Future<void> writeEncoded(
    String key,
    String raw, {
    bool secure = false,
  }) {
    _memory.remove(_memoryKey(key, secure));
    _reads.remove(_memoryKey(key, secure));
    return _queue(
      _memoryKey(key, secure),
      () => _persistEncoded(key, raw, secure, false),
    );
  }

  static Future<void> _persistEncoded(
    String key,
    String raw,
    bool secure,
    bool requirePersistence,
  ) async {
    File? temporary;
    try {
      if (secure) {
        await _secure.write(key: key, value: raw);
      } else {
        final file = await _file(key);
        temporary = File(
          '${file.path}.$pid.${DateTime.now().microsecondsSinceEpoch}.tmp',
        );
        await temporary.writeAsString(raw, flush: true);
        await temporary.rename(file.path);
      }
    } catch (e) {
      if (requirePersistence) rethrow;
      debugPrint('[cache] 写入失败: $key ($e)');
    } finally {
      if (temporary != null && await temporary.exists()) {
        await temporary.delete();
      }
    }
  }

  static Future<void> remove(
    String key, {
    bool secure = false,
    bool requirePersistence = false,
  }) async {
    _memory.remove(_memoryKey(key, secure));
    _reads.remove(_memoryKey(key, secure));
    await _queue(_memoryKey(key, secure), () async {
      try {
        if (secure) {
          await _secure.delete(key: key);
        } else {
          final file = await _file(key);
          if (await file.exists()) {
            await file.delete();
          }
        }
      } catch (_) {
        if (requirePersistence) rethrow;
      }
    });
  }

  /// 只清内存（测试用）。
  @visibleForTesting
  static void clearMemory() => _memory.clear();

  /// 这些缓存**不能**按时间删：它们不是"重新拉一次就有"的东西。
  /// 文件名是 key 的净化版（只保留字母数字和 `_ . -`），所以按前缀比。
  static const List<String> _durablePrefixes = <String>[
    'usst_appearance',
    'usst_legal_consent',
    'usst_user_profile',
    'usst_rollcall_watch', // 内部模式已处理点名记录（防重复提交）
    'usst_download_prefs', // 课件下载位置偏好
    'widget_appearance',
    'notice_prefs',
    'map.', // 地图校准 / 轨迹 / 草稿
  ];

  static const Duration _staleTmpAge = Duration(hours: 1);

  static bool _durable(String fileName) {
    final name = fileName.endsWith('.json')
        ? fileName.substring(0, fileName.length - 5)
        : fileName;
    return _durablePrefixes.any(name.startsWith);
  }

  static bool _isEphemeralMemoryKey(String mKey) =>
      mKey.startsWith('f:') && !_durable(_safeKey(mKey.substring(2)));

  static bool _isEphemeralDiskFile(String name, FileStat stat, DateTime now) {
    if (name.endsWith('.tmp')) {
      return now.difference(stat.modified) > _staleTmpAge;
    }
    if (name.endsWith('.json')) {
      return !_durable(name);
    }
    return false;
  }

  /// 统计可清理的临时缓存体积（字节）：仅包含非长驻 `.json` 与过期 `.tmp`，
  /// 跳过 [_durablePrefixes]（外观/偏好/地图等）与加密安全存储。
  static Future<int> cacheSize() async {
    final dir = await _existingDir();
    if (dir == null) return 0;
    final now = DateTime.now();
    var total = 0;
    try {
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.last;
        try {
          final stat = await entity.stat();
          if (_isEphemeralDiskFile(name, stat, now)) {
            total += stat.size;
          }
        } catch (_) {}
      }
    } catch (_) {}
    return total;
  }

  /// 手动清理可再生的临时缓存（内存一级缓存 + 磁盘 `<文档目录>/cache/*.json`），
  /// 严格保留 [_durablePrefixes] 长驻项与 `secure: true` 的安全存储数据。
  static Future<int> clearCache() async {
    final pending = _writes.entries
        .where((e) => _isEphemeralMemoryKey(e.key))
        .map((e) => e.value.catchError((Object _) {}))
        .toList();
    if (pending.isNotEmpty) {
      await Future.wait(pending);
    }
    _memory.removeWhere((mKey, _) => _isEphemeralMemoryKey(mKey));
    _reads.removeWhere((mKey, _) => _isEphemeralMemoryKey(mKey));

    final dir = await _existingDir();
    if (dir == null) return 0;
    final now = DateTime.now();
    var deleted = 0;
    try {
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.last;
        try {
          final stat = await entity.stat();
          if (_isEphemeralDiskFile(name, stat, now)) {
            await entity.delete();
            deleted++;
          }
        } catch (_) {}
      }
    } catch (_) {}
    return deleted;
  }

  /// 清理磁盘上的过期缓存。
  ///
  /// 为什么需要：缓存是"写过就没人删"的。key 里带学期 / 学号的那些
  /// （`life_exams_v1_<学期>`、`course_info_<学期>_<来源>`、`chaoxing_*_<学号>`）
  /// 会随学期和账号一直累加：**不读了、也不显示了，但文件还躺在
  /// `<文档目录>/cache/` 里**。旧学期的考试/课程信息就这么被"备着"，
  /// 既占空间，也让"过期数据"永远留在设备上。
  ///
  /// 规则：
  ///   * 超过 [maxAge] 没被写过 → 删（缓存本身都能重新拉）；
  ///   * 长驻项（外观 / 偏好 / 地图校准与轨迹）不动；
  ///   * 崩溃残留的 `.tmp` 一并清掉；
  ///   * 文件数超过 [maxFiles] 时按修改时间从旧到新删到限额。
  ///
  /// 返回删掉的文件数（日志和测试用）。
  static Future<int> enforceRetention({
    Duration maxAge = const Duration(days: 30),
    int maxFiles = 200,
  }) async {
    Directory dir;
    try {
      dir = await _dir();
    } catch (_) {
      return 0;
    }
    final now = DateTime.now();
    final kept = <({File file, DateTime modified})>[];
    var deleted = 0;
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.last;
      final FileStat stat;
      try {
        stat = await entity.stat();
      } catch (_) {
        continue;
      }
      // 半途崩溃留下的临时文件
      if (name.endsWith('.tmp')) {
        if (now.difference(stat.modified) > _staleTmpAge) {
          try {
            await entity.delete();
            deleted++;
          } catch (_) {}
        }
        continue;
      }
      if (!name.endsWith('.json')) continue;
      if (_durable(name)) continue;
      if (now.difference(stat.modified) > maxAge) {
        try {
          await entity.delete();
          deleted++;
        } catch (_) {}
        continue;
      }
      kept.add((file: entity, modified: stat.modified));
    }
    if (kept.length > maxFiles) {
      kept.sort((a, b) => a.modified.compareTo(b.modified));
      for (final entry in kept.take(kept.length - maxFiles)) {
        try {
          await entry.file.delete();
          deleted++;
        } catch (_) {}
      }
    }
    if (deleted > 0) {
      debugPrint('[cache] 清理了 $deleted 个过期缓存文件');
    }
    return deleted;
  }

  static Future<String?> _readFile(String key) async {
    final file = await _file(key);
    if (!await file.exists()) return null;
    return file.readAsString();
  }

  /// 序列化成 `{savedAt, data}`。
  static String encode(Object data, DateTime savedAt) => jsonEncode(
    <String, dynamic>{'savedAt': savedAt.toIso8601String(), 'data': data},
  );

  /// 解析缓存内容，兼容"没有时间戳"的旧格式。
  ///
  /// 公开是因为调用方可能把「读原始字符串 + 解析」分两步，
  /// 中间那步丢给 `compute()` 到后台 isolate 执行。
  static CacheEntry? decode(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic> &&
          decoded.containsKey('data') &&
          decoded['savedAt'] is String) {
        final savedAt = DateTime.tryParse(decoded['savedAt'] as String);
        if (savedAt != null) {
          return CacheEntry(data: decoded['data'], savedAt: savedAt);
        }
      }
      // 旧格式：整个 JSON 就是数据，时间当作很久以前
      return CacheEntry(
        data: decoded,
        savedAt: DateTime.fromMillisecondsSinceEpoch(0),
      );
    } catch (_) {
      return null;
    }
  }
}
