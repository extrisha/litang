import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import 'ext_asset_resolver.dart';
import 'ext_models.dart';

/// 中央目录单次解析的最大允许条目数（文件 + 目录），防范百万空目录 DoS。
const int _kExtMaxArchiveEntries = kExtMaxArchiveFiles * 2 + 1024;

/// 中央目录最大允许字节数（16 MB），防范伪造超大 CD 触发 OOM。
const int _kExtMaxCentralDirectoryBytes = 16 * 1024 * 1024;

const int _kZipEocdSignature = 0x06054b50;
const int _kZipEocdSize = 22;
const int _kZipMaxCommentLength = 65535;
const int _kZip64LocatorSignature = 0x07064b50;
const int _kZip64LocatorSize = 20;
const int _kZip64EocdSignature = 0x06064b50;
const int _kZip64EocdSize = 56;
const int _kZipCentralHeaderFixedSize = 46;
const int _kZipLocalHeaderFixedSize = 30;
const int _kZipSymlinkModeMask = 0xF000;
const int _kZipSymlinkModeType = 0xA000;
const Set<int> _kZipSupportedCompressionMethods = <int>{0, 8, 12, 93};

/// 已通过安全校验的 ZIP 多文件扩展包解析结果（包含包元数据及待落盘文件映射）。
class ExtVerifiedArchive {
  const ExtVerifiedArchive({required this.package, required this.files});

  final ExtPackage package;
  final Map<String, Uint8List> files;
}

class _ValidatedZipEntry {
  const _ValidatedZipEntry({required this.path, required this.header});

  final String path;
  final ZipFileHeader header;
}

class _ParsedArchiveManifest {
  const _ParsedArchiveManifest({
    required this.manifest,
    required this.manifestRaw,
    required this.workerEntryPath,
    required this.uiEntryPath,
    required this.iconOverride,
  });

  final Map<String, dynamic> manifest;
  final String manifestRaw;
  final String? workerEntryPath;
  final String? uiEntryPath;
  final ExtPackageIcon? iconOverride;
}

/// 复用单块 64 KB 缓冲区的有界文件输出流。
///
/// - 整个归档解压过程仅分配一次缓冲区，消除 `OutputFileStream` 默认每文件 1 MB 分配；
/// - 实时统计实际写入字节数，防范伪造头部大小的 Zip Bomb；
/// - 支持 `subset`（含负偏移）与 `writeBackReference`（LZ77 回溯复制），兼容纯 Dart 解压器。
class _ReusableBoundedFileOutputStream extends OutputStream {
  _ReusableBoundedFileOutputStream(
    this._buffer, {
    super.byteOrder = ByteOrder.littleEndian,
  });

  static const int bufferSize = 64 * 1024;
  static const int _streamChunkSize = 64 * 1024;

  final Uint8List _buffer;
  RandomAccessFile? _raf;
  int _maxBytes = 0;
  int _filePos = 0;
  int _bufferPos = 0;
  int _written = 0;

  void bind(RandomAccessFile raf, {required int maxBytes}) {
    _raf = raf;
    _maxBytes = maxBytes;
    _filePos = 0;
    _bufferPos = 0;
    _written = 0;
  }

  @override
  int get length => _written;

  @override
  bool get isOpen => _raf != null;

  void _checkBudget(int add) {
    if (add > _maxBytes - _written) {
      throw const ExtException.parse('扩展归档包解压总体积超出 128 MB 上限');
    }
  }

  @override
  void flush() {
    final raf = _raf;
    if (_bufferPos > 0 && raf != null) {
      raf.writeFromSync(_buffer, 0, _bufferPos);
      _filePos += _bufferPos;
      _bufferPos = 0;
    }
  }

  @override
  void clear() {
    flush();
    _raf = null;
  }

  @override
  void closeSync() {
    final raf = _raf;
    if (raf == null) return;
    _raf = null;
    try {
      if (_bufferPos > 0) {
        raf.writeFromSync(_buffer, 0, _bufferPos);
        _filePos += _bufferPos;
        _bufferPos = 0;
      }
    } finally {
      raf.closeSync();
    }
  }

  @override
  Future<void> close() async {
    final raf = _raf;
    if (raf == null) return;
    _raf = null;
    try {
      if (_bufferPos > 0) {
        raf.writeFromSync(_buffer, 0, _bufferPos);
        _filePos += _bufferPos;
        _bufferPos = 0;
      }
    } finally {
      await raf.close();
    }
  }

  void abortAndCloseSync() {
    final raf = _raf;
    _raf = null;
    _bufferPos = 0;
    _filePos = 0;
    _written = 0;
    raf?.closeSync();
  }

  @override
  void writeByte(int value) {
    _checkBudget(1);
    _buffer[_bufferPos++] = value;
    _written++;
    if (_bufferPos == _buffer.length) {
      flush();
    }
  }

  @override
  void writeBytes(List<int> bytes, {int? length}) {
    final len = length ?? bytes.length;
    if (len <= 0) return;
    _checkBudget(len);

    final bufLen = _buffer.length;
    if (_bufferPos + len <= bufLen) {
      _buffer.setRange(_bufferPos, _bufferPos + len, bytes);
      _bufferPos += len;
      _written += len;
      if (_bufferPos == bufLen) {
        flush();
      }
      return;
    }

    flush();
    if (len < bufLen) {
      _buffer.setRange(0, len, bytes);
      _bufferPos = len;
      _written += len;
      return;
    }

    final raf = _raf!;
    raf.writeFromSync(bytes, 0, len);
    _filePos += len;
    _written += len;
  }

  @override
  void writeStream(InputStream stream) {
    while (!stream.isEOS) {
      final chunk = stream.readBytes(_streamChunkSize);
      final data = chunk.toUint8List();
      if (data.isEmpty) break;
      writeBytes(data);
    }
  }

  @override
  void writeBackReference(int distance, int count) {
    if (distance <= 0 || count <= 0) return;
    final pos = _filePos + _bufferPos;
    if (distance > pos) {
      throw const ExtException.parse('扩展归档包压缩流回溯偏移非法');
    }
    _checkBudget(count);
    if (distance <= _bufferPos && _bufferPos + count <= _buffer.length) {
      var src = _bufferPos - distance;
      var dst = _bufferPos;
      for (var i = 0; i < count; i++) {
        _buffer[dst++] = _buffer[src++];
      }
      _bufferPos = dst;
      _written += count;
      if (_bufferPos == _buffer.length) {
        flush();
      }
      return;
    }
    // distance 不超过缓冲区时一次性取样并分块填充复用缓冲区，避免 distance=1 退化为逐字节分配。
    if (distance <= _buffer.length) {
      final pattern = subset(-distance);
      var patIdx = 0;
      var remaining = count;
      while (remaining > 0) {
        final space = _buffer.length - _bufferPos;
        final take = remaining < space ? remaining : space;
        for (var i = 0; i < take; i++) {
          _buffer[_bufferPos++] = pattern[patIdx++];
          if (patIdx == distance) patIdx = 0;
        }
        _written += take;
        remaining -= take;
        if (_bufferPos == _buffer.length) {
          flush();
        }
      }
      return;
    }
    var remaining = count;
    while (remaining > 0) {
      final curPos = _filePos + _bufferPos;
      final maxChunk = distance < _streamChunkSize
          ? distance
          : _streamChunkSize;
      final take = remaining < maxChunk ? remaining : maxChunk;
      writeBytes(subset(curPos - distance, curPos - distance + take));
      remaining -= take;
    }
  }

