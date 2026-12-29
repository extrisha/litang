import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';

import 'ext_asset_resolver.dart';
import 'ext_models.dart';

/// 已通过安全校验的 ZIP 多文件扩展包解析结果（包含包元数据及待落盘文件映射）。
class ExtVerifiedArchive {
  const ExtVerifiedArchive({required this.package, required this.files});

  final ExtPackage package;
  final Map<String, Uint8List> files;
}

/// 带实时总字节预算守卫的流式文件输出流，防范伪造头部大小的 Zip Bomb。
class _BoundedOutputStream extends OutputStream {
  _BoundedOutputStream(this._inner, {required this.maxBytes})
    : super(byteOrder: _inner.byteOrder);

  final OutputFileStream _inner;
  final int maxBytes;
  int _written = 0;

  @override
  int get length => _written;

  void _consume(int count) {
    _written += count;
    if (_written > maxBytes) {
      throw const ExtException.parse('扩展归档包解压总体积超出 128 MB 上限');
    }
  }

  @override
  void clear() => _inner.clear();

  @override
  void flush() => _inner.flush();

  @override
  void closeSync() => _inner.closeSync();

  @override
  Future<void> close() => _inner.close();

  @override
  void writeByte(int value) {
    _consume(1);
    _inner.writeByte(value);
  }

  @override
  void writeBytes(List<int> bytes, {int? length}) {
    final len = length ?? bytes.length;
    if (len <= 0) return;
    _consume(len);
    _inner.writeBytes(bytes, length: len);
  }

  @override
  Uint8List subset(int start, [int? end]) => _inner.subset(start, end);

