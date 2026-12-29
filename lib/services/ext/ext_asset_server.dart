import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../../data/ext/ext_asset_resolver.dart';
import '../../data/ext/ext_models.dart';
import 'ext_bridge.dart';

/// 扩展多文件归档包的静态资源服务层：
/// - Android / Windows：通过 [interceptPluginRequest] 供 `shouldInterceptRequest` 直接响应虚拟 HTTPS 源；
/// - iOS：按需懒启动仅绑定 `127.0.0.1` 的本地回环 HTTP 服务，并用会话随机 Token + 路径前缀 CSP 保证跨插件隔离。
class ExtAssetServer {
  ExtAssetServer({required this.packageLookup});

  final ExtPackage? Function(String pluginId) packageLookup;

  static const int _maxEntryHtmlCache = 32;
  static const int _maxSingleCachedAssetBytes = 256 * 1024;
  static const int _maxStaticAssetCacheBytes = 8 * 1024 * 1024;

  static final LinkedHashMap<String, Uint8List> _staticAssetCache =
      LinkedHashMap<String, Uint8List>();
  static int _staticAssetCacheBytes = 0;

  HttpServer? _server;
  String? _sessionToken;
  Future<void>? _starting;
  final LinkedHashMap<String, Uint8List> _entryHtmlCache =
      LinkedHashMap<String, Uint8List>();

  bool get isRunning => _server != null && _sessionToken != null;
  int? get port => _server?.port;
  String? get sessionToken => _sessionToken;

  static String _etagFor(ExtPackage package) {
    final fp = package.sha256Fingerprint;
    final short = fp.length >= 16 ? fp.substring(0, 16) : fp;
    return '"$short"';
  }

  /// 清空静态小文件内存热缓存（扩展升级、卸载或测试重置时调用）。
  static void clearStaticCache({String? rootPath}) {
    if (rootPath == null) {
      _staticAssetCache.clear();
      _staticAssetCacheBytes = 0;
      return;
    }
    final normPrefix = '${_normalizeCacheRoot(rootPath)}|';
    final keysToRemove = <String>[
      for (final key in _staticAssetCache.keys)
        if (key.startsWith(normPrefix)) key,
    ];
    for (final key in keysToRemove) {
      final removed = _staticAssetCache.remove(key);
      if (removed != null) {
        _staticAssetCacheBytes -= removed.length;
      }
    }
    if (_staticAssetCacheBytes < 0) _staticAssetCacheBytes = 0;
  }

  static String _normalizeCacheRoot(String rootPath) {
    var s = rootPath.replaceAll('\\', '/');
    while (s.length > 1 && s.endsWith('/')) {
      s = s.substring(0, s.length - 1);
    }
    return Platform.isWindows ? s.toLowerCase() : s;
  }

  static String _staticCacheKey(ExtPackage package, String normalizedPath) =>
      '${_normalizeCacheRoot(package.unpackedRootPath ?? '')}|${package.sha256Fingerprint}|$normalizedPath';

  static Uint8List? _getCachedAsset(String key) {
    final hit = _staticAssetCache.remove(key);
    if (hit != null) {
      _staticAssetCache[key] = hit;
    }
    return hit;
  }

  static void _putCachedAsset(String key, Uint8List bytes) {
    if (bytes.length > _maxSingleCachedAssetBytes) return;
    final prev = _staticAssetCache.remove(key);
    if (prev != null) {
      _staticAssetCacheBytes -= prev.length;
    }
    while (_staticAssetCache.isNotEmpty &&
        _staticAssetCacheBytes + bytes.length > _maxStaticAssetCacheBytes) {
      final oldestKey = _staticAssetCache.keys.first;
      final removed = _staticAssetCache.remove(oldestKey);
      if (removed != null) {
        _staticAssetCacheBytes -= removed.length;
      }
    }
    _staticAssetCache[key] = bytes;
    _staticAssetCacheBytes += bytes.length;
  }

  static void _evictCachedAsset(String key) {
    final removed = _staticAssetCache.remove(key);
    if (removed != null) {
      _staticAssetCacheBytes -= removed.length;
      if (_staticAssetCacheBytes < 0) _staticAssetCacheBytes = 0;
    }
  }

  /// 驱逐指定扩展的入口 HTML 与静态热缓存（扩展升级或卸载时调用）。
  void invalidate(String pluginId, {String? unpackedRootPath}) {
    final prefix = '$pluginId|';
    _entryHtmlCache.removeWhere((k, _) => k.startsWith(prefix));
    if (unpackedRootPath != null && unpackedRootPath.isNotEmpty) {
      clearStaticCache(rootPath: unpackedRootPath);
    }
  }

