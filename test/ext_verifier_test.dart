import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/ext/ext_models.dart';
import 'package:project_usst/data/ext/ext_verifier.dart';
import 'package:project_usst/data/ext/ml_dsa_65.dart';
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


const String _hybridKeyId = 'test-pqc-2026';

const String _hybridRsaPubPem = '''
-----BEGIN PUBLIC KEY-----
MIIBojANBgkqhkiG9w0BAQEFAAOCAY8AMIIBigKCAYEAwNEfL2BkTQZxhyZ7XJlZ
039kTq3a1ETcV6jn7ng36GgWKfqdmgRrlJIWJ+sjZ2+ghTngvQlMolzGYSJ9Qi9O
Z2q2KdzA65hRvoavVkU3TuXsSzV5UYyGh7usC0SfyH5uSEi5rBejQrtz96/GiyLU
b/sxAnOcb3+ZKpiNE4uwVWZCQ+7ASJ9Bmw6TiXcMh3zOQ4+t+GmLEFmnBre6xo0X
j3Y7eHom7Wu4iUWDz+tZ7Kjoyp8l0pzaxbDdaYVfBo5NaKKGV1Wa5u4YinhlHT3h
a25E2POWk0sE9N6dlhYIUXF1d27YunM/Fp29Yfnc172hx0PtsMB2C5TyZgQ3sFxO
M2UWDgnRqT7CBk3idZeGx9slBNwQLHXsjguBK9uzvpIoTOG2FLP2V4M2rnIGGbyx
K+emxU100wB322caFEKhWJwwpD77Jl1p+IBr+0AJnbzmf30dPyzBCvwTX/1RKOM+
ECUlGr+4bqpoKMVwpNv+Sw2vNNTwG5Vw+/F3BmR5a+UvAgMBAAE=
-----END PUBLIC KEY-----
''';

const String _hybridPqPubPem = '''
-----BEGIN PUBLIC KEY-----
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
oR0J7RQA
-----END PUBLIC KEY-----
''';

