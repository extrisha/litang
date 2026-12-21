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
        schemaVersion: kExtSchemaVersion,
        id: 'com.litang.ext.sample',
        name: '示例扩展',
        version: '1.0.0',
        minHostApi: kExtHostApiVersion,
        keyId: 'test',
        description: '',
        permissions: <ExtPermission>{},
        navSlot: ExtNavSlot(
          slot: kExtNavSlot3,
          label: '示例扩展',
          icon: 'rate_review',
        ),
        workerHtml: null,
        uiHtml: '<html><body>Sample</body></html>',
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
      'com.litang.ext.sample',
    );
  });

  test('ExtHost.activeNavSlotRecord 支持无 uiHtml 的 uiMode: native 槽位扩展', () {
    ExtHost.instance.records.value = <ExtRecord>[
      ExtRecord(
        package: const ExtPackage(
          schemaVersion: kExtSchemaVersion,
          id: 'com.litang.ext.sample.native',
          name: '示例扩展',
          version: '2.0.0',
          minHostApi: kExtHostApiVersion,
          keyId: 'test',
          description: '',
          permissions: <ExtPermission>{},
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
      'com.litang.ext.sample.native',
    );
  });

  testWidgets('nav.reselect.* 在全部四个 Tab 选中时触发重选回调与文案图标切换', (tester) async {
    final specs = <({int tabIndex, String slot, String label, String icon})>[
      (tabIndex: 0, slot: kExtNavReselectHome, label: '回顶', icon: 'home'),
      (tabIndex: 1, slot: kExtNavReselectLife, label: '速查', icon: 'search'),
      (tabIndex: 2, slot: kExtNavReselectToday, label: '快捷', icon: 'qr_code'),
      (
        tabIndex: 4,
        slot: kExtNavReselectProfile,
        label: '工具',
        icon: 'settings',
      ),
    ];

    final actions = <int, ExtNavSlot>{
      for (final s in specs)
        s.tabIndex: ExtNavSlot.fromJson(<String, dynamic>{
          'slot': s.slot,
          'label': s.label,
          'icon': s.icon,
        }),
    };

    for (final s in specs) {
      int? selected;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            bottomNavigationBar: AppBottomNav(
              index: s.tabIndex,
              onSelected: (i) => selected = i,
              reselectActions: actions,
            ),
          ),
        ),
      );
      expect(find.text(s.label), findsOneWidget);
      await tester.tap(find.text(s.label));
      expect(selected, s.tabIndex, reason: '${s.slot} 再次点击应回调当前 Tab');

      // 桌面侧栏同步校验
      selected = null;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AppDesktopNavRail(
              index: s.tabIndex,
              onSelected: (i) => selected = i,
              reselectActions: actions,
            ),
          ),
        ),
      );
      expect(find.byTooltip(s.label), findsOneWidget);
      await tester.tap(find.byTooltip(s.label));
      expect(selected, s.tabIndex, reason: '桌面侧栏 ${s.slot} 再次点击应回调当前 Tab');
    }

    // 未选中 Tab 保持默认标签
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: AppBottomNav(
            index: 3,
            onSelected: (_) {},
            reselectActions: actions,
          ),
        ),
      ),
    );
    expect(find.text('今日'), findsOneWidget);
    expect(find.text('快捷'), findsNothing);
  });
}
