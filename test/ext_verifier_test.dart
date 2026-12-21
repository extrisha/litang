import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/ext/ext_icons.dart';
import 'package:project_usst/data/ext/ext_models.dart';
import 'package:project_usst/data/ext/ext_verifier.dart';
import 'package:project_usst/pages/ext/ext_icon_registry.dart';

const String _testKeyId = 'test-2026';

String _validPayloadJson() => jsonEncode(<String, dynamic>{
  'schemaVersion': kExtSchemaVersion,
  'id': 'com.litang.ext.test',
  'name': '测试扩展',
  'version': '1.0.0',
  'minHostApi': kExtHostApiVersion,
  'description': '用于单测验证',
  'permissions': <String>['net:public', 'storage', 'notify', 'location'],
  'workerHtml': '<html><body><script>console.log(1)</script></body></html>',
  'uiHtml': '<html><body><h1>Hello</h1></body></html>',
});

String _validEnvelopeJson() => jsonEncode(<String, dynamic>{
  'format': 'ltplug',
  'keyId': _testKeyId,
  'payload': _validPayloadJson(),
});

void main() {
  test('统一图标注册表与 kExtAllowedIcons 双向完全一致', () {
    expect(kExtAllowedIcons.length, greaterThanOrEqualTo(70));
    expect(kExtIconRegistry.keys.toSet(), equals(kExtAllowedIcons));
  });

  test('兼容带 keyId 的信封并解析核心字段', () {
    final pkg = ExtVerifier.verifyAndParse(_validEnvelopeJson());

    expect(pkg.id, 'com.litang.ext.test');
    expect(pkg.name, '测试扩展');
    expect(pkg.version, '1.0.0');
    expect(pkg.minHostApi, kExtHostApiVersion);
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
    expect(pkg.sha256Fingerprint.length, 64);
  });

  test('无签名字符串、对象信封和纯 JSON 按原文计算指纹', () {
    final payload = _validPayloadJson();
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
  });

  test('拒绝旧 schemaVersion=1 并给出明确更新提示', () {
    final legacy = jsonEncode(<String, dynamic>{
      'schemaVersion': 1,
      'id': 'com.litang.ext.legacy',
      'name': '旧扩展',
      'version': '1.0.0',
      'uiHtml': '<html></html>',
    });
    expect(
      () => ExtVerifier.verifyAndParse(legacy),
      throwsA(
        isA<ExtException>().having(
          (e) => e.message,
          'message',
          contains('schemaVersion 2'),
        ),
      ),
    );
  });

  test('拒绝错误信封、畸形载荷和未知权限', () {
    for (final raw in [
      '[]',
      '{"format":"other","payload":{}}',
      '{"format":"ltplug","payload":"["}',
      '{"format":"ltplug","payload":[]}',
      '{"schemaVersion":2,"id":"abc","name":"a","version":"1","uiHtml":"a","permissions":["bad"]}',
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
      'schemaVersion': kExtSchemaVersion,
      'id': 'com.litang.ext.sample',
      'name': '示例',
      'version': '1.0.0',
      'minHostApi': kExtHostApiVersion,
      'permissions': <String>['storage'],
      'uiHtml': '<html></html>',
    };

    test('非法 id（路径穿越）拒绝', () {
      final p = validPayload()..['id'] = '../evil';
      expect(() => parsePayload(p), throwsA(isA<ExtException>()));
    });

    test('不支持的 schemaVersion 或非法 minHostApi 拒绝', () {
      expect(
        () => parsePayload(validPayload()..['schemaVersion'] = 3),
        throwsA(isA<ExtException>()),
      );
      expect(
        () => parsePayload(validPayload()..['schemaVersion'] = 2.9),
        throwsA(isA<ExtException>()),
      );
      expect(
        () => parsePayload(validPayload()..remove('minHostApi')),
        throwsA(isA<ExtException>()),
      );
      expect(
        () => parsePayload(validPayload()..['minHostApi'] = 1),
        throwsA(isA<ExtException>()),
      );
      expect(
        () => parsePayload(validPayload()..['minHostApi'] = 8.9),
        throwsA(isA<ExtException>()),
      );
      expect(
        () => parsePayload(validPayload()..['minHostApi'] = 9),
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

  group('Host API v8 契约校验', () {
    ExtPackage parsePayload(Map<String, dynamic> payload) =>
        ExtPackage.fromPayloadMap(
          payload,
          keyId: _testKeyId,
          rawEnvelopeJson: '{}',
          sha256Fingerprint: '0' * 64,
        );

    test('native 模式支持全部对称槽位与新增只读数据权限', () {
      expect(kExtHostApiVersion, 8);
      expect(kExtSchemaVersion, 2);
      final pkg = parsePayload(<String, dynamic>{
        'schemaVersion': kExtSchemaVersion,
        'id': 'com.litang.ext.native',
        'name': '原生扩展',
        'version': '2.0.0',
        'minHostApi': 8,
        'uiMode': 'native',
        'permissions': <String>[
          'data:profile',
          'data:calendar',
          'data:places',
          'data:notices',
          'data:courses',
          'data:courseHistory',
        ],
        'cardSlots': <String>[
          kExtCardSlotHome,
          kExtCardSlotLifeTop,
          kExtCardSlotLifeBottom,
          kExtCardSlotProfile,
        ],
        'navSlot': <String, dynamic>{
          'slot': kExtNavReselectToday,
          'label': '快捷动作',
          'icon': 'calendar',
        },
        'workerHtml': '<html><body>worker</body></html>',
      });
      expect(pkg.isNativeUi, isTrue);
      expect(pkg.hasUi, isTrue);
      expect(pkg.hasWebUi, isFalse);
      expect(
        pkg.highRiskPermissions,
        contains(ExtPermission.dataCourseHistory),
      );
      expect(
        pkg.cardSlots,
        containsAll(<String>[
          kExtCardSlotHome,
          kExtCardSlotLifeTop,
          kExtCardSlotLifeBottom,
          kExtCardSlotProfile,
        ]),
      );
    });

    test('拒绝旧槽位名 life.middleCards 与 nav.todayAction', () {
      expect(
        () => parsePayload(<String, dynamic>{
          'schemaVersion': kExtSchemaVersion,
          'id': 'com.litang.ext.oldslot',
          'name': 'Old',
          'version': '1.0.0',
          'uiMode': 'native',
          'cardSlots': <String>['life.middleCards'],
          'workerHtml': '<html></html>',
        }),
        throwsA(isA<ExtException>()),
      );
      expect(
        () => parsePayload(<String, dynamic>{
          'schemaVersion': kExtSchemaVersion,
          'id': 'com.litang.ext.oldnav',
          'name': 'Old',
          'version': '1.0.0',
          'uiMode': 'native',
          'navSlot': <String, dynamic>{
            'slot': 'nav.todayAction',
            'label': '快捷',
            'icon': 'qr_code',
          },
          'workerHtml': '<html></html>',
        }),
        throwsA(isA<ExtException>()),
      );
    });

    test('支持自定义插件图标（PNG/WebP/Emoji/内置图标名）并拒绝危险格式', () {
      Map<String, dynamic> validPayload() => <String, dynamic>{
        'schemaVersion': kExtSchemaVersion,
        'id': 'com.litang.ext.icon',
        'name': '图标示例',
        'version': '1.0.0',
        'minHostApi': 8,
        'uiHtml': '<html></html>',
      };

      const validPngDataUri =
          'data:image/png;base64,'
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';
      final webpBytes = <int>[
        0x52,
        0x49,
        0x46,
        0x46,
        0x04,
        0x00,
        0x00,
        0x00,
        0x57,
        0x45,
        0x42,
        0x50,
      ];
      final validWebpDataUri =
          'data:image/webp;base64,${base64Encode(webpBytes)}';

      expect(
        parsePayload(validPayload()..['icon'] = validPngDataUri).icon?.kind,
        ExtPackageIconKind.image,
      );
      expect(
        parsePayload(validPayload()..['icon'] = validWebpDataUri).icon?.kind,
        ExtPackageIconKind.image,
      );
      expect(
        parsePayload(
          validPayload()
            ..['icon'] = <String, dynamic>{'emoji': '🐱', 'role': 'grades'},
        ).icon?.kind,
        ExtPackageIconKind.emoji,
      );
      expect(
        parsePayload(validPayload()..['icon'] = 'palette').icon?.symbolName,
        'palette',
      );
      expect(
        parsePayload(
          validPayload()
            ..['icon'] = <String, dynamic>{'name': 'bolt', 'role': 'sport'},
        ).icon?.symbolName,
        'bolt',
      );
      expect(
        () => parsePayload(validPayload()..['minHostApi'] = 9),
        throwsA(isA<ExtException>()),
      );

      final fakePngUri =
          'data:image/png;base64,${base64Encode(utf8.encode('not-a-png'))}';
      for (final badIcon in <Object?>[
        'data:image/svg+xml;base64,PHN2Zz48L3N2Zz4=',
        'https://example.com/icon.png',
        fakePngUri,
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

    test('支持安全子域通配符 allowedHosts 并拒绝过宽通配', () {
      Map<String, dynamic> hostPayload(List<String> hosts) => <String, dynamic>{
        'schemaVersion': kExtSchemaVersion,
        'id': 'com.litang.ext.hosts',
        'name': '域名示例',
        'version': '1.0.0',
        'minHostApi': 8,
        'allowedHosts': hosts,
        'uiHtml': '<html></html>',
      };

      final pkg = parsePayload(
        hostPayload(const <String>[
          'media.example.edu.cn',
          '*.media.example.edu.cn',
          '*.example.edu.cn',
        ]),
      );
      expect(
        ExtPackage.isHostAllowed(
          'node1.media.example.edu.cn',
          pkg.allowedHosts,
        ),
        isTrue,
      );
      expect(
        ExtPackage.isHostAllowed('media.example.edu.cn', <String>{
          '*.media.example.edu.cn',
        }),
        isFalse,
      );
      for (final badHost in const <String>[
        '*.edu.cn',
        '*.com',
        '*.com.cn',
        '*.127.0.0.1',
        '*.localhost',
        '*.*.usst.edu.cn',
        '*',
        'localhost',
        '127.0.0.1',
      ]) {
        expect(
          () => parsePayload(hostPayload(<String>[badHost])),
          throwsA(isA<ExtException>()),
        );
      }
    });
  });
}
