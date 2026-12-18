import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/app_tokens.dart';
import 'package:project_usst/data/ext/ext_models.dart';
import 'package:project_usst/data/ext/ext_native_ui_models.dart';
import 'package:project_usst/data/ext/ext_store.dart';
import 'package:project_usst/pages/ext/ext_native_detail_page.dart';
import 'package:project_usst/pages/ext/ext_native_blocks.dart';
import 'package:project_usst/pages/ext/ext_native_grid_map.dart';
import 'package:project_usst/pages/ext/ext_native_sheet.dart';
import 'package:project_usst/pages/ext/ext_native_view.dart';
import 'package:project_usst/pages/ext/ext_view_page.dart';
import 'package:project_usst/services/ext/ext_bridge.dart';
import 'package:project_usst/services/ext/ext_host.dart';
import 'package:project_usst/services/screen_control.dart';
import 'package:project_usst/services/webview_env.dart';
import 'package:project_usst/widgets/app_choice_chip.dart';
import 'package:project_usst/widgets/app_data_image.dart';
import 'package:project_usst/widgets/app_overlays.dart';
import 'package:project_usst/widgets/app_routes.dart';
import 'package:project_usst/widgets/app_search_field.dart';
import 'package:project_usst/widgets/app_segmented_control.dart';
import 'package:project_usst/widgets/app_slider.dart';
import 'package:project_usst/widgets/app_surfaces.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('ext_native_ui_test_');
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

  ExtRecord makeNativeRecord({
    String id = 'com.litang.ext.native',
    Set<String> cardSlots = const <String>{},
  }) {
    return ExtRecord(
      package: ExtPackage(
        schemaVersion: 1,
        id: id,
        name: '原生测试扩展',
        version: '2.0.0',
        minHostApi: 3,
        keyId: 'test',
        description: '',
        permissions: const <ExtPermission>{},
        hooks: const <String>{},
        uiMode: ExtUiMode.native,
        cardSlots: cardSlots,
        workerHtml: '<html><body>worker</body></html>',
        uiHtml: null,
        rawEnvelopeJson: '{}',
        sha256Fingerprint: '1' * 64,
      ),
      enabled: true,
      installedAt: DateTime(2026, 1, 1),
    );
  }

  test('section_group slider 解析数值、标签并忽略非有限数值', () {
    final item = ExtNativeGroupItem.tryFromJson(<String, dynamic>{
      'kind': 'slider',
      'id': 'volume',
      'title': '音量',
      'value': 35,
      'min': 10,
      'max': 90.0,
      'step': 5,
      'minLabel': ' 静音 ',
      'maxLabel': '最大',
      'unit': '%',
    })!;
    expect(item.kind, ExtNativeGroupItemKind.slider);
    expect(item.value, 35);
    expect(item.min, 10.0);
    expect(item.max, 90.0);
    expect(item.step, 5.0);
    expect(item.minLabel, '静音');
    expect(item.maxLabel, '最大');
    expect(item.unit, '%');

    final invalid = ExtNativeGroupItem.tryFromJson(<String, dynamic>{
      'kind': 'slider',
      'title': '无效数值',
      'min': double.nan,
      'max': double.infinity,
      'step': 'invalid',
    })!;
    expect(invalid.min, isNull);
    expect(invalid.max, isNull);
    expect(invalid.step, isNull);
  });

  testWidgets('section_group slider 渲染、连续拖动并在放手时派发吸附值', (tester) async {
    final actions = <(String, Object?, Object?)>[];
    const payload = <String, dynamic>{'source': 'volume'};
    Widget buildSlider({double value = 35, String valueText = '宿主音量'}) =>
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: ExtNativeBlockWidget(
              block: ExtNativeSectionGroupBlock(
                items: <ExtNativeGroupItem>[
                  ExtNativeGroupItem(
                    kind: ExtNativeGroupItemKind.slider,
                    id: 'volume',
                    title: '音量',
                    min: 10,
                    max: 90,
                    step: 5,
                    value: value,
                    valueText: valueText,
                    minLabel: '静音',
                    maxLabel: '最大',
                    unit: '%',
                    payload: payload,
                  ),
                ],
              ),
              onAction: (id, {value, payload}) {
                actions.add((id, value, payload));
              },
            ),
          ),
        );
    await tester.pumpWidget(buildSlider());

    expect(find.text('音量'), findsOneWidget);
    expect(find.text('静音'), findsOneWidget);
    expect(find.text('最大'), findsOneWidget);
    expect(find.text('宿主音量'), findsOneWidget);
    expect(find.byType(AppSliderRow), findsOneWidget);
    expect(tester.widget<Slider>(find.byType(Slider)).divisions, isNull);

    AppSliderRow row() =>
        tester.widget<AppSliderRow>(find.byType(AppSliderRow));
    row().onChanged!(38);
    await tester.pump();
    expect(row().value, 38);
    expect(find.text('40%'), findsOneWidget);
    expect(find.text('宿主音量'), findsNothing);
    expect(actions, isEmpty);

    row().onChanged!(11);
    await tester.pump();
    expect(find.text('10%'), findsOneWidget);
    expect(find.text('静音'), findsOneWidget);
    expect(find.text('最大'), findsOneWidget);
    row().onChanged!(89);
    await tester.pump();
    expect(find.text('90%'), findsOneWidget);
    expect(find.text('静音'), findsOneWidget);
    expect(find.text('最大'), findsOneWidget);

    row().onChangeEnd!(38);
    await tester.pump();
    expect(actions, <(String, Object?, Object?)>[('volume', 40.0, payload)]);
    expect(row().value, 40.0);
    expect(find.text('40%'), findsOneWidget);
    expect(find.text('宿主音量'), findsNothing);

    await tester.pumpWidget(buildSlider(value: 40, valueText: '40%'));
    expect(row().value, 40.0);
    expect(find.text('40%'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1600));
    expect(row().value, 40.0);
    expect(find.text('40%'), findsOneWidget);
  });

  testWidgets('section_group slider 未收到回传时超时回退到真实值', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: ExtNativeBlockWidget(
            block: const ExtNativeSectionGroupBlock(
              items: <ExtNativeGroupItem>[
                ExtNativeGroupItem(
                  kind: ExtNativeGroupItemKind.slider,
                  id: 'volume',
                  title: '音量',
                  min: 10,
                  max: 90,
                  step: 5,
                  value: 35,
                  valueText: '宿主音量',
                  unit: '%',
                ),
              ],
            ),
            onAction: (id, {value, payload}) {},
          ),
        ),
      ),
    );

    AppSliderRow row() =>
        tester.widget<AppSliderRow>(find.byType(AppSliderRow));
    row().onChanged!(38);
    await tester.pump();
    row().onChangeEnd!(38);
    await tester.pump();
    expect(row().value, 40.0);
    expect(find.text('40%'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1600));
    expect(find.text('宿主音量'), findsOneWidget);
    expect(find.text('40%'), findsNothing);
    expect(row().value, 35);
  });

  test('ExtNativePageSpec 解析安全跳过未知积木并截断超限列表', () {
    final spec = ExtNativePageSpec.fromJson(<String, dynamic>{
      'title': '测试页',
      'blocks': <Map<String, dynamic>>[
        <String, dynamic>{'type': 'unknown_widget', 'foo': 'bar'},
        <String, dynamic>{
          'type': 'feed_card',
          'id': 'f1',
          'title': '高数',
          'tags': List<String>.generate(20, (i) => 't$i'),
        },
        ...List<Map<String, dynamic>>.generate(
          250,
          (i) => <String, dynamic>{'type': 'section_header', 'title': 'h$i'},
        ),
      ],
    });

    expect(spec.blocks.length, kExtNativeMaxBlocks);
    final first = spec.blocks.first as ExtNativeFeedCardBlock;
    expect(first.tags.length, kExtNativeMaxTags);
  });

  testWidgets('ExtNativeView 渲染积木、150ms 搜索防抖且不丢失输入焦点、支持详情页与浮层', (tester) async {
    final record = makeNativeRecord();
    ExtHost.instance.records.value = <ExtRecord>[record];

    final events = <(String, Map<String, dynamic>)>[];
    ExtHost.instance.debugEventObserver = (id, event, data) {
      events.add((event, data));
    };

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(body: ExtNativeView(pluginId: record.id)),
      ),
    );
    await tester.pump();

    expect(events.any((e) => e.$1 == 'ui.mount'), isTrue);

    await ExtHost.instance.bridge.handleCall(
      record.package,
      ExtEndpointSource.worker,
      'ui.render',
      <String, dynamic>{
        'slot': 'main',
        'page': <String, dynamic>{
          'title': '示例扩展',
          'segmented': <String, dynamic>{
            'id': 'tab',
            'selected': 'course',
            'expanded': true,
            'options': <Map<String, dynamic>>[
              <String, dynamic>{'value': 'course', 'label': '课程点评'},
              <String, dynamic>{'value': 'canteen', 'label': '食堂窗口'},
            ],
          },
          'searchBar': <String, dynamic>{
            'id': 'main_search',
            'placeholder': '搜索课程…',
            'value': '',
          },
          'filterBar': <String, dynamic>{
            'controls': <Map<String, dynamic>>[
              <String, dynamic>{
                'type': 'select',
                'id': 'sort',
                'label': '排序',
                'value': 'rating',
                'options': <Map<String, dynamic>>[
                  <String, dynamic>{'value': 'rating', 'label': '评分'},
                ],
              },
              <String, dynamic>{
                'type': 'chip',
                'id': 'high',
                'label': '高分',
                'selected': false,
              },
            ],
          },
          'blocks': <Map<String, dynamic>>[
            <String, dynamic>{
              'type': 'status_card',
              'icon': 'radar',
              'title': '监控中',
              'subtitle': '上次检查：刚刚',
              'badge': '演练中',
              'tone': 'success',
              'tags': <String>['前台守护'],
              'metrics': <Map<String, dynamic>>[
                <String, dynamic>{'label': '轮询周期', 'value': '20 秒'},
                <String, dynamic>{'label': '已处理', 'value': '3 条'},
              ],
            },
            <String, dynamic>{
              'type': 'section_group',
              'items': <Map<String, dynamic>>[
                <String, dynamic>{
                  'kind': 'switch',
                  'id': 'sw_monitor',
                  'title': '开启监控',
                  'value': true,
                },
                <String, dynamic>{
                  'kind': 'select',
                  'id': 'sel_mode',
                  'title': '检查模式',
                  'value': 'fast',
                  'options': <Map<String, dynamic>>[
                    <String, dynamic>{'value': 'fast', 'label': '快速'},
                  ],
                },
              ],
            },
            <String, dynamic>{
              'type': 'chips_card',
              'title': '间隔',
              'actionId': 'set_interval',
              'selected': '20',
              'options': <Map<String, dynamic>>[
                <String, dynamic>{'value': '10', 'label': '10 秒'},
                <String, dynamic>{'value': '20', 'label': '20 秒'},
              ],
            },
            <String, dynamic>{
              'type': 'feed_card',
              'id': 'c1',
              'title': '高等数学',
              'subtitle': '张老师',
              'badge': '4.8 ★',
              'tags': <String>['给分好'],
              'actionId': 'open_detail',
            },
            <String, dynamic>{
              'type': 'log_box',
              'title': '运行日志',
              'lines': <String>['12:00:00 启动'],
            },
          ],
        },
      },
    );
    await tester.pumpAndSettle();

    expect(find.text('示例扩展'), findsOneWidget);
    expect(find.text('监控中'), findsOneWidget);
    expect(find.text('开启监控'), findsOneWidget);
    expect(find.text('高等数学'), findsOneWidget);

    // 样式规范断言：顶栏标题为 AppType.title3、全宽 segmented、status_card 图标徽章与指标条、筛选栏与 select 行统一用 AppChoiceChip (AppRadius.md)
    final headerTitle = tester.widget<Text>(find.text('示例扩展'));
    expect(headerTitle.style?.fontSize, AppType.title3);
    expect(
      tester
          .widget<AppSegmentedControl<String>>(
            find.byType(AppSegmentedControl<String>),
          )
          .expanded,
      isTrue,
    );
    expect(find.byType(AppIconBadge), findsOneWidget);
    expect(find.text('前台守护'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AppCard).first,
        matching: find.text('20 秒'),
      ),
      findsOneWidget,
    );
    expect(find.text('轮询周期'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AppListGroup),
        matching: find.byType(AppChoiceChip),
      ),
      findsOneWidget,
    );
    for (final chip in tester.widgetList<AppChoiceChip>(
      find.byType(AppChoiceChip),
    )) {
      final box = tester.widget<AnimatedContainer>(
        find.descendant(
          of: find.byWidget(chip),
          matching: find.byType(AnimatedContainer),
        ),
      );
      expect(
        (box.decoration! as BoxDecoration).borderRadius,
        BorderRadius.circular(AppRadius.md),
      );
    }

    await tester.scrollUntilVisible(
      find.text('12:00:00 启动'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('12:00:00 启动'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('高等数学'),
      -200,
      scrollable: find.byType(Scrollable).last,
    );

    // 搜索防抖 150ms：输入后立即不发，满 150ms 才派发一次
    await tester.enterText(find.byType(TextField), '线性代数');
    await tester.pump(const Duration(milliseconds: 50));
    expect(events.where((e) => e.$1 == 'ui.queryChanged'), isEmpty);

    await tester.pump(const Duration(milliseconds: 120));
    final queryEvents = events.where((e) => e.$1 == 'ui.queryChanged').toList();
    expect(queryEvents, hasLength(1));
    expect(queryEvents.first.$2['query'], '线性代数');

    // 点击卡片触发 ui.action
    await tester.tap(find.text('高等数学'));
    await tester.pump();
    expect(
      events.any(
        (e) => e.$1 == 'ui.action' && e.$2['actionId'] == 'open_detail',
      ),
      isTrue,
    );

    // 推送详情页
    await ExtHost.instance.bridge.handleCall(
      record.package,
      ExtEndpointSource.worker,
      'ui.openDetail',
      <String, dynamic>{
        'detail': <String, dynamic>{
          'title': '课程评价',
          'blocks': <Map<String, dynamic>>[
            <String, dynamic>{
              'type': 'review_card',
              'badge': '5.0 ★',
              'body': '讲得很清楚',
            },
          ],
          'bottomActions': <Map<String, dynamic>>[
            <String, dynamic>{'id': 'fav', 'label': '收藏'},
          ],
        },
      },
    );
    await tester.pumpAndSettle();
    expect(find.text('课程评价'), findsOneWidget);
    expect(find.text('讲得很清楚'), findsOneWidget);

    // 推送半屏浮层
    await ExtHost.instance.bridge.handleCall(
      record.package,
      ExtEndpointSource.worker,
      'ui.openSheet',
      <String, dynamic>{
        'sheet': <String, dynamic>{
          'title': '选择对象',
          'blocks': <Map<String, dynamic>>[
            <String, dynamic>{
              'type': 'banner',
              'message': '请选择课程',
              'tone': 'info',
            },
            <String, dynamic>{
              'type': 'status_card',
              'title': '浮层内卡片',
              'tone': 'neutral',
            },
          ],
        },
      },
    );
    await tester.pumpAndSettle();
    expect(find.text('选择对象'), findsOneWidget);
    expect(find.text('请选择课程'), findsOneWidget);
    final sheetCard = tester.widget<AppCard>(
      find.ancestor(of: find.text('浮层内卡片'), matching: find.byType(AppCard)),
    );
    expect(sheetCard.bordered, isTrue);

    await ExtHost.instance.bridge.handleCall(
      record.package,
      ExtEndpointSource.worker,
      'ui.closeSheet',
      const <String, dynamic>{},
    );
    await tester.pumpAndSettle();
    expect(find.text('选择对象'), findsNothing);
  });

  testWidgets('ExtSlotCards 未安装匹配插件时零高度，安装后正常渲染卡片', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(body: ExtSlotCards(slot: kExtCardSlotLife)),
      ),
    );
    await tester.pump();
    expect(tester.getSize(find.byType(ExtSlotCards)).height, 0);

    final record = makeNativeRecord(
      cardSlots: const <String>{kExtCardSlotLife},
    );
    ExtHost.instance.records.value = <ExtRecord>[record];
    await tester.pump();

    await ExtHost.instance.bridge.handleCall(
      record.package,
      ExtEndpointSource.worker,
      'ui.render',
      <String, dynamic>{
        'slot': kExtCardSlotLife,
        'page': <String, dynamic>{
          'blocks': <Map<String, dynamic>>[
            <String, dynamic>{'type': 'status_card', 'title': '嵌入式卡片已挂载'},
          ],
        },
      },
    );
    await tester.pumpAndSettle();
    expect(find.text('嵌入式卡片已挂载'), findsOneWidget);
  });

  testWidgets('ExtSlotCards 支持 prominent section_header、两行入口及 ui.openMain 跳转', (
    tester,
  ) async {
    final record = makeNativeRecord(
      cardSlots: const <String>{kExtCardSlotProfile},
    );
    ExtHost.instance.records.value = <ExtRecord>[record];

    final events = <(String, Map<String, dynamic>)>[];
    ExtHost.instance.debugEventObserver = (id, event, data) {
      events.add((event, data));
    };

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(
          body: SingleChildScrollView(
            child: ExtSlotCards(slot: kExtCardSlotProfile),
          ),
        ),
      ),
    );
    await tester.pump();

    await ExtHost.instance.bridge.handleCall(
      record.package,
      ExtEndpointSource.worker,
      'ui.render',
      <String, dynamic>{
        'slot': kExtCardSlotProfile,
        'page': <String, dynamic>{
          'blocks': <Map<String, dynamic>>[
            <String, dynamic>{
              'type': 'section_header',
              'title': '签到监控',
              'prominent': true,
            },
            <String, dynamic>{
              'type': 'section_group',
              'items': <Map<String, dynamic>>[
                <String, dynamic>{
                  'kind': 'switch',
                  'id': 'toggle_monitor',
                  'icon': 'radar',
                  'title': '自动监控',
                  'subtitle': '开启后将在前台定时发现进行中的签到',
                  'value': false,
                },
                <String, dynamic>{
                  'kind': 'action',
                  'id': 'open_main',
                  'icon': 'tune',
                  'title': '监控日志与设置',
                  'subtitle': '配置轮询周期、自动策略、雷达基准点与日志',
                },
              ],
            },
          ],
        },
      },
    );
    await tester.pumpAndSettle();

    expect(find.byType(AppSectionTitle), findsOneWidget);
    expect(find.text('签到监控'), findsOneWidget);
    expect(find.text('自动监控'), findsOneWidget);
    expect(find.text('监控日志与设置'), findsOneWidget);

    await tester.tap(find.text('监控日志与设置'));
    await tester.pump();
    expect(
      events.any((e) => e.$1 == 'ui.action' && e.$2['actionId'] == 'open_main'),
      isTrue,
    );

    await ExtHost.instance.bridge.handleCall(
      record.package,
      ExtEndpointSource.worker,
      'ui.render',
      <String, dynamic>{
        'slot': kExtNativeMainSlot,
        'page': <String, dynamic>{
          'title': '签到助手',
          'blocks': <Map<String, dynamic>>[
            <String, dynamic>{'type': 'status_card', 'title': '监控中'},
          ],
        },
      },
    );
    await ExtHost.instance.bridge.handleCall(
      record.package,
      ExtEndpointSource.worker,
      'ui.openMain',
      const <String, dynamic>{},
    );
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(ExtViewPage), findsOneWidget);
    expect(find.text('签到助手'), findsOneWidget);
  });

  testWidgets('filterBar.equalWidth 渲染等分筛选行、全宽二级行及分段行右侧重置按钮', (tester) async {
    final record = makeNativeRecord();
    ExtHost.instance.records.value = <ExtRecord>[record];

    final events = <(String, Map<String, dynamic>)>[];
    ExtHost.instance.debugEventObserver = (id, event, data) {
      events.add((event, data));
    };

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(body: ExtNativeView(pluginId: record.id)),
      ),
    );
    await tester.pump();

    await ExtHost.instance.bridge.handleCall(
      record.package,
      ExtEndpointSource.worker,
      'ui.render',
      <String, dynamic>{
        'slot': 'main',
        'page': <String, dynamic>{
          'title': '示例扩展',
          'segmented': <String, dynamic>{
            'id': 'category',
            'selected': 'canteen',
            'expanded': false,
            'options': <Map<String, dynamic>>[
              <String, dynamic>{'value': 'course', 'label': '课程点评'},
              <String, dynamic>{'value': 'canteen', 'label': '食堂窗口'},
            ],
          },
          'filterBar': <String, dynamic>{
            'equalWidth': true,
            'resetActionId': 'reset_filters',
            'resetLabel': '重置',
            'controls': <Map<String, dynamic>>[
              <String, dynamic>{
                'type': 'select',
                'id': 'sort',
                'label': '按评分',
                'icon': 'star_outline',
                'value': 'rating',
                'selected': false,
                'options': <Map<String, dynamic>>[
                  <String, dynamic>{'value': 'rating', 'label': '按评分'},
                  <String, dynamic>{'value': 'count', 'label': '按评价数'},
                ],
              },
              <String, dynamic>{
                'type': 'chip',
                'id': 'high_rated',
                'label': '4分以上',
                'icon': 'star_outline',
                'selected': false,
              },
              <String, dynamic>{
                'type': 'chip',
                'id': 'favorites_only',
                'label': '我的收藏',
                'icon': 'bookmark_outline',
                'selected': true,
              },
              <String, dynamic>{
                'type': 'select',
                'id': 'canteen_filter',
                'label': '全部食堂',
                'icon': 'storefront',
                'value': '',
                'selected': false,
                'fullWidth': true,
                'searchable': true,
                'options': <Map<String, dynamic>>[
                  <String, dynamic>{'value': '', 'label': '全部食堂'},
                  <String, dynamic>{'value': '四食堂', 'label': '四食堂'},
                ],
              },
            ],
          },
          'blocks': const <Object>[],
        },
      },
    );
    await tester.pumpAndSettle();

    expect(find.byType(AppFilterPill), findsNWidgets(2));
    expect(find.text('按评分'), findsOneWidget);
    expect(find.text('4分以上'), findsOneWidget);
    expect(find.text('我的收藏'), findsOneWidget);
    expect(find.text('全部食堂'), findsOneWidget);
    expect(find.text('重置'), findsOneWidget);

    final sortPill = tester.widget<AppFilterPill>(
      find.byType(AppFilterPill).first,
    );
    expect(sortPill.isFiltered, isFalse);

    final canteenWidth = tester.getSize(find.byType(AppFilterPill).last).width;
    final sortWidth = tester.getSize(find.byType(AppFilterPill).first).width;
    expect(canteenWidth, greaterThan(sortWidth * 2));

    await tester.tap(find.text('重置'));
    await tester.pump();
    expect(
      events.any(
        (e) => e.$1 == 'ui.action' && e.$2['actionId'] == 'reset_filters',
      ),
      isTrue,
    );
  });

  testWidgets('Host API v4 image 积木渲染 Data URI 并响应 keepBright 屏幕提亮', (
    tester,
  ) async {
    const id = 'com.litang.ext.native.v4image';
    final brightnessEvents = <bool>[];
    ScreenControl.debugOverride = (max) async => brightnessEvents.add(max);
    addTearDown(ScreenControl.resetForTesting);

    const png1x1 =
        'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';

    final pkg = ExtPackage.fromPayloadMap(
      <String, dynamic>{
        'schemaVersion': 1,
        'id': id,
        'name': '图片与提亮',
        'version': '1.0.0',
        'minHostApi': 4,
        'uiMode': 'native',
        'workerHtml': '<html><body>worker</body></html>',
      },
      keyId: 'primary-2026',
      rawEnvelopeJson: '{}',
      sha256Fingerprint: '1' * 64,
    );
    ExtHost.instance.records.value = <ExtRecord>[
      ExtRecord(package: pkg, enabled: true, installedAt: DateTime(2026)),
    ];

    final notifier = ExtHost.instance.nativeUiNotifier(id);
    notifier.value = ExtNativeUiState(
      slots: <String, ExtNativePageSpec>{
        kExtNativeMainSlot: ExtNativePageSpec.fromJson(<String, dynamic>{
          'title': '扫码凭证',
          'keepBright': true,
          'blocks': <Map<String, dynamic>>[
            <String, dynamic>{
              'type': 'image',
              'dataUri': png1x1,
              'size': 180,
              'lightCanvas': true,
              'caption': '请对准终端扫码',
              'actionId': 'refresh_code',
            },
          ],
        }),
      },
    );

    final events = <(String, Map<String, dynamic>)>[];
    ExtHost.instance.debugEventObserver = (pid, ev, data) {
      if (pid == id) events.add((ev, data));
    };

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(body: ExtNativeView(pluginId: id)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(AppDataImage), findsOneWidget);
    expect(find.text('请对准终端扫码'), findsOneWidget);
    expect(brightnessEvents, contains(true));

    await tester.tap(find.byType(AppDataImage));
    await tester.pump();
    expect(
      events.any(
        (e) => e.$1 == 'ui.action' && e.$2['actionId'] == 'refresh_code',
      ),
      isTrue,
    );

    // 卸载视图时恢复屏幕亮度
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    await tester.pumpAndSettle();
    expect(brightnessEvents.last, isFalse);
  });

  testWidgets('多视图同时持有 keepBright 时关闭 Sheet 不熄灭底部视图，Detail 被覆盖时恢复亮度', (
    tester,
  ) async {
    const id = 'com.litang.ext.native.bright_holders';
    final brightnessEvents = <bool>[];
    ScreenControl.debugOverride = (max) async => brightnessEvents.add(max);
    addTearDown(ScreenControl.resetForTesting);

    final pkg = ExtPackage.fromPayloadMap(
      <String, dynamic>{
        'schemaVersion': 1,
        'id': id,
        'name': '亮度持有测试',
        'version': '1.0.0',
        'minHostApi': 4,
        'uiMode': 'native',
        'workerHtml': '<html><body>worker</body></html>',
      },
      keyId: 'primary-2026',
      rawEnvelopeJson: '{}',
      sha256Fingerprint: '2' * 64,
    );
    ExtHost.instance.records.value = <ExtRecord>[
      ExtRecord(package: pkg, enabled: true, installedAt: DateTime(2026)),
    ];

    final notifier = ExtHost.instance.nativeUiNotifier(id);
    notifier.value = ExtNativeUiState(
      slots: <String, ExtNativePageSpec>{
        kExtNativeMainSlot: ExtNativePageSpec.fromJson(<String, dynamic>{
          'title': '主视图',
          'keepBright': true,
          'blocks': <Object>[],
        }),
      },
      sheet: ExtNativeSheetSpec.fromJson(<String, dynamic>{
        'id': 's1',
        'title': '凭证浮层',
        'keepBright': true,
        'blocks': <Object>[],
      }),
      detail: ExtNativeDetailSpec.fromJson(<String, dynamic>{
        'id': 'd1',
        'title': '详情页',
        'keepBright': true,
        'blocks': <Object>[],
      }),
    );

    final navKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navKey,
        navigatorObservers: <NavigatorObserver>[appRouteObserver],
        theme: AppTheme.light(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Column(
              children: <Widget>[
                const Expanded(child: ExtNativeView(pluginId: id)),
                ElevatedButton(
                  onPressed: () => showAppSheet<void>(
                    context: context,
                    builder: (_) => const ExtNativeSheet(pluginId: id),
                  ),
                  child: const Text('开浮层'),
                ),
                ElevatedButton(
                  onPressed: () => navKey.currentState!.push(
                    appRoute<void>(
                      (_) => const ExtNativeDetailPage(pluginId: id),
                    ),
                  ),
                  child: const Text('开详情'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(brightnessEvents.last, isTrue);

    // 1. 弹出并关闭 keepBright Sheet：底部 ExtNativeView 仍在，亮度不回落 false
    await tester.tap(find.text('开浮层'));
    await tester.pumpAndSettle();
    brightnessEvents.clear();

    navKey.currentState!.pop();
    await tester.pumpAndSettle();
    expect(brightnessEvents, isNot(contains(false)));

    // 2. 卸载 ExtNativeView 后打开 ExtNativeDetailPage，并在其上再 push 新路由
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navKey,
        navigatorObservers: <NavigatorObserver>[appRouteObserver],
        theme: AppTheme.light(),
        home: const ExtNativeDetailPage(pluginId: id),
      ),
    );
    await tester.pumpAndSettle();
    expect(brightnessEvents.last, isTrue);

    navKey.currentState!.push(
      appRoute<void>((_) => const Scaffold(body: Text('遮挡页'))),
    );
    await tester.pumpAndSettle();
    expect(brightnessEvents.last, isFalse);

    navKey.currentState!.pop();
    await tester.pumpAndSettle();
    expect(brightnessEvents.last, isTrue);
  });

  testWidgets(
    'section_group action 显示 valueText，button_row 等宽排布且关浮层后打开详情不丢事件',
    (tester) async {
      final record = makeNativeRecord(
        cardSlots: const <String>{kExtCardSlotLifeTop},
      );
      ExtHost.instance.records.value = <ExtRecord>[record];

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: <Widget>[ExtSlotCards(slot: kExtCardSlotLifeTop)],
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      await ExtHost.instance.bridge.handleCall(
        record.package,
        ExtEndpointSource.worker,
        'ui.render',
        <String, dynamic>{
          'slot': kExtCardSlotLifeTop,
          'page': <String, dynamic>{
            'blocks': <Map<String, dynamic>>[
              <String, dynamic>{
                'type': 'section_group',
                'items': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'kind': 'action',
                    'id': 'floor_1',
                    'title': '1F · 阅览室',
                    'valueText': '余 12 / 80',
                  },
                ],
              },
              <String, dynamic>{
                'type': 'button_row',
                'buttons': <Map<String, dynamic>>[
                  <String, dynamic>{'id': 'b1', 'label': '选座图'},
                  <String, dynamic>{'id': 'b2', 'label': '搜座'},
                  <String, dynamic>{'id': 'b3', 'label': '更多'},
                ],
              },
            ],
          },
        },
      );
      await tester.pumpAndSettle();
      expect(find.text('余 12 / 80'), findsOneWidget);
      expect(find.text('选座图'), findsOneWidget);

      // 从顶部卡片先打开浮层，随后紧接 ui.closeSheet + ui.openDetail，详情页应能顺利推入
      await ExtHost.instance.bridge.handleCall(
        record.package,
        ExtEndpointSource.worker,
        'ui.openSheet',
        <String, dynamic>{
          'sheet': <String, dynamic>{
            'id': 'qr_sheet',
            'title': '凭证浮层',
            'blocks': <Object>[],
          },
        },
      );
      await tester.pumpAndSettle();
      expect(find.text('凭证浮层'), findsOneWidget);

      await ExtHost.instance.bridge.handleCall(
        record.package,
        ExtEndpointSource.worker,
        'ui.closeSheet',
        const <String, dynamic>{},
      );
      await ExtHost.instance.bridge.handleCall(
        record.package,
        ExtEndpointSource.worker,
        'ui.openDetail',
        <String, dynamic>{
          'detail': <String, dynamic>{
            'id': 'tx_detail',
            'title': '流水详情页',
            'blocks': <Map<String, dynamic>>[
              <String, dynamic>{
                'type': 'banner',
                'message': '明细已打开',
                'tone': 'info',
              },
            ],
          },
        },
      );
      await tester.pumpAndSettle();
      expect(find.text('流水详情页'), findsOneWidget);
      expect(find.text('明细已打开'), findsOneWidget);
    },
  );

  testWidgets('status_card 支持整卡空白区点击、高亮区、内嵌图、对称底栏与搜索栏且互不串扰', (tester) async {
    const tinyPng =
        'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';
    final record = makeNativeRecord(
      id: 'com.litang.ext.unified_card',
      cardSlots: const <String>{kExtCardSlotLifeTop},
    );
    ExtHost.instance.records.value = <ExtRecord>[record];

    final events = <(String, Map<String, dynamic>)>[];
    ExtHost.instance.debugEventObserver = (id, event, data) {
      events.add((event, data));
    };

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(
          body: SingleChildScrollView(
            child: ExtSlotCards(slot: kExtCardSlotLifeTop),
          ),
        ),
      ),
    );
    await tester.pump();

    // 验证未预约态（居中高亮 + 底部搜索栏 + 右侧星标）
    await ExtHost.instance.bridge.handleCall(
      record.package,
      ExtEndpointSource.worker,
      'ui.render',
      <String, dynamic>{
        'slot': kExtCardSlotLifeTop,
        'page': <String, dynamic>{
          'blocks': <Map<String, dynamic>>[
            <String, dynamic>{
              'type': 'status_card',
              'title': '通用预约',
              'icon': 'event_seat',
              'cardActionId': 'open_map',
              'highlight': <String, dynamic>{'title': '未预约', 'centered': true},
              'footerSearch': <String, dynamic>{
                'actionId': 'open_search',
                'placeholder': '搜索编号…',
                'trailingAction': <String, dynamic>{
                  'id': 'open_fav',
                  'icon': 'star_outline',
                  'tooltip': '常用收藏',
                },
              },
            },
          ],
        },
      },
    );
    await tester.pumpAndSettle();

    expect(find.text('未预约'), findsOneWidget);
    expect(find.text('搜索编号…'), findsOneWidget);

    events.clear();
    await tester.tap(find.text('搜索编号…'));
    await tester.pump();
    expect(
      events.where((e) => e.$1 == 'ui.action').map((e) => e.$2['actionId']),
      <Object?>['open_search'],
    );

    events.clear();
    await tester.tap(find.byIcon(Icons.star_outline_rounded));
    await tester.pump();
    expect(
      events.where((e) => e.$1 == 'ui.action').map((e) => e.$2['actionId']),
      <Object?>['open_fav'],
    );

    events.clear();
    await tester.tap(find.text('未预约'));
    await tester.pump();
    expect(
      events.where((e) => e.$1 == 'ui.action').map((e) => e.$2['actionId']),
      <Object?>['open_map'],
    );

    // 切换为已预约态（左侧标签 + 内嵌图片 + 对称双按钮底栏）
    await ExtHost.instance.bridge.handleCall(
      record.package,
      ExtEndpointSource.worker,
      'ui.render',
      <String, dynamic>{
        'slot': kExtCardSlotLifeTop,
        'page': <String, dynamic>{
          'blocks': <Map<String, dynamic>>[
            <String, dynamic>{
              'type': 'status_card',
              'title': '通用预约',
              'icon': 'event_seat',
              'badge': '待签到',
              'tone': 'info',
              'cardActionId': 'open_map',
              'highlight': <String, dynamic>{
                'badge': '明日',
                'badgeTone': 'info',
                'title': '3F · 3102 号位',
                'subtitle': '有效至 22:00',
              },
              'media': <String, dynamic>{
                'dataUri': tinyPng,
                'size': 120,
                'lightCanvas': true,
                'caption': '扫码凭证',
                'actionId': 'zoom_qr',
              },
              'actions': <Map<String, dynamic>>[
                <String, dynamic>{'id': 'hold', 'label': '暂离', 'icon': 'pause'},
                <String, dynamic>{
                  'id': 'release',
                  'label': '退座',
                  'icon': 'logout',
                  'tone': 'danger',
                },
              ],
            },
          ],
        },
      },
    );
    await tester.pumpAndSettle();

    expect(find.text('明日'), findsOneWidget);
    expect(find.text('3F · 3102 号位'), findsOneWidget);
    expect(find.text('有效至 22:00'), findsOneWidget);
    expect(find.byType(AppDataImage), findsOneWidget);

    events.clear();
    await tester.tap(find.byType(AppDataImage));
    await tester.pump();
    expect(
      events.where((e) => e.$1 == 'ui.action').map((e) => e.$2['actionId']),
      <Object?>['zoom_qr'],
    );

    events.clear();
    await tester.tap(find.text('暂离'));
    await tester.pump();
    expect(
      events.where((e) => e.$1 == 'ui.action').map((e) => e.$2['actionId']),
      <Object?>['hold'],
    );

    events.clear();
    await tester.tap(find.text('3F · 3102 号位'));
    await tester.pump();
    expect(
      events.where((e) => e.$1 == 'ui.action').map((e) => e.$2['actionId']),
      <Object?>['open_map'],
    );

    // 验证槽位下拉刷新事件派发
    events.clear();
    await ExtHost.instance.notifySlotRefresh(kExtCardSlotLifeTop);
    expect(
      events.any(
        (e) => e.$1 == 'ui.refresh' && e.$2['slot'] == kExtCardSlotLifeTop,
      ),
      isTrue,
    );
  });

  test('ExtNativeGridMapBlock 支持紧凑数组与 Map 格式解析并校验 life.middleCards 槽位', () {
    expect(kExtAllowedCardSlots.contains(kExtCardSlotLifeMiddle), isTrue);

    final spec = ExtNativeDetailSpec.fromJson(<String, dynamic>{
      'id': 'map_detail',
      'title': '网格选座',
      'segmented': <String, dynamic>{
        'id': 'mode',
        'selected': 'today',
        'options': <Map<String, dynamic>>[
          <String, dynamic>{'value': 'today', 'label': '今日'},
          <String, dynamic>{'value': 'tomorrow', 'label': '明日'},
        ],
      },
      'searchBar': <String, dynamic>{'id': 'locate', 'placeholder': '输入编号'},
      'filterBar': <String, dynamic>{
        'equalWidth': true,
        'controls': <Map<String, dynamic>>[
          <String, dynamic>{
            'type': 'select',
            'id': 'floor',
            'label': '选择楼层',
            'value': '7',
            'options': <Map<String, dynamic>>[
              <String, dynamic>{'value': '7', 'label': '3F · 10空'},
            ],
          },
          <String, dynamic>{
            'type': 'chip',
            'id': 'avail',
            'label': '只看空座',
            'selected': true,
          },
        ],
      },
      'blocks': <Map<String, dynamic>>[
        <String, dynamic>{
          'type': 'grid_map',
          'selectedKey': 'A1',
          'focusKey': 'A1',
          'onlyAvailable': true,
          'statsText': '余 1/2',
          'selectActionId': 'pick_cell',
          'cells': <Object>[
            <Object>[0, 0, 1, 0, 'A1', '101'],
            <String, dynamic>{
              'x': 1,
              'y': 0,
              'kind': 1,
              'status': 'occupied',
              'key': 'A2',
              'label': '102',
            },
            <Object>[0, 1, 2, 0, '', ''],
          ],
        },
      ],
    });

    expect(spec.segmented?.selected, 'today');
    expect(spec.searchBar?.id, 'locate');
    expect(spec.filterBar?.equalWidth, isTrue);
    expect(spec.filterBar?.controls.length, 2);
    expect(spec.blocks.length, 1);
    final grid = spec.blocks.first as ExtNativeGridMapBlock;
    expect(grid.cells.length, 3);
    expect(grid.cells[0].status, 'available');
    expect(grid.cells[0].label, '101');
    expect(grid.cells[1].status, 'occupied');
    expect(grid.cells[2].kind, 2);
  });

  testWidgets('ui.confirm 弹出原生居中确认框，且详情页支持分段器、搜索防抖、grid_map 与叠加浮层', (
    tester,
  ) async {
    final record = makeNativeRecord(
      id: 'com.litang.ext.detail_map',
      cardSlots: const <String>{kExtCardSlotLifeMiddle},
    );
    ExtHost.instance.records.value = <ExtRecord>[record];

    final events = <(String, Map<String, dynamic>)>[];
    ExtHost.instance.debugEventObserver = (id, event, data) {
      events.add((event, data));
    };

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(
          body: SingleChildScrollView(
            child: ExtSlotCards(slot: kExtCardSlotLifeMiddle),
          ),
        ),
      ),
    );
    await tester.pump();

    await ExtHost.instance.bridge.handleCall(
      record.package,
      ExtEndpointSource.worker,
      'ui.render',
      <String, dynamic>{
        'slot': kExtCardSlotLifeMiddle,
        'page': <String, dynamic>{
          'blocks': <Map<String, dynamic>>[
            <String, dynamic>{
              'type': 'status_card',
              'title': '中部槽位卡',
              'icon': 'event_seat',
            },
          ],
        },
      },
    );
    await tester.pumpAndSettle();
    expect(find.text('中部槽位卡'), findsOneWidget);

    // 1. 前台卡片触发 ui.confirm，渲染居中 AppAlertDialog 并返回确认结果
    final confirmFuture = ExtHost.instance.bridge.handleCall(
      record.package,
      ExtEndpointSource.worker,
      'ui.confirm',
      <String, dynamic>{
        'title': '确认操作',
        'message': '是否继续执行？',
        'confirmLabel': '确定',
        'cancelLabel': '取消',
        'tone': 'danger',
      },
    );
    await tester.pumpAndSettle();
    expect(find.text('确认操作'), findsOneWidget);
    expect(find.text('是否继续执行？'), findsOneWidget);
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    final confirmRes = await confirmFuture;
    expect(confirmRes['ok'], isTrue);
    expect((confirmRes['data'] as Map)['confirmed'], isTrue);

    // 2. 打开含 segmented + searchBar + grid_map + bottomActions 的原生详情页
    await ExtHost.instance.bridge.handleCall(
      record.package,
      ExtEndpointSource.worker,
      'ui.openDetail',
      <String, dynamic>{
        'detail': <String, dynamic>{
          'id': 'seat_map',
          'title': '选座图',
          'segmented': <String, dynamic>{
            'id': 'map_mode',
            'expanded': true,
            'selected': 'today',
            'options': <Map<String, dynamic>>[
              <String, dynamic>{'value': 'today', 'label': '今日选座'},
              <String, dynamic>{'value': 'tomorrow', 'label': '明日预约'},
            ],
          },
          'searchBar': <String, dynamic>{
            'id': 'map_locate_input',
            'placeholder': '定位座号',
            'value': '',
          },
          'filterBar': <String, dynamic>{
            'equalWidth': true,
            'controls': <Map<String, dynamic>>[
              <String, dynamic>{
                'type': 'select',
                'id': 'map_select_floor',
                'label': '选择楼层',
                'icon': 'local_library',
                'value': '7',
                'options': <Map<String, dynamic>>[
                  <String, dynamic>{'value': '7', 'label': '3F · 1空'},
                  <String, dynamic>{'value': '8', 'label': '4F · 2空'},
                ],
              },
              <String, dynamic>{
                'type': 'chip',
                'id': 'map_toggle_avail',
                'label': '只看空座',
                'icon': 'filter',
                'selected': false,
              },
            ],
          },
          'blocks': <Map<String, dynamic>>[
            <String, dynamic>{
              'type': 'grid_map',
              'statsText': '余 1/1',
              'selectActionId': 'map_select_seat',
              'cells': <Object>[
                <Object>[0, 0, 1, 0, 'S1', '5475'],
              ],
            },
          ],
          'bottomActions': <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'map_book',
              'label': '确认选座',
              'tone': 'accent',
            },
          ],
        },
      },
    );
    await tester.pumpAndSettle();
    expect(find.text('选座图'), findsOneWidget);
    expect(find.text('今日选座'), findsOneWidget);
    expect(find.text('3F · 1空'), findsOneWidget);
    expect(find.text('只看空座'), findsOneWidget);
    expect(find.text('适中视图'), findsOneWidget);
    expect(find.text('确认选座'), findsOneWidget);

    events.clear();
    await tester.tap(find.text('只看空座'));
    await tester.pump();
    expect(
      events.where((e) => e.$1 == 'ui.action').map((e) => e.$2['actionId']),
      <Object?>['map_toggle_avail'],
    );

    // 3. 在详情页之上打开浮层（如图形验证码）应正常弹出
    await ExtHost.instance.bridge.handleCall(
      record.package,
      ExtEndpointSource.worker,
      'ui.openSheet',
      <String, dynamic>{
        'sheet': <String, dynamic>{
          'id': 'cap',
          'title': '请输入图形验证码',
          'blocks': <Object>[],
        },
      },
    );
    await tester.pumpAndSettle();
    expect(find.text('请输入图形验证码'), findsOneWidget);

    // 4. 关闭浮层时保持动画平滑收起不报错
    await ExtHost.instance.bridge.handleCall(
      record.package,
      ExtEndpointSource.worker,
      'ui.closeSheet',
      const <String, dynamic>{},
    );
    await tester.pumpAndSettle();
    expect(find.text('请输入图形验证码'), findsNothing);
  });

  testWidgets('ExtNativeGridMapWidget 在非正方形地图拉到边界继续拖拽时不发生剧烈抖动', (tester) async {
    tester.view.physicalSize = const Size(390 * 2, 600 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    // 构造宽大于高的非正方形网格（30 列 × 6 行），模拟图书馆长条楼层
    final cells = <ExtNativeGridMapCell>[
      for (var y = 0; y < 6; y++)
        for (var x = 0; x < 30; x++)
          ExtNativeGridMapCell(
            x: x,
            y: y,
            kind: 1,
            status: 'available',
            key: '$x,$y',
            label: '${100 + y * 30 + x}',
          ),
    ];
    final block = ExtNativeGridMapBlock(
      cells: cells,
      onlyAvailable: false,
      selectActionId: 'map_select_seat',
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: SizedBox(
            width: 390,
            height: 600,
            child: ExtNativeGridMapWidget(
              block: block,
              onAction: (_, {payload, value}) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final viewer = tester.widget<InteractiveViewer>(
      find.byType(InteractiveViewer),
    );
    final controller = viewer.transformationController!;
    expect(controller.value.storage.every((v) => v.isFinite), isTrue);

    final center = tester.getCenter(find.byType(InteractiveViewer));
    // 向右拖拽到左边界并继续拖拽，Y 轴位移应保持稳定不剧烈跳变
    final initialTy = controller.value.storage[13];
    final gesture = await tester.startGesture(center);
    for (var i = 0; i < 6; i++) {
      await gesture.moveBy(const Offset(180, 0));
      await tester.pump(const Duration(milliseconds: 16));
      expect(controller.value.storage.every((v) => v.isFinite), isTrue);
      expect((controller.value.storage[13] - initialTy).abs(), lessThan(2.0));
    }
    await gesture.up();
    await tester.pumpAndSettle();

    // 反向拖到右边界、再上下拖到边界均不抛错且数值收敛
    await tester.drag(find.byType(InteractiveViewer), const Offset(-1200, 0));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(InteractiveViewer), const Offset(0, 600));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(InteractiveViewer), const Offset(0, -600));
    await tester.pumpAndSettle();

    expect(controller.value.storage.every((v) => v.isFinite), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('status_card 支持仅右上角 > 跳转、内联输入搜座与卡内列表区', (tester) async {
    await ExtHost.instance.debugReset();
    addTearDown(ExtHost.instance.debugReset);

    final record = makeNativeRecord(
      id: 'com.litang.ext.inline',
      cardSlots: const <String>{kExtCardSlotLifeTop},
    );
    ExtHost.instance.records.value = <ExtRecord>[record];
    final events = <(String, Map<String, dynamic>)>[];
    ExtHost.instance.debugEventObserver = (_, event, data) {
      events.add((event, data));
    };

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(body: ExtSlotCards(slot: kExtCardSlotLifeTop)),
      ),
    );
    await tester.pump();

    await ExtHost.instance.bridge.handleCall(
      record.package,
      ExtEndpointSource.worker,
      'ui.render',
      <String, dynamic>{
        'slot': kExtCardSlotLifeTop,
        'page': <String, dynamic>{
          'blocks': <Map<String, dynamic>>[
            <String, dynamic>{
              'type': 'status_card',
              'title': '通用预约',
              'icon': 'event_seat',
              'cardActionId': 'open_map',
              'cardActionMode': 'chevron',
              'cardActionTooltip': '打开选座图',
              'highlight': <String, dynamic>{'title': '未预约', 'centered': true},
              'footerSearch': <String, dynamic>{
                'fieldId': 'inline_search',
                'value': '',
                'placeholder': '搜索座位号…',
                'trailingActive': true,
                'trailingAction': <String, dynamic>{
                  'id': 'toggle_fav',
                  'icon': 'star',
                  'tooltip': '常用座位',
                },
              },
              'footerItems': <Map<String, dynamic>>[
                <String, dynamic>{
                  'id': '1:101',
                  'title': '101 号座',
                  'subtitle': '2F · 图书馆',
                  'badge': '空闲',
                  'badgeTone': 'success',
                  'actionId': 'book_seat',
                  'payload': <String, dynamic>{'seatKey': '101'},
                },
              ],
              'footerNote': '已展示前 1 个',
            },
          ],
        },
      },
    );
    await tester.pumpAndSettle();

    // 1. cardActionMode: chevron 时点标题/正文不触发跳转，只点 > 才触发
    events.clear();
    await tester.tap(find.text('未预约'));
    await tester.pump();
    expect(
      events.where((e) => e.$1 == 'ui.action').map((e) => e.$2['actionId']),
      isEmpty,
    );

    await tester.tap(find.byTooltip('打开选座图'));
    await tester.pump();
    expect(
      events.where((e) => e.$1 == 'ui.action').map((e) => e.$2['actionId']),
      <Object?>['open_map'],
    );

    // 2. 内联输入框直接复用 AppSearchField（白底），输入触发 ui.queryChanged，点清空立刻发空串
    expect(find.byType(AppSearchField), findsOneWidget);
    events.clear();
    await tester.enterText(find.byType(TextField), '5256');
    await tester.pump(const Duration(milliseconds: 160));
    expect(
      events.where((e) => e.$1 == 'ui.queryChanged').map((e) => e.$2),
      <Map<String, dynamic>>[
        <String, dynamic>{'fieldId': 'inline_search', 'query': '5256'},
      ],
    );

    events.clear();
    await tester.tap(find.byTooltip('清空搜索词'));
    await tester.pump();
    expect(
      events.where((e) => e.$1 == 'ui.queryChanged').map((e) => e.$2),
      <Map<String, dynamic>>[
        <String, dynamic>{'fieldId': 'inline_search', 'query': ''},
      ],
    );

    // 3. 卡内列表项点击触发对应 actionId 与 payload
    events.clear();
    await tester.tap(find.text('101 号座'));
    await tester.pump();
    final action = events.firstWhere((e) => e.$1 == 'ui.action').$2;
    expect(action['actionId'], 'book_seat');
    expect((action['payload'] as Map)['seatKey'], '101');
  });
}
