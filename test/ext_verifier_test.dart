import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/ext/ext_models.dart';
import 'package:project_usst/data/ext/ext_verifier.dart';

const String _testKeyId = 'test-2026';

const String _validEnvelopeJson =
    r'{"format":"ltplug","keyId":"test-2026","payload":"{\"schemaVersion\":1,\"id\":\"com.litang.ext.test\",\"name\":\"测试扩展\",\"version\":\"1.0.0\",\"minHostApi\":1,\"description\":\"用于单测与验签验证\",\"permissions\":[\"net:public\",\"storage\",\"notify\",\"location\"],\"hooks\":[\"demo.hook\"],\"workerHtml\":\"<html><body><script>console.log(1)</script></body></html>\",\"uiHtml\":\"<html><body><h1>Hello</h1></body></html>\"}","signature":"LORwuYaCXjjxZhjNzSAXSBgcnNGX6rCd1dYtTNIhPh47NxrwYBVlYyUR/iQc7y9eViJ5yEFqhnptsXPOH/uxPhne7/75ZQQld47B/Z11yEoih/eANAIjmZ2QgTX3jSQeevN6AKLFXOdqkSy+ywLKcXBaYNSxLf5rPKAoLKDHpKM9+mKwScSDsTXuQ2M0gBjfi68/57smv/aDW0oJ/nmXE2X4WlGC+4XK13m9pASYYa6/eYBn8mjJNM/gFkUqZw6B1SLeLeQwrw06zuPGI+QLG3hLQi+LWRESoscFdbTjeRHb1XGlWUTtPjed99Ag/j/e71Pw/3VFHMfBaWTGQywNXlqzOFHGTv/5O4iDuFkr7OwTHZCpAVPvKidG9FmmHSrXWqTWk2LuoFxHJksSVy8+zyl5WKOYfA3qC99V0tibmAYZrG9cW7tq+YBbS/wXavQG9l3FCWWfP+LfhhFq36a/MwOOdnGHuwqyfC4E2ewP0s/Sj1xiGm0RqB343vnqxsDR"}';

