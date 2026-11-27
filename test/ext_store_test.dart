import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/ext/ext_models.dart';
import 'package:project_usst/data/ext/ext_store.dart';

const String _testKeyId = 'test-2026';

const String _testPublicKeyPem = '''
-----BEGIN PUBLIC KEY-----
MIIBojANBgkqhkiG9w0BAQEFAAOCAY8AMIIBigKCAYEAxjt0C9W6NryeGP9bztLN
j2AscN1e66NGCc8+QKkvmXTJbNsgfqSiabyLkOJp58kURLpfBuXY/Yz2u71s5SIT
nXKVfk70/5t2SFLr3GZBiex2VZjLIq7WlOhJO8t3U5hTmh76YRV14fFNiAw56Xuh
Qrs39TFkKcxvU9UMABNAPS+148YgT/ZLwWxiWLdlNOUxx47UMtMZ/A+8Q+Ekp16B
mVRksODeTifoU09svmMMkNNx393w5ugJOAwPl27NGmBGOfBKXpFY23Efdxe/WY3q
Le1IiN9Txs9CjRn0lQvvr6tgYmopslWYmFJndmsFYZooC98vY1Oysvh0pmE/IJHa
V2zPbzOh6rCVyixz96aDrj3MQ/7rZD1P1KlCxeAEebdZ3Jh4r5PRIh046Er79Osy
DRpDahZzKFVXiRub4JIB2mMSvhkgIHvh/CFI7RDtSSjPaJ5EF17aa/gTHrVbsIEc
WpMdj0lVNOBBc7B7dZLmBFhGU8EuYy2b16Pl9hdF9BylAgMBAAE=
-----END PUBLIC KEY-----
''';

const String _validEnvelopeJson =
    r'{"format":"ltplug","keyId":"test-2026","payload":"{\"schemaVersion\":1,\"id\":\"com.litang.ext.test\",\"name\":\"测试扩展\",\"version\":\"1.0.0\",\"minHostApi\":1,\"description\":\"用于单测与验签验证\",\"permissions\":[\"net:tronclass\",\"storage\",\"notify\",\"location\"],\"hooks\":[\"rollcall.resolveLocation\"],\"workerHtml\":\"<html><body><script>console.log(1)</script></body></html>\",\"uiHtml\":\"<html><body><h1>Hello</h1></body></html>\"}","signature":"hOwSKfCokTDDSZujvxfiNQA6PCd9WLQN4OJTnPfx7S6SiH3WNE4E9/semt4G4YxKH30FJNTnQlI7Ky6DJm/b08e58FWUIzNlb8/7FNvVTKfWCzGWJcmmTfH5hXMAxeGvjW8kkYuHUpZpUvY2yI1kVS6pwHZQU4Ze4qJi0NB4wo7qbBD3PFjrVrv6v8gbG++6KQmgbPK2YyAsUPdenb0rHZ8jznFsUEq/U9tb9Pv/s9OBlIoTnLfqqLJsxA747Slz1QZPZYRF11E/ms4C367/I7K11o9Peu8tMZjOLy4Q235ETSxP90zv4yj4EGZX41n9zqfCD5Mv2Y0i2NCX7a1LzqhLsiOloGIEpsUMAmF/bed52q+R/4hVBOX1AafBR1wa6mFooLUGDKleBcuIyn2CeoFbK+MUg6fUZUYZa3h0GZhMM5+I2fPyno1Sasy6hz8HsZcGzikngbFVwMtU8j7LVgOqLvIziBJRBEjbes6+a/o8zOiEhZ1eCFBg4cgGy3ye"}';

