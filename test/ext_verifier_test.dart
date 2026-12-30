import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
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
        () => parsePayload(
          validPayload()..['minHostApi'] = kExtHostApiVersion + 1,
        ),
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
      expect(kExtHostApiVersion, 10);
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
        () => parsePayload(
          validPayload()..['minHostApi'] = kExtHostApiVersion + 1,
        ),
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

  group('Host API v9 多文件 ZIP .ltplug 归档校验', () {
    Uint8List buildZip(Map<String, List<int>> files) {
      final archive = Archive();
      for (final entry in files.entries) {
        archive.addFile(ArchiveFile.bytes(entry.key, entry.value));
      }
      return Uint8List.fromList(ZipEncoder().encode(archive));
    }

    final png1x1Bytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
    );

    Map<String, dynamic> validArchiveManifest({int minHostApi = 9}) =>
        <String, dynamic>{
          'schemaVersion': kExtSchemaVersion,
          'id': 'com.litang.ext.b40',
          'name': '学术 B40',
          'version': '1.0.0',
          'minHostApi': minHostApi,
          'description': '携带第三方库与美术素材的 ZIP 扩展',
          'icon': 'icon.png',
          'permissions': <String>['storage'],
          'worker': 'worker.html',
          'ui': 'dist/ui.html',
        };

    test('解析合法 ZIP 多文件包并识别入口、图标与资源清单', () {
      final zipBytes = buildZip(<String, List<int>>{
        'manifest.json': utf8.encode(jsonEncode(validArchiveManifest())),
        'icon.png': png1x1Bytes,
        'worker.html': utf8.encode('<html><body>worker</body></html>'),
        'dist/ui.html': utf8.encode(
          '<html><body><script src="./vendor/chart.js"></script></body></html>',
        ),
        'dist/vendor/chart.js': utf8.encode('window.Chart = {};'),
        'assets/bg.webp': <int>[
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
        ],
      });

      expect(ExtVerifier.isZipBytes(zipBytes), isTrue);
      final verified = ExtVerifier.verifyAndParseArchive(zipBytes);
      final pkg = verified.package;
      expect(pkg.isArchive, isTrue);
      expect(pkg.id, 'com.litang.ext.b40');
      expect(pkg.minHostApi, 9);
      expect(pkg.workerEntryPath, 'worker.html');
      expect(pkg.uiEntryPath, 'dist/ui.html');
      expect(pkg.icon?.kind, ExtPackageIconKind.image);
      expect(pkg.packageByteLength, zipBytes.length);
      expect(
        pkg.assetEntries.map((e) => e.path),
        containsAll(<String>[
          'assets/bg.webp',
          'dist/ui.html',
          'dist/vendor/chart.js',
          'icon.png',
          'worker.html',
        ]),
      );
      expect(pkg.sha256Fingerprint, sha256.convert(zipBytes).toString());
    });

    test('ZIP 归档要求 minHostApi 至少为 9，旧 v8 JSON 包仍无缝兼容', () {
      final oldMinZip = buildZip(<String, List<int>>{
        'manifest.json': utf8.encode(
          jsonEncode(validArchiveManifest(minHostApi: 8)),
        ),
        'icon.png': png1x1Bytes,
        'worker.html': utf8.encode('<html></html>'),
        'dist/ui.html': utf8.encode('<html></html>'),
      });
      expect(
        () => ExtVerifier.verifyAndParseBytes(oldMinZip),
        throwsA(
          isA<ExtException>().having(
            (e) => e.message,
            'message',
            contains('v9'),
          ),
        ),
      );

      final v8Json = jsonEncode(<String, dynamic>{
        'schemaVersion': kExtSchemaVersion,
        'id': 'com.litang.ext.legacy8',
        'name': 'v8 JSON 扩展',
        'version': '1.0.0',
        'minHostApi': 8,
        'uiHtml': '<html></html>',
      });
      final parsed = ExtVerifier.verifyAndParseBytes(
        Uint8List.fromList(utf8.encode(v8Json)),
      );
      expect(parsed.isArchive, isFalse);
      expect(parsed.minHostApi, 8);
    });

    test('拒绝路径穿越、大小写冲突、符号链接与缺失 manifest.json 的 ZIP 包', () {
      final traversalZip = buildZip(<String, List<int>>{
        'manifest.json': utf8.encode(jsonEncode(validArchiveManifest())),
        'icon.png': png1x1Bytes,
        'worker.html': utf8.encode('<html></html>'),
        'dist/ui.html': utf8.encode('<html></html>'),
        '../escape.js': utf8.encode('alert(1)'),
      });
      expect(
        () => ExtVerifier.verifyAndParseArchive(traversalZip),
        throwsA(isA<ExtException>()),
      );

      final dupCaseZip = buildZip(<String, List<int>>{
        'manifest.json': utf8.encode(jsonEncode(validArchiveManifest())),
        'icon.png': png1x1Bytes,
        'worker.html': utf8.encode('<html></html>'),
        'dist/ui.html': utf8.encode('<html></html>'),
        'assets/Cover.png': png1x1Bytes,
        'assets/cover.png': png1x1Bytes,
      });
      expect(
        () => ExtVerifier.verifyAndParseArchive(dupCaseZip),
        throwsA(isA<ExtException>()),
      );

      final symlinkFile = ArchiveFile.bytes(
        'assets/link.png',
        utf8.encode('/etc/passwd'),
      )..mode = 0xA1FF;
      final symlinkArchive = Archive()
        ..addFile(
          ArchiveFile.bytes(
            'manifest.json',
            utf8.encode(jsonEncode(validArchiveManifest())),
          ),
        )
        ..addFile(ArchiveFile.bytes('icon.png', png1x1Bytes))
        ..addFile(
          ArchiveFile.bytes('worker.html', utf8.encode('<html></html>')),
        )
        ..addFile(
          ArchiveFile.bytes('dist/ui.html', utf8.encode('<html></html>')),
        )
        ..addFile(symlinkFile);
      final symlinkZip = Uint8List.fromList(
        ZipEncoder().encode(symlinkArchive),
      );
      expect(
        () => ExtVerifier.verifyAndParseArchive(symlinkZip),
        throwsA(isA<ExtException>()),
      );

      final noManifestZip = buildZip(<String, List<int>>{
        'ui.html': utf8.encode('<html></html>'),
      });
      expect(
        () => ExtVerifier.verifyAndParseArchive(noManifestZip),
        throwsA(isA<ExtException>()),
      );

      // 拒绝 Windows 保留设备名、段尾点/空格与简写数字 IPv4 allowedHosts
      for (final badPath in const <String>[
        'assets/CON.png',
        'assets/nul',
        'assets/com1.txt',
        'assets/file.png.',
        'assets/file ',
      ]) {
        expect(tryNormalizeExtAssetPath(badPath), isNull, reason: badPath);
      }
      expect(ExtPackage.isValidAllowedHostEntry('127.1'), isFalse);
      expect(ExtPackage.isValidAllowedHostEntry('127.0.1'), isFalse);
    });

    /// 手动构造单条包含自定义 versionMadeBy 与 externalFileAttributes 的 ZIP，
    /// 用于模拟 UNIX 符号链接炸弹与畸形中央目录头部。
    Uint8List buildRawZipWithHeader({
      required List<
        ({
          String name,
          List<int> data,
          int versionMadeBy,
          int externalFileAttributes,
          int? overrideUncompressedSize,
          int? overrideCompressedSize,
          bool deflate,
        })
      >
      entries,
      int? overrideTotalEntries,
      int? overrideCdSize,
      int? overrideCdOffset,
      List<int> comment = const <int>[],
    }) {
      final out = BytesBuilder();
      final cd = BytesBuilder();
      for (final e in entries) {
        final nameBytes = utf8.encode(e.name);
        final rawData = Uint8List.fromList(e.data);
        final compData = e.deflate
            ? Uint8List.fromList(ZLibEncoder().encode(rawData).sublist(2))
            : rawData;
        final method = e.deflate ? 8 : 0;
        final localOffset = out.length;

        final lfh = ByteData(30);
        lfh.setUint32(0, 0x04034b50, Endian.little);
        lfh.setUint16(4, 20, Endian.little);
        lfh.setUint16(8, method, Endian.little);
        lfh.setUint32(18, compData.length, Endian.little);
        lfh.setUint32(22, rawData.length, Endian.little);
        lfh.setUint16(26, nameBytes.length, Endian.little);
        out.add(lfh.buffer.asUint8List());
        out.add(nameBytes);
        out.add(compData);

        final cfh = ByteData(46);
        cfh.setUint32(0, 0x02014b50, Endian.little);
        cfh.setUint16(4, e.versionMadeBy, Endian.little);
        cfh.setUint16(6, 20, Endian.little);
        cfh.setUint16(10, method, Endian.little);
        cfh.setUint32(
          20,
          e.overrideCompressedSize ?? compData.length,
          Endian.little,
        );
        cfh.setUint32(
          24,
          e.overrideUncompressedSize ?? rawData.length,
          Endian.little,
        );
        cfh.setUint16(28, nameBytes.length, Endian.little);
        cfh.setUint32(38, e.externalFileAttributes, Endian.little);
        cfh.setUint32(42, localOffset, Endian.little);
        cd.add(cfh.buffer.asUint8List());
        cd.add(nameBytes);
      }

      final cdOffset = out.length;
      final cdBytes = cd.takeBytes();
      out.add(cdBytes);

      final count = overrideTotalEntries ?? entries.length;
      final eocd = ByteData(22);
      eocd.setUint32(0, 0x06054b50, Endian.little);
      eocd.setUint16(8, count, Endian.little);
      eocd.setUint16(10, count, Endian.little);
      eocd.setUint32(12, overrideCdSize ?? cdBytes.length, Endian.little);
      eocd.setUint32(16, overrideCdOffset ?? cdOffset, Endian.little);
      eocd.setUint16(20, comment.length, Endian.little);
      out.add(eocd.buffer.asUint8List());
      if (comment.isNotEmpty) out.add(comment);
      return out.takeBytes();
    }

    test('拒绝文件与目录路径及大小写冲突（任意顺序）', () {
      final base = <String, List<int>>{
        'manifest.json': utf8.encode(jsonEncode(validArchiveManifest())),
        'icon.png': png1x1Bytes,
        'worker.html': utf8.encode('<html></html>'),
        'dist/ui.html': utf8.encode('<html></html>'),
      };

      final cases = <String, List<MapEntry<String, List<int>>>>{
        '文件在前-子文件在后': [
          MapEntry('assets', utf8.encode('file')),
          MapEntry('assets/cover.png', png1x1Bytes),
        ],
        '子文件在前-文件在后': [
          MapEntry('assets/cover.png', png1x1Bytes),
          MapEntry('assets', utf8.encode('file')),
        ],
        '大写文件在前-小写子文件在后': [
          MapEntry('Assets', utf8.encode('file')),
          MapEntry('assets/cover.png', png1x1Bytes),
        ],
        '小写子文件在前-大写文件在后': [
          MapEntry('assets/cover.png', png1x1Bytes),
          MapEntry('Assets', utf8.encode('file')),
        ],
        '显式目录与大写文件冲突': [
          MapEntry('assets/', const <int>[]),
          MapEntry('Assets', utf8.encode('file')),
        ],
        '大写文件与显式目录冲突': [
          MapEntry('Assets', utf8.encode('file')),
          MapEntry('assets/', const <int>[]),
        ],
        '深层嵌套文件与目录大小写冲突': [
          MapEntry('a/b', utf8.encode('file')),
          MapEntry('a/B/c.png', png1x1Bytes),
        ],
        '反斜杠与正斜杠冲突': [
          MapEntry(r'assets\cover.png', png1x1Bytes),
          MapEntry('Assets/cover.png', png1x1Bytes),
        ],
        '前导 ./ 与目录冲突': [
          MapEntry('./assets', utf8.encode('file')),
          MapEntry('assets/cover.png', png1x1Bytes),
        ],
      };

      for (final entry in cases.entries) {
        final archive = Archive();
        for (final b in base.entries) {
          archive.addFile(ArchiveFile.bytes(b.key, b.value));
        }
        for (final item in entry.value) {
          if (item.key.endsWith('/')) {
            archive.addFile(ArchiveFile.directory(item.key));
          } else {
            archive.addFile(ArchiveFile.bytes(item.key, item.value));
          }
        }
        final zipBytes = Uint8List.fromList(ZipEncoder().encode(archive));
        expect(
          () => ExtVerifier.verifyAndParseArchive(zipBytes),
          throwsA(
            isA<ExtException>().having(
              (e) => e.message,
              'message',
              anyOf(contains('冲突'), contains('重复')),
            ),
          ),
          reason: entry.key,
        );
        expect(
          () => ExtVerifier.inspectArchiveBytes(zipBytes),
          throwsA(isA<ExtException>()),
          reason: 'inspectArchiveBytes: ${entry.key}',
        );
      }
    });

    test('中央目录预检在解压前拦截 UNIX 符号链接炸弹、超大条目数与畸形偏移', () {
      final unixSymlinkBomb = buildRawZipWithHeader(
        entries: [
          (
            name: 'manifest.json',
            data: utf8.encode(jsonEncode(validArchiveManifest())),
            versionMadeBy: 0x031E,
            externalFileAttributes: 0x81A40000,
            overrideUncompressedSize: null,
            overrideCompressedSize: null,
            deflate: false,
          ),
          (
            name: 'assets/bomb.link',
            // 即使声明为 200 MB 且带 UNIX versionMadeBy=3 + 0xA000，也必须在预读前直接拦截
            data: utf8.encode('/etc/passwd'),
            versionMadeBy: 0x031E,
            externalFileAttributes: 0xA1FF0000,
            overrideUncompressedSize: 200 * 1024 * 1024,
            overrideCompressedSize: null,
            deflate: false,
          ),
        ],
      );
      expect(
        () => ExtVerifier.inspectArchiveBytes(unixSymlinkBomb),
        throwsA(
          isA<ExtException>().having(
            (e) => e.message,
            'message',
            contains('符号链接'),
          ),
        ),
      );
      expect(
        () => ExtVerifier.verifyAndParseArchive(unixSymlinkBomb),
        throwsA(
          isA<ExtException>().having(
            (e) => e.message,
            'message',
            contains('符号链接'),
          ),
        ),
      );

      final hugeCountZip = buildRawZipWithHeader(
        entries: [
          (
            name: 'manifest.json',
            data: utf8.encode(jsonEncode(validArchiveManifest())),
            versionMadeBy: 0x031E,
            externalFileAttributes: 0x81A40000,
            overrideUncompressedSize: null,
            overrideCompressedSize: null,
            deflate: false,
          ),
        ],
        overrideTotalEntries: 50000,
      );
      expect(
        () => ExtVerifier.inspectArchiveBytes(hugeCountZip),
        throwsA(
          isA<ExtException>().having(
            (e) => e.message,
            'message',
            contains('上限'),
          ),
        ),
      );

      final badCdOffsetZip = buildRawZipWithHeader(
        entries: [
          (
            name: 'manifest.json',
            data: utf8.encode(jsonEncode(validArchiveManifest())),
            versionMadeBy: 0x031E,
            externalFileAttributes: 0x81A40000,
            overrideUncompressedSize: null,
            overrideCompressedSize: null,
            deflate: false,
          ),
        ],
        overrideCdOffset: 999999,
      );
      expect(
        () => ExtVerifier.inspectArchiveBytes(badCdOffsetZip),
        throwsA(isA<ExtException>()),
      );

      final fakeZip64Sentinel = buildRawZipWithHeader(
        entries: [
          (
            name: 'manifest.json',
            data: utf8.encode(jsonEncode(validArchiveManifest())),
            versionMadeBy: 0x031E,
            externalFileAttributes: 0x81A40000,
            overrideUncompressedSize: null,
            overrideCompressedSize: null,
            deflate: false,
          ),
        ],
        overrideTotalEntries: 0xFFFF,
      );
      expect(
        () => ExtVerifier.inspectArchiveBytes(fakeZip64Sentinel),
        throwsA(isA<ExtException>()),
      );

      // EOCD 注释内嵌伪造 PK\x05\x06 签名时仍应精准定位真实 EOCD
      final commentWithFakeEocd = buildRawZipWithHeader(
        entries: [
          (
            name: 'manifest.json',
            data: utf8.encode(jsonEncode(validArchiveManifest())),
            versionMadeBy: 0x031E,
            externalFileAttributes: 0x81A40000,
            overrideUncompressedSize: null,
            overrideCompressedSize: null,
            deflate: false,
          ),
          (
            name: 'icon.png',
            data: png1x1Bytes,
            versionMadeBy: 0x031E,
            externalFileAttributes: 0x81A40000,
            overrideUncompressedSize: null,
            overrideCompressedSize: null,
            deflate: false,
          ),
          (
            name: 'worker.html',
            data: utf8.encode('<html><body>w</body></html>'),
            versionMadeBy: 0x031E,
            externalFileAttributes: 0x81A40000,
            overrideUncompressedSize: null,
            overrideCompressedSize: null,
            deflate: false,
          ),
          (
            name: 'dist/ui.html',
            data: utf8.encode('<html><body>u</body></html>'),
            versionMadeBy: 0x031E,
            externalFileAttributes: 0x81A40000,
            overrideUncompressedSize: null,
            overrideCompressedSize: null,
            deflate: false,
          ),
        ],
        comment: <int>[0x50, 0x4B, 0x05, 0x06, 0, 0, 0, 0, 0, 0],
      );
      final parsedWithComment = ExtVerifier.inspectArchiveBytes(
        commentWithFakeEocd,
      );
      expect(parsedWithComment.id, 'com.litang.ext.b40');
    });

    test('拒绝超过 4000 个文件的 ZIP 归档包', () {
      final archive = Archive();
      archive.addFile(
        ArchiveFile.bytes(
          'manifest.json',
          utf8.encode(jsonEncode(validArchiveManifest())),
        ),
      );
      for (var i = 0; i < kExtMaxArchiveFiles; i++) {
        archive.addFile(ArchiveFile.bytes('assets/f_$i.txt', const <int>[1]));
      }
      final tooManyZip = Uint8List.fromList(ZipEncoder().encode(archive));
      expect(
        () => ExtVerifier.inspectArchiveBytes(tooManyZip),
        throwsA(
          isA<ExtException>().having(
            (e) => e.message,
            'message',
            contains('$kExtMaxArchiveFiles'),
          ),
        ),
      );
    });

    test('流式解压：fail-fast 校验、复用 64 KB 缓冲、大文件/存储文件/零字节完整落盘', () async {
      final tempDir = await Directory.systemTemp.createTemp('ext_verifier_t_');
      try {
        // 1) fail-fast：manifest minHostApi 不合法时不得创建目标目录或落盘任何文件
        final badZipBytes = buildZip(<String, List<int>>{
          'manifest.json': utf8.encode(
            jsonEncode(validArchiveManifest(minHostApi: 8)),
          ),
          'icon.png': png1x1Bytes,
          'worker.html': utf8.encode('<html></html>'),
          'dist/ui.html': utf8.encode('<html></html>'),
          'assets/should_not_extract.bin': List<int>.filled(1024, 7),
        });
        final badZipFile = File('${tempDir.path}/bad.ltplug')
          ..writeAsBytesSync(badZipBytes);
        final badTargetPath = '${tempDir.path}/bad_out';

        await expectLater(
          ExtVerifier.extractArchiveFileToDirectoryInIsolate(
            sourceFilePath: badZipFile.path,
            targetDirPath: badTargetPath,
          ),
          throwsA(
            isA<ExtException>().having(
              (e) => e.message,
              'message',
              contains('v9'),
            ),
          ),
        );
        expect(Directory(badTargetPath).existsSync(), isFalse);

        // 2) 合法混合包：包含 0 字节、大于 64 KB 可压缩、大于 64 KB 随机近似、noCompress 存储、共享入口
        final largeCompressible = Uint8List.fromList(
          List<int>.generate(200 * 1024, (i) => (i ~/ 64) & 0xff),
        );
        final largePseudoRandom = Uint8List(150 * 1024);
        var state = 0x12345678;
        for (var i = 0; i < largePseudoRandom.length; i++) {
          state = (state * 1103515245 + 12345) & 0x7fffffff;
          largePseudoRandom[i] = (state >> 16) & 0xff;
        }
        final storedPayload = Uint8List.fromList(
          List<int>.generate(96 * 1024, (i) => i & 0xff),
        );

        final sharedManifest = validArchiveManifest()
          ..['worker'] = 'dist/shared.html'
          ..['ui'] = 'dist/shared.html';
        final sharedHtml = utf8.encode('<html><body>shared</body></html>');

        final archive = Archive()
          ..addFile(ArchiveFile.directory('assets/'))
          ..addFile(
            ArchiveFile.bytes(
              'manifest.json',
              utf8.encode(jsonEncode(sharedManifest)),
            ),
          )
          ..addFile(ArchiveFile.bytes('icon.png', png1x1Bytes))
          ..addFile(ArchiveFile.bytes('dist/shared.html', sharedHtml))
          ..addFile(ArchiveFile.bytes('assets/empty.txt', const <int>[]))
          ..addFile(
            ArchiveFile.bytes('assets/nested/comp.bin', largeCompressible),
          )
          ..addFile(
            ArchiveFile.bytes('assets/nested/rand.bin', largePseudoRandom),
          )
          ..addFile(
            ArchiveFile.noCompress(
              'assets/stored.bin',
              storedPayload.length,
              storedPayload,
            ),
          );
        final goodZipBytes = Uint8List.fromList(ZipEncoder().encode(archive));
        final goodZipFile = File('${tempDir.path}/good.ltplug')
          ..writeAsBytesSync(goodZipBytes);
        final expectedSha = sha256.convert(goodZipBytes).toString();

        // 预览与流式解压结果一致
        final preview = await ExtVerifier.inspectFileForPreview(goodZipFile);
        expect(preview.id, 'com.litang.ext.b40');
        expect(preview.sha256Fingerprint, expectedSha);
        expect(preview.workerEntryPath, 'dist/shared.html');
        expect(preview.uiEntryPath, 'dist/shared.html');

        final goodTargetPath = '${tempDir.path}/good_out';
        final pkg = await ExtVerifier.extractArchiveFileToDirectoryInIsolate(
          sourceFilePath: goodZipFile.path,
          targetDirPath: goodTargetPath,
        );
        expect(pkg.sha256Fingerprint, expectedSha);
        expect(pkg.unpackedRootPath, goodTargetPath);
        expect(pkg.packageByteLength, goodZipBytes.length);
        expect(pkg.assetEntries.length, 7);

        expect(
          File('$goodTargetPath/assets/empty.txt').readAsBytesSync(),
          isEmpty,
        );
        expect(
          File('$goodTargetPath/assets/nested/comp.bin').readAsBytesSync(),
          equals(largeCompressible),
        );
        expect(
          File('$goodTargetPath/assets/nested/rand.bin').readAsBytesSync(),
          equals(largePseudoRandom),
        );
        expect(
          File('$goodTargetPath/assets/stored.bin').readAsBytesSync(),
          equals(storedPayload),
        );
        expect(
          File('$goodTargetPath/dist/shared.html').readAsBytesSync(),
          equals(sharedHtml),
        );

        final compEntry = pkg.assetEntries.firstWhere(
          (e) => e.path == 'assets/nested/comp.bin',
        );
        expect(compEntry.size, largeCompressible.length);
      } finally {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      }
    });

    test('tryNormalizeExtAssetPath 零分配 Windows 保留名快速筛查边界用例', () {
      for (final bad in const <String>[
        'con',
        'CON',
        'CoN.png',
        'CON.a.b',
        'prn',
        'PRN.js',
        'aux',
        'AuX.css',
        'nul',
        'NuL.txt',
        'com1',
        'COM9.json',
        'lpt1',
        'LpT9.webp',
        'assets/com5/file.png',
        'assets/LPT3.txt',
      ]) {
        expect(tryNormalizeExtAssetPath(bad), isNull, reason: '应拒绝: $bad');
      }

      for (final good in const <String>[
        'console.js',
        'common.js',
        'component.css',
        'com0.txt',
        'com10.txt',
        'con1.txt',
        'lpt0',
        'lpt12.png',
        'audio.mp3',
        'null.js',
        'print.css',
        'assets/cover.png',
        'dist/vendor/chart.min.js',
        'c.js',
        'a.b.c',
      ]) {
        expect(tryNormalizeExtAssetPath(good), good, reason: '应允许: $good');
      }
    });

    /// 构造包含真实 Zip64 EOCD (0x06064b50) 与 Locator (0x07064b50) 的归档字节。
    Uint8List buildZip64(
      Map<String, List<int>> files, {
      int locatorDisk = 0,
      int totalDisks = 1,
      bool overlapCdWithZip64 = false,
      bool useExtraFieldForSizes = false,
    }) {
      final out = BytesBuilder();
      final cd = BytesBuilder();
      for (final entry in files.entries) {
        final nameBytes = utf8.encode(entry.key);
        final rawData = Uint8List.fromList(entry.value);
        final localOffset = out.length;

        final lfh = ByteData(30);
        lfh.setUint32(0, 0x04034b50, Endian.little);
        lfh.setUint16(4, 45, Endian.little);
        lfh.setUint32(18, rawData.length, Endian.little);
        lfh.setUint32(22, rawData.length, Endian.little);
        lfh.setUint16(26, nameBytes.length, Endian.little);
        out.add(lfh.buffer.asUint8List());
        out.add(nameBytes);
        out.add(rawData);

        final extra = useExtraFieldForSizes ? ByteData(28) : ByteData(0);
        if (useExtraFieldForSizes) {
          extra.setUint16(0, 1, Endian.little); // Zip64 extra id
          extra.setUint16(2, 24, Endian.little);
          extra.setUint64(4, rawData.length, Endian.little);
          extra.setUint64(12, rawData.length, Endian.little);
          extra.setUint64(20, localOffset, Endian.little);
        }

        final cfh = ByteData(46);
        cfh.setUint32(0, 0x02014b50, Endian.little);
        cfh.setUint16(4, 0x032D, Endian.little);
        cfh.setUint16(6, 45, Endian.little);
        cfh.setUint32(
          20,
          useExtraFieldForSizes ? 0xFFFFFFFF : rawData.length,
          Endian.little,
        );
        cfh.setUint32(
          24,
          useExtraFieldForSizes ? 0xFFFFFFFF : rawData.length,
          Endian.little,
        );
        cfh.setUint16(28, nameBytes.length, Endian.little);
        cfh.setUint16(30, extra.lengthInBytes, Endian.little);
        cfh.setUint32(38, 0x81A40000, Endian.little);
        cfh.setUint32(
          42,
          useExtraFieldForSizes ? 0xFFFFFFFF : localOffset,
          Endian.little,
        );
        cd.add(cfh.buffer.asUint8List());
        cd.add(nameBytes);
        if (useExtraFieldForSizes) cd.add(extra.buffer.asUint8List());
      }

      final cdOffset = out.length;
      final cdBytes = cd.takeBytes();
      out.add(cdBytes);

      final z64EocdPos = out.length;
      final z64 = ByteData(56);
      z64.setUint32(0, 0x06064b50, Endian.little);
      z64.setUint64(4, 44, Endian.little);
      z64.setUint16(12, 45, Endian.little);
      z64.setUint16(14, 45, Endian.little);
      z64.setUint64(24, files.length, Endian.little);
      z64.setUint64(32, files.length, Endian.little);
      z64.setUint64(
        40,
        overlapCdWithZip64 ? cdBytes.length + 10 : cdBytes.length,
        Endian.little,
      );
      z64.setUint64(48, cdOffset, Endian.little);
      out.add(z64.buffer.asUint8List());

      final loc = ByteData(20);
      loc.setUint32(0, 0x07064b50, Endian.little);
      loc.setUint32(4, locatorDisk, Endian.little);
      loc.setUint64(8, z64EocdPos, Endian.little);
      loc.setUint32(16, totalDisks, Endian.little);
      out.add(loc.buffer.asUint8List());

      final eocd = ByteData(22);
      eocd.setUint32(0, 0x06054b50, Endian.little);
      eocd.setUint16(8, 0xFFFF, Endian.little);
      eocd.setUint16(10, 0xFFFF, Endian.little);
      eocd.setUint32(12, 0xFFFFFFFF, Endian.little);
      eocd.setUint32(16, 0xFFFFFFFF, Endian.little);
      out.add(eocd.buffer.asUint8List());
      return out.takeBytes();
    }

    test('Zip64 正向解析（含 extra field）与异常结构拒绝', () async {
      final baseFiles = <String, List<int>>{
        'manifest.json': utf8.encode(jsonEncode(validArchiveManifest())),
        'icon.png': png1x1Bytes,
        'worker.html': utf8.encode('<html><body>w</body></html>'),
        'dist/ui.html': utf8.encode('<html><body>u</body></html>'),
      };

      final validZip64 = buildZip64(baseFiles, useExtraFieldForSizes: true);
      final preview = ExtVerifier.inspectArchiveBytes(validZip64);
      expect(preview.id, 'com.litang.ext.b40');
      expect(preview.assetEntries.length, 4);

      final tempDir = await Directory.systemTemp.createTemp('ext_zip64_t_');
      try {
        final z64File = File('${tempDir.path}/pkg.ltplug')
          ..writeAsBytesSync(validZip64);
        final outDir = '${tempDir.path}/out';
        final extracted =
            await ExtVerifier.extractArchiveFileToDirectoryInIsolate(
              sourceFilePath: z64File.path,
              targetDirPath: outDir,
            );
        expect(extracted.assetEntries.length, 4);
        expect(File('$outDir/icon.png').readAsBytesSync(), equals(png1x1Bytes));
      } finally {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      }

      // 分卷 Zip64 locator 拒绝
      final multiDiskZip64 = buildZip64(baseFiles, totalDisks: 2);
      expect(
        () => ExtVerifier.inspectArchiveBytes(multiDiskZip64),
        throwsA(
          isA<ExtException>().having(
            (e) => e.message,
            'message',
            contains('分卷'),
          ),
        ),
      );

      // 中央目录与 Zip64 EOCD 重叠拒绝
      final overlapZip64 = buildZip64(baseFiles, overlapCdWithZip64: true);
      expect(
        () => ExtVerifier.inspectArchiveBytes(overlapZip64),
        throwsA(isA<ExtException>()),
      );

      // cdSize == 0 但 declaredEntryCount > 0 拒绝
      final zeroCdWithEntries = buildRawZipWithHeader(
        entries: const [],
        overrideTotalEntries: 1,
        overrideCdSize: 0,
      );
      expect(
        () => ExtVerifier.inspectArchiveBytes(zeroCdWithEntries),
        throwsA(isA<ExtException>()),
      );
    });

    test('中央目录拒绝加密条目、不支持压缩方式、分卷条目与本地头压缩方式篡改', () async {
      Uint8List buildCustomEntryZip({
        int flags = 0,
        int cdMethod = 0,
        int localMethod = 0,
        int diskNumberStart = 0,
        List<int> data = const <int>[1, 2, 3],
      }) {
        final out = BytesBuilder();
        final cd = BytesBuilder();
        final entries = <MapEntry<String, List<int>>>[
          MapEntry(
            'manifest.json',
            utf8.encode(jsonEncode(validArchiveManifest())),
          ),
          MapEntry('icon.png', png1x1Bytes),
          MapEntry('worker.html', utf8.encode('<html></html>')),
          MapEntry('dist/ui.html', utf8.encode('<html></html>')),
          MapEntry('assets/target.bin', data),
        ];
        for (final e in entries) {
          final isTarget = e.key == 'assets/target.bin';
          final nameBytes = utf8.encode(e.key);
          final rawData = Uint8List.fromList(e.value);
          final localOffset = out.length;

          final lfh = ByteData(30);
          lfh.setUint32(0, 0x04034b50, Endian.little);
          lfh.setUint16(4, 20, Endian.little);
          lfh.setUint16(6, isTarget ? flags : 0, Endian.little);
          lfh.setUint16(8, isTarget ? localMethod : 0, Endian.little);
          lfh.setUint32(18, rawData.length, Endian.little);
          lfh.setUint32(22, rawData.length, Endian.little);
          lfh.setUint16(26, nameBytes.length, Endian.little);
          out.add(lfh.buffer.asUint8List());
          out.add(nameBytes);
          out.add(rawData);

          final cfh = ByteData(46);
          cfh.setUint32(0, 0x02014b50, Endian.little);
          cfh.setUint16(4, 0x031E, Endian.little);
          cfh.setUint16(6, 20, Endian.little);
          cfh.setUint16(8, isTarget ? flags : 0, Endian.little);
          cfh.setUint16(10, isTarget ? cdMethod : 0, Endian.little);
          cfh.setUint32(20, rawData.length, Endian.little);
          cfh.setUint32(24, rawData.length, Endian.little);
          cfh.setUint16(28, nameBytes.length, Endian.little);
          cfh.setUint16(34, isTarget ? diskNumberStart : 0, Endian.little);
          cfh.setUint32(38, 0x81A40000, Endian.little);
          cfh.setUint32(42, localOffset, Endian.little);
          cd.add(cfh.buffer.asUint8List());
          cd.add(nameBytes);
        }
        final cdOffset = out.length;
        final cdBytes = cd.takeBytes();
        out.add(cdBytes);

        final eocd = ByteData(22);
        eocd.setUint32(0, 0x06054b50, Endian.little);
        eocd.setUint16(8, entries.length, Endian.little);
        eocd.setUint16(10, entries.length, Endian.little);
        eocd.setUint32(12, cdBytes.length, Endian.little);
        eocd.setUint32(16, cdOffset, Endian.little);
        out.add(eocd.buffer.asUint8List());
        return out.takeBytes();
      }

      expect(
        () => ExtVerifier.inspectArchiveBytes(buildCustomEntryZip(flags: 0x1)),
        throwsA(
          isA<ExtException>().having(
            (e) => e.message,
            'message',
            contains('加密'),
          ),
        ),
      );
      expect(
        () => ExtVerifier.inspectArchiveBytes(
          buildCustomEntryZip(cdMethod: 9, localMethod: 9),
        ),
        throwsA(
          isA<ExtException>().having(
            (e) => e.message,
            'message',
            contains('压缩方式'),
          ),
        ),
      );
      expect(
        () => ExtVerifier.inspectArchiveBytes(
          buildCustomEntryZip(diskNumberStart: 1),
        ),
        throwsA(
          isA<ExtException>().having(
            (e) => e.message,
            'message',
            contains('分卷'),
          ),
        ),
      );

      final mismatchedZip = buildCustomEntryZip(cdMethod: 8, localMethod: 0);
      expect(
        () => ExtVerifier.verifyAndParseArchive(mismatchedZip),
        throwsA(
          isA<ExtException>().having(
            (e) => e.message,
            'message',
            contains('不匹配'),
          ),
        ),
      );

      // 加密/不支持压缩方式应在流式解压创建目录前 fail-fast
      final tempDir = await Directory.systemTemp.createTemp('ext_cd_fail_t_');
      try {
        final badFile = File('${tempDir.path}/enc.ltplug')
          ..writeAsBytesSync(buildCustomEntryZip(flags: 0x1));
        final outDir = '${tempDir.path}/out';
        await expectLater(
          ExtVerifier.extractArchiveFileToDirectoryInIsolate(
            sourceFilePath: badFile.path,
            targetDirPath: outDir,
          ),
          throwsA(isA<ExtException>()),
        );
        expect(Directory(outDir).existsSync(), isFalse);
      } finally {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      }
    });

    test('Zip Bomb 防护：伪造 uncompressedSize、总体积超 128 MB 与失败清理残留文件', () async {
      final bombPayload = Uint8List(100 * 1024); // 全零高压缩比
      final forgedAssetBomb = buildRawZipWithHeader(
        entries: [
          (
            name: 'manifest.json',
            data: utf8.encode(jsonEncode(validArchiveManifest())),
            versionMadeBy: 0x031E,
            externalFileAttributes: 0x81A40000,
            overrideUncompressedSize: null,
            overrideCompressedSize: null,
            deflate: false,
          ),
          (
            name: 'icon.png',
            data: png1x1Bytes,
            versionMadeBy: 0x031E,
            externalFileAttributes: 0x81A40000,
            overrideUncompressedSize: null,
            overrideCompressedSize: null,
            deflate: false,
          ),
          (
            name: 'worker.html',
            data: utf8.encode('<html></html>'),
            versionMadeBy: 0x031E,
            externalFileAttributes: 0x81A40000,
            overrideUncompressedSize: null,
            overrideCompressedSize: null,
            deflate: false,
          ),
          (
            name: 'dist/ui.html',
            data: utf8.encode('<html></html>'),
            versionMadeBy: 0x031E,
            externalFileAttributes: 0x81A40000,
            overrideUncompressedSize: null,
            overrideCompressedSize: null,
            deflate: false,
          ),
          (
            name: 'assets/bomb.bin',
            data: bombPayload,
            versionMadeBy: 0x031E,
            externalFileAttributes: 0x81A40000,
            overrideUncompressedSize: 10, // 伪造声明仅 10 字节
            overrideCompressedSize: null,
            deflate: true,
          ),
        ],
      );

      expect(
        () => ExtVerifier.verifyAndParseArchive(forgedAssetBomb),
        throwsA(isA<ExtException>()),
      );

      final tempDir = await Directory.systemTemp.createTemp('ext_bomb_t_');
      try {
        final bombFile = File('${tempDir.path}/bomb.ltplug')
          ..writeAsBytesSync(forgedAssetBomb);
        final outDir = '${tempDir.path}/bomb_out';
        await expectLater(
          ExtVerifier.extractArchiveFileToDirectoryInIsolate(
            sourceFilePath: bombFile.path,
            targetDirPath: outDir,
          ),
          throwsA(isA<ExtException>()),
        );
        // 失败条目自身不应残留半写文件
        expect(File('$outDir/assets/bomb.bin').existsSync(), isFalse);

        // 两条目各声明 70 MB（总计 140 MB > 128 MB），不得创建目标目录
        final overTotalZip = buildRawZipWithHeader(
          entries: [
            (
              name: 'manifest.json',
              data: utf8.encode(jsonEncode(validArchiveManifest())),
              versionMadeBy: 0x031E,
              externalFileAttributes: 0x81A40000,
              overrideUncompressedSize: null,
              overrideCompressedSize: null,
              deflate: false,
            ),
            (
              name: 'assets/a.bin',
              data: const <int>[0],
              versionMadeBy: 0x031E,
              externalFileAttributes: 0x81A40000,
              overrideUncompressedSize: 70 * 1024 * 1024,
              overrideCompressedSize: null,
              deflate: false,
            ),
            (
              name: 'assets/b.bin',
              data: const <int>[0],
              versionMadeBy: 0x031E,
              externalFileAttributes: 0x81A40000,
              overrideUncompressedSize: 70 * 1024 * 1024,
              overrideCompressedSize: null,
              deflate: false,
            ),
          ],
        );
        final overTotalFile = File('${tempDir.path}/over.ltplug')
          ..writeAsBytesSync(overTotalZip);
        final overTotalDir = '${tempDir.path}/over_out';
        await expectLater(
          ExtVerifier.extractArchiveFileToDirectoryInIsolate(
            sourceFilePath: overTotalFile.path,
            targetDirPath: overTotalDir,
          ),
          throwsA(
            isA<ExtException>().having(
              (e) => e.message,
              'message',
              contains('128 MB'),
            ),
          ),
        );
        expect(Directory(overTotalDir).existsSync(), isFalse);
      } finally {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      }

      // manifest.json 自身伪造 uncompressedSize
      final forgedManifestBomb = buildRawZipWithHeader(
        entries: [
          (
            name: 'manifest.json',
            data: utf8.encode(jsonEncode(validArchiveManifest())),
            versionMadeBy: 0x031E,
            externalFileAttributes: 0x81A40000,
            overrideUncompressedSize: 8,
            overrideCompressedSize: null,
            deflate: true,
          ),
        ],
      );
      expect(
        () => ExtVerifier.inspectArchiveBytes(forgedManifestBomb),
        throwsA(isA<ExtException>()),
      );
    });

    test(
      '复用 64 KB 输出流：writeBackReference（重叠/跨 flush/大距离）与 subset 负偏移',
      () async {
        final tempDir = await Directory.systemTemp.createTemp(
          'ext_reusable_t_',
        );
        try {
          // 1) 缓冲区内重叠 RLE + distance=1 跨 64 KB flush 边界
          final f1 = File('${tempDir.path}/rle.bin');
          final expected1 = BytesBuilder();
          ExtVerifier.debugWithReusableOutputStream(
            f1.openSync(mode: FileMode.write),
            maxBytes: 1024 * 1024,
            body: (out) {
              out.writeBytes(const <int>[0x41, 0x42, 0x43]);
              expected1.add(const <int>[0x41, 0x42, 0x43]);
              out.writeBackReference(3, 10);
              expected1.add(const <int>[
                0x41,
                0x42,
                0x43,
                0x41,
                0x42,
                0x43,
                0x41,
                0x42,
                0x43,
                0x41,
              ]);
              // 填至接近 64 KB 边界后再以 distance=1 写入 70000 字节，验证跨 flush 无逐字节分配退化
              final pad = Uint8List.fromList(
                List<int>.generate(65500 - 13, (i) => i & 0xff),
              );
              out.writeBytes(pad);
              expected1.add(pad);
              out.writeByte(0x5A);
              expected1.addByte(0x5A);
              out.writeBackReference(1, 70000);
              expected1.add(Uint8List(70000)..fillRange(0, 70000, 0x5A));
              expect(out.subset(-5), equals(List<int>.filled(5, 0x5A)));
              expect(out.subset(-10, -5), equals(List<int>.filled(5, 0x5A)));
            },
          );
          expect(f1.readAsBytesSync(), equals(expected1.takeBytes()));

          // 2) distance > 64 KB 缓冲区，跨多块回溯读取并重叠复制
          final f2 = File('${tempDir.path}/large_dist.bin');
          final seed = Uint8List.fromList(
            List<int>.generate(120000, (i) => (i * 31 + 7) & 0xff),
          );
          final expected2 = BytesBuilder()..add(seed);
          const dist = 100000;
          const count = 150000;
          final tail2 = Uint8List(count);
          for (var i = 0; i < count; i++) {
            tail2[i] = seed[seed.length - dist + (i % dist)];
          }
          expected2.add(tail2);
          ExtVerifier.debugWithReusableOutputStream(
            f2.openSync(mode: FileMode.write),
            maxBytes: 1024 * 1024,
            body: (out) {
              out.writeBytes(seed);
              out.writeBackReference(dist, count);
              expect(out.subset(100, 120), equals(seed.sublist(100, 120)));
            },
          );
          expect(f2.readAsBytesSync(), equals(expected2.takeBytes()));

          // 3) 非法回溯偏移（distance > pos）与预算超限
          final f3 = File('${tempDir.path}/bad_dist.bin');
          expect(
            () => ExtVerifier.debugWithReusableOutputStream(
              f3.openSync(mode: FileMode.write),
              maxBytes: 100,
              body: (out) {
                out.writeBytes(const <int>[1, 2, 3]);
                out.writeBackReference(10, 2);
              },
            ),
            throwsA(isA<ExtException>()),
          );
          final f4 = File('${tempDir.path}/over_budget.bin');
          expect(
            () => ExtVerifier.debugWithReusableOutputStream(
              f4.openSync(mode: FileMode.write),
              maxBytes: 10,
              body: (out) {
                out.writeBytes(const <int>[1, 2, 3, 4, 5]);
                out.writeBackReference(2, 6);
              },
            ),
            throwsA(isA<ExtException>()),
          );
        } finally {
          if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
        }
      },
    );

    test('恰好 4000 个文件的 ZIP 归档预览与流式解压正确性', () async {
      final archive = Archive()
        ..addFile(
          ArchiveFile.bytes(
            'manifest.json',
            utf8.encode(jsonEncode(validArchiveManifest())),
          ),
        )
        ..addFile(ArchiveFile.bytes('icon.png', png1x1Bytes))
        ..addFile(
          ArchiveFile.bytes('worker.html', utf8.encode('<html></html>')),
        )
        ..addFile(
          ArchiveFile.bytes('dist/ui.html', utf8.encode('<html></html>')),
        );
      final assetPayload = utf8.encode('const v = 1;\n' * 16);
      for (var i = 0; i < kExtMaxArchiveFiles - 4; i++) {
        archive.addFile(ArchiveFile.bytes('assets/f_$i.js', assetPayload));
      }
      final zipBytes = Uint8List.fromList(ZipEncoder().encode(archive));
      final expectedSha = sha256.convert(zipBytes).toString();

      final tempDir = await Directory.systemTemp.createTemp('ext_4000_t_');
      try {
        final zipFile = File('${tempDir.path}/max4000.ltplug')
          ..writeAsBytesSync(zipBytes);
        final preview = await ExtVerifier.inspectFileForPreview(zipFile);
        expect(preview.assetEntries.length, kExtMaxArchiveFiles);
        expect(preview.sha256Fingerprint, expectedSha);

        final outDir = '${tempDir.path}/out';
        final pkg = await ExtVerifier.extractArchiveFileToDirectoryInIsolate(
          sourceFilePath: zipFile.path,
          targetDirPath: outDir,
        );
        expect(pkg.assetEntries.length, kExtMaxArchiveFiles);
        expect(pkg.sha256Fingerprint, expectedSha);
        expect(
          File('$outDir/assets/f_3995.js').readAsBytesSync(),
          equals(assetPayload),
        );
      } finally {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      }
    });
  });
}