void main() {
  test('兼容旧签名信封并保留 keyId', () {
    final pkg = ExtVerifier.verifyAndParse(_validEnvelopeJson);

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

  test('无签名字符串、对象信封和纯 JSON 按原文计算指纹', () {
    final legacy = jsonDecode(_validEnvelopeJson) as Map<String, dynamic>;
    final payload = legacy['payload'] as String;
    for (final raw in [
      payload,
      jsonEncode({'format': 'ltplug', 'payload': payload}),
      jsonEncode({
        'format': 'ltplug',
        'payload': jsonDecode(payload),
        'keyId': ' ',
      }),
    ]) {
      final pkg = ExtVerifier.verifyAndParse(raw);
      expect(pkg.id, 'com.litang.ext.test');
      expect(pkg.keyId, 'local');
      expect(pkg.rawEnvelopeJson, raw);
      expect(
        pkg.sha256Fingerprint,
        sha256.convert(utf8.encode(raw)).toString(),
      );
    }
    legacy['signature'] = 'ignored';
    expect(ExtVerifier.verifyAndParse(jsonEncode(legacy)).keyId, _testKeyId);
  });

  test('拒绝错误信封、畸形载荷和未知权限', () {
    for (final raw in [
      '[]',
      '{"format":"other","payload":{}}',
      '{"format":"ltplug","payload":"["}',
      '{"format":"ltplug","payload":[]}',
      '{"schemaVersion":1,"id":"abc","name":"a","version":"1","uiHtml":"a","permissions":["bad"]}',
    ]) {
      expect(
        () => ExtVerifier.verifyAndParse(raw),
        throwsA(isA<ExtException>()),
      );
    }
  });

  test('超出 2 MB 上限拒绝', () {
    final huge = ' ' * (kExtMaxPackageBytes + 1);
    expect(
      () => ExtVerifier.verifyAndParse(huge),
      throwsA(isA<ExtException>()),
    );
  });

  group('载荷字段契约校验', () {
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

    test('Host API v6 支持自定义插件图标（PNG/WebP/Emoji/内置图标名）并拒绝危险格式', () {
      expect(kExtHostApiVersion, 6);

      Map<String, dynamic> validPayload() => <String, dynamic>{
        'schemaVersion': 1,
        'id': 'com.litang.ext.icon',
        'name': '图标示例',
        'version': '1.0.0',
        'minHostApi': 6,
        'uiHtml': '<html></html>',
      };

      // 合法 1x1 透明 PNG
      const validPngDataUri =
          'data:image/png;base64,'
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';
      // 合法最小 WebP 头 (RIFF + size + WEBP)
      final webpBytes = <int>[
        0x52, 0x49, 0x46, 0x46, 0x04, 0x00, 0x00, 0x00,
        0x57, 0x45, 0x42, 0x50,
      ];
      final validWebpDataUri = 'data:image/webp;base64,${base64Encode(webpBytes)}';

      final pngPkg = parsePayload(
        validPayload()
          ..['minHostApi'] = 6
          ..['icon'] = validPngDataUri,
      );
      expect(pngPkg.icon?.kind, ExtPackageIconKind.image);
      expect(pngPkg.icon?.imageBytes, isNotEmpty);

      final webpPkg = parsePayload(validPayload()..['icon'] = validWebpDataUri);
      expect(webpPkg.icon?.kind, ExtPackageIconKind.image);

      final emojiPkg = parsePayload(
        validPayload()..['icon'] = <String, dynamic>{'emoji': '🐱', 'role': 'grades'},
      );
      expect(emojiPkg.icon?.kind, ExtPackageIconKind.emoji);
      expect(emojiPkg.icon?.emoji, '🐱');
      expect(emojiPkg.icon?.role, 'grades');

      final symPkg = parsePayload(validPayload()..['icon'] = 'palette');
      expect(symPkg.icon?.kind, ExtPackageIconKind.symbol);
      expect(symPkg.icon?.symbolName, 'palette');

      final symObjPkg = parsePayload(
        validPayload()..['icon'] = <String, dynamic>{'name': 'bolt', 'role': 'sport'},
      );
      expect(symObjPkg.icon?.kind, ExtPackageIconKind.symbol);
      expect(symObjPkg.icon?.symbolName, 'bolt');
      expect(symObjPkg.icon?.role, 'sport');

      // minHostApi 7 拒绝
      expect(
        () => parsePayload(validPayload()..['minHostApi'] = 7),
        throwsA(isA<ExtException>()),
      );

      // 非法图标均拒绝（SVG / 外链 / 假 PNG 头 / 超限 / 未知角色 / 未知符号 / 冲突字段）
      final fakePngUri = 'data:image/png;base64,${base64Encode(utf8.encode('not-a-png'))}';
      final oversizedPng = List<int>.filled(kExtMaxIconBytes + 1, 0)
        ..setRange(0, 8, const <int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
      final oversizedUri = 'data:image/png;base64,${base64Encode(oversizedPng)}';

      for (final badIcon in <Object?>[
        'data:image/svg+xml;base64,PHN2Zz48L3N2Zz4=',
        'https://example.com/icon.png',
        fakePngUri,
        oversizedUri,
        'not_in_whitelist',
        <String, dynamic>{'emoji': '🐱', 'name': 'palette'},
        <String, dynamic>{'emoji': '🐱', 'role': 'evilRole'},
        <String, dynamic>{'name': 'evil_icon'},
        <String, dynamic>{},
        123,
      ]) {
        expect(
          () => parsePayload(validPayload()..['icon'] = badIcon),
          throwsA(isA<ExtException>()),
          reason: '应拒绝非法图标配置: $badIcon',
        );
      }
    });
  });
}