  @override
  Uint8List subset(int start, [int? end]) {
    final pos = _filePos + _bufferPos;
    var s = start < 0 ? pos + start : start;
    var e = end == null ? pos : (end < 0 ? pos + end : end);
    if (s < 0) s = 0;
    if (e > pos) e = pos;
    if (e <= s) return Uint8List(0);

    if (s >= _filePos) {
      return _buffer.sublist(s - _filePos, e - _filePos);
    }

    flush();
    final raf = _raf!;
    final needed = e - s;
    final out = Uint8List(needed);
    raf.setPositionSync(s);
    var offset = 0;
    while (offset < needed) {
      final read = raf.readIntoSync(out, offset, needed);
      if (read <= 0) {
        throw const ExtException.parse('扩展归档包解压回溯读取失败');
      }
      offset += read;
    }
    raf.setPositionSync(pos);
    return out;
  }
}

/// 带实时字节上限的内存输出流（防范预览及内存解包路径的伪造头部 Zip Bomb OOM）。
class _BoundedMemoryOutputStream extends OutputStream {
  _BoundedMemoryOutputStream({
    required this.maxBytes,
    required this.overflowMessage,
  }) : super(byteOrder: ByteOrder.littleEndian);

  final int maxBytes;
  final String overflowMessage;
  final BytesBuilder _builder = BytesBuilder(copy: false);

  @override
  int get length => _builder.length;

  void _check(int add) {
    if (add > maxBytes - _builder.length) {
      throw ExtException.parse(overflowMessage);
    }
  }

  Uint8List takeBytes() => _builder.takeBytes();

  @override
  void clear() => _builder.clear();

  @override
  void flush() {}

  @override
  void writeByte(int value) {
    _check(1);
    _builder.addByte(value & 0xff);
  }

  @override
  void writeBytes(List<int> bytes, {int? length}) {
    final len = length ?? bytes.length;
    if (len <= 0) return;
    _check(len);
    if (bytes is Uint8List && len == bytes.length) {
      _builder.add(bytes);
    } else {
      _builder.add(
        len == bytes.length
            ? Uint8List.fromList(bytes)
            : Uint8List.fromList(bytes.sublist(0, len)),
      );
    }
  }

  @override
  void writeStream(InputStream stream) {
    while (!stream.isEOS) {
      final chunk = stream.readBytes(64 * 1024);
      final data = chunk.toUint8List();
      if (data.isEmpty) break;
      _check(data.length);
      _builder.add(data);
    }
  }

  @override
  Uint8List subset(int start, [int? end]) {
    final all = _builder.toBytes();
    final len = all.length;
    var s = start < 0 ? len + start : start;
    var e = end == null ? len : (end < 0 ? len + end : end);
    if (s < 0) s = 0;
    if (e > len) e = len;
    if (e <= s) return Uint8List(0);
    return Uint8List.sublistView(all, s, e);
  }
}

/// 校验扩展结构：自动识别单文件 JSON 信封与多文件 ZIP `.ltplug` 归档包。
///
/// 旧信封中的 `keyId` 仅作元数据保留。
class ExtVerifier {
  ExtVerifier._();

  /// 检测原始字节是否为 ZIP 归档魔数（`PK\x03\x04` 或空归档 `PK\x05\x06`）。
  static bool isZipBytes(Uint8List bytes) {
    if (bytes.length < 4) return false;
    return bytes[0] == 0x50 &&
        bytes[1] == 0x4B &&
        ((bytes[2] == 0x03 && bytes[3] == 0x04) ||
            (bytes[2] == 0x05 && bytes[3] == 0x06));
  }

  /// 校验并解析纯 JSON / 旧信封格式 `.ltplug`。
  static ExtPackage verifyAndParse(String rawJson) {
    final bytes = Uint8List.fromList(utf8.encode(rawJson));
    return _verifyJsonBytes(bytes, rawJson: rawJson);
  }

  /// 校验并解析任意 `.ltplug` 原始字节（自动嗅探 ZIP 多文件包或单文件 JSON 包）。
  ///
  /// 对 ZIP 包仅校验中央目录结构并按需解压清单/入口/图标，避免预览场景下全量解压。
  static ExtPackage verifyAndParseBytes(Uint8List bytes) {
    if (isZipBytes(bytes)) {
      return inspectArchiveBytes(bytes);
    }
    return _verifyJsonBytes(bytes);
  }

  /// 在后台 Isolate 中快速预览本地 `.ltplug` 文件（ZIP 仅读中央目录与清单/入口/图标，不解压素材）。
  static Future<ExtPackage> inspectFileForPreview(
    File file, {
    String? precomputedSha256,
  }) {
    final path = file.path;
    return Isolate.run<ExtPackage>(
      () => _inspectFileSync(path, precomputedSha256: precomputedSha256),
    );
  }

  static ExtPackage _inspectFileSync(
    String filePath, {
    String? precomputedSha256,
  }) {
    final file = File(filePath);
    if (!file.existsSync()) {
      throw const ExtException.parse('扩展包文件不存在');
    }
    final len = file.lengthSync();
    final raf = file.openSync();
    final Uint8List header;
    final List<_ValidatedZipEntry> validated;
    try {
      header = raf.readSync(4);
      if (!isZipBytes(header)) {
        // 非 ZIP 路径稍后按 JSON 处理
        validated = const <_ValidatedZipEntry>[];
      } else if (len > kExtMaxArchiveBytes) {
        throw const ExtException.parse('多文件扩展包体积超出 64 MB 上限');
      } else {
        validated = _readAndValidateCentralDirectory(
          totalLength: len,
          readAt: (offset, count) => _readExactAtSync(raf, offset, count),
        );
      }
    } finally {
      raf.closeSync();
    }

    if (!isZipBytes(header)) {
      if (len > kExtMaxPackageBytes) {
        throw const ExtException.parse('扩展包体积超出 2 MB 上限');
      }
      return _verifyJsonBytes(file.readAsBytesSync());
    }

    final input = InputFileStream(filePath);
    try {
      final byPath = <String, ZipFileHeader>{
        for (final item in validated) item.path: item.header,
      };
      final parsed = _parseArchiveManifestAndEntries(
        readFile: (path, maxBytes) {
          final entry = byPath[path];
          if (entry == null) return null;
          if (entry.uncompressedSize > maxBytes) {
            throw ExtException.parse('扩展文件体积超出上限：$path');
          }
          return _readZipEntryBounded(
            input,
            entry,
            path: path,
            maxBytes: maxBytes,
            overflowMessage: '扩展文件体积超出上限：$path',
          );
        },
      );
      // 先校验 manifest 载荷契约，失败时避免对整包计算 SHA-256。
      final validatedPkg = _buildArchivePackage(
        parsed,
        assetEntries: const <ExtAssetEntry>[],
        sha256Fingerprint: precomputedSha256 ?? '',
        packageByteLength: len,
      );
      final fingerprint = precomputedSha256 ?? _hashFileSync(file);
      final assets = <ExtAssetEntry>[
        for (final item in validated)
          ExtAssetEntry(
            path: item.path,
            size: item.header.uncompressedSize,
            mimeType: ExtAssetResolver.mimeTypeForPath(item.path),
          ),
      ]..sort((a, b) => a.path.compareTo(b.path));
      return _copyPackageWithArchiveMetadata(
        validatedPkg,
        sha256Fingerprint: fingerprint,
        assetEntries: List<ExtAssetEntry>.unmodifiable(assets),
      );
    } finally {
      input.closeSync();
    }
  }