  /// 计算 Android / Windows 虚拟 HTTPS 源下插件入口路径。
  static String entryPathFor(ExtPackage package, ExtEndpointSource source) {
    final raw = source == ExtEndpointSource.worker
        ? package.workerEntryPath
        : package.uiEntryPath;
    if (raw != null && raw.trim().isNotEmpty) {
      return tryNormalizeExtAssetPath(raw) ?? raw.trim();
    }
    return source == ExtEndpointSource.worker ? 'worker.html' : 'ui.html';
  }

  /// Android / Windows 虚拟 HTTPS 源上的入口完整 URI。
  static WebUri virtualEntryUri(
    ExtPackage package,
    ExtEndpointSource source,
    WebUri origin,
  ) {
    if (!package.isArchive) return origin;
    final entry = entryPathFor(package, source);
    return WebUri('${origin.toString().replaceAll(RegExp(r'/$'), '')}/$entry');
  }

  static bool _isDocumentLikeMime(String mime) =>
      mime.startsWith('text/html') || mime.startsWith('image/svg+xml');

  /// Android / Windows `shouldInterceptRequest` 通用拦截处理。
  ///
  /// - 放行 `blob:` / `data:` / `about:` 交由内核原生处理；
  /// - 仅响应当前插件虚拟 HTTPS 源（标准 443 端口）的入口 HTML 与解压目录内的静态文件；
  /// - 入口判定前统一规范化路径，杜绝 `./ui.html` 或 `%5C` 绕过 CSP/SDK 注入；
  /// - 任何外域请求一律返回 `403 Forbidden`。
  static Future<WebResourceResponse?> interceptPluginRequest({
    required ExtPackage package,
    required ExtEndpointSource source,
    required WebUri origin,
    required Uint8List sandboxedEntryBytes,
    required WebUri requestUrl,
    required String csp,
  }) async {
    final scheme = requestUrl.scheme.toLowerCase();
    if (scheme == 'blob' || scheme == 'data' || scheme == 'about') {
      return null;
    }
    final port = requestUrl.port;
    final validPort = port <= 0 || port == 443;
    if (scheme != 'https' ||
        !validPort ||
        requestUrl.host.toLowerCase() != origin.host.toLowerCase()) {
      return _forbiddenResponse();
    }

    final decodedPath = _decodeRawUrlPath(requestUrl.path);
    final normalizedPath = tryNormalizeExtAssetPath(
      decodedPath,
      allowEmpty: true,
    );
    if (normalizedPath == null) {
      return _notFoundResponse();
    }

    final entryPath = package.isArchive ? entryPathFor(package, source) : '';
    final isEntryDoc =
        normalizedPath.isEmpty ||
        (package.isArchive && normalizedPath == entryPath);

    if (isEntryDoc) {
      // 不设置 contentEncoding，避免 Windows WebView2 将其误写为 Content-Encoding 响应头。
      return WebResourceResponse(
        contentType: 'text/html; charset=utf-8',
        statusCode: 200,
        reasonPhrase: 'OK',
        headers: <String, String>{
          'Content-Security-Policy': csp,
          'X-Content-Type-Options': 'nosniff',
          'Cache-Control': 'no-store',
        },
        data: sandboxedEntryBytes,
      );
    }

    if (!package.isArchive) {
      return _forbiddenResponse();
    }

    final mime = ExtAssetResolver.mimeTypeForPath(normalizedPath);
    final cacheKey = _staticCacheKey(package, normalizedPath);
    Uint8List? bytes = _getCachedAsset(cacheKey);
    if (bytes == null) {
      final file = ExtAssetResolver.resolvePackageFile(package, normalizedPath);
      if (file == null) {
        return _notFoundResponse();
      }
      try {
        bytes = await file.readAsBytes();
      } on FileSystemException {
        ExtAssetResolver.evictFile(package, normalizedPath);
        _evictCachedAsset(cacheKey);
        return _notFoundResponse();
      }
      _putCachedAsset(cacheKey, bytes);
    }

    final headers = <String, String>{
      'X-Content-Type-Options': 'nosniff',
      'Cache-Control': 'private, max-age=3600',
      'ETag': _etagFor(package),
      if (_isDocumentLikeMime(mime)) 'Content-Security-Policy': csp,
    };
    return WebResourceResponse(
      contentType: mime,
      statusCode: 200,
      reasonPhrase: 'OK',
      headers: headers,
      data: bytes,
    );
  }

