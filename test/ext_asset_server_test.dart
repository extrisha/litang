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
    File('${tempDir.path}${Platform.pathSeparator}ui.html')
        .writeAsStringSync('<html><head></head><body><h1>B40</h1></body></html>');
    final vendorDir = Directory(
      '${tempDir.path}${Platform.pathSeparator}vendor',
    )..createSync(recursive: true);
    File('${vendorDir.path}${Platform.pathSeparator}chart.mjs')
        .writeAsStringSync('export const version = 1;');
    File('${vendorDir.path}${Platform.pathSeparator}engine.wasm')
        .writeAsBytesSync(<int>[0x00, 0x61, 0x73, 0x6D, 0x01, 0x00, 0x00, 0x00]);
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
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  test('Android/Windows shouldInterceptRequest 响应入口、静态资源并阻断越界与外域', () async {
    final origin = ExtHost.pluginOrigin(archivePkg.id);
    final csp = ExtBridge.buildArchiveCsp();
    final entryBytes = Uint8List.fromList(
      utf8.encode(
        ExtBridge.buildSandboxedHtml(archivePkg.uiHtml!, csp: csp),
      ),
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
    expect(wasmResp?.data, <int>[0x00, 0x61, 0x73, 0x6D, 0x01, 0x00, 0x00, 0x00]);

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
}
