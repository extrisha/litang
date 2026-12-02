import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/ext/ext_models.dart';
import 'package:project_usst/data/ext/ext_verifier.dart';
import 'package:project_usst/data/ext/rsa_spki.dart';

const String _testKeyId = 'test-2026';

const String _testPublicKeyPem = '''
-----BEGIN PUBLIC KEY-----
MIIBojANBgkqhkiG9w0BAQEFAAOCAY8AMIIBigKCAYEAicM2IdjZO7INJgprtuCL
9CsaZ+PlGcLj5N96rvjpd1YjCkWOcQ7DspIvUHNsQMgvGTguEzLMFSZ466FokTOQ
YG127iVcqy6ReAT+fFbMvlWiVHljDZsW2TAvVZiTxPnytAMHD2r7Ihu1Ekg7qfAo
8gDk6wkbUKb9cdOvce6jsGjjFnSzv68JOSSXYfW+CVdSJikAzebF3E1ysjRZM65i
euwWD+2wOBq4L0kQAuW6O6kTu5V3ziB3IWasQQ0Y3d3f1ethBv06scyxNsXWAWP7
VtyQRGrncTi9qpae/vm1QpC+WXGUjN5KXSEi+6YEgYOgj2ak9EMiHqLryKE5Z2WY
KtYspwZZUjfZ5xBS5ycTLm2nK8Gu6uHONaG2NqDcfXXAvGHaVDmZZzJi8zZWK7yj
0E1MSTXUJQpnIXDfRjvrHp+kKAe9+t+8xsCOWQDt8JTM08XDWQKt/wXVVRvAq7me
ohhylUWGxQnCw7iuS7viUW3E/V0HKAd0ekQI34eeFAK1AgMBAAE=
-----END PUBLIC KEY-----
''';

/// 由 `tools/plugin/pack.mjs` 使用对应 RSA-3072 私钥真实签发的测试信封。
const String _validEnvelopeJson =
    r'{"format":"ltplug","keyId":"test-2026","payload":"{\"schemaVersion\":1,\"id\":\"com.litang.ext.test\",\"name\":\"测试扩展\",\"version\":\"1.0.0\",\"minHostApi\":1,\"description\":\"用于单测与验签验证\",\"permissions\":[\"net:public\",\"storage\",\"notify\",\"location\"],\"hooks\":[\"demo.hook\"],\"workerHtml\":\"<html><body><script>console.log(1)</script></body></html>\",\"uiHtml\":\"<html><body><h1>Hello</h1></body></html>\"}","signature":"LORwuYaCXjjxZhjNzSAXSBgcnNGX6rCd1dYtTNIhPh47NxrwYBVlYyUR/iQc7y9eViJ5yEFqhnptsXPOH/uxPhne7/75ZQQld47B/Z11yEoih/eANAIjmZ2QgTX3jSQeevN6AKLFXOdqkSy+ywLKcXBaYNSxLf5rPKAoLKDHpKM9+mKwScSDsTXuQ2M0gBjfi68/57smv/aDW0oJ/nmXE2X4WlGC+4XK13m9pASYYa6/eYBn8mjJNM/gFkUqZw6B1SLeLeQwrw06zuPGI+QLG3hLQi+LWRESoscFdbTjeRHb1XGlWUTtPjed99Ag/j/e71Pw/3VFHMfBaWTGQywNXlqzOFHGTv/5O4iDuFkr7OwTHZCpAVPvKidG9FmmHSrXWqTWk2LuoFxHJksSVy8+zyl5WKOYfA3qC99V0tibmAYZrG9cW7tq+YBbS/wXavQG9l3FCWWfP+LfhhFq36a/MwOOdnGHuwqyfC4E2ewP0s/Sj1xiGm0RqB343vnqxsDR"}';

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
        ExtPermission.netPublic,
        ExtPermission.storage,
        ExtPermission.notify,
        ExtPermission.location,
      ]),
    );
    expect(pkg.hooks, contains('demo.hook'));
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
      'hooks': <String>['demo.hook'],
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
      final legacy = validPayload()
        ..['permissions'] = <String>['net:legacy_scope'];
      expect(() => parsePayload(legacy), throwsA(isA<ExtException>()));
    });

    test('workerHtml 与 uiHtml 同为空时拒绝', () {
      final p = validPayload()..remove('uiHtml');
      expect(() => parsePayload(p), throwsA(isA<ExtException>()));
    });
  });

  test('内置受信任公钥格式合法', () {
    expect(ExtVerifier.trustedPublicKeys, isNotEmpty);
    for (final pem in ExtVerifier.trustedPublicKeys.values) {
      final key = RsaSpki.parse(pem);
      expect(key.byteLength, greaterThanOrEqualTo(256));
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
          'label': '示例扩展',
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

    test('Host API v4 支持 net:fetch / auth:sso / web:auth 与 life.topCards', () {
      final pkg = parsePayload(<String, dynamic>{
        'schemaVersion': 1,
        'id': 'com.litang.ext.v4',
        'name': 'v4扩展',
        'version': '1.0.0',
        'minHostApi': 4,
        'uiMode': 'native',
        'permissions': <String>['net:fetch', 'auth:sso', 'web:auth', 'storage'],
        'allowedHosts': <String>['example.usst.edu.cn'],
        'cardSlots': <String>[kExtCardSlotLifeTop],
        'workerHtml': '<html><body>worker</body></html>',
      });
      expect(pkg.minHostApi, 4);
      expect(pkg.hasPermission(ExtPermission.netFetch), isTrue);
      expect(pkg.hasPermission(ExtPermission.authSso), isTrue);
      expect(pkg.hasPermission(ExtPermission.webAuth), isTrue);
      expect(pkg.cardSlots, contains(kExtCardSlotLifeTop));
    });
  });
}
