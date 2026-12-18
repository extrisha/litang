import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/ext/ext_models.dart';
import 'package:project_usst/data/ext/ext_store.dart';

const String _validEnvelopeJson =
    r'{"format":"ltplug","keyId":"test-2026","payload":"{\"schemaVersion\":1,\"id\":\"com.litang.ext.test\",\"name\":\"测试扩展\",\"version\":\"1.0.0\",\"minHostApi\":1,\"description\":\"用于单测与验签验证\",\"permissions\":[\"net:public\",\"storage\",\"notify\",\"location\"],\"hooks\":[\"demo.hook\"],\"workerHtml\":\"<html><body><script>console.log(1)</script></body></html>\",\"uiHtml\":\"<html><body><h1>Hello</h1></body></html>\"}","signature":"LORwuYaCXjjxZhjNzSAXSBgcnNGX6rCd1dYtTNIhPh47NxrwYBVlYyUR/iQc7y9eViJ5yEFqhnptsXPOH/uxPhne7/75ZQQld47B/Z11yEoih/eANAIjmZ2QgTX3jSQeevN6AKLFXOdqkSy+ywLKcXBaYNSxLf5rPKAoLKDHpKM9+mKwScSDsTXuQ2M0gBjfi68/57smv/aDW0oJ/nmXE2X4WlGC+4XK13m9pASYYa6/eYBn8mjJNM/gFkUqZw6B1SLeLeQwrw06zuPGI+QLG3hLQi+LWRESoscFdbTjeRHb1XGlWUTtPjed99Ag/j/e71Pw/3VFHMfBaWTGQywNXlqzOFHGTv/5O4iDuFkr7OwTHZCpAVPvKidG9FmmHSrXWqTWk2LuoFxHJksSVy8+zyl5WKOYfA3qC99V0tibmAYZrG9cW7tq+YBbS/wXavQG9l3FCWWfP+LfhhFq36a/MwOOdnGHuwqyfC4E2ewP0s/Sj1xiGm0RqB343vnqxsDR"}';

const String _ver100Json =
    r'{"format":"ltplug","keyId":"ver-2026","payload":"{\"schemaVersion\":1,\"id\":\"com.litang.ext.ver\",\"name\":\"版本测试\",\"version\":\"1.0.0\",\"minHostApi\":1,\"description\":\"vtest\",\"permissions\":[\"storage\"],\"hooks\":[],\"workerHtml\":\"<html></html>\",\"uiHtml\":\"<html>v1</html>\"}","signature":"NLn8EeBIKihiOUhMHd/TZAS/dOVjME6wyRQSxDCif7leyCxqKflu6fAfK3B0CMXtx6oTYpFtHP6SvMNrYi+FGi0JvjbSkINXh7qdNxqKO+Q0iSqWfPQWnwfx1yeeDdNjOv8zyweDLkuSZX8T2myNG1w2x1UoSbXwq13FcroM9lMtVzu1j2QuluK/NQTZJZ+EtAOUhmbFkv6Z+43cYWpjEaJqtiHv2zvPQRUmF/yc6MMVVdkh99Zdh1p797+AxTWXl51dMsFnKAbbcg5daFdcZHU5tVA6apIWRYt97o76Xtlc9KzsHBOPen3lJJec6fy5LLDlgfxhOgC72pcXfdNRHg=="}';

const String _ver110Json =
    r'{"format":"ltplug","keyId":"ver-2026","payload":"{\"schemaVersion\":1,\"id\":\"com.litang.ext.ver\",\"name\":\"版本测试\",\"version\":\"1.1.0\",\"minHostApi\":1,\"description\":\"vtest\",\"permissions\":[\"storage\"],\"hooks\":[],\"workerHtml\":\"<html></html>\",\"uiHtml\":\"<html>v1.1</html>\"}","signature":"WnHC6P8zEWmnY7DjkuQjJcZ+5K+o+nofBpdv4ICqwG+FiANEZMb61x8d5tBoFqZcdaei4YjVdbpr+evncEtPVXuH5YlfKCrdSBC4WBrETEHuVfR0qNfFXK950TxqCd46eXAEkyeKmO2MAa8gTsV1gAANe78Shf2GavGbVOZQWncUmz9BKwVJCgU1bn5w5ZFemuAFuTTsdD8uTkr0IqUp5XaZFucLc4DHhKPKHdw6qgMpTUYUL/EM/YlFyCBWdejnOkjclGET9bJLoZfOz3NDtHAbbOG3aAJojpMoLU9gEhAux129bbBaBDw57alkj6OkYRVxURoeT5+u8cpgds8d/A=="}';

