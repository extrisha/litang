import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/ext/ext_models.dart';
import 'package:project_usst/data/ext/ext_store.dart';
import 'package:project_usst/pages/ext/ext_page.dart';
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
        schemaVersion: 1,
        id: 'com.litang.ext.page',
        name: '签到助手',
        version: '1.0.1',
        minHostApi: 1,
        keyId: 'test',
        description: '测试扩展',
        permissions: <ExtPermission>{ExtPermission.storage},
        hooks: <String>{},
        workerHtml: '<html></html>',
        uiHtml: '<html><body>UI</body></html>',
        rawEnvelopeJson: '{}',
        sha256Fingerprint: 'abcd',
      ),
      enabled: enabled,
      installedAt: DateTime(2026, 1, 1),
    );
  }

  testWidgets('点击开关与详情按钮不会误触发进入扩展内页', (tester) async {
    await tester.runAsync(() => ExtHost.instance.bootstrap());
    ExtHost.instance.records.value = <ExtRecord>[makeRecord(enabled: true)];

    await tester.pumpWidget(const MaterialApp(home: ExtPage()));
    await tester.pump();

    expect(find.text('签到助手'), findsOneWidget);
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

    await tester.tap(find.byIcon(Icons.info_outline));
    await tester.pumpAndSettle();

    expect(find.text('签到助手 v1.0.1'), findsOneWidget);
    expect(find.byType(ExtPage), findsOneWidget);
  });
}