  /// 仅校验 ZIP 中央目录并按需解压清单/入口/图标（供预览与轻量解析使用，不将全部素材驻留内存）。
  static ExtPackage inspectArchiveBytes(Uint8List bytes) {
    if (!isZipBytes(bytes)) {
      throw const ExtException.parse('不是有效的 ZIP 扩展归档包');
    }
    if (bytes.length > kExtMaxArchiveBytes) {
      throw const ExtException.parse('多文件扩展包体积超出 64 MB 上限');
    }
    final validated = _readAndValidateCentralDirectory(
      totalLength: bytes.length,
      readAt: (offset, count) =>
          Uint8List.sublistView(bytes, offset, offset + count),
    );
    final input = InputMemoryStream(bytes);
    final byPath = <String, ZipFileHeader>{
      for (final item in validated) item.path: item.header,
    };
    final assets = <ExtAssetEntry>[
      for (final item in validated)
        ExtAssetEntry(
          path: item.path,
          size: item.header.uncompressedSize,
          mimeType: ExtAssetResolver.mimeTypeForPath(item.path),
        ),
    ]..sort((a, b) => a.path.compareTo(b.path));

    final parsed = _parseArchiveManifestAndEntries(
      readFile: (path, maxBytes) {
        final entry = byPath[path];
        if (entry == null) return null;
        if (entry.uncompressedSize > maxBytes) {
          throw ExtException.parse('扩展文件体积超出上限：$path');
        }
        return _readZipEntryBounded(
          input,
          entry,
          path: path,
          maxBytes: maxBytes,
          overflowMessage: '扩展文件体积超出上限：$path',
        );
      },
    );
    return _buildArchivePackage(
      parsed,
      assetEntries: List<ExtAssetEntry>.unmodifiable(assets),
      sha256Fingerprint: sha256.convert(bytes).toString(),
      packageByteLength: bytes.length,
    );
  }

  /// 校验并全量解包 ZIP 多文件 `.ltplug` 至内存映射（保留给单测及内存校验调用）。
  static ExtVerifiedArchive verifyAndParseArchive(Uint8List bytes) {
    if (!isZipBytes(bytes)) {
      throw const ExtException.parse('不是有效的 ZIP 扩展归档包');
    }
    if (bytes.length > kExtMaxArchiveBytes) {
      throw const ExtException.parse('多文件扩展包体积超出 64 MB 上限');
    }

    final validated = _readAndValidateCentralDirectory(
      totalLength: bytes.length,
      readAt: (offset, count) =>
          Uint8List.sublistView(bytes, offset, offset + count),
    );
    final input = InputMemoryStream(bytes);
    final files = <String, Uint8List>{};
    var totalUnpackedBytes = 0;

    for (final item in validated) {
      final remaining = kExtMaxArchiveUnpackedBytes - totalUnpackedBytes;
      final content = _readZipEntryBounded(
        input,
        item.header,
        path: item.path,
        maxBytes: remaining,
        overflowMessage: '扩展归档包解压总体积超出 128 MB 上限',
      );
      totalUnpackedBytes += content.length;
      if (totalUnpackedBytes > kExtMaxArchiveUnpackedBytes) {
        throw const ExtException.parse('扩展归档包解压总体积超出 128 MB 上限');
      }
      files[item.path] = content;
    }

    final fingerprint = sha256.convert(bytes).toString();
    final pkg = _parseArchiveContents(
      readFile: (path, maxBytes) {
        final data = files[path];
        if (data != null && data.length > maxBytes) {
          throw ExtException.parse('扩展文件体积超出上限：$path');
        }
        return data;
      },
      assetEntries: _buildAssetEntriesFromMemory(files),
      sha256Fingerprint: fingerprint,
      packageByteLength: bytes.length,
    );
    return ExtVerifiedArchive(package: pkg, files: files);
  }

  /// 在后台 Isolate 中单遍流式校验并将磁盘上的 ZIP `.ltplug` 直接解压至 [targetDirPath]。
  ///
  /// - 零全包 `Map<String, Uint8List>` 内存驻留；
  /// - 先行通过中央目录预检（拒绝符号链接、超大条目数、大小写/文件目录冲突）；
  /// - 在落盘前快速校验 `manifest.json` 及入口/主题/图标并复用已解码字节；
  /// - 复用单块 64 KB 缓冲区有界输出流，消除每文件 1 MB 缓冲分配并防范 Zip Bomb。
  static Future<ExtPackage> extractArchiveFileToDirectoryInIsolate({
    required String sourceFilePath,
    required String targetDirPath,
    String? precomputedSha256,
  }) {
    return Isolate.run<ExtPackage>(
      () => _extractArchiveFileSync(
        sourceFilePath: sourceFilePath,
        targetDirPath: targetDirPath,
        precomputedSha256: precomputedSha256,
      ),
    );
  }

  /// 在后台 Isolate 中计算磁盘文件 SHA-256，避免阻塞 UI 线程。
  static Future<String> computeFileSha256InIsolate(String filePath) {
    return Isolate.run<String>(() => _hashFileSync(File(filePath)));
  }

