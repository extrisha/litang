import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/ext/ext_models.dart';
import 'package:project_usst/data/ext/ext_store.dart';
import 'package:project_usst/main.dart';
import 'package:project_usst/pages/today/widgets/today_header_bar.dart';
import 'package:project_usst/services/ext/ext_host.dart';
import 'package:project_usst/services/webview_env.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('ext_nav_slot_test_');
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

  ExtRecord makeSlotRecord({required bool enabled}) {
    return ExtRecord(
      package: const ExtPackage(
        schemaVersion: 1,
        id: 'com.litang.ext.forum',
        name: '示例扩展',
        version: '1.0.0',
        minHostApi: 2,
        keyId: 'test',
        description: '',
        permissions: <ExtPermission>{},
        hooks: <String>{},
        navSlot: ExtNavSlot(
          slot: kExtNavSlot3,
          label: '示例扩展',
          icon: 'rate_review',
        ),
        workerHtml: null,
        uiHtml: '<html><body>Forum</body></html>',
        rawEnvelopeJson: '{}',
        sha256Fingerprint: 'abcd',
      ),
      enabled: enabled,
      installedAt: DateTime(2026, 1, 1),
    );
  }

  testWidgets('AppBottomNav 与 AppDesktopNavRail 根据 slot3 动态切换地图与扩展', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: AppBottomNav(index: 0, onSelected: (_) {}),
        ),
      ),
    );
    expect(find.text('地图'), findsOneWidget);
    expect(find.text('示例扩展'), findsNothing);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: AppBottomNav(
            index: 3,
            onSelected: (_) {},
            slot3: const ExtNavSlot(
              slot: kExtNavSlot3,
              label: '示例扩展',
              icon: 'rate_review',
            ),
          ),
        ),
      ),
    );
    expect(find.text('示例扩展'), findsOneWidget);
    expect(find.text('地图'), findsNothing);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppDesktopNavRail(
            index: 3,
            onSelected: (_) {},
            slot3: const ExtNavSlot(
              slot: kExtNavSlot3,
              label: '示例扩展',
              icon: 'rate_review',
            ),
          ),
        ),
      ),
    );
    expect(find.byTooltip('示例扩展'), findsOneWidget);
    expect(find.byTooltip('地图'), findsNothing);
  });

  testWidgets('TodayHeaderBar 仅在传入 onOpenMap 时显示右上角地图入口', (tester) async {
    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TodayHeaderBar(
            selectedWeek: 1,
            currentWeek: 1,
            termLabel: '2026-2027 第1学期',
            weekMenuOpen: false,
            weekAnchorKey: key,
            onOpenWeekMenu: () {},
            onBackToCurrentWeek: () {},
            onOpenMap: null,
          ),
        ),
      ),
    );
    expect(find.byTooltip('校园地图'), findsNothing);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TodayHeaderBar(
            selectedWeek: 1,
            currentWeek: 1,
            termLabel: '2026-2027 第1学期',
            weekMenuOpen: false,
            weekAnchorKey: key,
            onOpenWeekMenu: () {},
            onBackToCurrentWeek: () {},
            onOpenMap: () {},
          ),
        ),
      ),
    );
    expect(find.byTooltip('校园地图'), findsOneWidget);
  });

  test('ExtHost.activeNavSlotRecord 仅匹配已启用且含 uiHtml 的槽位扩展', () {
    ExtHost.instance.records.value = <ExtRecord>[
      makeSlotRecord(enabled: false),
    ];
    expect(ExtHost.instance.hasNavSlotOverride(kExtNavSlot3), isFalse);

    ExtHost.instance.records.value = <ExtRecord>[makeSlotRecord(enabled: true)];
    expect(ExtHost.instance.hasNavSlotOverride(kExtNavSlot3), isTrue);
    expect(
      ExtHost.instance.activeNavSlotRecord(kExtNavSlot3)?.id,
      'com.litang.ext.forum',
    );
  });

  test('ExtHost.activeNavSlotRecord 支持无 uiHtml 的 uiMode: native 槽位扩展', () {
    ExtHost.instance.records.value = <ExtRecord>[
      ExtRecord(
        package: const ExtPackage(
          schemaVersion: 1,
          id: 'com.litang.ext.forum.native',
          name: '示例扩展',
          version: '2.0.0',
          minHostApi: 3,
          keyId: 'test',
          description: '',
          permissions: <ExtPermission>{},
          hooks: <String>{},
          navSlot: ExtNavSlot(
            slot: kExtNavSlot3,
            label: '示例扩展',
            icon: 'rate_review',
          ),
          uiMode: ExtUiMode.native,
          workerHtml: '<html><body>worker</body></html>',
          uiHtml: null,
          rawEnvelopeJson: '{}',
          sha256Fingerprint: 'efgh',
        ),
        enabled: true,
        installedAt: DateTime(2026, 1, 2),
      ),
    ];
    expect(ExtHost.instance.hasNavSlotOverride(kExtNavSlot3), isTrue);
    expect(
      ExtHost.instance.activeNavSlotRecord(kExtNavSlot3)?.id,
      'com.litang.ext.forum.native',
    );
  });

  testWidgets('nav.todayAction 与 qr_code 图标在今日页激活切换，其余页签保持今日', (tester) async {
    final parsed = ExtNavSlot.fromJson(<String, dynamic>{
      'slot': kExtNavTodayAction,
      'label': '二维码',
      'icon': 'qr_code',
    });
    expect(parsed.slot, kExtNavTodayAction);
    expect(parsed.label, '二维码');
    expect(parsed.icon, 'qr_code');

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: AppBottomNav(
            index: 0,
            onSelected: (_) {},
            todayAction: parsed,
          ),
        ),
      ),
    );
    expect(find.text('今日'), findsOneWidget);
    expect(find.text('二维码'), findsNothing);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: AppBottomNav(
            index: 2,
            onSelected: (_) {},
            todayAction: parsed,
          ),
        ),
      ),
    );
    expect(find.text('二维码'), findsOneWidget);
    expect(find.byIcon(Icons.qr_code_2), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppDesktopNavRail(
            index: 2,
            onSelected: (_) {},
            todayAction: parsed,
          ),
        ),
      ),
    );
    expect(find.byTooltip('二维码'), findsOneWidget);
    expect(find.byIcon(Icons.qr_code_2), findsOneWidget);
  });
}
