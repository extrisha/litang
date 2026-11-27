import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/ecard/rsa_oaep.dart';
import 'package:project_usst/data/ext/ext_models.dart';
import 'package:project_usst/data/ext/ext_verifier.dart';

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

/// 由 `tools/plugin/pack.mjs` 使用对应 RSA-3072 私钥真实签发的测试信封。
const String _validEnvelopeJson =
    r'{"format":"ltplug","keyId":"test-2026","payload":"{\"schemaVersion\":1,\"id\":\"com.litang.ext.test\",\"name\":\"测试扩展\",\"version\":\"1.0.0\",\"minHostApi\":1,\"description\":\"用于单测与验签验证\",\"permissions\":[\"net:tronclass\",\"storage\",\"notify\",\"location\"],\"hooks\":[\"rollcall.resolveLocation\"],\"workerHtml\":\"<html><body><script>console.log(1)</script></body></html>\",\"uiHtml\":\"<html><body><h1>Hello</h1></body></html>\"}","signature":"hOwSKfCokTDDSZujvxfiNQA6PCd9WLQN4OJTnPfx7S6SiH3WNE4E9/semt4G4YxKH30FJNTnQlI7Ky6DJm/b08e58FWUIzNlb8/7FNvVTKfWCzGWJcmmTfH5hXMAxeGvjW8kkYuHUpZpUvY2yI1kVS6pwHZQU4Ze4qJi0NB4wo7qbBD3PFjrVrv6v8gbG++6KQmgbPK2YyAsUPdenb0rHZ8jznFsUEq/U9tb9Pv/s9OBlIoTnLfqqLJsxA747Slz1QZPZYRF11E/ms4C367/I7K11o9Peu8tMZjOLy4Q235ETSxP90zv4yj4EGZX41n9zqfCD5Mv2Y0i2NCX7a1LzqhLsiOloGIEpsUMAmF/bed52q+R/4hVBOX1AafBR1wa6mFooLUGDKleBcuIyn2CeoFbK+MUg6fUZUYZa3h0GZhMM5+I2fPyno1Sasy6hz8HsZcGzikngbFVwMtU8j7LVgOqLvIziBJRBEjbes6+a/o8zOiEhZ1eCFBg4cgGy3ye"}';

const Map<String, String> _trustedKeys = <String, String>{
  _testKeyId: _testPublicKeyPem,
};