  static ExtPackage _extractArchiveFileSync({
    required String sourceFilePath,
    required String targetDirPath,
    String? precomputedSha256,
  }) {
    final sourceFile = File(sourceFilePath);
    final packageByteLength = sourceFile.lengthSync();
    if (packageByteLength > kExtMaxArchiveBytes) {
      throw const ExtException.parse('多文件扩展包体积超出 64 MB 上限');
    }

    final raf = sourceFile.openSync();
    final List<_ValidatedZipEntry> validatedEntries;
    try {
      validatedEntries = _readAndValidateCentralDirectory(
        totalLength: packageByteLength,
        readAt: (offset, count) => _readExactAtSync(raf, offset, count),
      );
    } finally {
      raf.closeSync();
    }

    final byPath = <String, ZipFileHeader>{
      for (final item in validatedEntries) item.path: item.header,
    };

    final input = InputFileStream(sourceFilePath);
    try {
      // Fail-fast：在创建目标目录和解压其余资源前校验 manifest 与入口/主题/图标，并缓存已解码字节。
      final preloadedFiles = <String, Uint8List>{};
      var preloadedTotalBytes = 0;

      Uint8List? readAndCache(String path, int maxBytes) {
        final cached = preloadedFiles[path];
        if (cached != null) {
          if (cached.length > maxBytes) {
            throw ExtException.parse('扩展文件体积超出上限：$path');
          }
          return cached;
        }
        final header = byPath[path];
        if (header == null) return null;
        if (header.uncompressedSize > maxBytes) {
          throw ExtException.parse('扩展文件体积超出上限：$path');
        }
        final remaining = kExtMaxArchiveUnpackedBytes - preloadedTotalBytes;
        final limit = maxBytes < remaining ? maxBytes : remaining;
        final overflowIsTotal = limit == remaining && maxBytes > remaining;
        final bytes = _readZipEntryBounded(
          input,
          header,
          path: path,
          maxBytes: limit,
          overflowMessage: overflowIsTotal
              ? '扩展归档包解压总体积超出 128 MB 上限'
              : '扩展文件体积超出上限：$path',
        );
        preloadedFiles[path] = bytes;
        preloadedTotalBytes += bytes.length;
        return bytes;
      }

      final parsedManifest = _parseArchiveManifestAndEntries(
        readFile: readAndCache,
      );
      final validatedPkg = _buildArchivePackage(
        parsedManifest,
        assetEntries: const <ExtAssetEntry>[],
        sha256Fingerprint: precomputedSha256 ?? '',
        packageByteLength: packageByteLength,
      );

      final rootDir = Directory(targetDirPath)..createSync(recursive: true);
      final createdDirs = <String>{rootDir.path};
      final sep = Platform.pathSeparator;
      final assets = <ExtAssetEntry>[];
      var totalUnpackedBytes = 0;
      final reusableOut = _ReusableBoundedFileOutputStream(
        Uint8List(_ReusableBoundedFileOutputStream.bufferSize),
      );

      for (final item in validatedEntries) {
        final relNative = item.path.replaceAll('/', sep);
        final outPath = '${rootDir.path}$sep$relNative';
        final lastSep = outPath.lastIndexOf(sep);
        if (lastSep > rootDir.path.length) {
          final parentPath = outPath.substring(0, lastSep);
          if (createdDirs.add(parentPath)) {
            Directory(parentPath).createSync(recursive: true);
          }
        }

        final remaining = kExtMaxArchiveUnpackedBytes - totalUnpackedBytes;
        final preloaded = preloadedFiles.remove(item.path);
        final int actualSize;
        if (preloaded != null) {
          if (preloaded.length > remaining) {
            throw const ExtException.parse('扩展归档包解压总体积超出 128 MB 上限');
          }
          try {
            File(outPath).writeAsBytesSync(preloaded, flush: false);
          } catch (e) {
            throw ExtException.parse('写入扩展归档文件失败：${item.path}', e);
          }
          actualSize = preloaded.length;
        } else {
          final outRaf = File(outPath).openSync(mode: FileMode.write);
          reusableOut.bind(outRaf, maxBytes: remaining);
          var succeeded = false;
          try {
            final zf = _openZipFile(input, item.header, item.path);
            zf.decompress(reusableOut);
            reusableOut.flush();
            succeeded = true;
          } on ExtException {
            rethrow;
          } catch (e) {
            throw ExtException.parse('解压扩展归档文件失败：${item.path}', e);
          } finally {
            if (succeeded) {
              reusableOut.closeSync();
            } else {
              reusableOut.abortAndCloseSync();
              try {
                final partial = File(outPath);
                if (partial.existsSync()) partial.deleteSync();
              } catch (_) {}
            }
          }
          actualSize = reusableOut.length;
        }

        totalUnpackedBytes += actualSize;
        if (totalUnpackedBytes > kExtMaxArchiveUnpackedBytes) {
          throw const ExtException.parse('扩展归档包解压总体积超出 128 MB 上限');
        }
        assets.add(
          ExtAssetEntry(
            path: item.path,
            size: actualSize,
            mimeType: ExtAssetResolver.mimeTypeForPath(item.path),
          ),
        );
      }

      assets.sort((a, b) => a.path.compareTo(b.path));
      final fingerprint = precomputedSha256 ?? _hashFileSync(sourceFile);
      return _copyPackageWithArchiveMetadata(
        validatedPkg,
        sha256Fingerprint: fingerprint,
        unpackedRootPath: rootDir.path,
        assetEntries: List<ExtAssetEntry>.unmodifiable(assets),
      );
    } finally {
      input.closeSync();
    }
  }

  /// 冷启动快速路径（命中 `.litang_index.json` 缓存）：跳过 4000 文件磁盘遍历，直接解析清单与入口。
  static ExtPackage verifyUnpackedDirectoryFast(
    Directory unpackedDir, {
    required String sha256Fingerprint,
    required int packageByteLength,
    required List<ExtAssetEntry> cachedAssets,
  }) {
    if (!unpackedDir.existsSync()) {
      throw const ExtException.parse('扩展解压目录不存在');
    }
    if (cachedAssets.length > kExtMaxArchiveFiles) {
      throw const ExtException.parse('扩展归档包文件数量超出 $kExtMaxArchiveFiles 个上限');
    }
    final canonicalRoot = unpackedDir.resolveSymbolicLinksSync();
    return _parseArchiveContents(
      readFile: (path, maxBytes) => _readUnpackedFileSync(
        unpackedDir.path,
        canonicalRoot,
        path,
        maxBytes: maxBytes,
      ),
      assetEntries: List<ExtAssetEntry>.unmodifiable(cachedAssets),
      sha256Fingerprint: sha256Fingerprint,
      packageByteLength: packageByteLength,
      unpackedRootPath: unpackedDir.path,
    );
  }

  /// 在后台 Isolate 中执行解压目录扫描与校验，避免 4000 文件回退路径阻塞 UI 线程。
  static Future<ExtPackage> verifyUnpackedDirectoryInIsolate(
    String unpackedDirPath, {
    required String sha256Fingerprint,
    required int packageByteLength,
  }) {
    return Isolate.run<ExtPackage>(
      () => verifyUnpackedDirectory(
        Directory(unpackedDirPath),
        sha256Fingerprint: sha256Fingerprint,
        packageByteLength: packageByteLength,
      ),
    );
  }