  @override
  void writeStream(InputStream stream) {
    while (!stream.isEOS) {
      final chunk = stream.readBytes(256 * 1024);
      final data = chunk.toUint8List();
      if (data.isEmpty) break;
      _consume(data.length);
      _inner.writeBytes(data);
    }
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
    if (_builder.length + add > maxBytes) {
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
    return Uint8List.sublistView(all, start, end);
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
    try {
      header = raf.readSync(4);
    } finally {
      raf.closeSync();
    }
    if (!isZipBytes(header)) {
      if (len > kExtMaxPackageBytes) {
        throw const ExtException.parse('扩展包体积超出 2 MB 上限');
      }
      return _verifyJsonBytes(file.readAsBytesSync());
    }
    if (len > kExtMaxArchiveBytes) {
      throw const ExtException.parse('多文件扩展包体积超出 64 MB 上限');
    }

    final fingerprint = precomputedSha256 ?? _hashFileSync(file);
    final input = InputFileStream(filePath);
    try {
      final archive = _decodeZipStream(input);
      return _inspectArchiveEntries(
        archive,
        sha256Fingerprint: fingerprint,
        packageByteLength: len,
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
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes);
    } catch (e) {
      throw ExtException.parse('扩展归档包 ZIP 结构损坏', e);
    }
    return _inspectArchiveEntries(
      archive,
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

    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes);
    } catch (e) {
      throw ExtException.parse('扩展归档包 ZIP 结构损坏', e);
    }

    final validatedEntries = _validateCentralDirectory(archive);
    final files = <String, Uint8List>{};
    var totalUnpackedBytes = 0;

    for (final item in validatedEntries) {
      final remaining = kExtMaxArchiveUnpackedBytes - totalUnpackedBytes;
      final content = _readArchiveEntryBounded(
        item.entry,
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
  /// - 实时统计实际解压字节数，防范伪造头部长度的 Zip Bomb；
  /// - 缓存已创建父目录，避免对同一子目录重复 `existsSync`/`createSync`。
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

    final fingerprint = precomputedSha256 ?? _hashFileSync(sourceFile);
    final input = InputFileStream(sourceFilePath);
    try {
      final archive = _decodeZipStream(input);
      final validatedEntries = _validateCentralDirectory(archive);

      final rootDir = Directory(targetDirPath)..createSync(recursive: true);
      final createdDirs = <String>{rootDir.path};
      final sep = Platform.pathSeparator;
      final assets = <ExtAssetEntry>[];
      var totalUnpackedBytes = 0;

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
        final rawOut = OutputFileStream(outPath);
        final boundedOut = _BoundedOutputStream(rawOut, maxBytes: remaining);
        try {
          item.entry.writeContent(boundedOut, freeMemory: true);
        } on ExtException {
          rethrow;
        } catch (e) {
          throw ExtException.parse('解压扩展归档文件失败：${item.path}', e);
        } finally {
          boundedOut.closeSync();
        }

        final actualSize = boundedOut.length;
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
      final canonicalRoot = rootDir.resolveSymbolicLinksSync();
      return _parseArchiveContents(
        readFile: (path, maxBytes) => _readUnpackedFileSync(
          rootDir.path,
          canonicalRoot,
          path,
          maxBytes: maxBytes,
        ),
        assetEntries: List<ExtAssetEntry>.unmodifiable(assets),
        sha256Fingerprint: fingerprint,
        packageByteLength: packageByteLength,
        unpackedRootPath: rootDir.path,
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

  static Archive _decodeZipStream(InputFileStream input) {
    try {
      return ZipDecoder().decodeStream(input);
    } catch (e) {
      throw ExtException.parse('扩展归档包 ZIP 结构损坏', e);
    }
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
          count == buffer.length ? buffer : Uint8List.sublistView(buffer, 0, count),
        );
      }
      sink.close();
      return result!.toString();
    } finally {
      raf.closeSync();
    }
  }

  static List<({String path, ArchiveFile entry})> _validateCentralDirectory(
    Archive archive,
  ) {
    final validated = <({String path, ArchiveFile entry})>[];
    final seenLowerPaths = <String>{};
    var fileCount = 0;
    var declaredTotalBytes = 0;

    for (final entry in archive.files) {
      if (entry.isSymbolicLink || (entry.mode & 0xF000) == 0xA000) {
        throw ExtException.parse('扩展归档包不允许包含符号链接：${entry.name}');
      }
      if (entry.isDirectory) {
        final rawDir = entry.name.replaceAll('\\', '/');
        final trimmedDir = rawDir.endsWith('/')
            ? rawDir.substring(0, rawDir.length - 1)
            : rawDir;
        if (trimmedDir.isNotEmpty) {
          normalizeExtAssetPath(trimmedDir, fieldLabel: '归档目录路径');
        }
        continue;
      }

      fileCount++;
      if (fileCount > kExtMaxArchiveFiles) {
        throw const ExtException.parse('扩展归档包文件数量超出 $kExtMaxArchiveFiles 个上限');
      }

      final normalized = normalizeExtAssetPath(
        entry.name,
        fieldLabel: '归档文件路径',
      );
      final lowerKey = normalized.toLowerCase();
      if (!seenLowerPaths.add(lowerKey)) {
        throw ExtException.parse('扩展归档包存在重复或大小写冲突的文件路径：$normalized');
      }

      if (entry.size < 0 ||
          entry.size > kExtMaxArchiveUnpackedBytes ||
          declaredTotalBytes + entry.size > kExtMaxArchiveUnpackedBytes) {
        throw const ExtException.parse('扩展归档包解压总体积超出 128 MB 上限');
      }
      declaredTotalBytes += entry.size;
      validated.add((path: normalized, entry: entry));
    }

    return validated;
  }

  static Uint8List _readArchiveEntryBounded(
    ArchiveFile entry, {
    required String path,
    required int maxBytes,
    required String overflowMessage,
  }) {
    final out = _BoundedMemoryOutputStream(
      maxBytes: maxBytes,
      overflowMessage: overflowMessage,
    );
    try {
      entry.writeContent(out, freeMemory: true);
    } on ExtException {
      rethrow;
    } catch (e) {
      throw ExtException.parse('读取扩展归档文件失败：$path', e);
    }
    return out.takeBytes();
  }

  static ExtPackage _inspectArchiveEntries(
    Archive archive, {
    required String sha256Fingerprint,
    required int packageByteLength,
  }) {
    final validated = _validateCentralDirectory(archive);
    final byPath = <String, ArchiveFile>{
      for (final item in validated) item.path: item.entry,
    };
    final assets = <ExtAssetEntry>[
      for (final item in validated)
        ExtAssetEntry(
          path: item.path,
          size: item.entry.size,
          mimeType: ExtAssetResolver.mimeTypeForPath(item.path),
        ),
    ]..sort((a, b) => a.path.compareTo(b.path));

    return _parseArchiveContents(
      readFile: (path, maxBytes) {
        final entry = byPath[path];
        if (entry == null) return null;
        if (entry.size > maxBytes) {
          throw ExtException.parse('扩展文件体积超出上限：$path');
        }
        return _readArchiveEntryBounded(
          entry,
          path: path,
          maxBytes: maxBytes,
          overflowMessage: '扩展文件体积超出上限：$path',
        );
      },
      assetEntries: List<ExtAssetEntry>.unmodifiable(assets),
      sha256Fingerprint: sha256Fingerprint,
      packageByteLength: packageByteLength,
    );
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

  static ExtPackage _parseArchiveContents({
    required Uint8List? Function(String path, int maxBytes) readFile,
    required List<ExtAssetEntry> assetEntries,
    required String sha256Fingerprint,
    required int packageByteLength,
    String? unpackedRootPath,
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

    return ExtPackage.fromPayloadMap(
      manifest,
      keyId: 'local',
      rawEnvelopeJson: manifestRaw,
      sha256Fingerprint: sha256Fingerprint,
      format: ExtPackageFormat.archive,
      workerEntryPath: workerEntryPath,
      uiEntryPath: uiEntryPath,
      unpackedRootPath: unpackedRootPath,
      packageByteLength: packageByteLength,
      assetEntries: assetEntries,
      iconOverride: iconOverride,
    );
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