const String _ver100ModifiedJson =
    r'{"format":"ltplug","keyId":"ver-2026","payload":"{\"schemaVersion\":1,\"id\":\"com.litang.ext.ver\",\"name\":\"版本测试\",\"version\":\"1.0.0\",\"minHostApi\":1,\"description\":\"vtest\",\"permissions\":[\"storage\"],\"hooks\":[],\"workerHtml\":\"<html></html>\",\"uiHtml\":\"<html>v1b</html>\"}","signature":"q/Ek7Lxa4IXhpFx3tCKIYd3KdBIzW14DDTfWvXIRQBI5ixPPJfQ8gp+84cHDKiYFJ/ajTHDi97nSIZXht3pdk7UjjImDNnVMoRSn3EUxB6dyPoO/UxuOlGe+GR0DoOk+fakTo0iFkb7v9xSloE7AtMQSL9PAzGaoYRrMtPD3MKDBpZi8pqOgP5kbCUM/iNHLBn/YzfQm7BdUkkiIjUYdgdJWBYm4Qv1Nv+KxGk/DDOLsdtTC9srHz3uOhUG2wt1ZAlAeuYjTok+urDR/j2jszN3U5XOAdmqFYWw2WzjzcN/iCT0cJk5Al4OBlWHng8BPYqmoxwn9b14GojYraJtc+g=="}';

void main() {
  late Directory tempDir;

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
    final installed = await store.install(_validEnvelopeJson);
    expect(installed.id, 'com.litang.ext.test');
    expect(installed.enabled, isTrue);

    await store.setEnabled(installed.id, false);
    final reloaded = await store.loadAll();
    expect(reloaded, hasLength(1));
    expect(reloaded.first.enabled, isFalse);

    // 覆盖升级保留原停用状态
    final upgraded = await store.install(_validEnvelopeJson);
    expect(upgraded.enabled, isFalse);

    await store.uninstall(installed.id);
    expect(await store.loadAll(), isEmpty);
  });

  test('磁盘上的 .ltplug 载荷损坏后 loadAll 自动拒绝加载', () async {
    final store = ExtStore.instance;
    final installed = await store.install(_validEnvelopeJson);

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
  });

  test('旧状态缺少授权时默认关闭，加载只恢复已声明的高敏项', () async {
    final store = ExtStore.instance;
    final record = await store.install(_validEnvelopeJson);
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

  test('高敏权限默认关闭，启停与升级只保留仍声明的授权', () async {
    final store = ExtStore.instance;
    String raw(int version, List<String> codes) => jsonEncode({
      'schemaVersion': 1,
      'id': 'demo.test',
      'name': '测试',
      'version': '$version.0.0',
      'uiHtml': '<html></html>',
      'permissions': ['storage', ...codes],
    });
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

    final first = await store.installWithResult(_ver100Json);
    expect(first.outcome, ExtInstallOutcome.installed);
    expect(first.changed, isTrue);
    expect(first.previousVersion, isNull);

    await store.setEnabled('com.litang.ext.ver', false);

    // 同版本且指纹一致：跳过落盘
    final dup = await store.installWithResult(_ver100Json);
    expect(dup.outcome, ExtInstallOutcome.unchanged);
    expect(dup.changed, isFalse);
    expect(dup.record.enabled, isFalse);

    // 升级：直接覆盖并保留原停用状态
    final up = await store.installWithResult(_ver110Json);
    expect(up.outcome, ExtInstallOutcome.upgraded);
    expect(up.changed, isTrue);
    expect(up.previousVersion, '1.0.0');
    expect(up.record.package.version, '1.1.0');
    expect(up.record.enabled, isFalse);

    // 降级覆盖
    final down = await store.installWithResult(_ver100Json);
    expect(down.outcome, ExtInstallOutcome.downgraded);
    expect(down.changed, isTrue);
    expect(down.previousVersion, '1.1.0');
    expect(down.record.package.version, '1.0.0');

    // 同版本但内容指纹不同：直接覆盖
    final rebuilt = await store.installWithResult(_ver100ModifiedJson);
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
