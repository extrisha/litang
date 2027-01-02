import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphor_icons/phosphor_icons.dart';
import 'package:project_usst/data/ext/ext_models.dart';
import 'package:project_usst/data/ext/ext_store.dart';
import 'package:project_usst/pages/ext/ext_page.dart';
import 'package:project_usst/pages/ext/ext_plugin_icon.dart';
import 'package:project_usst/services/ext/ext_host.dart';
import 'package:project_usst/services/webview_env.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('ext_page_test_');
    ExtStore.directoryOverride = () async => tempDir;
    AppWebViewEnv.skipPlatformInitForTest = true;
    await ExtHost.instance.debugReset();
  });

  tearDown(() async {
    await ExtHost.instance.debugReset();
    AppWebViewEnv.debugReset();
    ExtStore.directoryOverride = null;
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  ExtRecord makeRecord({bool enabled = true}) {
    return ExtRecord(
      package: const ExtPackage(
        schemaVersion: kExtSchemaVersion,
        id: 'com.litang.ext.page',
        name: '示例扩展',
        version: '1.0.1',
        minHostApi: kExtHostApiVersion,
        keyId: 'test',
        description: '测试扩展',
        permissions: <ExtPermission>{ExtPermission.storage},
        workerHtml: '<html></html>',
        uiHtml: '<html><body>UI</body></html>',
        rawEnvelopeJson: '{}',
        sha256Fingerprint: 'abcd',
      ),
      enabled: enabled,
      installedAt: DateTime(2026, 1, 1),
    );
  }

  testWidgets('右上角工具栏可打开扩展说明，列表与空态不再重复展示底部按钮', (tester) async {
    await tester.runAsync(() => ExtHost.instance.bootstrap());
    await tester.pumpWidget(const MaterialApp(home: ExtPage()));
    expect(find.text('查看扩展说明与开发文档'), findsNothing);
    final entry = find.byTooltip('扩展说明与开发文档');
    await tester.tap(entry);
    await tester.pumpAndSettle();
    expect(find.textContaining('无签名 .ltplug'), findsOneWidget);
    expect(find.text('开发文档'), findsOneWidget);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
  });

  testWidgets('剪贴板导入先确认，更新保留旧授权并关闭新增权限', (tester) async {
    final host = ExtHost.instance;
    await tester.runAsync(() => host.bootstrap());
    var updating = false;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method != 'Clipboard.getData') return null;
      return {
        'text': jsonEncode({
          'schemaVersion': kExtSchemaVersion,
          'minHostApi': kExtHostApiVersion,
          'id': 'demo.page',
          'name': '导入测试',
          'version': updating ? '2' : '1',
          'uiHtml': '<html></html>',
          'allowedHosts': ['api.example.com'],
          'permissions': ['storage', 'location', if (updating) 'net:fetch'],
        }),
      };
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester.pumpWidget(const MaterialApp(home: ExtPage()));
    Future<void> startImport() async {
      await tester.tap(find.byTooltip('从剪贴板导入'));
      await tester.pumpAndSettle();
    }

    await startImport();
    expect(find.text('确认安装'), findsOneWidget);
    expect(find.textContaining('api.example.com'), findsOneWidget);
    final tiles = find.byType(SwitchListTile);
    expect(tester.widget<SwitchListTile>(tiles).value, isFalse);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(host.records.value, isEmpty);

    await startImport();
    await tester.ensureVisible(tiles);
    await tester.tap(tiles);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(tiles).value, isTrue);
    await tester.tap(find.text('确认安装'));
    await tester.pumpAndSettle();
    for (var i = 0; i < 50 && host.records.value.isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(
      host.isPermissionGranted('demo.page', ExtPermission.location),
      isTrue,
    );
    updating = true;
    await startImport();
    expect(find.text('确认更新'), findsOneWidget);
    expect(tester.widget<SwitchListTile>(tiles.first).value, isTrue);
    expect(tester.widget<SwitchListTile>(tiles.last).value, isFalse);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('详情与卸载'));
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(tiles).value, isTrue);
    await tester.ensureVisible(tiles);
    await tester.tap(tiles);
    await tester.pump();
    for (var i = 0; i < 50; i++) {
      if (!host.isPermissionGranted('demo.page', ExtPermission.location)) break;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(tiles).value, isFalse);
    expect(
      host.isPermissionGranted('demo.page', ExtPermission.location),
      isFalse,
    );
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
  });

  Future<void> verifyRegrantClears({
    required WidgetTester tester,
    required String id,
    required String v1Version,
    required String v1Html,
    required List<String> v1Hosts,
    required String v2Version,
    required String v2Html,
    required List<String> v2Hosts,
  }) async {
    final host = ExtHost.instance;
    await tester.runAsync(() => host.bootstrap());

    String makePkg(String version, String uiHtml, List<String> hosts) =>
        jsonEncode(<String, dynamic>{
          'schemaVersion': kExtSchemaVersion,
          'minHostApi': kExtHostApiVersion,
          'id': id,
          'name': '重授权测试',
          'version': version,
          'uiHtml': uiHtml,
          'allowedHosts': hosts,
          'permissions': const <String>['location', 'data:courseHistory'],
        });

    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method != 'Clipboard.getData') return null;
      return <String, dynamic>{'text': makePkg(v2Version, v2Html, v2Hosts)};
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );

    await tester.runAsync(
      () => host.installFromJsonWithResult(
        makePkg(v1Version, v1Html, v1Hosts),
        grantedHighRiskPermissions: const <ExtPermission>{
          ExtPermission.location,
          ExtPermission.dataCourseHistory,
        },
      ),
    );
    expect(
      host.isPermissionGranted(id, ExtPermission.dataCourseHistory),
      isTrue,
    );

    await tester.pumpWidget(const MaterialApp(home: ExtPage()));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('从剪贴板导入'));
    await tester.pumpAndSettle();
    expect(find.text('确认更新'), findsOneWidget);
    final tiles = tester.widgetList<SwitchListTile>(
      find.byType(SwitchListTile),
    );
    expect(tiles, hasLength(2));
    for (final tile in tiles) {
      expect(tile.value, isFalse);
    }

    await tester.tap(find.text('确认更新'));
    await tester.pumpAndSettle();
    for (var i = 0; i < 50; i++) {
      if (!host.isPermissionGranted(id, ExtPermission.location) &&
          !host.isPermissionGranted(id, ExtPermission.dataCourseHistory)) {
        break;
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();

    expect(host.isPermissionGranted(id, ExtPermission.location), isFalse);
    expect(
      host.isPermissionGranted(id, ExtPermission.dataCourseHistory),
      isFalse,
    );
    final persisted = await tester.runAsync(() => ExtStore.instance.loadAll());
    expect(persisted, isNotNull);
    final match = persisted!.singleWhere((r) => r.id == id);
    expect(match.grantedHighRiskPermissions, isEmpty);
  }

  testWidgets('同版本换包重装不预选高敏权限并持久化清空', (tester) async {
    await verifyRegrantClears(
      tester: tester,
      id: 'demo.regrant.same',
      v1Version: '1.0.0',
      v1Html: '<html>v1</html>',
      v1Hosts: const <String>['a.example.com'],
      v2Version: '1.0.0',
      v2Html: '<html>v1b</html>',
      v2Hosts: const <String>['a.example.com'],
    );
  });

  testWidgets('新增域名升级不预选高敏权限并持久化清空', (tester) async {
    await verifyRegrantClears(
      tester: tester,
      id: 'demo.regrant.hosts',
      v1Version: '1.0.0',
      v1Html: '<html>v1</html>',
      v1Hosts: const <String>['a.example.com'],
      v2Version: '1.1.0',
      v2Html: '<html>v1.1</html>',
      v2Hosts: const <String>['a.example.com', 'b.example.com'],
    );
  });

  testWidgets('点击开关与详情按钮不会误触发进入扩展内页', (tester) async {
    await tester.runAsync(() => ExtHost.instance.bootstrap());
    ExtHost.instance.records.value = <ExtRecord>[makeRecord(enabled: true)];

    await tester.pumpWidget(const MaterialApp(home: ExtPage()));
    await tester.pump();

    expect(find.text('示例扩展'), findsOneWidget);
    final switchFinder = find.byType(Switch);
    expect(switchFinder, findsOneWidget);

    await tester.tap(switchFinder);
    await tester.pump();
    for (
      var i = 0;
      i < 20 && ExtHost.instance.records.value.first.enabled;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();

    expect(ExtHost.instance.records.value.first.enabled, isFalse);
    expect(find.byType(ExtPage), findsOneWidget);

    await tester.tap(find.byIcon(PhosphorIconsRegular.info));
    await tester.pumpAndSettle();

    expect(find.text('示例扩展 v1.0.1'), findsOneWidget);
    expect(find.byType(ExtPage), findsOneWidget);
  });

  testWidgets('ExtPage 支持渲染自定义 Emoji 与 PNG 图片插件图标', (tester) async {
    const validPngDataUri =
        'data:image/png;base64,'
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';
    final emojiPayload = jsonEncode(<String, dynamic>{
      'schemaVersion': kExtSchemaVersion,
      'id': 'com.litang.ext.emojiicon',
      'name': '表情图标扩展',
      'version': '1.0.0',
      'minHostApi': kExtHostApiVersion,
      'icon': <String, dynamic>{'emoji': '🐱', 'role': 'grades'},
      'uiHtml': '<html><body>emoji</body></html>',
    });
    final pngPayload = jsonEncode(<String, dynamic>{
      'schemaVersion': kExtSchemaVersion,
      'id': 'com.litang.ext.pngicon',
      'name': '图片图标扩展',
      'version': '1.0.0',
      'minHostApi': kExtHostApiVersion,
      'icon': validPngDataUri,
      'uiHtml': '<html><body>png</body></html>',
    });

    await tester.runAsync(() async {
      await ExtHost.instance.bootstrap();
      await ExtHost.instance.installFromJson(emojiPayload);
      await ExtHost.instance.installFromJson(pngPayload);
    });

    await tester.pumpWidget(const MaterialApp(home: ExtPage()));
    await tester.pumpAndSettle();

    expect(find.byType(ExtPluginIcon), findsNWidgets(2));
    expect(find.text('🐱'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
