import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// 作业附件下载目录（持久化，可手动清理）。
class AttachmentCache {
  AttachmentCache._();

  static final RegExp _unsafeFilenameCharacter = RegExp(r'[\\/:*?"<>|]');
  static final RegExp _filenamePunctuation = RegExp(r'[._]');

  /// 当前下载目录占用，下载/清理后自动通知界面刷新。
  static final ValueNotifier<int> sizeNotifier = ValueNotifier<int>(0);
  static final Map<String, Future<String>> _downloads = {};
  static final Map<String, CancelToken> _tokens = {};
  static int _generation = 0;
  static Future<void>? _clearing;

  @visibleForTesting
  static Future<Directory> Function()? directoryOverride;

  /// Upload IDs are stable within a source/account. A replacement upload gets
  /// its own ID; size/version further distinguishes updated metadata.
  static String key({
    required String source,
    required String account,
    required String attachmentId,
    String version = '',
  }) => sha256
      .convert(
        utf8.encode(jsonEncode([source, account, attachmentId, version])),
      )
      .toString();

  static Future<Directory> _dir() async {
    final base =
        await (directoryOverride?.call() ?? getApplicationDocumentsDirectory());
    final dir = Directory('${base.path}/downloads');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  static String safeFilename(String name) {
    var safe = name.replaceAll(_unsafeFilenameCharacter, '_').trim();
    while (safe.contains('..')) {
      safe = safe.replaceAll('..', '_');
    }
    final stripped = safe.replaceAll(_filenamePunctuation, '');
    if (stripped.isEmpty) {
      safe = 'attachment_${DateTime.now().millisecondsSinceEpoch}';
    }
    return safe;
  }

  /// Stream into a temporary file, then publish atomically. Partial downloads
  /// never count as hits. Unversioned content is revalidated after one day.
  static Future<String> download({
    required String key,
    required String name,
    required Future<void> Function(String path, CancelToken token) receive,
    Duration maxAge = const Duration(days: 1),
  }) async {
    await _clearing;
    final active = _downloads[key];
    if (active != null) return active;
    final token = CancelToken();
    final generation = _generation;
    late final Future<String> operation;
    operation =
        (() async {
          final base = await _dir();
          final dir = Directory('${base.path}/$key');
          await dir.create(recursive: true);
          final file = File('${dir.path}/${safeFilename(name)}');
          if (await file.exists() &&
              await file.length() > 0 &&
              DateTime.now().difference(await file.lastModified()) < maxAge) {
            return file.path;
          }
          final part = File('${file.path}.part');
          try {
            if (token.isCancelled) throw token.cancelError!;
            await receive(part.path, token);
            if (token.isCancelled) throw token.cancelError!;
            if (generation != _generation) throw StateError('附件缓存已清理');
            if (!await part.exists() || await part.length() == 0) {
              throw StateError('附件内容为空，请重新下载');
            }
            await part.rename(file.path);
            await refreshSize();
            return file.path;
          } finally {
            if (await part.exists()) await part.delete();
          }
        })().whenComplete(() {
          if (identical(_downloads[key], operation)) {
            _downloads.remove(key);
            _tokens.remove(key);
          }
        });
    _tokens[key] = token;
    _downloads[key] = operation;
    return operation;
  }

  static void cancel(String key) => _tokens[key]?.cancel('已取消下载');

  static Future<int> size() async {
    final dir = await _dir();
    var total = 0;
    await for (final entity in dir.list(recursive: true, followLinks: false)) {
      if (entity is File && !entity.path.endsWith('.part')) {
        total += await entity.length();
      }
    }
    sizeNotifier.value = total;
    return total;
  }

  static Future<void> refreshSize() async {
    await size();
  }

  /// 列出已下载完成的附件文件（跳过 `.part` 临时文件）。
  static Future<List<File>> listFiles() async {
    if (_clearing != null) {
      await _clearing;
    }
    final root = await _dir();
    if (!await root.exists()) return const <File>[];
    final files = <File>[];
    await for (final entity in root.list(recursive: true, followLinks: false)) {
      if (entity is File && !entity.path.endsWith('.part')) {
        files.add(entity);
      }
    }
    return files;
  }

  /// 删除指定的缓存文件并顺带清理变空的哈希子目录，最后刷新体积统计。
  static Future<void> deleteFiles(Iterable<File> files) async {
    final root = await _dir();
    final parents = <String, Directory>{};
    for (final file in files) {
      parents[file.parent.path] = file.parent;
      try {
        if (await file.exists()) {
          await file.delete();
        }
      } on FileSystemException catch (e) {
        // 单个文件删除失败时不中断其余清理
        debugPrint('[attachment] 删除已转移缓存文件失败 (${file.path}): $e');
      }
    }
    for (final dir in parents.values) {
      if (dir.path == root.path) continue;
      try {
        if (await dir.exists() && await dir.list().isEmpty) {
          await dir.delete();
        }
      } catch (_) {
        // 尽力清理空哈希目录，失败不影响主流程
      }
    }
    await refreshSize();
  }

  /// 按时间 + 容量清理附件缓存，返回删掉的文件个数。
  ///
  /// 和 [CacheStore.enforceRetention] 是同一个问题：下载过的附件没人用之后
  /// 就再也不会被访问，也就永远没人删——只在「设置」里手动清才腾得出来。
  /// 这里在启动时兜一次：超过 [maxAge] 的直接删（再打开会重新下载）；
  /// 总量超过 [maxBytes] 时按最久未用的顺序删到限额以内。
  static Future<int> trim({
    Duration maxAge = const Duration(days: 14),
    int maxBytes = 200 * 1024 * 1024,
  }) async {
    await _clearing;
    Directory dir;
    try {
      dir = await _dir();
    } catch (_) {
      return 0;
    }
    if (!await dir.exists()) return 0;
    final now = DateTime.now();
    final files = <({File file, DateTime modified, int size})>[];
    await for (final entity in dir.list(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      final FileStat stat;
      try {
        stat = await entity.stat();
      } catch (_) {
        continue;
      }
      if (entity.path.endsWith('.part')) {
        // 下载中断留下的半截文件
        if (now.difference(stat.modified) > const Duration(hours: 1)) {
          try {
            await entity.delete();
          } catch (_) {}
        }
        continue;
      }
      files.add((file: entity, modified: stat.modified, size: stat.size));
    }

    var deleted = 0;
    var total = files.fold<int>(0, (sum, f) => sum + f.size);
    for (final entry in files) {
      if (now.difference(entry.modified) <= maxAge) continue;
      try {
        await entry.file.delete();
        total -= entry.size;
        deleted++;
      } catch (_) {}
    }
    if (total > maxBytes) {
      final alive = <({File file, DateTime modified, int size})>[
        for (final f in files)
          if (f.file.existsSync()) f,
      ]..sort((a, b) => a.modified.compareTo(b.modified));
      for (final entry in alive) {
        if (total <= maxBytes) break;
        try {
          await entry.file.delete();
          total -= entry.size;
          deleted++;
        } catch (_) {}
      }
    }
    if (deleted > 0) {
      debugPrint('[attachment] 清理了 $deleted 个过期附件');
      await refreshSize();
    }
    return deleted;
  }

  static Future<void> clear() {
    if (_clearing != null) return _clearing!;
    _generation++;
    for (final token in _tokens.values) {
      token.cancel('附件缓存已清理');
    }
    final pending = _downloads.values.toList();
    late final Future<void> operation;
    operation =
        (() async {
          await Future.wait(
            pending.map((f) async {
              try {
                await f;
              } catch (_) {
                // 这里只是「等在途下载全部结束」再删目录：单个下载失败
                // 不影响清理，且失败原因已由各自的下载流程记录，不再重复打日志。
              }
            }),
          );
          final dir = await _dir();
          if (await dir.exists()) await dir.delete(recursive: true);
          sizeNotifier.value = 0;
        })().whenComplete(() {
          if (identical(_clearing, operation)) _clearing = null;
        });
    return _clearing = operation;
  }
}
