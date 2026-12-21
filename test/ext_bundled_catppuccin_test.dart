import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/app_appearance.dart';
import 'package:project_usst/data/ext/ext_store.dart';
import 'package:project_usst/services/ext/ext_host.dart';
import 'package:project_usst/services/webview_env.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;
  late String bundledRaw;

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('ext_bundled_catppuccin_');
    bundledRaw = File('assets/extensions/com.litang.theme.catppuccin.ltplug')
        .readAsStringSync();
    ExtStore.directoryOverride = () async => tempDir;
    ExtStore.secureStorageOverride = <String, String>{};
    ExtStore.bundledExtensionsLoaderOverride = () async =>
        <({String id, String rawJson})>[
          (id: 'com.litang.theme.catppuccin', rawJson: bundledRaw),
        ];
    AppWebViewEnv.skipPlatformInitForTest = true;
    AppAppearance.instance.debugReset();
    await ExtHost.instance.debugReset();
  });

  tearDown(() async {
    await ExtHost.instance.debugReset();
    AppWebViewEnv.debugReset();
    AppAppearance.instance.debugReset();
    ExtStore.bundledExtensionsLoaderOverride = null;
    ExtStore.secureStorageOverride = null;
    ExtStore.directoryOverride = null;
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  test('首次启动自动预装 Catppuccin 主题扩展且默认不切换皮肤', () async {
    await ExtHost.instance.bootstrap();

    final records = ExtHost.instance.records.value;
    expect(records, hasLength(1));
    final rec = records.single;
    expect(rec.id, 'com.litang.theme.catppuccin');
    expect(rec.enabled, isTrue);
    expect(rec.package.isTheme, isTrue);
    expect(rec.package.icon?.emoji, '🐱');
    expect(rec.package.icon?.role, 'grades');
    expect(
      ExtHost.instance.activeThemeRecords().map((r) => r.id),
      contains('com.litang.theme.catppuccin'),
    );
    expect(AppAppearance.instance.skinId.value, kDefaultSkinId);
  });

  test('卸载内置 Catppuccin 后再次启动不会自动复活', () async {
    await ExtHost.instance.bootstrap();
    expect(ExtHost.instance.records.value, hasLength(1));

    await ExtHost.instance.uninstall('com.litang.theme.catppuccin');
    expect(ExtHost.instance.records.value, isEmpty);

    await ExtHost.instance.debugReset();
    await ExtHost.instance.bootstrap();
    expect(ExtHost.instance.records.value, isEmpty);
  });

  test('用户此前已安装并停用时，预装保留原有停用状态不覆盖', () async {
    final installed = await ExtStore.instance.install(bundledRaw);
    await ExtStore.instance.setEnabled(installed.id, false);

    await ExtHost.instance.bootstrap();

    final rec = ExtHost.instance.findRecord('com.litang.theme.catppuccin');
    expect(rec, isNotNull);
    expect(rec!.enabled, isFalse);
  });

  test('缺少 bundled_seeded.json 且磁盘存在旧协议包时首次启动即完成迁移', () async {
    final extDir = Directory('${tempDir.path}${Platform.pathSeparator}ext');
    await extDir.create(recursive: true);
    final legacyFile = File(
      '${extDir.path}${Platform.pathSeparator}com.litang.theme.catppuccin.ltplug',
    );
    await legacyFile.writeAsString(
      '{"format":"ltplug","payload":"{\\"schemaVersion\\":1,\\"id\\":\\"com.litang.theme.catppuccin\\"}"}',
    );
    final seededFile = File(
      '${extDir.path}${Platform.pathSeparator}bundled_seeded.json',
    );
    expect(await seededFile.exists(), isFalse);

    await ExtHost.instance.bootstrap();

    final rec = ExtHost.instance.findRecord('com.litang.theme.catppuccin');
    expect(rec, isNotNull);
    expect(rec!.package.schemaVersion, 2);
    expect(rec.package.minHostApi, 8);
    expect(await seededFile.exists(), isTrue);
  });
}
