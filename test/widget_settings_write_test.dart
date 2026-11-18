import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_palette.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/data/cache_store.dart';
import 'package:project_usst/pages/widget/widget_settings_section.dart';
import 'package:project_usst/services/weather_service.dart';
import 'package:project_usst/services/widget_settings_store.dart';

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
      MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(
          body: SingleChildScrollView(
            padding: EdgeInsets.all(16),
            child: WidgetSettingsSection(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// 点开胶囊下拉菜单并选择一项。
  Future<void> pickDropdown(
    WidgetTester tester,
    String triggerLabel,
    String optionLabel,
  ) async {
    final trigger = find.text(triggerLabel);
    await tester.ensureVisible(trigger);
    await tester.pumpAndSettle();
    await tester.tap(trigger);
    await tester.pumpAndSettle();
    await tester.tap(find.text(optionLabel).last);
    await tester.pumpAndSettle();
  }

  /// 点一个普通选项（例如分段按钮）。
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

    await pickDropdown(tester, '跟随系统', '深色');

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

    await tapTile(tester, '作业');

    final byKey = <String, Object?>{for (final w in writes()) w.$1: w.$2};
    expect(byKey['widget_view_mode_default'], 'todo');
    expect(byKey['widget_view_mode'], 'todo', reason: '用户显式改了默认视图，当前值也跟着切');
  });

  testWidgets('保存后会通知原生重绘', (tester) async {
    await pumpPage(tester);
    calls.clear();

    await pickDropdown(tester, '磨砂玻璃', '实心卡片');

    expect(
      calls.where((c) => c.method == 'updateWidget'),
      isNotEmpty,
      reason: '不通知 updateWidget，桌面上改了也看不出来',
    );
  });

  testWidgets('滑杆：读屏念百分比，非磨砂玻璃时隐藏不透明度', (tester) async {
    await pumpPage(tester);
    expect(find.byType(Slider), findsNWidgets(2));
    final slider = tester.widget<Slider>(find.byType(Slider).first);

    expect(
      slider.semanticFormatterCallback?.call(slider.value),
      '85%',
      reason: '40~100 是百分比，读屏不该只念一个数',
    );
    expect(slider.divisions, isNull, reason: '连续拖动更跟手，不再按整数格吸附');

    final theme = AppTheme.light().sliderTheme;
    expect(
      theme.disabledActiveTrackColor,
      isNotNull,
      reason: '不给就回落到 M3 的 onSurface 12%，和这套皮肤不是一家',
    );
    expect(theme.disabledInactiveTrackColor, isNotNull);
    expect(theme.disabledThumbColor, isNotNull);

    await pickDropdown(tester, '磨砂玻璃', '实心卡片');
    expect(find.byType(Slider), findsOneWidget);
  });

  testWidgets('保存后会同时通知 4×2 与 4×1 两个原生小组件', (tester) async {
    await pumpPage(tester);
    calls.clear();

    await pickDropdown(tester, '磨砂玻璃', '实心卡片');

    final updatedNames = <Object?>[
      for (final call in calls)
        if (call.method == 'updateWidget') (call.arguments as Map)['android'],
    ];
    expect(
      updatedNames,
      containsAll(<String>[
        'TodayScheduleWidgetProvider',
        'TodayCompactWidgetProvider',
      ]),
    );
  });

  test('refreshWeatherStatus 成功直接写天气与时间戳；失败时不擦掉原有成功时间', () async {
    final store = <String, Object?>{
      'weather_synced_at': 1700000000000,
      'weather_source': '中国天气网',
    };
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          final args = (call.arguments as Map?) ?? const <Object?, Object?>{};
          if (call.method == 'getWidgetData') {
            return store[args['id'] as String];
          }
          if (call.method == 'saveWidgetData') {
            store[args['id'] as String] = args['data'];
            return true;
          }
          return null;
        });

    final failed = await WidgetSettingsStore.refreshWeatherStatus(
      fetcher: () async =>
          (summary: WeatherSummary.fallback(), error: 'timeout'),
    );
    expect(failed.syncedAt, 1700000000000, reason: '失败时应保留上次成功时间');
    expect(failed.error, 'timeout');
    expect(store['weather_synced_at'], 1700000000000);
    expect(store['weather_last_error'], 'timeout');

    calls.clear();
    final ok = await WidgetSettingsStore.refreshWeatherStatus(
      fetcher: () async => (
        summary: WeatherSummary(
          hasRainOrSnow: false,
          weatherStatus: '晴',
          rainTimeWindow: '今日全天无雨',
          probabilityText: '全天干爽',
          umbrellaAdvice: '',
          tempRange: '12° ~ 20°C',
          iconType: 'sunny',
          updatedAt: DateTime(2026, 11, 18, 10),
        ),
        error: null,
      ),
    );
    expect(ok.error, isNull);
    expect(ok.source, '中国天气网');
    expect(ok.syncedAt, greaterThan(1700000000000));
    expect(store['weather_time_window'], '今日全天无雨');
    expect(store['weather_last_error'], '');
    expect(calls.where((c) => c.method == 'updateWidget'), hasLength(2));
  });

  testWidgets('预览卡片实时跟随主题深浅色与默认显示模式变化', (tester) async {
    await pumpPage(tester);
    expect(find.text('查待办'), findsOneWidget);
    expect(find.text('今日 3 节'), findsOneWidget);
    expect(find.textContaining('高等数学 (下)'), findsNWidgets(2));
    final lightSample = tester.widget<Text>(find.text('11月14日'));
    expect(lightSample.style?.color, AppPalette.light.textPrimary);

    await pickDropdown(tester, '跟随系统', '深色');
    await tapTile(tester, '作业');
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 800));
    await tester.pumpAndSettle();

    final darkSample = tester.widget<Text>(find.text('11月14日'));
    expect(darkSample.style?.color, AppPalette.dark.textPrimary);
    expect(find.text('查课表'), findsOneWidget);
    expect(find.text('今日 3 节'), findsNothing);
    expect(find.text('高数第四章习题'), findsOneWidget);
    expect(find.textContaining('一网畅学'), findsOneWidget);
    expect(find.textContaining('学习通'), findsOneWidget);
    // 4×1 紧凑小组件始终展示下一节课与天气
    expect(find.text('08:00 高等数学 (下)'), findsOneWidget);
  });
}