  /// 冷启动慢路径/回退修复：扫描已解压目录并解析扩展元数据。
  static ExtPackage verifyUnpackedDirectory(
    Directory unpackedDir, {
    required String sha256Fingerprint,
    required int packageByteLength,
  }) {
    if (!unpackedDir.existsSync()) {
      throw const ExtException.parse('扩展解压目录不存在');
    }
    final entries = ExtAssetResolver.scanUnpackedAssets(unpackedDir);
    if (entries.length > kExtMaxArchiveFiles) {
      throw const ExtException.parse('扩展归档包文件数量超出 $kExtMaxArchiveFiles 个上限');
    }
    var totalBytes = 0;
    for (final item in entries) {
      totalBytes += item.size;
      if (totalBytes > kExtMaxArchiveUnpackedBytes) {
        throw const ExtException.parse('扩展归档包解压总体积超出 128 MB 上限');
      }
    }
    return verifyUnpackedDirectoryFast(
      unpackedDir,
      sha256Fingerprint: sha256Fingerprint,
      packageByteLength: packageByteLength,
      cachedAssets: entries,
    );
  }

  static Uint8List _readExactAtSync(
    RandomAccessFile raf,
    int offset,
    int count,
  ) {
    raf.setPositionSync(offset);
    final data = raf.readSync(count);
    if (data.length != count) {
      throw const ExtException.parse('扩展归档包 ZIP 结构损坏');
    }
    return data;
  }