const String _hybridEnvelopeJson = "{\"format\":\"ltplug\",\"keyId\":\"test-pqc-2026\",\"payload\":\"{\\\"schemaVersion\\\":1,\\\"id\\\":\\\"com.litang.ext.pqc\\\",\\\"name\\\":\\\"抗量子测试扩展\\\",\\\"version\\\":\\\"1.0.0\\\",\\\"minHostApi\\\":1,\\\"permissions\\\":[\\\"storage\\\"],\\\"hooks\\\":[\\\"demo.hook\\\"],\\\"uiHtml\\\":\\\"<html><body><h1>PQC</h1></body></html>\\\"}\",\"signature\":\"uozOzAf67YJORSUj6yvaoX29u+irsSrwP86uO0TyxhZ/jCgCQR3FKbc5kQSeKIjHY9gMVI1ZNXX+cC71I5JQN3eWdzsQ6q+vzCYDM7JY2u0Li02zTWL8OmYOQuLNv+O14qFLuCxvYrhhpxoSAgyn3BTEi7kwXv+RkbdF0ZEIgiFljoVHnezsoT84tDdsuAgr+Ib0hFV8fpSEV+ftQqGcC/ZzQRjOi+e5psZTRuY+tcHj81Md5cp4uL1h9up/rGXtoDsruAtyVKmEzXOXxaaF/lwbYCGXfRIJZLflOAW8Glpj6CPmrBG9E12rnSlBw8QxVYHL+iH9nz5zRXErPxr4Fxqen0qkfk7MNXDSt1xB/kWpQphrXjeCNeszRK5ASEem6YfHHEP3t7dyin40jjBDJJa7IJUiugVk26j9AWYYX9OKeb91HPs746cxkejNqWRDE4XGuO8NfVv+4Q6uABCYccL+Dq1mJSWJNiEGzmICIJ0rJ2gGUGH4sGQD69cDCFPv\",\"pqAlg\":\"ml-dsa-65\",\"pqSignature\":\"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\"}";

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

  group('RSA-3072 + ML-DSA-65 混合抗量子验签', () {
    const rsaKeys = <String, String>{_hybridKeyId: _hybridRsaPubPem};
    const pqKeys = <String, String>{_hybridKeyId: _hybridPqPubPem};

    test('双签信封通过 RSA-3072 与 ML-DSA-65 双重校验', () {
      final pkg = ExtVerifier.verifyAndParse(
        _hybridEnvelopeJson,
        trustedKeys: rsaKeys,
        trustedPqKeys: pqKeys,
      );
      expect(pkg.id, 'com.litang.ext.pqc');
      expect(pkg.keyId, _hybridKeyId);
    });

    test('剥离 pqSignature 或 pqAlg（降级攻击）立即拒绝', () {
      final noSig = Map<String, dynamic>.from(
        jsonDecode(_hybridEnvelopeJson) as Map,
      )..remove('pqSignature');
      expect(
        () => ExtVerifier.verifyAndParse(
          jsonEncode(noSig),
          trustedKeys: rsaKeys,
          trustedPqKeys: pqKeys,
        ),
        throwsA(isA<ExtException>().having((e) => e.needsRelogin, 'auth', isTrue)),
      );

      final wrongAlg = Map<String, dynamic>.from(
        jsonDecode(_hybridEnvelopeJson) as Map,
      )..['pqAlg'] = 'none';
      expect(
        () => ExtVerifier.verifyAndParse(
          jsonEncode(wrongAlg),
          trustedKeys: rsaKeys,
          trustedPqKeys: pqKeys,
        ),
        throwsA(isA<ExtException>()),
      );
    });

    test('仅篡改 pqSignature 或仅篡改 RSA signature 均拒绝', () {
      final badPq = Map<String, dynamic>.from(
        jsonDecode(_hybridEnvelopeJson) as Map,
      );
      final pqSig = badPq['pqSignature'] as String;
      badPq['pqSignature'] = (pqSig.startsWith('A') ? 'B' : 'A') + pqSig.substring(1);
      expect(
        () => ExtVerifier.verifyAndParse(
          jsonEncode(badPq),
          trustedKeys: rsaKeys,
          trustedPqKeys: pqKeys,
        ),
        throwsA(isA<ExtException>()),
      );

      final badRsa = Map<String, dynamic>.from(
        jsonDecode(_hybridEnvelopeJson) as Map,
      );
      final rsaSig = badRsa['signature'] as String;
      badRsa['signature'] = (rsaSig.startsWith('A') ? 'B' : 'A') + rsaSig.substring(1);
      expect(
        () => ExtVerifier.verifyAndParse(
          jsonEncode(badRsa),
          trustedKeys: rsaKeys,
          trustedPqKeys: pqKeys,
        ),
        throwsA(isA<ExtException>()),
      );
    });

    test('篡改 payload 立即拒绝', () {
      final badPayload = Map<String, dynamic>.from(
        jsonDecode(_hybridEnvelopeJson) as Map,
      );
      badPayload['payload'] = (badPayload['payload'] as String).replaceFirst('1.0.0', '9.9.9');
      expect(
        () => ExtVerifier.verifyAndParse(
          jsonEncode(badPayload),
          trustedKeys: rsaKeys,
          trustedPqKeys: pqKeys,
        ),
        throwsA(isA<ExtException>()),
      );
    });

    test('内置所有受信任公钥均绑定合法 ML-DSA-65 后量子公钥', () {
      for (final keyId in ExtVerifier.trustedPublicKeys.keys) {
        final pqPem = ExtVerifier.trustedPqPublicKeys[keyId];
        expect(pqPem, isNotNull, reason: 'missing ML-DSA-65 key for $keyId');
        final parsed = MlDsa65.parseSpkiPem(pqPem!);
        expect(parsed.rawBytes.length, MlDsa65.publicKeyBytes);
      }
    });
  });
}