void main() {
  test('真实 Node.js 签发的 .ltplug 信封通过验签与解析', () {
    final pkg = ExtVerifier.verifyAndParse(
      _validEnvelopeJson,
      trustedKeys: _trustedKeys,
    );

    expect(pkg.id, 'com.litang.ext.test');
    expect(pkg.name, '测试扩展');
    expect(pkg.version, '1.0.0');
    expect(pkg.minHostApi, 1);
    expect(pkg.keyId, _testKeyId);
    expect(pkg.hasWorker, isTrue);
    expect(pkg.hasUi, isTrue);
    expect(
      pkg.permissions,
      containsAll(<ExtPermission>[
        ExtPermission.netTronclass,
        ExtPermission.storage,
        ExtPermission.notify,
        ExtPermission.location,
      ]),
    );
    expect(pkg.hooks, contains('rollcall.resolveLocation'));
    expect(pkg.sha256Fingerprint.length, 64);
  });

  test('篡改 payload 后验签立即拒绝', () {
    final map = Map<String, dynamic>.from(
      jsonDecode(_validEnvelopeJson) as Map,
    );
    map['payload'] = (map['payload'] as String).replaceFirst('1.0.0', '1.0.1');

    expect(
      () => ExtVerifier.verifyAndParse(
        jsonEncode(map),
        trustedKeys: _trustedKeys,
      ),
      throwsA(
        isA<ExtException>().having((e) => e.needsRelogin, 'auth', isTrue),
      ),
    );
  });

  test('篡改 signature 后验签拒绝', () {
    final map = Map<String, dynamic>.from(
      jsonDecode(_validEnvelopeJson) as Map,
    );
    final sig = map['signature'] as String;
    map['signature'] = (sig.startsWith('A') ? 'B' : 'A') + sig.substring(1);

    expect(
      () => ExtVerifier.verifyAndParse(
        jsonEncode(map),
        trustedKeys: _trustedKeys,
      ),
      throwsA(isA<ExtException>()),
    );
  });

  test('未知 keyId 或空公钥表均拒绝', () {
    expect(
      () => ExtVerifier.verifyAndParse(
        _validEnvelopeJson,
        trustedKeys: const <String, String>{},
      ),
      throwsA(isA<ExtException>()),
    );
    expect(
      () => ExtVerifier.verifyAndParse(
        _validEnvelopeJson,
        trustedKeys: const <String, String>{'other': _testPublicKeyPem},
      ),
      throwsA(isA<ExtException>()),
    );
  });

  test('超出 2 MB 上限拒绝', () {
    final huge = ' ' * (kExtMaxPackageBytes + 1);
    expect(
      () => ExtVerifier.verifyAndParse(huge, trustedKeys: _trustedKeys),
      throwsA(isA<ExtException>()),
    );
  });

  group('载荷字段契约校验（在合法签名信封之外验证模型约束）', () {
    ExtPackage parsePayload(Map<String, dynamic> payload) =>
        ExtPackage.fromPayloadMap(
          payload,
          keyId: _testKeyId,
          rawEnvelopeJson: '{}',
          sha256Fingerprint: '0' * 64,
        );

    Map<String, dynamic> validPayload() => <String, dynamic>{
      'schemaVersion': 1,
      'id': 'com.litang.ext.sample',
      'name': '示例',
      'version': '1.0.0',
      'minHostApi': 1,
      'permissions': <String>['storage'],
      'hooks': <String>['rollcall.resolveLocation'],
      'uiHtml': '<html></html>',
    };

    test('非法 id（路径穿越）拒绝', () {
      final p = validPayload()..['id'] = '../evil';
      expect(() => parsePayload(p), throwsA(isA<ExtException>()));
    });

    test('不支持的 schemaVersion 或过高 minHostApi 拒绝', () {
      expect(
        () => parsePayload(validPayload()..['schemaVersion'] = 2),
        throwsA(isA<ExtException>()),
      );
      expect(
        () => parsePayload(validPayload()..['minHostApi'] = 99),
        throwsA(isA<ExtException>()),
      );
    });

    test('未知权限拒绝', () {
      final p = validPayload()..['permissions'] = <String>['read_passwords'];
      expect(() => parsePayload(p), throwsA(isA<ExtException>()));
    });

    test('workerHtml 与 uiHtml 同为空时拒绝', () {
      final p = validPayload()..remove('uiHtml');
      expect(() => parsePayload(p), throwsA(isA<ExtException>()));
    });
  });

  test('内置受信任公钥格式合法，且本地打包的扩展包可通过真实验签', () {
    expect(ExtVerifier.trustedPublicKeys, isNotEmpty);
    for (final pem in ExtVerifier.trustedPublicKeys.values) {
      final key = RsaOaep.parseSpki(pem);
      expect(key.byteLength, greaterThanOrEqualTo(256));
    }

    final localPkg = File('scratch/rollcall_plugin/litang-rollcall.ltplug');
    if (localPkg.existsSync()) {
      final pkg = ExtVerifier.verifyAndParse(localPkg.readAsStringSync());
      expect(pkg.id, 'com.litang.ext.rollcall');
      expect(pkg.isNativeUi, isTrue);
      expect(pkg.hasWorker, isTrue);
      expect(pkg.hasUi, isTrue);
      expect(pkg.hasWebUi, isFalse);
      expect(pkg.cardSlots, contains(kExtCardSlotProfile));
      expect(pkg.hooks, contains('rollcall.resolveLocation'));
    }

    final forumPkgFile = File('scratch/forum_plugin/litang-forum.ltplug');
    if (forumPkgFile.existsSync()) {
      final forumPkg = ExtVerifier.verifyAndParse(
        forumPkgFile.readAsStringSync(),
      );
      expect(forumPkg.id, 'com.litang.ext.forum');
      expect(forumPkg.isNativeUi, isTrue);
      expect(forumPkg.hasWorker, isTrue);
      expect(forumPkg.hasUi, isTrue);
      expect(forumPkg.hasWebUi, isFalse);
      expect(forumPkg.navSlot?.slot, kExtNavSlot3);
    }
  });

  group('Host API v3 uiMode / cardSlots 契约校验', () {
    ExtPackage parsePayload(Map<String, dynamic> payload) =>
        ExtPackage.fromPayloadMap(
          payload,
          keyId: _testKeyId,
          rawEnvelopeJson: '{}',
          sha256Fingerprint: '0' * 64,
        );

    test('native 模式支持省略 uiHtml 并接管 navSlot 与 cardSlots', () {
      final pkg = parsePayload(<String, dynamic>{
        'schemaVersion': 1,
        'id': 'com.litang.ext.native',
        'name': '原生扩展',
        'version': '2.0.0',
        'minHostApi': 3,
        'uiMode': 'native',
        'cardSlots': <String>[kExtCardSlotLife, kExtCardSlotProfile],
        'navSlot': <String, dynamic>{
          'slot': kExtNavSlot3,
          'label': '理评',
          'icon': 'rate_review',
        },
        'workerHtml': '<html><body>worker</body></html>',
      });
      expect(pkg.isNativeUi, isTrue);
      expect(pkg.hasUi, isTrue);
      expect(pkg.hasWebUi, isFalse);
      expect(
        pkg.cardSlots,
        containsAll(<String>[kExtCardSlotLife, kExtCardSlotProfile]),
      );
    });

    test('非法 uiMode、缺失 workerHtml 或非法 cardSlots 均拒绝', () {
      expect(
        () => parsePayload(<String, dynamic>{
          'schemaVersion': 1,
          'id': 'com.litang.ext.badmode',
          'name': 'Bad',
          'version': '1.0.0',
          'uiMode': 'flutter',
          'workerHtml': '<html></html>',
        }),
        throwsA(isA<ExtException>()),
      );
      expect(
        () => parsePayload(<String, dynamic>{
          'schemaVersion': 1,
          'id': 'com.litang.ext.noworker',
          'name': 'NoWorker',
          'version': '1.0.0',
          'uiMode': 'native',
          'uiHtml': '<html></html>',
        }),
        throwsA(isA<ExtException>()),
      );
      expect(
        () => parsePayload(<String, dynamic>{
          'schemaVersion': 1,
          'id': 'com.litang.ext.badcard',
          'name': 'BadCard',
          'version': '1.0.0',
          'uiMode': 'native',
          'cardSlots': <String>['unknown.slot'],
          'workerHtml': '<html></html>',
        }),
        throwsA(isA<ExtException>()),
      );
    });
  });
}
