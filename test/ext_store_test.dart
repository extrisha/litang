import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/ext/ext_models.dart';
import 'package:project_usst/data/ext/ext_store.dart';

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
}