  /// 直接解析 EOCD（含可选 Zip64）并单次读取中央目录，在触及任何本地头或
  /// `ZipDecoder` 符号链接预读之前完成全部结构与安全校验。
  static List<_ValidatedZipEntry> _readAndValidateCentralDirectory({
    required int totalLength,
    required Uint8List Function(int offset, int count) readAt,
  }) {
    if (totalLength < _kZipEocdSize) {
      throw const ExtException.parse('扩展归档包 ZIP 结构损坏');
    }

    final maxTail = _kZipEocdSize + _kZipMaxCommentLength;
    final tailLen = totalLength < maxTail ? totalLength : maxTail;
    final tailStart = totalLength - tailLen;
    final tail = readAt(tailStart, tailLen);
    final tailBd = ByteData.sublistView(tail);

    var eocdOffsetInTail = -1;
    for (var i = tailLen - _kZipEocdSize; i >= 0; i--) {
      if (tailBd.getUint32(i, Endian.little) == _kZipEocdSignature) {
        final commentLen = tailBd.getUint16(i + 20, Endian.little);
        if (i + _kZipEocdSize + commentLen == tailLen) {
          eocdOffsetInTail = i;
          break;
        }
      }
    }
    if (eocdOffsetInTail < 0) {
      throw const ExtException.parse('扩展归档包 ZIP 结构损坏');
    }

    final eocdPos = tailStart + eocdOffsetInTail;
    var numberOfThisDisk = tailBd.getUint16(
      eocdOffsetInTail + 4,
      Endian.little,
    );
    var diskWithCd = tailBd.getUint16(eocdOffsetInTail + 6, Endian.little);
    var totalEntriesOnThisDisk = tailBd.getUint16(
      eocdOffsetInTail + 8,
      Endian.little,
    );
    var totalEntries = tailBd.getUint16(eocdOffsetInTail + 10, Endian.little);
    var cdSize = tailBd.getUint32(eocdOffsetInTail + 12, Endian.little);
    var cdOffset = tailBd.getUint32(eocdOffsetInTail + 16, Endian.little);

    var hasZip64 = false;
    var cdUpperBound = eocdPos;
    final locPos = eocdPos - _kZip64LocatorSize;
    if (locPos >= 0) {
      final loc = readAt(locPos, _kZip64LocatorSize);
      final locBd = ByteData.sublistView(loc);
      if (locBd.getUint32(0, Endian.little) == _kZip64LocatorSignature) {
        final z64Offset = locBd.getUint64(8, Endian.little);
        if (z64Offset < 0 || z64Offset > locPos - _kZip64EocdSize) {
          throw const ExtException.parse('扩展归档包 ZIP 结构损坏');
        }
        final z64 = readAt(z64Offset, _kZip64EocdSize);
        final z64Bd = ByteData.sublistView(z64);
        if (z64Bd.getUint32(0, Endian.little) == _kZip64EocdSignature) {
          final z64LocatorDisk = locBd.getUint32(4, Endian.little);
          final z64TotalDisks = locBd.getUint32(16, Endian.little);
          if (z64LocatorDisk != 0 || z64TotalDisks > 1) {
            throw const ExtException.parse('不支持分卷 ZIP 扩展归档包');
          }
          hasZip64 = true;
          cdUpperBound = z64Offset;
          numberOfThisDisk = z64Bd.getUint32(16, Endian.little);
          diskWithCd = z64Bd.getUint32(20, Endian.little);
          totalEntriesOnThisDisk = z64Bd.getUint64(24, Endian.little);
          totalEntries = z64Bd.getUint64(32, Endian.little);
          cdSize = z64Bd.getUint64(40, Endian.little);
          cdOffset = z64Bd.getUint64(48, Endian.little);
        }
      }
    }

    if (!hasZip64 &&
        (totalEntries == 0xFFFF ||
            cdSize == 0xFFFFFFFF ||
            cdOffset == 0xFFFFFFFF)) {
      throw const ExtException.parse('扩展归档包 ZIP 结构损坏');
    }
    if (numberOfThisDisk != 0 || diskWithCd != 0) {
      throw const ExtException.parse('不支持分卷 ZIP 扩展归档包');
    }
    if (totalEntries < 0 || totalEntriesOnThisDisk < 0) {
      throw const ExtException.parse('扩展归档包 ZIP 结构损坏');
    }
    final declaredEntryCount = totalEntries > totalEntriesOnThisDisk
        ? totalEntries
        : totalEntriesOnThisDisk;
    if (declaredEntryCount > _kExtMaxArchiveEntries) {
      throw const ExtException.parse('扩展归档包文件数量超出 $kExtMaxArchiveFiles 个上限');
    }
    if (cdSize < 0 || cdSize > _kExtMaxCentralDirectoryBytes) {
      throw const ExtException.parse('扩展归档包中央目录体积超出上限');
    }
    if (cdOffset < 0 ||
        cdOffset > cdUpperBound ||
        cdSize > cdUpperBound - cdOffset) {
      throw const ExtException.parse('扩展归档包 ZIP 结构损坏');
    }
    if (cdSize == 0) {
      if (declaredEntryCount > 0) {
        throw const ExtException.parse('扩展归档包 ZIP 结构损坏');
      }
      return const <_ValidatedZipEntry>[];
    }

    final cdBytes = readAt(cdOffset, cdSize);
    final cdBd = ByteData.sublistView(cdBytes);
    final cdStream = InputMemoryStream(cdBytes);

    final validated = <_ValidatedZipEntry>[];
    final seenLowerFiles = <String>{};
    final seenLowerDirs = <String>{};
    var entryCount = 0;
    var fileCount = 0;
    var declaredTotalBytes = 0;

    while (cdStream.position < cdBytes.length) {
      final startPos = cdStream.position;
      if (cdBytes.length - startPos < _kZipCentralHeaderFixedSize) {
        throw const ExtException.parse('扩展归档包 ZIP 结构损坏');
      }
      final sig = cdBd.getUint32(startPos, Endian.little);
      if (sig != ZipFileHeader.signature) {
        throw const ExtException.parse('扩展归档包 ZIP 结构损坏');
      }

      final fnameLen = cdBd.getUint16(startPos + 28, Endian.little);
      final extraLen = cdBd.getUint16(startPos + 30, Endian.little);
      final commentLen = cdBd.getUint16(startPos + 32, Endian.little);
      final externalAttr = cdBd.getUint32(startPos + 38, Endian.little);
      final headerTotalLen =
          _kZipCentralHeaderFixedSize + fnameLen + extraLen + commentLen;
      if (headerTotalLen > cdBytes.length - startPos) {
        throw const ExtException.parse('扩展归档包 ZIP 结构损坏');
      }

      // 在解析或预读任何符号链接载荷之前立即拒绝符号链接条目（修复 ZipDecoder OOM 风险）。
      final entryMode = externalAttr >> 16;
      if ((entryMode & _kZipSymlinkModeMask) == _kZipSymlinkModeType) {
        final nameStart = startPos + _kZipCentralHeaderFixedSize;
        final badName = utf8.decode(
          Uint8List.sublistView(cdBytes, nameStart, nameStart + fnameLen),
          allowMalformed: true,
        );
        throw ExtException.parse('扩展归档包不允许包含符号链接：$badName');
      }

      entryCount++;
      if (entryCount > _kExtMaxArchiveEntries) {
        throw const ExtException.parse('扩展归档包文件数量超出 $kExtMaxArchiveFiles 个上限');
      }

      cdStream.skip(4);
      final header = ZipFileHeader();
      try {
        header.read(cdStream);
      } on FormatException catch (e) {
        throw ExtException.parse('扩展归档包文件名编码损坏', e);
      } on RangeError catch (e) {
        throw ExtException.parse('扩展归档包 ZIP 结构损坏', e);
      }

      if (header.diskNumberStart != 0) {
        throw const ExtException.parse('不支持分卷 ZIP 扩展归档包');
      }
      if ((header.generalPurposeBitFlag & 0x1) != 0) {
        throw ExtException.parse('扩展归档包不支持加密条目：${header.filename}');
      }
      if (!_kZipSupportedCompressionMethods.contains(
        header.compressionMethod,
      )) {
        throw ExtException.parse('扩展归档包包含不支持的压缩方式：${header.filename}');
      }
      if (header.localHeaderOffset < 0 ||
          header.localHeaderOffset >= cdOffset ||
          header.compressedSize < 0 ||
          header.compressedSize > cdOffset - header.localHeaderOffset) {
        throw const ExtException.parse('扩展归档包 ZIP 结构损坏');
      }

      final rawName = header.filename;
      final isDirectory = rawName.endsWith('/') || rawName.endsWith('\\');
      if (isDirectory) {
        final posixDir = rawName.replaceAll('\\', '/');
        final trimmedDir = posixDir.endsWith('/')
            ? posixDir.substring(0, posixDir.length - 1)
            : posixDir;
        if (trimmedDir.isNotEmpty) {
          final normalizedDir = normalizeExtAssetPath(
            trimmedDir,
            fieldLabel: '归档目录路径',
          );
          final lowerDir = normalizedDir.toLowerCase();
          if (seenLowerFiles.contains(lowerDir)) {
            throw ExtException.parse('扩展归档包存在文件与目录路径冲突：$normalizedDir');
          }
          _registerDirectoryAndParents(
            lowerDir,
            displayPath: normalizedDir,
            seenLowerFiles: seenLowerFiles,
            seenLowerDirs: seenLowerDirs,
          );
        }
        continue;
      }

      fileCount++;
      if (fileCount > kExtMaxArchiveFiles) {
        throw const ExtException.parse('扩展归档包文件数量超出 $kExtMaxArchiveFiles 个上限');
      }

      final normalized = normalizeExtAssetPath(rawName, fieldLabel: '归档文件路径');
      final lowerKey = normalized.toLowerCase();
      if (seenLowerDirs.contains(lowerKey)) {
        throw ExtException.parse('扩展归档包存在文件与目录路径冲突：$normalized');
      }
      if (!seenLowerFiles.add(lowerKey)) {
        throw ExtException.parse('扩展归档包存在重复或大小写冲突的文件路径：$normalized');
      }
      final lastSlash = lowerKey.lastIndexOf('/');
      if (lastSlash > 0) {
        _registerDirectoryAndParents(
          lowerKey.substring(0, lastSlash),
          displayPath: normalized,
          seenLowerFiles: seenLowerFiles,
          seenLowerDirs: seenLowerDirs,
        );
      }

      if (header.uncompressedSize < 0 ||
          header.uncompressedSize > kExtMaxArchiveUnpackedBytes ||
          declaredTotalBytes >
              kExtMaxArchiveUnpackedBytes - header.uncompressedSize) {
        throw const ExtException.parse('扩展归档包解压总体积超出 128 MB 上限');
      }
      declaredTotalBytes += header.uncompressedSize;
      validated.add(_ValidatedZipEntry(path: normalized, header: header));
    }

    return validated;
  }

  /// 登记目录及其所有祖先前缀，并检测与已存在文件路径的大小写无关冲突。
  static void _registerDirectoryAndParents(
    String lowerDir, {
    required String displayPath,
    required Set<String> seenLowerFiles,
    required Set<String> seenLowerDirs,
  }) {
    var current = lowerDir;
    while (true) {
      if (seenLowerFiles.contains(current)) {
        throw ExtException.parse('扩展归档包存在文件与目录路径冲突：$displayPath');
      }
      if (!seenLowerDirs.add(current)) break;
      final slash = current.lastIndexOf('/');
      if (slash <= 0) break;
      current = current.substring(0, slash);
    }
  }

