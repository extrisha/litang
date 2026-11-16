import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/data/cache_store.dart';
import 'package:project_usst/pages/widget_settings_page.dart';

/// 小组件设置页写盘行为的回归测试。
///
/// 背景：以前「默认显示」和「当前显示」共用一个 key（`widget_view_mode`），
/// 于是
///   * 在桌面上点一下切换按钮，设置页里选的默认值就被悄悄改掉；
///   * 反过来，只在设置页拖一下透明度，也会把用户在桌面上切好的状态顶回去。
///
/// 现在：设置页只写 `widget_view_mode_default`；只有用户**真的改了**默认视图
/// 时才顺带把 `widget_view_mode`（当前值）也覆盖一次。
///
/// 注：这里让 `CacheStore` 的目录访问直接抛错——真实文件 IO 在 `testWidgets`
/// 的 fake-async 里永远不会完成，页面自己的 `_loadLocal` / `_saveLocal` 都有
/// try/catch，抛错正好走「没有本地缓存」那条分支。
void main() {
  const channel = MethodChannel('home_widget');
  late List<MethodCall> calls;

  setUp(() {
    CacheStore.clearMemory();
    CacheStore.directoryOverride = () async =>
        throw const FileSystemException('测试环境不落盘');

    calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          if (call.method == 'getWidgetData') return null;
          if (call.method == 'saveWidgetData') return true;
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    CacheStore.directoryOverride = null;
    CacheStore.clearMemory();
  });

  /// 取这一次 `saveWidgetData` 写进去的 (key, value)。
  List<(String, Object?)> writes() => <(String, Object?)>[
    for (final call in calls)
      if (call.method == 'saveWidgetData')
        (
          (call.arguments as Map)['id'] as String,
          (call.arguments as Map)['data'],
        ),
  ];

  Future<void> pumpPage(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light(), home: const WidgetSettingsPage()),
    );
    await tester.pumpAndSettle();
  }

  /// 点一个设置项：先滚到可见再点（页面是长列表，主题项在折叠线以下）。
  Future<void> tapTile(WidgetTester tester, String label) async {
    final target = find.text(label);
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  testWidgets('只改主题：写默认值，但不动当前模式', (tester) async {
    await pumpPage(tester);
    calls.clear();

    await tapTile(tester, '深色');

    final keys = writes().map((w) => w.$1).toList();
    expect(keys, contains('widget_theme'));
    expect(
      keys,
      contains('widget_view_mode_default'),
      reason: '默认值每次都写一遍（幂等，便于老版本补齐）',
    );
    expect(
      keys,
      isNot(contains('widget_view_mode')),
      reason: '改主题不该把桌面上手动切换过的状态顶掉',
    );
  });

  testWidgets('改默认视图：同时写默认值和当前模式', (tester) async {
    await pumpPage(tester);
    calls.clear();

    await tapTile(tester, '待办作业');

    final byKey = <String, Object?>{for (final w in writes()) w.$1: w.$2};
    expect(byKey['widget_view_mode_default'], 'todo');
    expect(byKey['widget_view_mode'], 'todo', reason: '用户显式改了默认视图，当前值也跟着切');
  });

  testWidgets('保存后会通知原生重绘', (tester) async {
    await pumpPage(tester);
    calls.clear();

    await tapTile(tester, '实心卡片');

    expect(
      calls.where((c) => c.method == 'updateWidget'),
      isNotEmpty,
      reason: '不通知 updateWidget，桌面上改了也看不出来',
    );
  });

  testWidgets('滑杆：读屏念百分比，禁用态有自己的配色', (tester) async {
    await pumpPage(tester);
    final slider = tester.widget<Slider>(find.byType(Slider));

    expect(
      slider.semanticFormatterCallback?.call(slider.value),
      '85%',
      reason: '40~100 是百分比，读屏不该只念一个数',
    );
    expect(slider.divisions, 60, reason: '1% 一档');

    final theme = AppTheme.light().sliderTheme;
    expect(
      theme.disabledActiveTrackColor,
      isNotNull,
      reason: '不给就回落到 M3 的 onSurface 12%，和这套皮肤不是一家',
    );
    expect(theme.disabledInactiveTrackColor, isNotNull);
    expect(theme.disabledThumbColor, isNotNull);
  });
}