const Map<String, String> _trustedKeys = <String, String>{
  _testKeyId: _testPublicKeyPem,
  'ver-2026': '-----BEGIN PUBLIC KEY-----\nMIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEArCLHC0X1xbS6ysur/igR\n3t0HQozyog76qlw02m3hOd1CFZpXcNvSjt3zmKtyyLqofOc7Htwva8lD9BVDHghE\nak1r2GhvVKOsTCLUMMsJuDLGTRF9sjffZPQl1LqiQIGIeL8rcNX9kzOCtu0VMWrP\nYAl7NaTtZe8zKMO4Ud6sSnGhUBKs0jXMIieki7X/jZbBwlMN5Hs+28NUx8VBPiGV\nGsBh+tvl09i13TQ/ooHQnh1oQlHACx9elG5Pe5C1y+HdMeo0zChI+O3L6wMcIcjn\njDGl9vrVkDaxdFk/RglrbAoveaA8cYz44DEqMJtLwhvI/D8WulcY/5CXSbnhdyw9\nBQIDAQAB\n-----END PUBLIC KEY-----',
};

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
  });

  tearDown(() {
    ExtStore.directoryOverride = null;
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  test('安装、重载二次验签、启停状态持久化、卸载', () async {
    final store = ExtStore.instance;
    final installed = await store.install(
      _validEnvelopeJson,
      trustedKeys: _trustedKeys,
    );
    expect(installed.id, 'com.litang.ext.test');
    expect(installed.enabled, isTrue);

    await store.setEnabled(installed.id, false);
    final reloaded = await store.loadAll(trustedKeys: _trustedKeys);
    expect(reloaded, hasLength(1));
    expect(reloaded.first.enabled, isFalse);

    // 覆盖升级保留原停用状态
    final upgraded = await store.install(
      _validEnvelopeJson,
      trustedKeys: _trustedKeys,
    );
    expect(upgraded.enabled, isFalse);

    await store.uninstall(installed.id);
    expect(await store.loadAll(trustedKeys: _trustedKeys), isEmpty);
  });

  test('磁盘上的 .ltplug 被篡改后 loadAll 自动拒绝加载', () async {
    final store = ExtStore.instance;
    final installed = await store.install(
      _validEnvelopeJson,
      trustedKeys: _trustedKeys,
    );

    final file = File(
      '${tempDir.path}${Platform.pathSeparator}ext${Platform.pathSeparator}${installed.id}.ltplug',
    );
    final map = Map<String, dynamic>.from(
      jsonDecode(await file.readAsString()) as Map,
    );
    map['payload'] = (map['payload'] as String).replaceFirst('Hello', 'Evil');
    await file.writeAsString(jsonEncode(map));

    final reloaded = await store.loadAll(trustedKeys: _trustedKeys);
    expect(reloaded, isEmpty);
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

    final first = await store.installWithResult(
      _ver100Json,
      trustedKeys: _trustedKeys,
    );
    expect(first.outcome, ExtInstallOutcome.installed);
    expect(first.changed, isTrue);
    expect(first.previousVersion, isNull);

    await store.setEnabled('com.litang.ext.ver', false);

    // 同版本且指纹一致：跳过落盘
    final dup = await store.installWithResult(
      _ver100Json,
      trustedKeys: _trustedKeys,
    );
    expect(dup.outcome, ExtInstallOutcome.unchanged);
    expect(dup.changed, isFalse);
    expect(dup.record.enabled, isFalse);

    // 升级：直接覆盖并保留原停用状态
    final up = await store.installWithResult(
      _ver110Json,
      trustedKeys: _trustedKeys,
    );
    expect(up.outcome, ExtInstallOutcome.upgraded);
    expect(up.changed, isTrue);
    expect(up.previousVersion, '1.0.0');
    expect(up.record.package.version, '1.1.0');
    expect(up.record.enabled, isFalse);

    // 降级覆盖
    final down = await store.installWithResult(
      _ver100Json,
      trustedKeys: _trustedKeys,
    );
    expect(down.outcome, ExtInstallOutcome.downgraded);
    expect(down.changed, isTrue);
    expect(down.previousVersion, '1.1.0');
    expect(down.record.package.version, '1.0.0');

    // 同版本但内容指纹不同：直接覆盖
    final rebuilt = await store.installWithResult(
      _ver100ModifiedJson,
      trustedKeys: _trustedKeys,
    );
    expect(rebuilt.outcome, ExtInstallOutcome.reinstalled);
    expect(rebuilt.changed, isTrue);
    expect(rebuilt.record.package.uiHtml, '<html>v1b</html>');
  });
}
