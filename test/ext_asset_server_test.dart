import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/ext/ext_asset_resolver.dart';
import 'package:project_usst/data/ext/ext_models.dart';
import 'package:project_usst/services/ext/ext_asset_server.dart';
import 'package:project_usst/services/ext/ext_bridge.dart';
import 'package:project_usst/services/ext/ext_host.dart';

void main() {
  late Directory tempDir;
  late ExtPackage archivePkg;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('ext_asset_server_test_');
    File(
      '${tempDir.path}${Platform.pathSeparator}ui.html',
    ).writeAsStringSync('<html><head></head><body><h1>B40</h1></body></html>');
    final vendorDir = Directory(
      '${tempDir.path}${Platform.pathSeparator}vendor',
    )..createSync(recursive: true);
    File('${vendorDir.path}${Platform.pathSeparator}chart.mjs')
        .writeAsStringSync('export const version = 1;');
    File(
      '${vendorDir.path}${Platform.pathSeparator}engine.wasm',
    ).writeAsBytesSync(<int>[0x00, 0x61, 0x73, 0x6D, 0x01, 0x00, 0x00, 0x00]);
    File('${tempDir.path}${Platform.pathSeparator}.litang_sha256')
        .writeAsStringSync('secret-marker');

    archivePkg = ExtPackage(
      schemaVersion: kExtSchemaVersion,
      id: 'com.litang.ext.servertest',
      name: '资源服务测试',
      version: '1.0.0',
      minHostApi: 9,
      description: '',
      permissions: const <ExtPermission>{},
      workerHtml: null,
      uiHtml: '<html><head></head><body><h1>B40</h1></body></html>',
      rawEnvelopeJson: '{}',
      sha256Fingerprint: '1' * 64,
      format: ExtPackageFormat.archive,
      uiEntryPath: 'ui.html',
      unpackedRootPath: tempDir.path,
      assetEntries: ExtAssetResolver.scanUnpackedAssets(tempDir),
    );
  });

  tearDown(() {
    ExtAssetServer.clearStaticCache(rootPath: tempDir.path);
    ExtAssetResolver.clearCache(rootPath: tempDir.path);
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  test('Android/Windows shouldInterceptRequest 响应入口、静态资源并阻断越界与外域', () async {
    final origin = ExtHost.pluginOrigin(archivePkg.id);
    final csp = ExtBridge.buildArchiveCsp();
    final entryBytes = Uint8List.fromList(
      utf8.encode(ExtBridge.buildSandboxedHtml(archivePkg.uiHtml!, csp: csp)),
    );

    // 1. 放行 blob/data/about
    for (final url in const <String>[
      'blob:https://com.litang.ext.servertest.plugin.litang.invalid/123',
      'data:image/png;base64,AA==',
      'about:blank',
    ]) {
      final pass = await ExtAssetServer.interceptPluginRequest(
        package: archivePkg,
        source: ExtEndpointSource.ui,
        origin: origin,
        sandboxedEntryBytes: entryBytes,
        requestUrl: WebUri(url),
        csp: csp,
      );
      expect(pass, isNull, reason: '应放行 $url');
    }

    // 2. 入口 HTML 返回 200 + CSP 头
    final entryResp = await ExtAssetServer.interceptPluginRequest(
      package: archivePkg,
      source: ExtEndpointSource.ui,
      origin: origin,
      sandboxedEntryBytes: entryBytes,
      requestUrl: ExtAssetServer.virtualEntryUri(
        archivePkg,
        ExtEndpointSource.ui,
        origin,
      ),
      csp: csp,
    );
    expect(entryResp?.statusCode, 200);
    expect(entryResp?.contentType, 'text/html; charset=utf-8');
    expect(entryResp?.headers?['Content-Security-Policy'], csp);
    expect(utf8.decode(entryResp!.data!), contains('wasm-unsafe-eval'));

    // 3. 静态 JS / WASM 返回正确 MIME
    final jsResp = await ExtAssetServer.interceptPluginRequest(
      package: archivePkg,
      source: ExtEndpointSource.ui,
      origin: origin,
      sandboxedEntryBytes: entryBytes,
      requestUrl: WebUri('${origin}vendor/chart.mjs'),
      csp: csp,
    );
    expect(jsResp?.statusCode, 200);
    expect(jsResp?.contentType, 'application/javascript; charset=utf-8');
    expect(utf8.decode(jsResp!.data!), 'export const version = 1;');

    final wasmResp = await ExtAssetServer.interceptPluginRequest(
      package: archivePkg,
      source: ExtEndpointSource.ui,
      origin: origin,
      sandboxedEntryBytes: entryBytes,
      requestUrl: WebUri('${origin}vendor/engine.wasm'),
      csp: csp,
    );
    expect(wasmResp?.statusCode, 200);
    expect(wasmResp?.contentType, 'application/wasm');
    expect(wasmResp?.data, <int>[
      0x00,
      0x61,
      0x73,
      0x6D,
      0x01,
      0x00,
      0x00,
      0x00,
    ]);

    // 4. 拒绝读取内部标记文件与路径穿越
    final markerResp = await ExtAssetServer.interceptPluginRequest(
      package: archivePkg,
      source: ExtEndpointSource.ui,
      origin: origin,
      sandboxedEntryBytes: entryBytes,
      requestUrl: WebUri('$origin.litang_sha256'),
      csp: csp,
    );
    expect(markerResp?.statusCode, 404);

    // 5. 拒绝外域请求
    final extResp = await ExtAssetServer.interceptPluginRequest(
      package: archivePkg,
      source: ExtEndpointSource.ui,
      origin: origin,
      sandboxedEntryBytes: entryBytes,
      requestUrl: WebUri('https://cdn.example.com/lib.js'),
      csp: csp,
    );
    expect(extResp?.statusCode, 403);
  });

  test('iOS 回环 HttpServer 支持令牌鉴权、路径前缀 CSP 隔离与 Range 分片响应', () async {
    final server = ExtAssetServer(
      packageLookup: (id) => id == archivePkg.id ? archivePkg : null,
    );
    await server.ensureStarted();
    addTearDown(server.stop);

    final client = HttpClient();
    addTearDown(() => client.close(force: true));

    // 1. 合法入口请求：返回 200 与精确前缀隔离 CSP
    final entryUri = Uri.parse(
      server.loopbackEntryUri(archivePkg, ExtEndpointSource.ui).toString(),
    );
    final req1 = await client.getUrl(entryUri);
    final res1 = await req1.close();
    final body1 = await utf8.decodeStream(res1);
    expect(res1.statusCode, 200);
    final expectedPrefix = server.prefixUrlFor(
      archivePkg,
      ExtEndpointSource.ui,
    );
    expect(
      res1.headers.value('content-security-policy'),
      contains('script-src $expectedPrefix'),
    );
    expect(body1, contains('window.LitangBridge'));

    // 2. 静态资源 + Range 分片请求
    final wasmUri = Uri.parse('${expectedPrefix}vendor/engine.wasm');
    final req2 = await client.getUrl(wasmUri);
    req2.headers.set(HttpHeaders.rangeHeader, 'bytes=0-3');
    final res2 = await req2.close();
    final slice = await res2.fold<List<int>>(
      <int>[],
      (acc, chunk) => acc..addAll(chunk),
    );
    expect(res2.statusCode, 206);
    expect(res2.headers.value('content-range'), 'bytes 0-3/8');
    expect(res2.headers.value('content-type'), 'application/wasm');
    expect(slice, <int>[0x00, 0x61, 0x73, 0x6D]);

    // 3. 错误 Token 返回 403
    final badTokenUri = Uri.parse(
      'http://127.0.0.1:${server.port}/wrong-token/${archivePkg.id}/ui/ui.html',
    );
    final res3 = await (await client.getUrl(badTokenUri)).close();
    await res3.drain<void>();
    expect(res3.statusCode, 403);

    // 4. POST 方法返回 405
    final res4 = await (await client.postUrl(entryUri)).close();
    await res4.drain<void>();
    expect(res4.statusCode, 405);

    // 5. If-None-Match 弱 ETag 与逗号列表返回 304
    final etag = res2.headers.value(HttpHeaders.etagHeader);
    expect(etag, isNotNull);
    final req5 = await client.getUrl(wasmUri);
    req5.headers.set(HttpHeaders.ifNoneMatchHeader, '"other", W/$etag');
    final res5 = await req5.close();
    await res5.drain<void>();
    expect(res5.statusCode, 304);

    // 6. 超大 end Range 钳位返回 206，多段 Range 按 RFC 9110 回退 200 全文
    final req6 = await client.getUrl(wasmUri);
    req6.headers.set(HttpHeaders.rangeHeader, 'bytes=2-999999999999999999999');
    final res6 = await req6.close();
    final slice6 = await res6.fold<List<int>>(<int>[], (a, b) => a..addAll(b));
    expect(res6.statusCode, 206);
    expect(res6.headers.value('content-range'), 'bytes 2-7/8');
    expect(slice6.length, 6);

    final req7 = await client.getUrl(wasmUri);
    req7.headers.set(HttpHeaders.rangeHeader, 'bytes=0-1, 4-5');
    final res7 = await req7.close();
    final slice7 = await res7.fold<List<int>>(<int>[], (a, b) => a..addAll(b));
    expect(res7.statusCode, 200);
    expect(slice7.length, 8);
  });

  test('防范 ./ui.html 绕过入口 CSP、非入口 HTML/SVG 强制 CSP 头与非标准端口阻断', () async {
    File('${tempDir.path}${Platform.pathSeparator}extra.html')
        .writeAsStringSync('<html><body>extra</body></html>');
    File('${tempDir.path}${Platform.pathSeparator}icon.svg')
        .writeAsStringSync('<svg xmlns="http://www.w3.org/2000/svg"></svg>');
    final refreshed = archivePkg.copyWithUnpacked(
      assetEntries: ExtAssetResolver.scanUnpackedAssets(tempDir),
    );
    final origin = ExtHost.pluginOrigin(refreshed.id);
    final csp = ExtBridge.buildArchiveCsp();
    final entryBytes = Uint8List.fromList(
      utf8.encode(ExtBridge.buildSandboxedHtml(refreshed.uiHtml!, csp: csp)),
    );

    // ./ui.html 不得绕过入口 CSP/SDK 注入
    final dotEntry = await ExtAssetServer.interceptPluginRequest(
      package: refreshed,
      source: ExtEndpointSource.ui,
      origin: origin,
      sandboxedEntryBytes: entryBytes,
      requestUrl: WebUri('$origin./ui.html'),
      csp: csp,
    );
    expect(dotEntry?.statusCode, 200);
    expect(dotEntry?.headers?['Content-Security-Policy'], csp);
    expect(utf8.decode(dotEntry!.data!), contains('Content-Security-Policy'));

    // 非入口 HTML 与 SVG 必须携带 CSP 头
    for (final name in const <String>['extra.html', 'icon.svg']) {
      final resp = await ExtAssetServer.interceptPluginRequest(
        package: refreshed,
        source: ExtEndpointSource.ui,
        origin: origin,
        sandboxedEntryBytes: entryBytes,
        requestUrl: WebUri('$origin$name'),
        csp: csp,
      );
      expect(resp?.statusCode, 200);
      expect(resp?.headers?['Content-Security-Policy'], csp);
    }

    // 非标准端口返回 403
    final weirdPort = await ExtAssetServer.interceptPluginRequest(
      package: refreshed,
      source: ExtEndpointSource.ui,
      origin: origin,
      sandboxedEntryBytes: entryBytes,
      requestUrl: WebUri('https://${origin.host}:8443/ui.html'),
      csp: csp,
    );
    expect(weirdPort?.statusCode, 403);
  });

  test('回环服务热缓存命中时零磁盘读取响应 304/200/206/HEAD，未命中时已删除文件返回 404', () async {
    final server = ExtAssetServer(
      packageLookup: (id) => id == archivePkg.id ? archivePkg : null,
    );
    await server.ensureStarted();
    addTearDown(server.stop);

    final client = HttpClient();
    addTearDown(() => client.close(force: true));

    final prefix = server.prefixUrlFor(archivePkg, ExtEndpointSource.ui);
    final wasmUri = Uri.parse('${prefix}vendor/engine.wasm');
    final wasmFile = File(
      '${tempDir.path}${Platform.pathSeparator}vendor${Platform.pathSeparator}engine.wasm',
    );

    // 1. 首次请求预热内存缓存
    final warmRes = await (await client.getUrl(wasmUri)).close();
    final warmBytes = await warmRes.fold<List<int>>(
      <int>[],
      (a, b) => a..addAll(b),
    );
    final etag = warmRes.headers.value(HttpHeaders.etagHeader);
    expect(warmRes.statusCode, 200);
    expect(warmBytes, <int>[0x00, 0x61, 0x73, 0x6D, 0x01, 0x00, 0x00, 0x00]);
    expect(etag, isNotNull);

    // 2. 删除磁盘文件并清空路径解析缓存后，缓存命中仍应零 syscall 响应 304 / 206 / 200 / HEAD
    wasmFile.deleteSync();
    ExtAssetResolver.clearCache(rootPath: tempDir.path);

    var statCalls = 0;
    var readCalls = 0;
    var openReadCalls = 0;
    await _runWithCountingFile(
      targetPath: wasmFile.path,
      onStat: () => statCalls++,
      onReadAsBytes: () => readCalls++,
      onOpenRead: () => openReadCalls++,
      body: () async {
        final req304 = await client.getUrl(wasmUri);
        req304.headers.set(HttpHeaders.ifNoneMatchHeader, etag!);
        final res304 = await req304.close();
        await res304.drain<void>();
        expect(res304.statusCode, 304);

        final req206 = await client.getUrl(wasmUri);
        req206.headers.set(HttpHeaders.rangeHeader, 'bytes=1-4');
        final res206 = await req206.close();
        final slice206 = await res206.fold<List<int>>(
          <int>[],
          (a, b) => a..addAll(b),
        );
        expect(res206.statusCode, 206);
        expect(res206.headers.value('content-range'), 'bytes 1-4/8');
        expect(slice206, <int>[0x61, 0x73, 0x6D, 0x01]);

        final res200 = await (await client.getUrl(wasmUri)).close();
        final body200 = await res200.fold<List<int>>(
          <int>[],
          (a, b) => a..addAll(b),
        );
        expect(res200.statusCode, 200);
        expect(body200, warmBytes);

        final resHead = await (await client.headUrl(wasmUri)).close();
        final bodyHead = await resHead.fold<List<int>>(
          <int>[],
          (a, b) => a..addAll(b),
        );
        expect(resHead.statusCode, 200);
        expect(resHead.headers.value('content-length'), '8');
        expect(bodyHead, isEmpty);
      },
    );
    expect(statCalls, 0);
    expect(readCalls, 0);
    expect(openReadCalls, 0);

    // 3. 清空热缓存后，带匹配 ETag 的请求必须先 stat 文件并返回 404 而非 304
    ExtAssetServer.clearStaticCache(rootPath: tempDir.path);
    final reqDeleted = await client.getUrl(wasmUri);
    reqDeleted.headers.set(HttpHeaders.ifNoneMatchHeader, etag!);
    final resDeleted = await reqDeleted.close();
    await resDeleted.drain<void>();
    expect(resDeleted.statusCode, 404);
  });

  test('interceptPluginRequest 支持 512KB 热缓存阈值、并发读盘、HEAD 与 405 守卫', () async {
    final bytes300k = Uint8List(300 * 1024);
    for (var i = 0; i < bytes300k.length; i++) {
      bytes300k[i] = i & 0xFF;
    }
    final file300k = File(
      '${tempDir.path}${Platform.pathSeparator}vendor${Platform.pathSeparator}mid.bin',
    )..writeAsBytesSync(bytes300k);

    final bytes520k = Uint8List(520 * 1024);
    final file520k = File(
      '${tempDir.path}${Platform.pathSeparator}vendor${Platform.pathSeparator}big.bin',
    )..writeAsBytesSync(bytes520k);

    final pkg = archivePkg.copyWithUnpacked(
      assetEntries: ExtAssetResolver.scanUnpackedAssets(tempDir),
    );
    final origin = ExtHost.pluginOrigin(pkg.id);
    final csp = ExtBridge.buildArchiveCsp();
    final entryBytes = Uint8List.fromList(
      utf8.encode(ExtBridge.buildSandboxedHtml(pkg.uiHtml!, csp: csp)),
    );

    // 1. 并发读取 300KB 资源（大于旧 256KB、小于新 512KB 阈值），验证只读盘 1 次
    final midRealPath = file300k.resolveSymbolicLinksSync();
    var midReadCalls = 0;
    final concurrent = await _runWithCountingFile<List<WebResourceResponse?>>(
      targetPath: midRealPath,
      onReadAsBytes: () => midReadCalls++,
      readDelay: const Duration(milliseconds: 20),
      body: () => Future.wait<WebResourceResponse?>(
        List<Future<WebResourceResponse?>>.generate(
          4,
          (_) => ExtAssetServer.interceptPluginRequest(
            package: pkg,
            source: ExtEndpointSource.ui,
            origin: origin,
            sandboxedEntryBytes: entryBytes,
            requestUrl: WebUri('${origin}vendor/mid.bin'),
            csp: csp,
          ),
        ),
      ),
    );
    expect(midReadCalls, 1);
    for (final resp in concurrent) {
      expect(resp?.statusCode, 200);
      expect(resp?.data?.length, bytes300k.length);
    }

    // 删除磁盘文件后仍从内存缓存命中
    file300k.deleteSync();
    final cachedResp = await ExtAssetServer.interceptPluginRequest(
      package: pkg,
      source: ExtEndpointSource.ui,
      origin: origin,
      sandboxedEntryBytes: entryBytes,
      requestUrl: WebUri('${origin}vendor/mid.bin'),
      csp: csp,
    );
    expect(cachedResp?.statusCode, 200);
    expect(cachedResp?.data, bytes300k);

    // 2. 未缓存文件 HEAD 请求仅 stat，不触发 readAsBytes
    final bigRealPath = file520k.resolveSymbolicLinksSync();
    var bigHeadReads = 0;
    var bigHeadStats = 0;
    final uncachedHead = await _runWithCountingFile<WebResourceResponse?>(
      targetPath: bigRealPath,
      onStat: () => bigHeadStats++,
      onReadAsBytes: () => bigHeadReads++,
      body: () => ExtAssetServer.interceptPluginRequest(
        package: pkg,
        source: ExtEndpointSource.ui,
        origin: origin,
        sandboxedEntryBytes: entryBytes,
        requestUrl: WebUri('${origin}vendor/big.bin'),
        csp: csp,
        method: 'HEAD',
      ),
    );
    expect(uncachedHead?.statusCode, 200);
    expect(uncachedHead?.data, isEmpty);
    expect(bigHeadReads, 0);
    expect(bigHeadStats, 1);

    // 3. 520KB 超过单文件缓存上限，不常驻缓存
    final bigResp = await ExtAssetServer.interceptPluginRequest(
      package: pkg,
      source: ExtEndpointSource.ui,
      origin: origin,
      sandboxedEntryBytes: entryBytes,
      requestUrl: WebUri('${origin}vendor/big.bin'),
      csp: csp,
    );
    expect(bigResp?.statusCode, 200);
    file520k.deleteSync();
    final bigAfterDelete = await ExtAssetServer.interceptPluginRequest(
      package: pkg,
      source: ExtEndpointSource.ui,
      origin: origin,
      sandboxedEntryBytes: entryBytes,
      requestUrl: WebUri('${origin}vendor/big.bin'),
      csp: csp,
    );
    expect(bigAfterDelete?.statusCode, 404);

    // 3. HEAD 返回空 body，POST 返回 405，跨源 POST 仍返回 403
    final headResp = await ExtAssetServer.interceptPluginRequest(
      package: pkg,
      source: ExtEndpointSource.ui,
      origin: origin,
      sandboxedEntryBytes: entryBytes,
      requestUrl: WebUri('${origin}vendor/mid.bin'),
      csp: csp,
      method: 'HEAD',
    );
    expect(headResp?.statusCode, 200);
    expect(headResp?.data, isEmpty);

    final postResp = await ExtAssetServer.interceptPluginRequest(
      package: pkg,
      source: ExtEndpointSource.ui,
      origin: origin,
      sandboxedEntryBytes: entryBytes,
      requestUrl: WebUri('${origin}vendor/mid.bin'),
      csp: csp,
      method: 'POST',
    );
    expect(postResp?.statusCode, 405);
    expect(postResp?.headers?['Allow'], 'GET, HEAD');

    final crossPostResp = await ExtAssetServer.interceptPluginRequest(
      package: pkg,
      source: ExtEndpointSource.ui,
      origin: origin,
      sandboxedEntryBytes: entryBytes,
      requestUrl: WebUri('https://evil.example.com/api'),
      csp: csp,
      method: 'POST',
    );
    expect(crossPostResp?.statusCode, 403);
  });

  test('回环服务 recoverIfDead 在健康时复用端口，异常时自动重启恢复', () async {
    final server = ExtAssetServer(
      packageLookup: (id) => id == archivePkg.id ? archivePkg : null,
    );
    await server.ensureStarted();
    addTearDown(server.stop);

    final client = HttpClient();
    addTearDown(() => client.close(force: true));

    final initialPort = server.port;
    final initialToken = server.sessionToken;
    var revisionEvents = 0;
    void onRev() => revisionEvents++;
    server.loopbackRevision.addListener(onRev);
    addTearDown(() => server.loopbackRevision.removeListener(onRev));

    // 1. 健康状态：真实 TCP 探活通过，不重启
    final restartedHealthy = await server.recoverIfDead();
    expect(restartedHealthy, isFalse);
    expect(server.port, initialPort);
    expect(server.sessionToken, initialToken);
    expect(revisionEvents, 0);

    // 2. 模拟底层监听 socket 被系统回收：并发调用 recoverIfDead 仅重启一次并通知监听者
    var probeCount = 0;
    server.debugLivenessProbeOverride = (_, _, _) async {
      probeCount++;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      return false;
    };
    final results = await Future.wait<bool>(<Future<bool>>[
      server.recoverIfDead(),
      server.recoverIfDead(),
    ]);
    expect(results, <bool>[true, true]);
    expect(probeCount, 1);
    expect(server.isRunning, isTrue);
    expect(server.sessionToken, isNot(initialToken));
    expect(revisionEvents, 1);

    // 3. 重启后的新入口可正常响应 200
    server.debugLivenessProbeOverride = null;
    final recoveredEntry = Uri.parse(
      server.loopbackEntryUri(archivePkg, ExtEndpointSource.ui).toString(),
    );
    final res = await (await client.getUrl(recoveredEntry)).close();
    await res.drain<void>();
    expect(res.statusCode, 200);

    // 4. stop() 与进行中的 recoverIfDead() 竞态时不得复活已停止服务
    final probeEntered = Completer<void>();
    final probeGate = Completer<bool>();
    server.debugLivenessProbeOverride = (_, _, _) {
      if (!probeEntered.isCompleted) probeEntered.complete();
      return probeGate.future;
    };
    final pendingRecover = server.recoverIfDead();
    await probeEntered.future;
    await server.stop();
    probeGate.complete(false);
    expect(await pendingRecover, isFalse);
    expect(server.isRunning, isFalse);
    server.debugLivenessProbeOverride = null;

    // 5. stop() 与进行中的 ensureStarted() 竞态时不得泄露或复活服务
    final startFuture = server.ensureStarted();
    await server.stop();
    await startFuture;
    expect(server.isRunning, isFalse);

    // 6. 已停止状态调用 recoverIfDead 自动重新拉起并递增 revision
    final revBeforeRestart = revisionEvents;
    expect(await server.recoverIfDead(), isTrue);
    expect(server.isRunning, isTrue);
    expect(revisionEvents, greaterThan(revBeforeRestart));
  });
}

Future<T> _runWithCountingFile<T>({
  required String targetPath,
  required Future<T> Function() body,
  void Function()? onStat,
  void Function()? onReadAsBytes,
  void Function()? onOpenRead,
  Duration? readDelay,
}) {
  final parentZone = Zone.current;
  final parentOverrides = IOOverrides.current;
  return IOOverrides.runZoned<Future<T>>(
    body,
    createFile: (path) {
      final inner = parentZone.run<File>(
        () => parentOverrides != null
            ? parentOverrides.createFile(path)
            : File(path),
      );
      return _CountingFile(
        inner,
        targetPath: targetPath,
        onStat: onStat,
        onReadAsBytes: onReadAsBytes,
        onOpenRead: onOpenRead,
        readDelay: readDelay,
      );
    },
  );
}

class _CountingFile implements File {
  _CountingFile(
    this._inner, {
    required this.targetPath,
    this.onStat,
    this.onReadAsBytes,
    this.onOpenRead,
    this.readDelay,
  });

  final File _inner;
  final String targetPath;
  final void Function()? onStat;
  final void Function()? onReadAsBytes;
  final void Function()? onOpenRead;
  final Duration? readDelay;

  bool get _matches {
    final a = _inner.path.replaceAll('\\', '/');
    final b = targetPath.replaceAll('\\', '/');
    return Platform.isWindows ? a.toLowerCase() == b.toLowerCase() : a == b;
  }

  @override
  Future<FileStat> stat() {
    if (_matches) onStat?.call();
    return _inner.stat();
  }

  @override
  Future<Uint8List> readAsBytes() async {
    if (_matches) {
      onReadAsBytes?.call();
      if (readDelay != null) {
        await Future<void>.delayed(readDelay!);
      }
    }
    return _inner.readAsBytes();
  }

  @override
  Stream<List<int>> openRead([int? start, int? end]) {
    if (_matches) onOpenRead?.call();
    return _inner.openRead(start, end);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  String get path => _inner.path;

  @override
  File get absolute => _inner.absolute;

  @override
  bool existsSync() => _inner.existsSync();

  @override
  FileStat statSync() => _inner.statSync();

  @override
  String resolveSymbolicLinksSync() => _inner.resolveSymbolicLinksSync();
}