  static ZipFile _openZipFile(
    InputStream input,
    ZipFileHeader header,
    String path,
  ) {
    if (header.localHeaderOffset < 0 ||
        header.localHeaderOffset >
            input.totalLength - _kZipLocalHeaderFixedSize) {
      throw ExtException.parse('扩展归档包本地文件头损坏：$path');
    }
    input.setPosition(header.localHeaderOffset);
    final sig = input.readUint32();
    if (sig != ZipFile.zipSignature) {
      throw ExtException.parse('扩展归档包本地文件头损坏：$path');
    }
    input.skip(2); // versionNeededToExtract
    final localFlags = input.readUint16();
    final localMethod = input.readUint16();
    if ((localFlags & 0x1) != 0) {
      throw ExtException.parse('扩展归档包不支持加密条目：$path');
    }
    if (localMethod != header.compressionMethod) {
      throw ExtException.parse('扩展归档包本地文件头压缩方式不匹配：$path');
    }
    input.rewind(10);
    final zf = ZipFile(header);
    try {
      zf.read(input);
    } on FormatException catch (e) {
      throw ExtException.parse('扩展归档包本地文件头编码损坏：$path', e);
    } on RangeError catch (e) {
      throw ExtException.parse('扩展归档包 ZIP 结构损坏：$path', e);
    }
    return zf;
  }

  static Uint8List _readZipEntryBounded(
    InputStream input,
    ZipFileHeader header, {
    required String path,
    required int maxBytes,
    required String overflowMessage,
  }) {
    final out = _BoundedMemoryOutputStream(
      maxBytes: maxBytes,
      overflowMessage: overflowMessage,
    );
    try {
      final zf = _openZipFile(input, header, path);
      zf.decompress(out);
    } on ExtException {
      rethrow;
    } catch (e) {
      throw ExtException.parse('读取扩展归档文件失败：$path', e);
    }
    return out.takeBytes();
  }

  static String _hashFileSync(File file) {
    final raf = file.openSync();
    try {
      Digest? result;
      final sink = sha256.startChunkedConversion(
        _SingleDigestSink((d) => result = d),
      );
      final buffer = Uint8List(256 * 1024);
      while (true) {
        final count = raf.readIntoSync(buffer);
        if (count <= 0) break;
        sink.add(
          count == buffer.length
              ? buffer
              : Uint8List.sublistView(buffer, 0, count),
        );
      }
      sink.close();
      return result!.toString();
    } finally {
      raf.closeSync();
    }
  }

  static Uint8List? _readUnpackedFileSync(
    String rootPath,
    String canonicalRoot,
    String relativePath, {
    required int maxBytes,
  }) {
    final normalized = tryNormalizeExtAssetPath(relativePath);
    if (normalized == null) return null;
    final sep = Platform.pathSeparator;
    final fullPath = '$rootPath$sep${normalized.replaceAll('/', sep)}';
    if (FileSystemEntity.typeSync(fullPath, followLinks: false) !=
        FileSystemEntityType.file) {
      return null;
    }
    final file = File(fullPath);
    final resolved = file.resolveSymbolicLinksSync();
    if (!ExtAssetResolver.isWithinCanonicalDirectory(canonicalRoot, resolved)) {
      return null;
    }
    if (file.lengthSync() > maxBytes) {
      throw ExtException.parse('扩展文件体积超出上限：$normalized');
    }
    return file.readAsBytesSync();
  }

  static ExtPackage _verifyJsonBytes(Uint8List bytes, {String? rawJson}) {
    if (bytes.length > kExtMaxPackageBytes) {
      throw const ExtException.parse('扩展包体积超出 2 MB 上限');
    }
    final String text;
    try {
      text = rawJson ?? utf8.decode(bytes);
    } on FormatException catch (e) {
      throw ExtException.parse('扩展包 UTF-8 编码损坏', e);
    }
    try {
      final root = jsonDecode(text);
      if (root is! Map<String, dynamic>) {
        throw const ExtException.parse('扩展包必须是 JSON 对象');
      }
      Object? payload = root;
      var keyId = 'local';
      if (root.containsKey('format') || root.containsKey('payload')) {
        if (root['format'] != 'ltplug') {
          throw const ExtException.parse('不支持的扩展包格式');
        }
        final key = root['keyId'];
        if (key is String && key.trim().isNotEmpty) keyId = key.trim();
        payload = root['payload'];
        if (payload is String) payload = jsonDecode(payload);
      }
      if (payload is! Map<String, dynamic>) {
        throw const ExtException.parse('扩展载荷必须是 JSON 对象');
      }
      return ExtPackage.fromPayloadMap(
        payload,
        keyId: keyId,
        rawEnvelopeJson: text,
        sha256Fingerprint: sha256.convert(bytes).toString(),
        format: ExtPackageFormat.json,
        packageByteLength: bytes.length,
      );
    } on FormatException catch (e) {
      throw ExtException.parse('扩展包 JSON 格式错误', e);
    } on TypeError catch (e) {
      throw ExtException.parse('扩展包字段类型错误', e);
    }
  }

  static List<ExtAssetEntry> _buildAssetEntriesFromMemory(
    Map<String, Uint8List> files,
  ) {
    final entries = <ExtAssetEntry>[
      for (final item in files.entries)
        ExtAssetEntry(
          path: item.key,
          size: item.value.length,
          mimeType: ExtAssetResolver.mimeTypeForPath(item.key),
        ),
    ]..sort((a, b) => a.path.compareTo(b.path));
    return List<ExtAssetEntry>.unmodifiable(entries);
  }

  static String _decodeTextEntry(
    Uint8List? bytes,
    String path, {
    required String label,
  }) {
    if (bytes == null) {
      throw ExtException.parse('扩展归档包缺少$label：$path');
    }
    if (bytes.length > kExtMaxTextEntryBytes) {
      throw ExtException.parse('扩展$label体积超出 4 MB 上限：$path');
    }
    try {
      return utf8.decode(bytes);
    } on FormatException catch (e) {
      throw ExtException.parse('扩展$label UTF-8 编码损坏：$path', e);
    }
  }

