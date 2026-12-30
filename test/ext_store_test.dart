import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/ext/ext_asset_resolver.dart';
import 'package:project_usst/data/ext/ext_models.dart';
import 'package:project_usst/data/ext/ext_store.dart';
import 'package:project_usst/data/ext/ext_verifier.dart';

String _makeEnvelope({
  required String id,
  required String version,
  String uiHtml = '<html><body><h1>Hello</h1></body></html>',
  List<String> permissions = const <String>['storage'],
  List<String> allowedHosts = const <String>[],
  String? keyId,
}) {
  final payload = jsonEncode(<String, dynamic>{
    'schemaVersion': kExtSchemaVersion,
    'id': id,
    'name': '测试扩展',
    'version': version,
    'minHostApi': kExtHostApiVersion,
    'description': '用于单测验证',
    'permissions': permissions,
    if (allowedHosts.isNotEmpty) 'allowedHosts': allowedHosts,
    'workerHtml': '<html><body><script>console.log(1)</script></body></html>',
    'uiHtml': uiHtml,
  });
  return jsonEncode(<String, dynamic>{
    'format': 'ltplug',
    'keyId': ?keyId,
    'payload': payload,
  });
}

void main() {
  late Directory tempDir;

  final validEnvelopeJson = _makeEnvelope(
    id: 'com.litang.ext.test',
    version: '1.0.0',
    keyId: 'test-2026',
    permissions: const <String>['net:public', 'storage', 'notify', 'location'],
  );

  final ver100Json = _makeEnvelope(
    id: 'com.litang.ext.ver',
    version: '1.0.0',
    uiHtml: '<html>v1</html>',
    permissions: const <String>['storage', 'location', 'data:courseHistory'],
    allowedHosts: const <String>['a.example.com'],
  );

  final ver110Json = _makeEnvelope(
    id: 'com.litang.ext.ver',
    version: '1.1.0',
    uiHtml: '<html>v1.1</html>',
    permissions: const <String>['storage', 'location', 'data:courseHistory'],
    allowedHosts: const <String>['a.example.com'],
  );

  final ver120ExpandedHostJson = _makeEnvelope(
    id: 'com.litang.ext.ver',
    version: '1.2.0',
    uiHtml: '<html>v1.2</html>',
    permissions: const <String>['storage', 'location', 'data:courseHistory'],
    allowedHosts: const <String>['a.example.com', 'b.example.com'],
  );

  final ver100ModifiedJson = _makeEnvelope(
    id: 'com.litang.ext.ver',
    version: '1.0.0',
    uiHtml: '<html>v1b</html>',
    permissions: const <String>['storage', 'location', 'data:courseHistory'],
    allowedHosts: const <String>['a.example.com'],
  );

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('ext_store_test_');
    ExtStore.directoryOverride = () async => tempDir;
    ExtStore.secureStorageOverride = <String, String>{};
  });

  tearDown(() {
    ExtStore.directoryOverride = null;
    ExtStore.secureStorageOverride = null;
    ExtStore.replacePackageFileOverride = null;
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  test('安装、重载、启停状态持久化、卸载', () async {
    final store = ExtStore.instance;
    final installed = await store.install(validEnvelopeJson);
    expect(installed.id, 'com.litang.ext.test');
    expect(installed.enabled, isTrue);

    await store.setEnabled(installed.id, false);
    final reloaded = await store.loadAll();
    expect(reloaded, hasLength(1));
    expect(reloaded.first.enabled, isFalse);

    final upgraded = await store.install(validEnvelopeJson);
    expect(upgraded.enabled, isFalse);

    await store.uninstall(installed.id);
    expect(await store.loadAll(), isEmpty);
  });

  test('磁盘上的 .ltplug 载荷损坏后 loadAll 自动拒绝加载并保留 KV', () async {
    final store = ExtStore.instance;
    final installed = await store.install(validEnvelopeJson);
    await store.writeKv(installed.id, 'keep', 'yes');

    final file = File(
      '${tempDir.path}${Platform.pathSeparator}ext${Platform.pathSeparator}${installed.id}.ltplug',
    );
    final map = Map<String, dynamic>.from(
      jsonDecode(await file.readAsString()) as Map,
    );
    map['payload'] = '{}';
    await file.writeAsString(jsonEncode(map));

    final reloaded = await store.loadAll();
    expect(reloaded, isEmpty);
    expect(await store.readKv(installed.id, 'keep'), 'yes');
  });

  test('旧状态缺少授权时默认关闭，加载只恢复已声明的高敏项', () async {
    final store = ExtStore.instance;
    final record = await store.install(validEnvelopeJson);
    final file = File('${tempDir.path}/ext/state.json');
    final states = jsonDecode(await file.readAsString()) as Map;
    final state = states[record.id] as Map;
    state.remove('grantedHighRiskPermissions');
    await file.writeAsString(jsonEncode(states));
    expect((await store.loadAll()).single.grantedHighRiskPermissions, isEmpty);
    state['grantedHighRiskPermissions'] = ['location', 'storage', 'auth:sso'];
    await file.writeAsString(jsonEncode(states));
    expect((await store.loadAll()).single.grantedHighRiskPermissions, {
      ExtPermission.location,
    });
  });

  test('高敏权限默认关闭，启停与同域升级保留授权', () async {
    final store = ExtStore.instance;
    String raw(int version, List<String> codes) => _makeEnvelope(
      id: 'demo.test',
      version: '$version.0.0',
      permissions: <String>['storage', ...codes],
    );
    final first = await store.install(raw(1, ['location']));
    expect(first.isPermissionGranted(ExtPermission.storage), isTrue);
    expect(first.isPermissionGranted(ExtPermission.location), isFalse);
    await store.setHighRiskPermissions(first.id, {
      ExtPermission.storage,
      ExtPermission.location,
      ExtPermission.authSso,
    });
    await store.setEnabled(first.id, false);
    final saved = (await store.loadAll()).single;
    expect(saved.grantedHighRiskPermissions, {ExtPermission.location});
    final update = raw(2, ['location', 'auth:sso']);
    final upgraded = await store.install(update);
    expect(upgraded.grantedHighRiskPermissions, {ExtPermission.location});
    expect(upgraded.enabled, isFalse);
    final duplicate = await store.installWithResult(
      update,
      grantedHighRiskPermissions: {
        ExtPermission.authSso,
        ExtPermission.netFetch,
      },
    );
    expect(duplicate.outcome, ExtInstallOutcome.unchanged);
    expect((await store.loadAll()).single.grantedHighRiskPermissions, {
      ExtPermission.authSso,
    });
    final removed = await store.install(raw(3, ['location']));
    expect(removed.grantedHighRiskPermissions, isEmpty);
  });

  test('无签名降级、同版本替换或新增域名时不自动继承高敏权限（含 data:courseHistory）', () async {
    final store = ExtStore.instance;
    await store.install(ver110Json);
    await store.setHighRiskPermissions('com.litang.ext.ver', {
      ExtPermission.location,
      ExtPermission.dataCourseHistory,
    });

    // 降级：清空旧授权
    final down = await store.installWithResult(ver100Json);
    expect(down.outcome, ExtInstallOutcome.downgraded);
    expect(down.record.grantedHighRiskPermissions, isEmpty);

    // 重新授权后做同版本不同内容替换：清空旧授权
    await store.setHighRiskPermissions('com.litang.ext.ver', {
      ExtPermission.location,
      ExtPermission.dataCourseHistory,
    });
    final rebuilt = await store.installWithResult(ver100ModifiedJson);
    expect(rebuilt.outcome, ExtInstallOutcome.reinstalled);
    expect(rebuilt.record.grantedHighRiskPermissions, isEmpty);

    // 重新授权后升级但新增域名：清空旧授权
    await store.setHighRiskPermissions('com.litang.ext.ver', {
      ExtPermission.location,
      ExtPermission.dataCourseHistory,
    });
    final expanded = await store.installWithResult(ver120ExpandedHostJson);
    expect(expanded.outcome, ExtInstallOutcome.upgraded);
    expect(expanded.record.grantedHighRiskPermissions, isEmpty);
  });

  test('KV 隔离存储与账号级清理保留全局数据', () async {
    final store = ExtStore.instance;
    const id = 'com.litang.ext.test';

    await store.writeKv(id, 'theme', 'dark', accountScoped: false);
    await store.writeKv(id, 'seen', <String>['1', '2'], accountScoped: true);

    expect(await store.readKv(id, 'theme', accountScoped: false), 'dark');
    expect(await store.readKv(id, 'seen', accountScoped: true), <String>[
      '1',
      '2',
    ]);

    await store.clearAllAccountScopedKv();
    expect(await store.readKv(id, 'theme', accountScoped: false), 'dark');
    expect(await store.readKv(id, 'seen', accountScoped: true), isNull);

    await store.removeKv(id, 'theme', accountScoped: false);
    expect(await store.readKv(id, 'theme', accountScoped: false), isNull);
  });

  test('compareExtVersions 正确比较语义化版本', () {
    expect(compareExtVersions('1.0.1', '1.0.0'), greaterThan(0));
    expect(compareExtVersions('1.10.0', '1.2.0'), greaterThan(0));
    expect(compareExtVersions('v2.0.0', '1.9.9'), greaterThan(0));
    expect(compareExtVersions('1.0.0', '1.0'), 0);
    expect(compareExtVersions('1.0.0-beta.1', '1.0.0'), lessThan(0));
    expect(compareExtVersions('1.0.0-beta.2', '1.0.0-beta.1'), greaterThan(0));
  });

  test('installWithResult 版本校验与同 ID 不同版本直接覆盖', () async {
    final store = ExtStore.instance;

    final first = await store.installWithResult(ver100Json);
    expect(first.outcome, ExtInstallOutcome.installed);
    expect(first.changed, isTrue);
    expect(first.previousVersion, isNull);

    await store.setEnabled('com.litang.ext.ver', false);

    final dup = await store.installWithResult(ver100Json);
    expect(dup.outcome, ExtInstallOutcome.unchanged);
    expect(dup.changed, isFalse);
    expect(dup.record.enabled, isFalse);

    final up = await store.installWithResult(ver110Json);
    expect(up.outcome, ExtInstallOutcome.upgraded);
    expect(up.changed, isTrue);
    expect(up.previousVersion, '1.0.0');
    expect(up.record.package.version, '1.1.0');
    expect(up.record.enabled, isFalse);

    final down = await store.installWithResult(ver100Json);
    expect(down.outcome, ExtInstallOutcome.downgraded);
    expect(down.changed, isTrue);
    expect(down.previousVersion, '1.1.0');
    expect(down.record.package.version, '1.0.0');

    final rebuilt = await store.installWithResult(ver100ModifiedJson);
    expect(rebuilt.outcome, ExtInstallOutcome.reinstalled);
    expect(rebuilt.changed, isTrue);
    expect(rebuilt.record.package.uiHtml, '<html>v1b</html>');
  });

  test('secure KV 隔离存储与账号级清理保留全局加密数据', () async {
    final fakeSecure = <String, String>{};
    ExtStore.secureStorageOverride = fakeSecure;
    addTearDown(() => ExtStore.secureStorageOverride = null);

    final store = ExtStore.instance;
    const id = 'com.litang.ext.secure';

    await store.writeKv(
      id,
      'deviceId',
      'dev-1',
      accountScoped: false,
      secure: true,
    );
    await store.writeKv(
      id,
      'token',
      'secret-tok',
      accountScoped: true,
      secure: true,
    );

    expect(
      await store.readKv(id, 'deviceId', accountScoped: false, secure: true),
      'dev-1',
    );
    expect(
      await store.readKv(id, 'token', accountScoped: true, secure: true),
      'secret-tok',
    );
    expect(fakeSecure.keys, contains('ext_secure_kv_v1_$id'));

    await store.clearAllAccountScopedKv();
    expect(
      await store.readKv(id, 'deviceId', accountScoped: false, secure: true),
      'dev-1',
    );
    expect(
      await store.readKv(id, 'token', accountScoped: true, secure: true),
      isNull,
    );

    await store.removeKv(id, 'deviceId', accountScoped: false, secure: true);
    expect(
      await store.readKv(id, 'deviceId', accountScoped: false, secure: true),
      isNull,
    );
  });

  test('ZIP 多文件扩展原子解压、冷启动指纹复用、缺目录自动修复、切换 JSON 及卸载清理', () async {
    Uint8List buildZipPkg({
      required String id,
      required String version,
      required String jsContent,
      List<String> permissions = const <String>['storage', 'location'],
    }) {
      final archive = Archive()
        ..addFile(
          ArchiveFile.bytes(
            'manifest.json',
            utf8.encode(
              jsonEncode(<String, dynamic>{
                'schemaVersion': kExtSchemaVersion,
                'id': id,
                'name': 'ZIP 测试扩展',
                'version': version,
                'minHostApi': 9,
                'permissions': permissions,
                'ui': 'ui.html',
              }),
            ),
          ),
        )
        ..addFile(
          ArchiveFile.bytes(
            'ui.html',
            utf8.encode(
              '<html><body><script src="./lib.js"></script></body></html>',
            ),
          ),
        )
        ..addFile(ArchiveFile.bytes('lib.js', utf8.encode(jsContent)));
      return Uint8List.fromList(ZipEncoder().encode(archive));
    }

    final store = ExtStore.instance;
    const id = 'com.litang.ext.zipstore';
    final v1Bytes = buildZipPkg(
      id: id,
      version: '1.0.0',
      jsContent: 'const v = 1;',
    );

    final installRes = await store.installBytesWithResult(v1Bytes);
    expect(installRes.outcome, ExtInstallOutcome.installed);
    final pkg1 = installRes.record.package;
    expect(pkg1.isArchive, isTrue);
    expect(pkg1.unpackedRootPath, isNotNull);

    final libFile = ExtAssetResolver.resolvePackageFile(pkg1, 'lib.js');
    expect(libFile, isNotNull);
    expect(await libFile!.readAsString(), 'const v = 1;');

    // 高敏权限在 ZIP 扩展上同样可以持久化与读取
    await store.setHighRiskPermissions(id, <ExtPermission>{
      ExtPermission.location,
    });

    // 冷启动快速路径（指纹命中，无需重解压）
    final loaded1 = await store.loadAll();
    expect(loaded1, hasLength(1));
    expect(loaded1.single.package.isArchive, isTrue);
    expect(loaded1.single.isPermissionGranted(ExtPermission.location), isTrue);
    expect(
      await ExtAssetResolver.resolvePackageFile(
        loaded1.single.package,
        'lib.js',
      )!.readAsString(),
      'const v = 1;',
    );

    // 模拟解压目录意外丢失：loadAll 自动从 .ltplug 重建
    await Directory(pkg1.unpackedRootPath!).delete(recursive: true);
    expect(Directory(pkg1.unpackedRootPath!).existsSync(), isFalse);
    final recovered = await store.loadAll();
    expect(recovered, hasLength(1));
    expect(
      await ExtAssetResolver.resolvePackageFile(
        recovered.single.package,
        'lib.js',
      )!.readAsString(),
      'const v = 1;',
    );

    // 升级到 v2 ZIP：内容原子替换
    final v2Bytes = buildZipPkg(
      id: id,
      version: '2.0.0',
      jsContent: 'const v = 2;',
    );
    final upRes = await store.installBytesWithResult(v2Bytes);
    expect(upRes.outcome, ExtInstallOutcome.upgraded);
    expect(
      await ExtAssetResolver.resolvePackageFile(
        upRes.record.package,
        'lib.js',
      )!.readAsString(),
      'const v = 2;',
    );

    // 同 ID 覆盖回纯 JSON 包：清理残留 unpacked/<id>/
    final jsonDowngrade = _makeEnvelope(id: id, version: '3.0.0');
    final jsonRes = await store.installWithResult(jsonDowngrade);
    expect(jsonRes.record.package.isArchive, isFalse);
    expect(Directory(pkg1.unpackedRootPath!).existsSync(), isFalse);

    // 再装回 ZIP 并卸载：确认彻底清理 unpacked/<id>/
    final rezip = await store.installBytesWithResult(v2Bytes);
    expect(
      Directory(rezip.record.package.unpackedRootPath!).existsSync(),
      isTrue,
    );
    await store.uninstall(id);
    expect(
      Directory(rezip.record.package.unpackedRootPath!).existsSync(),
      isFalse,
    );
    expect(await store.loadAll(), isEmpty);
  });

  Uint8List buildZipArchive({
    required String id,
    required String version,
    required String jsContent,
    List<int> imageBytes = const <int>[1, 2, 3, 4],
    List<String> permissions = const <String>['storage'],
  }) {
    final archive = Archive()
      ..addFile(
        ArchiveFile.bytes(
          'manifest.json',
          utf8.encode(
            jsonEncode(<String, dynamic>{
              'schemaVersion': kExtSchemaVersion,
              'id': id,
              'name': 'ZIP 测试扩展 $version',
              'version': version,
              'minHostApi': 9,
              'permissions': permissions,
              'ui': 'ui.html',
            }),
          ),
        ),
      )
      ..addFile(
        ArchiveFile.bytes(
          'ui.html',
          utf8.encode(
            '<html><body><img src="./logo.png"><script src="./lib.js"></script></body></html>',
          ),
        ),
      )
      ..addFile(ArchiveFile.bytes('lib.js', utf8.encode(jsContent)))
      ..addFile(ArchiveFile.bytes('logo.png', imageBytes));
    return Uint8List.fromList(ZipEncoder().encode(archive));
  }

  test('版本化解压目录防止同名资源 ImageCache 复用，并清理旧版本/残留目录与迁移旧版索引', () async {
    final store = ExtStore.instance;
    const id = 'com.litang.ext.versioned';
    final v1Bytes = buildZipArchive(
      id: id,
      version: '1.0.0',
      jsContent: 'const v = 1;',
      imageBytes: const <int>[10, 20, 30, 40],
    );
    final v2Bytes = buildZipArchive(
      id: id,
      version: '2.0.0',
      jsContent: 'const v = 2;',
      imageBytes: const <int>[90, 80, 70, 60],
    );

    final res1 = await store.installBytesWithResult(v1Bytes);
    final pkg1 = res1.record.package;
    final shortSha1 = pkg1.sha256Fingerprint.substring(0, 16);
    expect(
      pkg1.unpackedRootPath,
      endsWith(
        '${Platform.pathSeparator}$id${Platform.pathSeparator}$shortSha1',
      ),
    );
    expect(
      await ExtAssetResolver.resolvePackageFile(
        pkg1,
        'logo.png',
      )!.readAsBytes(),
      <int>[10, 20, 30, 40],
    );

    final res2 = await store.installBytesWithResult(v2Bytes);
    final pkg2 = res2.record.package;
    final shortSha2 = pkg2.sha256Fingerprint.substring(0, 16);
    expect(shortSha2, isNot(shortSha1));
    expect(pkg2.unpackedRootPath, isNot(pkg1.unpackedRootPath));
    expect(
      pkg2.unpackedRootPath,
      endsWith(
        '${Platform.pathSeparator}$id${Platform.pathSeparator}$shortSha2',
      ),
    );
    // 旧版本目录在升级提交后已被清理
    expect(Directory(pkg1.unpackedRootPath!).existsSync(), isFalse);
    expect(
      await ExtAssetResolver.resolvePackageFile(
        pkg2,
        'logo.png',
      )!.readAsBytes(),
      <int>[90, 80, 70, 60],
    );

    // 模拟遗留旧版本目录、临时目录及旧平铺文件：loadAll 应自动清理
    final containerDir = Directory(pkg2.unpackedRootPath!).parent;
    final staleOld = Directory(
      '${containerDir.path}${Platform.pathSeparator}deadbeefdeadbeef',
    )..createSync();
    final staleTmp = Directory(
      '${containerDir.path}${Platform.pathSeparator}stage.tmp-999',
    )..createSync();
    final legacyFile = File(
      '${containerDir.path}${Platform.pathSeparator}legacy.txt',
    )..writeAsStringSync('old');

    final loaded = await store.loadAll();
    expect(loaded, hasLength(1));
    expect(loaded.single.package.unpackedRootPath, pkg2.unpackedRootPath);
    expect(staleOld.existsSync(), isFalse);
    expect(staleTmp.existsSync(), isFalse);
    expect(legacyFile.existsSync(), isFalse);

    // 模拟旧版 v1 `.litang_index.json` 或被篡改的 `dir: '../escape'`：安全回退并自愈重写 v2 索引
    final indexFile = File(
      '${containerDir.path}${Platform.pathSeparator}.litang_index.json',
    );
    await indexFile.writeAsString(
      jsonEncode(<String, dynamic>{
        'v': 1,
        'sha256': pkg2.sha256Fingerprint,
        'packageBytes': 123,
        'packageMtimeMs': 456,
        'assets': <Object>[],
      }),
    );
    final migrated = await store.loadAll();
    expect(migrated.single.package.unpackedRootPath, pkg2.unpackedRootPath);
    final rewritten =
        jsonDecode(await indexFile.readAsString()) as Map<String, dynamic>;
    expect(rewritten['v'], 2);
    expect(rewritten['dir'], shortSha2);

    rewritten['dir'] = '../escape';
    await indexFile.writeAsString(jsonEncode(rewritten));
    final healed = await store.loadAll();
    expect(healed.single.package.unpackedRootPath, pkg2.unpackedRootPath);
    final healedIndex =
        jsonDecode(await indexFile.readAsString()) as Map<String, dynamic>;
    expect(healedIndex['dir'], shortSha2);
  });

  test('TOCTOU 防护：预览后源文件或字节被篡改时拒绝安装', () async {
    final store = ExtStore.instance;
    const id = 'com.litang.ext.toctou';
    final v1Bytes = buildZipArchive(
      id: id,
      version: '1.0.0',
      jsContent: 'const safe = true;',
    );
    final evilBytes = buildZipArchive(
      id: id,
      version: '1.0.0',
      jsContent: 'const safe = false;',
      permissions: const <String>['storage', 'auth:sso'],
    );

    final pkgFile = File(
      '${tempDir.path}${Platform.pathSeparator}source.ltplug',
    );
    await pkgFile.writeAsBytes(v1Bytes, flush: true);

    // 1. 首次安装前源文件被替换
    final preview = await ExtVerifier.inspectFileForPreview(pkgFile);
    await pkgFile.writeAsBytes(evilBytes, flush: true);
    await expectLater(
      store.installFileWithResult(pkgFile, preverifiedPreview: preview),
      throwsA(isA<ExtException>()),
    );
    expect(await store.loadAll(), isEmpty);
    expect(
      File(
        '${tempDir.path}${Platform.pathSeparator}ext${Platform.pathSeparator}$id.ltplug.tmp',
      ).existsSync(),
      isFalse,
    );

    // 2. 已安装同版本（unchanged 路径）但预览后源文件被篡改，同样必须拒绝
    await pkgFile.writeAsBytes(v1Bytes, flush: true);
    final installed = await store.installFileWithResult(pkgFile);
    expect(installed.outcome, ExtInstallOutcome.installed);
    final previewSame = await ExtVerifier.inspectFileForPreview(pkgFile);
    await pkgFile.writeAsBytes(evilBytes, flush: true);
    await expectLater(
      store.installFileWithResult(pkgFile, preverifiedPreview: previewSame),
      throwsA(isA<ExtException>()),
    );

    // 3. JSON 文件预览后被篡改
    final jsonFile = File(
      '${tempDir.path}${Platform.pathSeparator}json_src.ltplug',
    );
    await jsonFile.writeAsString(ver100Json, flush: true);
    final jsonPreview = await ExtVerifier.inspectFileForPreview(jsonFile);
    await jsonFile.writeAsString(ver100ModifiedJson, flush: true);
    await expectLater(
      store.installFileWithResult(jsonFile, preverifiedPreview: jsonPreview),
      throwsA(isA<ExtException>()),
    );

    // 4. installBytesWithResult 传入不匹配的 preverifiedPreview 时拒绝安装
    await expectLater(
      store.installBytesWithResult(evilBytes, preverifiedPreview: preview),
      throwsA(isA<ExtException>()),
    );
  });

  test('提交顺序回滚：替换 .ltplug 失败时不得覆盖已解压的旧版本资源', () async {
    final store = ExtStore.instance;
    const id = 'com.litang.ext.rollback';
    final v1Bytes = buildZipArchive(
      id: id,
      version: '1.0.0',
      jsContent: 'const version = 1;',
    );
    final v2Bytes = buildZipArchive(
      id: id,
      version: '2.0.0',
      jsContent: 'const version = 2;',
    );

    final res1 = await store.installBytesWithResult(v1Bytes);
    final pkg1 = res1.record.package;
    final shortSha1 = pkg1.sha256Fingerprint.substring(0, 16);
    final containerDir = Directory(pkg1.unpackedRootPath!).parent;
    final v2Preview = ExtVerifier.verifyAndParseBytes(v2Bytes);
    final shortSha2 = v2Preview.sha256Fingerprint.substring(0, 16);
    final targetV2Dir = Directory(
      '${containerDir.path}${Platform.pathSeparator}$shortSha2',
    );
    final ltplugFile = File(
      '${tempDir.path}${Platform.pathSeparator}ext${Platform.pathSeparator}$id.ltplug',
    );
    final originalLtplugBytes = await ltplugFile.readAsBytes();

    ExtStore.replacePackageFileOverride = (tmp, target) async {
      throw const FileSystemException('模拟替换 .ltplug 失败');
    };

    await expectLater(
      store.installBytesWithResult(v2Bytes),
      throwsA(isA<FileSystemException>()),
    );

    // 恢复默认实现后验证磁盘与索引仍完整指向 v1
    ExtStore.replacePackageFileOverride = null;
    expect(await ltplugFile.readAsBytes(), originalLtplugBytes);
    expect(Directory(pkg1.unpackedRootPath!).existsSync(), isTrue);
    expect(targetV2Dir.existsSync(), isFalse);
    expect(File('${ltplugFile.path}.tmp').existsSync(), isFalse);

    final indexJson = jsonDecode(
      await File(
        '${containerDir.path}${Platform.pathSeparator}.litang_index.json',
      ).readAsString(),
    ) as Map<String, dynamic>;
    expect(indexJson['dir'], shortSha1);

    final reloaded = await store.loadAll();
    expect(reloaded, hasLength(1));
    expect(reloaded.single.package.version, '1.0.0');
    expect(
      await ExtAssetResolver.resolvePackageFile(
        reloaded.single.package,
        'lib.js',
      )!.readAsString(),
      'const version = 1;',
    );
  });

  test('loadAll 并发加载混合扩展且极速路径免读 .litang_sha256', () async {
    final store = ExtStore.instance;
    final expectedIds = <String>[];
    for (var i = 0; i < 3; i++) {
      final id = 'com.litang.ext.json$i';
      expectedIds.add(id);
      await store.install(_makeEnvelope(id: id, version: '1.0.$i'));
    }
    String? firstZipRoot;
    for (var i = 0; i < 3; i++) {
      final id = 'com.litang.ext.zip$i';
      expectedIds.add(id);
      final res = await store.installBytesWithResult(
        buildZipArchive(
          id: id,
          version: '1.0.$i',
          jsContent: 'const idx = $i;',
        ),
      );
      firstZipRoot ??= res.record.package.unpackedRootPath;
    }

    // 删除某个 ZIP 版本目录内的 `.litang_sha256`，验证冷启动命中 v2 `.litang_index.json` 极速路径时不依赖该文件也不触发重解压
    final markerFile = File(
      '$firstZipRoot${Platform.pathSeparator}.litang_sha256',
    );
    expect(markerFile.existsSync(), isTrue);
    await markerFile.delete();

    final loaded = await store.loadAll();
    expect(loaded.map((r) => r.id).toSet(), expectedIds.toSet());
    expect(loaded, hasLength(6));
    // 确认极速路径命中，没有重新生成 .litang_sha256
    expect(markerFile.existsSync(), isFalse);
    for (var i = 1; i < loaded.length; i++) {
      expect(
        loaded[i].installedAt.isBefore(loaded[i - 1].installedAt),
        isFalse,
      );
    }
  });

  test('同 SHA 回滚：targetDir 已存在时替换 .ltplug 失败应完整恢复原目录', () async {
    final store = ExtStore.instance;
    const id = 'com.litang.ext.samesha_rollback';
    final v1Bytes = buildZipArchive(
      id: id,
      version: '1.0.0',
      jsContent: 'const intact = true;',
    );

    final res1 = await store.installBytesWithResult(v1Bytes);
    final unpackedDir = Directory(res1.record.package.unpackedRootPath!);
    final containerDir = unpackedDir.parent;
    final sentinel = File(
      '${unpackedDir.path}${Platform.pathSeparator}sentinel.txt',
    )..writeAsStringSync('keep-me');

    // 破坏磁盘 .ltplug 使 _installCore 走 install 分支，同时保留现有 unpacked/<id>/<shortSha>/
    final ltplugFile = File(
      '${tempDir.path}${Platform.pathSeparator}ext${Platform.pathSeparator}$id.ltplug',
    );
    await ltplugFile.writeAsString('{corrupt', flush: true);

    ExtStore.replacePackageFileOverride = (tmp, target) async {
      throw const FileSystemException('模拟同 SHA 替换 .ltplug 失败');
    };

    await expectLater(
      store.installBytesWithResult(v1Bytes),
      throwsA(isA<FileSystemException>()),
    );

    ExtStore.replacePackageFileOverride = null;
    expect(unpackedDir.existsSync(), isTrue);
    expect(sentinel.existsSync(), isTrue);
    expect(await sentinel.readAsString(), 'keep-me');
    expect(await ltplugFile.readAsString(), '{corrupt');
    expect(File('${ltplugFile.path}.tmp').existsSync(), isFalse);
    final leftovers = containerDir
        .listSync()
        .map((e) => e.uri.pathSegments.where((s) => s.isNotEmpty).last)
        .where((n) => n.contains('.old-') || n.contains('.tmp-'))
        .toList();
    expect(leftovers, isEmpty);
  });

  test('大体积多块 (>256 KB) 流式 SHA-256 校验与 unchanged/TOCTOU 边界处理', () async {
    final store = ExtStore.instance;
    const id = 'com.litang.ext.multichunk';
    // 构造 > 300 KB 的 ZIP（不可压缩随机字节，确保跨越多个 256 KB 读取块）
    final rng = Random(42);
    final largePayload = List<int>.generate(
      320 * 1024,
      (_) => rng.nextInt(256),
    );
    final bigZipBytes = buildZipArchive(
      id: id,
      version: '1.0.0',
      jsContent: 'const big = 1;',
      imageBytes: largePayload,
    );
    expect(bigZipBytes.length, greaterThan(256 * 1024));

    final srcFile = File(
      '${tempDir.path}${Platform.pathSeparator}big_ext.ltplug',
    );
    await srcFile.writeAsBytes(bigZipBytes, flush: true);

    final preview = await ExtVerifier.inspectFileForPreview(srcFile);
    final installed = await store.installFileWithResult(
      srcFile,
      preverifiedPreview: preview,
    );
    expect(installed.outcome, ExtInstallOutcome.installed);

    // 删除 .litang_sha256 后对同一文件再次 installFileWithResult（unchanged 分支）
    // 应复用经 v2 索引校验的 existing，不触发整包重解压
    final marker = File(
      '${installed.record.package.unpackedRootPath!}${Platform.pathSeparator}.litang_sha256',
    );
    expect(marker.existsSync(), isTrue);
    await marker.delete();

    final unchangedRes = await store.installFileWithResult(
      srcFile,
      preverifiedPreview: preview,
    );
    expect(unchangedRes.outcome, ExtInstallOutcome.unchanged);
    expect(
      unchangedRes.record.package.unpackedRootPath,
      installed.record.package.unpackedRootPath,
    );
    expect(marker.existsSync(), isFalse);

    // unchanged 分支：源文件在预览后被删除 -> 抛出 ExtException 而非裸 PathNotFoundException
    await srcFile.delete();
    await expectLater(
      store.installFileWithResult(srcFile, preverifiedPreview: preview),
      throwsA(isA<ExtException>()),
    );

    // JSON unchanged 分支：预览后源文件被替换为 >2 MB 超大文件 -> 立即抛 ExtException
    final jsonFile = File(
      '${tempDir.path}${Platform.pathSeparator}json_big.ltplug',
    );
    await jsonFile.writeAsString(ver100Json, flush: true);
    await store.installFileWithResult(jsonFile);
    final jsonPreview = await ExtVerifier.inspectFileForPreview(jsonFile);
    final oversizedBytes = Uint8List(kExtMaxPackageBytes + 1024);
    await jsonFile.writeAsBytes(oversizedBytes, flush: true);
    await expectLater(
      store.installFileWithResult(jsonFile, preverifiedPreview: jsonPreview),
      throwsA(isA<ExtException>()),
    );
    await expectLater(
      store.installBytesWithResult(
        oversizedBytes,
        preverifiedPreview: jsonPreview,
      ),
      throwsA(isA<ExtException>()),
    );

    // 确认旧文件未被破坏，多块扩展仍可正常冷启动读取
    final reloaded = await store.loadAll();
    expect(reloaded.map((r) => r.id).toSet(), {id, 'com.litang.ext.ver'});
  });
}