  /// 懒启动本地回环 HTTP 服务（主要供 iOS WKWebView 提供标准 HTTP 语义）。
  Future<void> ensureStarted() {
    if (isRunning) return Future<void>.value();
    return _starting ??= _startInternal().whenComplete(() {
      _starting = null;
    });
  }

  Future<void> _startInternal() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final rng = math.Random.secure();
    final token = List<String>.generate(
      16,
      (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    _server = server;
    _sessionToken = token;
    unawaited(_serveLoop(server));
  }

  /// 停止回环服务并释放端口。
  Future<void> stop() async {
    final server = _server;
    _server = null;
    _sessionToken = null;
    _starting = null;
    _entryHtmlCache.clear();
    if (server != null) {
      await server.close(force: true);
    }
  }

  /// 返回指定插件及端点的回环路径前缀（以 `/` 结尾），用于导航与 CSP 跨插件隔离。
  String prefixUrlFor(ExtPackage package, ExtEndpointSource source) {
    final currentPort = _server?.port;
    final token = _sessionToken;
    if (currentPort == null || token == null) {
      throw StateError('ExtAssetServer 尚未启动');
    }
    return Uri(
      scheme: 'http',
      host: InternetAddress.loopbackIPv4.address,
      port: currentPort,
      path: '/$token/${package.id}/${source.name}/',
    ).toString();
  }

  /// 返回指定插件及端点的回环入口完整 URI。
  WebUri loopbackEntryUri(ExtPackage package, ExtEndpointSource source) {
    final prefix = prefixUrlFor(package, source);
    final entry = entryPathFor(package, source);
    return WebUri('$prefix$entry');
  }

  Future<void> _serveLoop(HttpServer server) async {
    await for (final request in server) {
      unawaited(_handleHttpRequest(request));
    }
  }

  Future<void> _handleHttpRequest(HttpRequest request) async {
    final response = request.response;
    try {
      if (request.method != 'GET' && request.method != 'HEAD') {
        response.statusCode = HttpStatus.methodNotAllowed;
        await response.close();
        return;
      }

      // 防 DNS Rebinding：校验 Host 头必须指向本回环地址与端口。
      final expectedPort = _server?.port;
      final hostHeader = request.headers.value(HttpHeaders.hostHeader)?.trim();
      if (expectedPort != null &&
          hostHeader != null &&
          hostHeader.isNotEmpty &&
          hostHeader != '127.0.0.1:$expectedPort' &&
          hostHeader != '127.0.0.1') {
        response.statusCode = HttpStatus.forbidden;
        await response.close();
        return;
      }

      final token = _sessionToken;
      // `pathSegments` 已由 Dart Uri 完成一次解码，禁止再次调用 Uri.decodeComponent。
      final segments = request.uri.pathSegments;
      if (token == null || segments.length < 4 || segments[0] != token) {
        response.statusCode = HttpStatus.forbidden;
        await response.close();
        return;
      }

      final pluginId = segments[1];
      final endpointName = segments[2];
      final ExtEndpointSource source;
      if (endpointName == ExtEndpointSource.worker.name) {
        source = ExtEndpointSource.worker;
      } else if (endpointName == ExtEndpointSource.ui.name) {
        source = ExtEndpointSource.ui;
      } else {
        response.statusCode = HttpStatus.forbidden;
        await response.close();
        return;
      }

      final package = packageLookup(pluginId);
      if (package == null || !package.isArchive) {
        response.statusCode = HttpStatus.notFound;
        await response.close();
        return;
      }

      final relRaw = segments.sublist(3).join('/');
      final normalizedPath = tryNormalizeExtAssetPath(
        relRaw,
        allowEmpty: true,
      );
      if (normalizedPath == null) {
        response.statusCode = HttpStatus.notFound;
        await response.close();
        return;
      }

      final entryPath = entryPathFor(package, source);
      final selfPrefix = prefixUrlFor(package, source);
      final csp = ExtBridge.buildArchiveCsp(selfSource: selfPrefix);
      response.headers.set('X-Content-Type-Options', 'nosniff');

      if (normalizedPath.isEmpty || normalizedPath == entryPath) {
        final rawHtml = source == ExtEndpointSource.worker
            ? package.workerHtml
            : package.uiHtml;
        if (rawHtml == null || rawHtml.trim().isEmpty) {
          response.statusCode = HttpStatus.notFound;
          await response.close();
          return;
        }
        final cacheKey =
            '${package.id}|${package.sha256Fingerprint}|${source.name}|$selfPrefix';
        var bytes = _entryHtmlCache.remove(cacheKey);
        if (bytes != null) {
          _entryHtmlCache[cacheKey] = bytes;
        } else {
          final sdkScript = ExtBridge.buildSdkScript(package, source);
          final html = ExtBridge.buildSandboxedHtml(
            rawHtml,
            sdkScript: sdkScript,
            csp: csp,
          );
          bytes = Uint8List.fromList(utf8.encode(html));
          if (_entryHtmlCache.length >= _maxEntryHtmlCache) {
            _entryHtmlCache.remove(_entryHtmlCache.keys.first);
          }
          _entryHtmlCache[cacheKey] = bytes;
        }
        response.statusCode = HttpStatus.ok;
        response.headers.set('Cache-Control', 'no-store');
        response.headers.set('Content-Type', 'text/html; charset=utf-8');
        response.headers.set('Content-Security-Policy', csp);
        response.headers.set('Content-Length', bytes.length.toString());
        if (request.method == 'GET') {
          response.add(bytes);
        }
        await response.close();
        return;
      }

      final file = ExtAssetResolver.resolvePackageFile(package, normalizedPath);
      if (file == null) {
        response.statusCode = HttpStatus.notFound;
        await response.close();
        return;
      }

      final etag = _etagFor(package);
      final ifNoneMatch = request.headers.value(HttpHeaders.ifNoneMatchHeader);
      if (ifNoneMatch != null && _etagMatches(ifNoneMatch, etag)) {
        response.statusCode = HttpStatus.notModified;
        response.headers.set('ETag', etag);
        response.headers.set('Cache-Control', 'private, max-age=3600');
        await response.close();
        return;
      }

      final FileStat stat;
      try {
        stat = await file.stat();
        if (stat.type != FileSystemEntityType.file) {
          ExtAssetResolver.evictFile(package, normalizedPath);
          response.statusCode = HttpStatus.notFound;
          await response.close();
          return;
        }
      } on FileSystemException {
        ExtAssetResolver.evictFile(package, normalizedPath);
        response.statusCode = HttpStatus.notFound;
        await response.close();
        return;
      }

      final totalLen = stat.size;
      final mime = ExtAssetResolver.mimeTypeForPath(normalizedPath);
      response.headers.set('Content-Type', mime);
      response.headers.set('Accept-Ranges', 'bytes');
      response.headers.set('ETag', etag);
      response.headers.set('Cache-Control', 'private, max-age=3600');
      if (_isDocumentLikeMime(mime)) {
        response.headers.set('Content-Security-Policy', csp);
      }

      final rangeHeader = request.headers.value(HttpHeaders.rangeHeader);
      if (rangeHeader != null && totalLen > 0) {
        final rangeResult = _parseByteRange(rangeHeader, totalLen);
        if (rangeResult.invalid) {
          response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
          response.headers.set('Content-Range', 'bytes */$totalLen');
          await response.close();
          return;
        }
        if (rangeResult.range != null) {
          final (start, end) = rangeResult.range!;
          final chunkLen = end - start + 1;
          response.statusCode = HttpStatus.partialContent;
          response.headers.set('Content-Range', 'bytes $start-$end/$totalLen');
          response.headers.set('Content-Length', chunkLen.toString());
          if (request.method == 'GET') {
            try {
              await response.addStream(file.openRead(start, end + 1));
            } on FileSystemException {
              ExtAssetResolver.evictFile(package, normalizedPath);
            }
          }
          await response.close();
          return;
        }
        // 多段 Range 按 RFC 9110 回退 200 OK 返回完整内容。
      }

      if (request.method == 'GET') {
        final cacheKey = _staticCacheKey(package, normalizedPath);
        final cached = _getCachedAsset(cacheKey);
        if (cached != null && cached.length == totalLen) {
          response.statusCode = HttpStatus.ok;
          response.headers.set('Content-Length', totalLen.toString());
          response.add(cached);
        } else if (totalLen <= _maxSingleCachedAssetBytes) {
          final Uint8List data;
          try {
            data = await file.readAsBytes();
          } on FileSystemException {
            ExtAssetResolver.evictFile(package, normalizedPath);
            _evictCachedAsset(cacheKey);
            response.statusCode = HttpStatus.notFound;
            await response.close();
            return;
          }
          if (data.length == totalLen) {
            _putCachedAsset(cacheKey, data);
          }
          response.statusCode = HttpStatus.ok;
          response.headers.set('Content-Length', data.length.toString());
          response.add(data);
        } else {
          response.statusCode = HttpStatus.ok;
          response.headers.set('Content-Length', totalLen.toString());
          try {
            await response.addStream(file.openRead());
          } on FileSystemException {
            ExtAssetResolver.evictFile(package, normalizedPath);
          }
        }
      } else {
        response.statusCode = HttpStatus.ok;
        response.headers.set('Content-Length', totalLen.toString());
      }
      await response.close();
    } catch (_) {
      try {
        response.statusCode = HttpStatus.internalServerError;
        await response.close();
      } catch (_) {}
    }
  }

  static final RegExp _asciiDigitsPattern = RegExp(r'^[0-9]+$');

  /// 按 RFC 9110 弱比较匹配 `If-None-Match`（支持 `*`、逗号分隔列表及 `W/` 前缀）。
  static bool _etagMatches(String header, String currentEtag) {
    final trimmed = header.trim();
    if (trimmed == '*') return true;
    for (final rawPart in trimmed.split(',')) {
      var candidate = rawPart.trim();
      if (candidate.startsWith('W/')) {
        candidate = candidate.substring(2).trim();
      }
      if (candidate == currentEtag) return true;
    }
    return false;
  }

  static ({(int, int)? range, bool invalid}) _parseByteRange(
    String header,
    int totalLength,
  ) {
    final trimmed = header.trim().toLowerCase();
    if (!trimmed.startsWith('bytes=')) {
      return (range: null, invalid: false);
    }
    final rawSpec = trimmed.substring('bytes='.length).trim();
    // 多段 Range（含逗号）回退 200 全文，避免静默截断为首段。
    if (rawSpec.contains(',')) {
      return (range: null, invalid: false);
    }
    final dash = rawSpec.indexOf('-');
    if (dash < 0) return (range: null, invalid: true);
    final startStr = rawSpec.substring(0, dash).trim();
    final endStr = rawSpec.substring(dash + 1).trim();

    if (startStr.isEmpty) {
      if (!_asciiDigitsPattern.hasMatch(endStr)) {
        return (range: null, invalid: true);
      }
      final suffix = BigInt.tryParse(endStr);
      if (suffix == null || suffix <= BigInt.zero) {
        return (range: null, invalid: true);
      }
      final totalBig = BigInt.from(totalLength);
      final clampedSuffix = suffix >= totalBig ? totalLength : suffix.toInt();
      final start = (totalLength - clampedSuffix).clamp(0, totalLength - 1);
      return (range: (start, totalLength - 1), invalid: false);
    }

    if (!_asciiDigitsPattern.hasMatch(startStr)) {
      return (range: null, invalid: true);
    }
    final startBig = BigInt.tryParse(startStr);
    if (startBig == null ||
        startBig < BigInt.zero ||
        startBig >= BigInt.from(totalLength)) {
      return (range: null, invalid: true);
    }
    final start = startBig.toInt();
    if (endStr.isEmpty) {
      return (range: (start, totalLength - 1), invalid: false);
    }
    if (!_asciiDigitsPattern.hasMatch(endStr)) {
      return (range: null, invalid: true);
    }
    final endBig = BigInt.tryParse(endStr);
    if (endBig == null || endBig < startBig) {
      return (range: null, invalid: true);
    }
    final lastBig = BigInt.from(totalLength - 1);
    final end = endBig >= lastBig ? totalLength - 1 : endBig.toInt();
    return (range: (start, end), invalid: false);
  }

  static String _decodeRawUrlPath(String rawPath) {
    var s = rawPath;
    try {
      s = Uri.decodeComponent(s);
    } catch (_) {}
    while (s.startsWith('/')) {
      s = s.substring(1);
    }
    return s;
  }

  static WebResourceResponse _forbiddenResponse() => WebResourceResponse(
    contentType: 'text/plain',
    statusCode: 403,
    reasonPhrase: 'Forbidden',
    data: Uint8List(0),
  );

  static WebResourceResponse _notFoundResponse() => WebResourceResponse(
    contentType: 'text/plain',
    statusCode: 404,
    reasonPhrase: 'Not Found',
    data: Uint8List(0),
  );
}