  static _ParsedArchiveManifest _parseArchiveManifestAndEntries({
    required Uint8List? Function(String path, int maxBytes) readFile,
  }) {
    final manifestBytes = readFile('manifest.json', kExtMaxTextEntryBytes);
    final manifestRaw = _decodeTextEntry(
      manifestBytes,
      'manifest.json',
      label: '清单文件',
    );

    final Map<String, dynamic> manifest;
    try {
      final decoded = jsonDecode(manifestRaw);
      if (decoded is! Map<String, dynamic>) {
        throw const ExtException.parse('manifest.json 必须是 JSON 对象');
      }
      manifest = Map<String, dynamic>.from(decoded);
    } on FormatException catch (e) {
      throw ExtException.parse('manifest.json JSON 格式错误', e);
    }

    String? workerEntryPath;
    final rawWorkerPath = manifest['worker'];
    if (rawWorkerPath != null) {
      if (rawWorkerPath is! String) {
        throw const ExtException.parse('manifest.worker 必须为相对路径字符串');
      }
      final trimmed = rawWorkerPath.trim();
      if (trimmed.isNotEmpty) {
        workerEntryPath = normalizeExtAssetPath(trimmed, fieldLabel: '后台入口路径');
        manifest['workerHtml'] = _decodeTextEntry(
          readFile(workerEntryPath, kExtMaxTextEntryBytes),
          workerEntryPath,
          label: '后台入口文件',
        );
      }
    }

    String? uiEntryPath;
    final rawUiPath = manifest['ui'];
    if (rawUiPath != null) {
      if (rawUiPath is! String) {
        throw const ExtException.parse('manifest.ui 必须为相对路径字符串');
      }
      final trimmed = rawUiPath.trim();
      if (trimmed.isNotEmpty) {
        uiEntryPath = normalizeExtAssetPath(trimmed, fieldLabel: '界面入口路径');
        manifest['uiHtml'] = _decodeTextEntry(
          readFile(uiEntryPath, kExtMaxTextEntryBytes),
          uiEntryPath,
          label: '界面入口文件',
        );
      }
    }

    final rawTheme = manifest['theme'];
    if (rawTheme is String && rawTheme.trim().isNotEmpty) {
      final themePath = normalizeExtAssetPath(rawTheme, fieldLabel: '主题文件路径');
      final themeRaw = _decodeTextEntry(
        readFile(themePath, kExtMaxTextEntryBytes),
        themePath,
        label: '主题配置文件',
      );
      try {
        manifest['theme'] = jsonDecode(themeRaw);
      } on FormatException catch (e) {
        throw ExtException.parse('扩展主题文件 JSON 格式错误：$themePath', e);
      }
    }

    ExtPackageIcon? iconOverride;
    final rawIcon = manifest['icon'];
    if (rawIcon is String) {
      final trimmed = rawIcon.trim();
      if (!trimmed.startsWith('data:image/') &&
          (trimmed.toLowerCase().endsWith('.png') ||
              trimmed.toLowerCase().endsWith('.webp'))) {
        final iconPath = normalizeExtAssetPath(trimmed, fieldLabel: '图标文件路径');
        final iconBytes = readFile(iconPath, kExtMaxIconBytes);
        if (iconBytes == null) {
          throw ExtException.parse('扩展归档包缺少图标文件：$iconPath');
        }
        iconOverride = ExtPackageIcon.fromBinaryImage(
          iconBytes,
          path: iconPath,
        );
      }
    } else if (rawIcon is Map && rawIcon['file'] != null) {
      final rawFile = rawIcon['file'];
      if (rawFile is! String || rawFile.trim().isEmpty) {
        throw const ExtException.parse('扩展图标 file 必须为非空相对路径');
      }
      if (rawIcon['dataUri'] != null ||
          rawIcon['image'] != null ||
          rawIcon['emoji'] != null ||
          rawIcon['name'] != null) {
        throw const ExtException.parse(
          '扩展图标对象须在 file/dataUri/image、emoji、name 中恰好指定一项',
        );
      }
      final iconPath = normalizeExtAssetPath(rawFile, fieldLabel: '图标文件路径');
      final iconBytes = readFile(iconPath, kExtMaxIconBytes);
      if (iconBytes == null) {
        throw ExtException.parse('扩展归档包缺少图标文件：$iconPath');
      }
      iconOverride = ExtPackageIcon.fromBinaryImage(
        iconBytes,
        path: iconPath,
        role: rawIcon['role']?.toString(),
      );
    }

    return _ParsedArchiveManifest(
      manifest: manifest,
      manifestRaw: manifestRaw,
      workerEntryPath: workerEntryPath,
      uiEntryPath: uiEntryPath,
      iconOverride: iconOverride,
    );
  }

  static ExtPackage _buildArchivePackage(
    _ParsedArchiveManifest parsed, {
    required List<ExtAssetEntry> assetEntries,
    required String sha256Fingerprint,
    required int packageByteLength,
    String? unpackedRootPath,
  }) {
    return ExtPackage.fromPayloadMap(
      parsed.manifest,
      keyId: 'local',
      rawEnvelopeJson: parsed.manifestRaw,
      sha256Fingerprint: sha256Fingerprint,
      format: ExtPackageFormat.archive,
      workerEntryPath: parsed.workerEntryPath,
      uiEntryPath: parsed.uiEntryPath,
      unpackedRootPath: unpackedRootPath,
      packageByteLength: packageByteLength,
      assetEntries: assetEntries,
      iconOverride: parsed.iconOverride,
    );
  }

  static ExtPackage _copyPackageWithArchiveMetadata(
    ExtPackage pkg, {
    required String sha256Fingerprint,
    required List<ExtAssetEntry> assetEntries,
    String? unpackedRootPath,
  }) {
    return ExtPackage(
      schemaVersion: pkg.schemaVersion,
      id: pkg.id,
      name: pkg.name,
      version: pkg.version,
      minHostApi: pkg.minHostApi,
      keyId: pkg.keyId,
      description: pkg.description,
      permissions: pkg.permissions,
      allowedHosts: pkg.allowedHosts,
      navSlot: pkg.navSlot,
      icon: pkg.icon,
      uiMode: pkg.uiMode,
      cardSlots: pkg.cardSlots,
      themeSpec: pkg.themeSpec,
      workerHtml: pkg.workerHtml,
      uiHtml: pkg.uiHtml,
      rawEnvelopeJson: pkg.rawEnvelopeJson,
      sha256Fingerprint: sha256Fingerprint,
      format: pkg.format,
      workerEntryPath: pkg.workerEntryPath,
      uiEntryPath: pkg.uiEntryPath,
      unpackedRootPath: unpackedRootPath ?? pkg.unpackedRootPath,
      packageByteLength: pkg.packageByteLength,
      assetEntries: assetEntries,
    );
  }

  static ExtPackage _parseArchiveContents({
    required Uint8List? Function(String path, int maxBytes) readFile,
    required List<ExtAssetEntry> assetEntries,
    required String sha256Fingerprint,
    required int packageByteLength,
    String? unpackedRootPath,
  }) {
    final parsed = _parseArchiveManifestAndEntries(readFile: readFile);
    return _buildArchivePackage(
      parsed,
      assetEntries: assetEntries,
      sha256Fingerprint: sha256Fingerprint,
      packageByteLength: packageByteLength,
      unpackedRootPath: unpackedRootPath,
    );
  }

  /// 仅供单元测试验证复用 64 KB 有界输出流的 `writeBackReference` 与 `subset` 边界。
  @visibleForTesting
  static void debugWithReusableOutputStream(
    RandomAccessFile raf, {
    required int maxBytes,
    required void Function(OutputStream stream) body,
  }) {
    final out = _ReusableBoundedFileOutputStream(
      Uint8List(_ReusableBoundedFileOutputStream.bufferSize),
    )..bind(raf, maxBytes: maxBytes);
    try {
      body(out);
      out.flush();
    } finally {
      out.abortAndCloseSync();
    }
  }
}

class _SingleDigestSink implements Sink<Digest> {
  _SingleDigestSink(this._onValue);

  final void Function(Digest digest) _onValue;

  @override
  void add(Digest data) => _onValue(data);

  @override
  void close() {}
}
