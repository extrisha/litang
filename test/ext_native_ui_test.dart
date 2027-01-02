import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphor_icons/phosphor_icons.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/app_tokens.dart';
import 'package:project_usst/data/ext/ext_models.dart';
import 'package:project_usst/data/ext/ext_native_ui_models.dart';
import 'package:project_usst/data/ext/ext_store.dart';
import 'package:project_usst/pages/ext/ext_native_detail_page.dart';
import 'package:project_usst/pages/ext/ext_native_blocks.dart';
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
import 'package:project_usst/widgets/app_progress.dart';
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
        schemaVersion: kExtSchemaVersion,
        id: id,
        name: '原生测试扩展',
        version: '2.0.0',
        minHostApi: kExtHostApiVersion,
        keyId: 'test',
        description: '',
        permissions: const <ExtPermission>{},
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
          'type': 'item_card',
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
    final first = spec.blocks.first as ExtNativeItemCardBlock;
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
            'selected': 'docs',
            'expanded': true,
            'options': <Map<String, dynamic>>[
              <String, dynamic>{'value': 'docs', 'label': '文档目录'},
              <String, dynamic>{'value': 'places', 'label': '地点索引'},
            ],
          },
          'searchBar': <String, dynamic>{
            'id': 'main_search',
            'placeholder': '搜索条目…',
            'value': '',
          },
          'filterBar': <String, dynamic>{
            'controls': <Map<String, dynamic>>[
              <String, dynamic>{
                'type': 'select',
                'id': 'sort',
                'label': '排序',
                'value': 'default',
                'options': <Map<String, dynamic>>[
                  <String, dynamic>{'value': 'default', 'label': '默认'},
                ],
              },
              <String, dynamic>{
                'type': 'chip',
                'id': 'recent',
                'label': '最近',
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
              'type': 'item_card',
              'id': 'c1',
              'title': '条目甲',
              'subtitle': '示例部门',
              'badge': '置顶',
              'tags': <String>['常用'],
              'actionId': 'open_detail',
            },
            <String, dynamic>{
              'type': 'mono_box',
              'title': '输出内容',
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
    expect(find.text('条目甲'), findsOneWidget);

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
      find.text('条目甲'),
      -200,
      scrollable: find.byType(Scrollable).last,
    );

    // 搜索防抖 150ms：输入后立即不发，满 150ms 才派发一次
    await tester.enterText(find.byType(TextField), '关键字');
    await tester.pump(const Duration(milliseconds: 50));
    expect(events.where((e) => e.$1 == 'ui.queryChanged'), isEmpty);

    await tester.pump(const Duration(milliseconds: 120));
    final queryEvents = events.where((e) => e.$1 == 'ui.queryChanged').toList();
    expect(queryEvents, hasLength(1));
    expect(queryEvents.first.$2['query'], '关键字');

    // 点击卡片触发 ui.action
    await tester.tap(find.text('条目甲'));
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
          'title': '条目详情',
          'blocks': <Map<String, dynamic>>[
            <String, dynamic>{
              'type': 'article_card',
              'title': '详情说明',
              'badge': '说明',
              'body': '内容清晰完整',
            },
          ],
          'bottomActions': <Map<String, dynamic>>[
            <String, dynamic>{'id': 'pin', 'label': '置顶'},
          ],
        },
      },
    );
    await tester.pumpAndSettle();
    expect(find.text('条目详情'), findsOneWidget);
    expect(find.text('内容清晰完整'), findsOneWidget);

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
              'message': '请选择条目',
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
    expect(find.text('请选择条目'), findsOneWidget);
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
        home: const Scaffold(body: ExtSlotCards(slot: kExtCardSlotLifeBottom)),
      ),
    );
    await tester.pump();
    expect(tester.getSize(find.byType(ExtSlotCards)).height, 0);

    final record = makeNativeRecord(
      cardSlots: const <String>{kExtCardSlotLifeBottom},
    );
    ExtHost.instance.records.value = <ExtRecord>[record];
    await tester.pump();

    await ExtHost.instance.bridge.handleCall(
      record.package,
      ExtEndpointSource.worker,
      'ui.render',
      <String, dynamic>{
        'slot': kExtCardSlotLifeBottom,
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
              'title': '状态提醒',
              'prominent': true,
            },
            <String, dynamic>{
              'type': 'section_group',
              'items': <Map<String, dynamic>>[
                <String, dynamic>{
                  'kind': 'switch',
                  'id': 'toggle_monitor',
                  'icon': 'radar',
                  'title': '自动刷新',
                  'subtitle': '开启后将在前台定时检查状态更新',
                  'value': false,
                },
                <String, dynamic>{
                  'kind': 'action',
                  'id': 'open_main',
                  'icon': 'tune',
                  'title': '运行日志与设置',
                  'subtitle': '配置刷新周期、过滤规则与运行日志',
                },
              ],
            },
          ],
        },
      },
    );
    await tester.pumpAndSettle();

    expect(find.byType(AppSectionTitle), findsOneWidget);
    expect(find.text('状态提醒'), findsOneWidget);
    expect(find.text('自动刷新'), findsOneWidget);
    expect(find.text('运行日志与设置'), findsOneWidget);

    await tester.tap(find.text('运行日志与设置'));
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
          'title': '状态面板',
          'blocks': <Map<String, dynamic>>[
            <String, dynamic>{'type': 'status_card', 'title': '运行中'},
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
    expect(find.text('状态面板'), findsOneWidget);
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
            'selected': 'places',
            'expanded': false,
            'options': <Map<String, dynamic>>[
              <String, dynamic>{'value': 'docs', 'label': '文档目录'},
              <String, dynamic>{'value': 'places', 'label': '地点索引'},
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
                'label': '按时间',
                'icon': 'schedule',
                'value': 'time',
                'selected': false,
                'options': <Map<String, dynamic>>[
                  <String, dynamic>{'value': 'time', 'label': '按时间'},
                  <String, dynamic>{'value': 'name', 'label': '按名称'},
                ],
              },
              <String, dynamic>{
                'type': 'chip',
                'id': 'active_only',
                'label': '仅开放',
                'icon': 'check',
                'selected': false,
              },
              <String, dynamic>{
                'type': 'chip',
                'id': 'pinned_only',
                'label': '已置顶',
                'icon': 'bookmark_outline',
                'selected': true,
              },
              <String, dynamic>{
                'type': 'select',
                'id': 'area_filter',
                'label': '全部区域',
                'icon': 'location',
                'value': '',
                'selected': false,
                'fullWidth': true,
                'searchable': true,
                'options': <Map<String, dynamic>>[
                  <String, dynamic>{'value': '', 'label': '全部区域'},
                  <String, dynamic>{'value': '北区', 'label': '北区'},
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
    expect(find.text('按时间'), findsOneWidget);
    expect(find.text('仅开放'), findsOneWidget);
    expect(find.text('已置顶'), findsOneWidget);
    expect(find.text('全部区域'), findsOneWidget);
    expect(find.text('重置'), findsOneWidget);

    final sortPill = tester.widget<AppFilterPill>(
      find.byType(AppFilterPill).first,
    );
    expect(sortPill.isFiltered, isFalse);

    final areaWidth = tester.getSize(find.byType(AppFilterPill).last).width;
    final sortWidth = tester.getSize(find.byType(AppFilterPill).first).width;
    expect(areaWidth, greaterThan(sortWidth * 2));

    await tester.tap(find.text('重置'));
    await tester.pump();
    expect(
      events.any(
        (e) => e.$1 == 'ui.action' && e.$2['actionId'] == 'reset_filters',
      ),
      isTrue,
    );
  });

  testWidgets('Host API v8 image 三态背景渲染 Data URI 并响应 display.brightness', (
    tester,
  ) async {
    const id = 'com.litang.ext.native.v8image';
    final brightnessEvents = <bool>[];
    ScreenControl.debugOverride = (max) async => brightnessEvents.add(max);
    addTearDown(ScreenControl.resetForTesting);

    const png1x1 =
        'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';

    final pkg = ExtPackage.fromPayloadMap(
      <String, dynamic>{
        'schemaVersion': kExtSchemaVersion,
        'id': id,
        'name': '图片与提亮',
        'version': '1.0.0',
        'minHostApi': kExtHostApiVersion,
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
          'title': '图片展示',
          'display': <String, dynamic>{'brightness': 'high'},
          'blocks': <Map<String, dynamic>>[
            <String, dynamic>{
              'type': 'image',
              'dataUri': png1x1,
              'size': 120,
              'background': 'auto',
              'caption': '自动背景预览',
            },
            <String, dynamic>{
              'type': 'image',
              'dataUri': png1x1,
              'size': 120,
              'background': 'light',
              'caption': '浅色背景预览',
            },
            <String, dynamic>{
              'type': 'image',
              'dataUri': png1x1,
              'size': 180,
              'background': 'dark',
              'caption': '深色背景预览',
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

    final imgs = tester
        .widgetList<AppDataImage>(find.byType(AppDataImage))
        .toList();
    expect(imgs, hasLength(3));
    expect(imgs[0].background, AppDataImageBackground.auto);
    expect(imgs[1].background, AppDataImageBackground.light);
    expect(imgs[2].background, AppDataImageBackground.dark);
    expect(find.text('深色背景预览'), findsOneWidget);
    expect(brightnessEvents, contains(true));

    await tester.tap(find.byType(AppDataImage).last);
    await tester.pump();
    expect(
      events.any(
        (e) => e.$1 == 'ui.action' && e.$2['actionId'] == 'refresh_code',
      ),
      isTrue,
    );

    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    await tester.pumpAndSettle();
    expect(brightnessEvents.last, isFalse);
  });

  testWidgets('多视图同时持有 display.brightness=high 时关闭 Sheet 不熄灭底部视图', (
    tester,
  ) async {
    const id = 'com.litang.ext.native.bright_holders';
    final brightnessEvents = <bool>[];
    ScreenControl.debugOverride = (max) async => brightnessEvents.add(max);
    addTearDown(ScreenControl.resetForTesting);

    final pkg = ExtPackage.fromPayloadMap(
      <String, dynamic>{
        'schemaVersion': kExtSchemaVersion,
        'id': id,
        'name': '亮度持有测试',
        'version': '1.0.0',
        'minHostApi': kExtHostApiVersion,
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
          'display': <String, dynamic>{'brightness': 'high'},
          'blocks': <Object>[],
        }),
      },
      sheet: ExtNativeSheetSpec.fromJson(<String, dynamic>{
        'id': 's1',
        'title': '浮层',
        'display': <String, dynamic>{'brightness': 'high'},
        'blocks': <Object>[],
      }),
      detail: ExtNativeDetailSpec.fromJson(<String, dynamic>{
        'id': 'd1',
        'title': '详情页',
        'display': <String, dynamic>{'brightness': 'high'},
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
                    'title': '1F · 服务台',
                    'valueText': '余 12 / 80',
                  },
                ],
              },
              <String, dynamic>{
                'type': 'button_row',
                'buttons': <Map<String, dynamic>>[
                  <String, dynamic>{'id': 'b1', 'label': '平面图'},
                  <String, dynamic>{'id': 'b2', 'label': '检索'},
                  <String, dynamic>{'id': 'b3', 'label': '更多'},
                ],
              },
            ],
          },
        },
      );
      await tester.pumpAndSettle();
      expect(find.text('余 12 / 80'), findsOneWidget);
      expect(find.text('平面图'), findsOneWidget);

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

  testWidgets('v8 status_card 瘦身、panel 容器禁止嵌套、metric_grid 与 progress_card 渲染', (
    tester,
  ) async {
    final page = ExtNativePageSpec.fromJson(<String, dynamic>{
      'title': '仪表盘',
      'blocks': <Map<String, dynamic>>[
        <String, dynamic>{
          'type': 'status_card',
          'title': '运行摘要',
          'icon': 'dashboard',
          'cardActionId': 'open_card',
          'highlight': <String, dynamic>{'title': '状态正常', 'centered': true},
          'actions': <Map<String, dynamic>>[
            <String, dynamic>{'id': 'act_a', 'label': '刷新', 'icon': 'refresh'},
            <String, dynamic>{
              'id': 'act_b',
              'label': '停用',
              'icon': 'pause',
              'tone': 'danger',
            },
          ],
        },
        <String, dynamic>{
          'type': 'panel',
          'title': '组合面板',
          'icon': 'widgets',
          'children': <Map<String, dynamic>>[
            <String, dynamic>{
              'type': 'panel',
              'title': '不应嵌套的面板',
              'children': <Map<String, dynamic>>[
                <String, dynamic>{'type': 'banner', 'message': 'ignored'},
              ],
            },
            <String, dynamic>{
              'type': 'progress_card',
              'title': '学期进度',
              'value': 0.65,
              'valueLabel': '65%',
              'footnote': '第 10 / 16 周',
            },
            <String, dynamic>{
              'type': 'metric_grid',
              'title': '核心指标',
              'columns': 3,
              'items': <Map<String, dynamic>>[
                <String, dynamic>{'label': '当前周', 'value': '10'},
                <String, dynamic>{'label': '总周数', 'value': '16'},
                <String, dynamic>{'label': '剩余天', 'value': '42'},
              ],
            },
          ],
        },
      ],
    });

    final panel = page.blocks[1] as ExtNativePanelBlock;
    expect(panel.children, hasLength(2));

    final record = makeNativeRecord(
      id: 'com.litang.ext.v8blocks',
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
        home: const Scaffold(
          body: SingleChildScrollView(
            child: ExtSlotCards(slot: kExtCardSlotLifeTop),
          ),
        ),
      ),
    );
    await tester.pump();

    ExtHost.instance.setNativeUiStateForTesting(
      record.id,
      ExtNativeUiState(
        slots: <String, ExtNativePageSpec>{kExtCardSlotLifeTop: page},
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('运行摘要'), findsOneWidget);
    expect(find.text('组合面板'), findsOneWidget);
    expect(find.text('不应嵌套的面板'), findsNothing);
    expect(find.text('学期进度'), findsOneWidget);
    expect(find.text('65%'), findsOneWidget);
    expect(find.byType(AppProgressBar), findsOneWidget);
    expect(find.text('核心指标'), findsOneWidget);

    await tester.tap(find.text('状态正常'));
    await tester.pump();
    expect(
      events.any(
        (e) =>
            e.$1 == 'ui.action' &&
            e.$2['actionId'] == 'open_card' &&
            e.$2['slot'] == kExtCardSlotLifeTop,
      ),
      isTrue,
    );

    await ExtHost.instance.notifySlotRefresh(kExtCardSlotLifeTop);
    expect(
      events.any(
        (e) => e.$1 == 'ui.refresh' && e.$2['slot'] == kExtCardSlotLifeTop,
      ),
      isTrue,
    );
  });

  testWidgets('同一插件同时挂载 life.top 与 life.bottom 时单次导航仅 push 一次', (tester) async {
    final record = makeNativeRecord(
      id: 'com.litang.ext.dualslot',
      cardSlots: const <String>{kExtCardSlotLifeTop, kExtCardSlotLifeBottom},
    );
    ExtHost.instance.records.value = <ExtRecord>[record];

    final navObserver = _PushCounterObserver();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        navigatorObservers: <NavigatorObserver>[navObserver],
        home: const Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: <Widget>[
                ExtSlotCards(slot: kExtCardSlotLifeTop),
                ExtSlotCards(slot: kExtCardSlotLifeBottom),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    await ExtHost.instance.bridge.handleCall(
      record.package,
      ExtEndpointSource.worker,
      'ui.openMain',
      const <String, dynamic>{},
    );
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(navObserver.pushCount, 1);
    expect(find.byType(ExtViewPage), findsOneWidget);
  });

  test('progress_card 对 NaN/Inf/越界值安全钳制，panel 嵌套在递归前直接排除', () {
    for (final (raw, expected) in <(double, double)>[
      (double.nan, 0.0),
      (double.infinity, 0.0),
      (double.negativeInfinity, 0.0),
      (-0.5, 0.0),
      (1.8, 1.0),
      (0.42, 0.42),
    ]) {
      final block = ExtNativeBlock.tryFromJson(<String, dynamic>{
        'type': 'progress_card',
        'title': '测试进度',
        'value': raw,
      }) as ExtNativeProgressCardBlock;
      expect(block.value, expected, reason: 'raw=$raw');
    }

    // 构造深度嵌套 panel：若未在递归前短路则会触发堆栈溢出或被计入子项
    Map<String, dynamic> deep = <String, dynamic>{
      'type': 'banner',
      'message': 'leaf',
    };
    for (var i = 0; i < 60; i++) {
      deep = <String, dynamic>{
        'type': 'panel',
        'title': 'nested_$i',
        'children': <Map<String, dynamic>>[deep],
      };
    }
    final root = ExtNativeBlock.tryFromJson(<String, dynamic>{
      'type': 'panel',
      'title': '根面板',
      'children': <Map<String, dynamic>>[
        deep,
        <String, dynamic>{'type': 'banner', 'message': '合法子项'},
      ],
    }) as ExtNativePanelBlock;
    expect(root.children, hasLength(1));
    expect((root.children.single as ExtNativeBannerBlock).message, '合法子项');
  });

  testWidgets('text_field 在主页、详情页与卡片槽均应用初始值并派发 queryChanged', (tester) async {
    final record = makeNativeRecord(
      id: 'com.litang.ext.textfield.all',
      cardSlots: const <String>{kExtCardSlotLifeTop},
    );
    ExtHost.instance.records.value = <ExtRecord>[record];
    final events = <(String, Map<String, dynamic>)>[];
    ExtHost.instance.debugEventObserver = (_, ev, data) =>
        events.add((ev, data));

    // 1) 主页
    ExtHost.instance.setNativeUiStateForTesting(
      record.id,
      ExtNativeUiState(
        slots: <String, ExtNativePageSpec>{
          kExtNativeMainSlot: ExtNativePageSpec.fromJson(<String, dynamic>{
            'title': '输入主页',
            'blocks': <Map<String, dynamic>>[
              <String, dynamic>{
                'type': 'text_field',
                'id': 'main_input',
                'value': '初始值A',
                'placeholder': '请输入',
              },
            ],
          }),
          kExtCardSlotLifeTop: ExtNativePageSpec.fromJson(<String, dynamic>{
            'title': '输入卡片',
            'blocks': <Map<String, dynamic>>[
              <String, dynamic>{
                'type': 'text_field',
                'id': 'card_input',
                'value': '初始值C',
                'placeholder': '卡片输入',
              },
            ],
          }),
        },
        detail: ExtNativeDetailSpec.fromJson(<String, dynamic>{
          'title': '输入详情',
          'blocks': <Map<String, dynamic>>[
            <String, dynamic>{
              'type': 'text_field',
              'id': 'detail_input',
              'value': '初始值B',
              'placeholder': '详情输入',
            },
          ],
        }),
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(body: ExtNativeView(pluginId: record.id)),
      ),
    );
    await tester.pump();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller?.text,
      '初始值A',
    );
    await tester.enterText(find.byType(TextField), '更新A');
    // 聚焦且防抖未到期时重绘下发旧值，不应覆盖用户输入
    ExtHost.instance.setNativeUiStateForTesting(
      record.id,
      ExtNativeUiState(
        slots: <String, ExtNativePageSpec>{
          ...ExtHost.instance.nativeUiNotifier(record.id).value.slots,
          kExtNativeMainSlot: ExtNativePageSpec.fromJson(<String, dynamic>{
            'title': '输入主页',
            'blocks': <Map<String, dynamic>>[
              <String, dynamic>{
                'type': 'text_field',
                'id': 'main_input',
                'value': '初始值A',
                'placeholder': '请输入',
              },
            ],
          }),
        },
        detail: ExtHost.instance.nativeUiNotifier(record.id).value.detail,
      ),
    );
    await tester.pump();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller?.text,
      '更新A',
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(
      events.any(
        (e) =>
            e.$1 == 'ui.queryChanged' &&
            e.$2['fieldId'] == 'main_input' &&
            e.$2['query'] == '更新A',
      ),
      isTrue,
    );

    // 2) 详情页
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: ExtNativeDetailPage(pluginId: record.id),
      ),
    );
    await tester.pump();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller?.text,
      '初始值B',
    );
    await tester.enterText(find.byType(TextField), '更新B');
    await tester.pump(const Duration(milliseconds: 200));
    expect(
      events.any(
        (e) =>
            e.$1 == 'ui.queryChanged' &&
            e.$2['fieldId'] == 'detail_input' &&
            e.$2['query'] == '更新B',
      ),
      isTrue,
    );

    // 3) 卡片槽
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(body: ExtSlotCards(slot: kExtCardSlotLifeTop)),
      ),
    );
    await tester.pump();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller?.text,
      '初始值C',
    );
    await tester.enterText(find.byType(TextField), '更新C');
    // 卡片槽聚焦且防抖未到期时重绘下发旧值，不应覆盖用户输入
    ExtHost.instance.setNativeUiStateForTesting(
      record.id,
      ExtNativeUiState(
        slots: <String, ExtNativePageSpec>{
          ...ExtHost.instance.nativeUiNotifier(record.id).value.slots,
          kExtCardSlotLifeTop: ExtNativePageSpec.fromJson(<String, dynamic>{
            'title': '输入卡片',
            'blocks': <Map<String, dynamic>>[
              <String, dynamic>{
                'type': 'text_field',
                'id': 'card_input',
                'value': '初始值C',
                'placeholder': '卡片输入',
              },
            ],
          }),
        },
      ),
    );
    await tester.pump();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller?.text,
      '更新C',
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(
      events.any(
        (e) =>
            e.$1 == 'ui.queryChanged' &&
            e.$2['fieldId'] == 'card_input' &&
            e.$2['query'] == '更新C' &&
            e.$2['slot'] == kExtCardSlotLifeTop,
      ),
      isTrue,
    );
  });

  testWidgets('同 ID 插件重启导致 navEpoch 归零后卡片槽仍可正常响应后续 openMain', (tester) async {
    final record = makeNativeRecord(
      id: 'com.litang.ext.restart.epoch',
      cardSlots: const <String>{kExtCardSlotLifeTop},
    );
    ExtHost.instance.records.value = <ExtRecord>[record];

    final navObserver = _PushCounterObserver();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        navigatorObservers: <NavigatorObserver>[navObserver],
        home: const Scaffold(body: ExtSlotCards(slot: kExtCardSlotLifeTop)),
      ),
    );
    await tester.pump();

    // 首次 openMain (epoch = 1)
    await ExtHost.instance.bridge.handleCall(
      record.package,
      ExtEndpointSource.worker,
      'ui.openMain',
      const <String, dynamic>{},
    );
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(navObserver.pushCount, 1);

    // 返回主页面
    Navigator.of(tester.element(find.byType(ExtViewPage))).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // 模拟覆盖安装/重启 Worker：宿主重置 UI 状态与 navEpoch 回 0
    ExtHost.instance.setNativeUiStateForTesting(
      record.id,
      const ExtNativeUiState(),
    );
    await tester.pump();

    // 新 Worker 再次发起首次 openMain (epoch = 1)
    await ExtHost.instance.bridge.handleCall(
      record.package,
      ExtEndpointSource.worker,
      'ui.openMain',
      const <String, dynamic>{},
    );
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(navObserver.pushCount, 2);
  });

  testWidgets(
    'panel 扁平渲染仅保留单层 AppCard，支持 highlight、actions、search 样式输入框与尾随图标动作',
    (tester) async {
      const png1x1 =
          'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';
      final record = makeNativeRecord(
        id: 'com.litang.ext.panel.flat',
        cardSlots: const <String>{kExtCardSlotLifeTop},
      );
      ExtHost.instance.records.value = <ExtRecord>[record];
      final events = <(String, Map<String, dynamic>)>[];
      ExtHost.instance.debugEventObserver = (_, ev, data) =>
          events.add((ev, data));

      ExtHost.instance.setNativeUiStateForTesting(
        record.id,
        ExtNativeUiState(
          slots: <String, ExtNativePageSpec>{
            kExtCardSlotLifeTop: ExtNativePageSpec.fromJson(<String, dynamic>{
              'blocks': <Map<String, dynamic>>[
                <String, dynamic>{
                  'type': 'panel',
                  'title': '快捷面板',
                  'icon': 'local_library',
                  'tone': 'accent',
                  'badge': '正常',
                  'headerAction': <String, dynamic>{
                    'id': 'open_panel_detail',
                    'label': '',
                    'tooltip': '打开详情',
                  },
                  'highlight': <String, dynamic>{
                    'title': '未预约',
                    'centered': true,
                  },
                  'children': <Map<String, dynamic>>[
                    <String, dynamic>{
                      'type': 'text_field',
                      'id': 'inline_search',
                      'style': 'search',
                      'placeholder': '搜索编号…',
                      'value': '',
                      'trailingActive': true,
                      'trailingAction': <String, dynamic>{
                        'id': 'toggle_pin',
                        'icon': 'star',
                        'tooltip': '常用项',
                      },
                    },
                    <String, dynamic>{
                      'type': 'image',
                      'dataUri': png1x1,
                      'size': 96,
                      'background': 'light',
                      'caption': '内嵌预览图',
                    },
                    <String, dynamic>{
                      'type': 'item_card',
                      'id': 'item_1',
                      'title': '扁平条目',
                      'badge': '可用',
                      'actionId': 'pick_item',
                    },
                  ],
                  'actions': <Map<String, dynamic>>[
                    <String, dynamic>{'id': 'act_1', 'label': '操作一'},
                    <String, dynamic>{
                      'id': 'act_2',
                      'label': '操作二',
                      'tone': 'danger',
                    },
                  ],
                },
              ],
            }),
          },
        ),
      );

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
      await tester.pumpAndSettle();

      // 关键视觉断言：外层单卡，内部子积木不再套娃产生第二层 AppCard
      expect(find.byType(AppCard), findsOneWidget);
      expect(find.byType(AppSearchField), findsOneWidget);
      expect(find.text('未预约'), findsOneWidget);
      expect(find.text('正常'), findsOneWidget);
      expect(find.text('内嵌预览图'), findsOneWidget);
      expect(find.text('扁平条目'), findsOneWidget);
      expect(find.text('操作一'), findsOneWidget);
      expect(find.text('操作二'), findsOneWidget);

      await tester.tap(find.byIcon(PhosphorIconsRegular.caretRight).first);
      await tester.pump();
      expect(
        events.any(
          (e) => e.$1 == 'ui.action' && e.$2['actionId'] == 'open_panel_detail',
        ),
        isTrue,
      );

      await tester.tap(find.byIcon(PhosphorIconsRegular.star));
      await tester.pump();
      expect(
        events.any(
          (e) => e.$1 == 'ui.action' && e.$2['actionId'] == 'toggle_pin',
        ),
        isTrue,
      );
    },
  );

  testWidgets('image 积木支持包内 asset 相对路径、fullWidth 与 aspectRatio，并拒绝非法路径与 SVG', (
    tester,
  ) async {
    expect(
      ExtNativeBlock.tryFromJson(<String, dynamic>{
        'type': 'image',
        'asset': '../secret.png',
      }),
      isNull,
    );
    expect(
      ExtNativeBlock.tryFromJson(<String, dynamic>{
        'type': 'image',
        'asset': 'assets/vector.svg',
      }),
      isNull,
    );

    final parsed = ExtNativeBlock.tryFromJson(<String, dynamic>{
      'type': 'image',
      'asset': './assets/b40.png',
      'fullWidth': true,
      'aspectRatio': 1.6,
      'fit': 'cover',
      'caption': 'B40 成绩总览',
      'actionId': 'tap_b40',
    }) as ExtNativeImageBlock;
    expect(parsed.asset, 'assets/b40.png');
    expect(parsed.fullWidth, isTrue);
    expect(parsed.aspectRatio, 1.6);
    expect(parsed.fit, ExtNativeImageFit.cover);

    final tempDir = Directory.systemTemp.createTempSync('ext_native_img_');
    addTearDown(() {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });
    final imgFile = File(
      '${tempDir.path}${Platform.pathSeparator}assets${Platform.pathSeparator}b40.png',
    );
    imgFile.parent.createSync(recursive: true);
    imgFile.writeAsBytesSync(
      base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
      ),
    );

    const id = 'com.litang.ext.native.asset_img';
    final pkg = ExtPackage(
      schemaVersion: kExtSchemaVersion,
      id: id,
      name: '本地图片积木测试',
      version: '1.0.0',
      minHostApi: kExtHostApiVersion,
      description: '',
      permissions: const <ExtPermission>{},
      uiMode: ExtUiMode.native,
      workerHtml: '<html></html>',
      uiHtml: null,
      rawEnvelopeJson: '{}',
      sha256Fingerprint: 'a' * 64,
      format: ExtPackageFormat.archive,
      workerEntryPath: 'worker.html',
      unpackedRootPath: tempDir.path,
    );
    ExtHost.instance.records.value = <ExtRecord>[
      ExtRecord(package: pkg, enabled: true, installedAt: DateTime(2026)),
    ];
    final events = <(String, Map<String, dynamic>)>[];
    ExtHost.instance.debugEventObserver = (_, ev, data) =>
        events.add((ev, data));

    ExtHost.instance.setNativeUiStateForTesting(
      id,
      ExtNativeUiState(
        slots: <String, ExtNativePageSpec>{
          kExtNativeMainSlot: ExtNativePageSpec.fromJson(<String, dynamic>{
            'title': '图片测试',
            'blocks': <Map<String, dynamic>>[
              <String, dynamic>{
                'type': 'image',
                'asset': 'assets/b40.png',
                'fullWidth': true,
                'aspectRatio': 1.5,
                'caption': 'B40 成绩总览',
                'actionId': 'tap_b40',
              },
            ],
          }),
        },
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(body: ExtNativeView(pluginId: id)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(Image), findsOneWidget);
    expect(find.byType(AspectRatio), findsOneWidget);
    expect(find.text('B40 成绩总览'), findsOneWidget);

    await tester.tap(find.byType(Image));
    await tester.pump();
    expect(
      events.any((e) => e.$1 == 'ui.action' && e.$2['actionId'] == 'tap_b40'),
      isTrue,
    );
  });

  testWidgets('image 积木使用 ResizeImagePolicy.fit 避免非正方形图片解码拉伸', (tester) async {
    // 400x100 (4:1) PNG
    const png400x100B64 =
        'iVBORw0KGgoAAAANSUhEUgAAAZAAAABkCAYAAACoy2Z3AAAAAXNSR0IArs4c6QAAAARnQU1BAACxjwv8YQUAAAAJcEhZcwAADsMAAA7DAcdvqGQAAAF7SURBVHhe7dWhAQAgDMCw/f/08CiojojpA52dWQD4NXcAgBcGAkBiIAAkBgJAYiAAJAYCQGIgACQGAkBiIAAkBgJAYiAAJAYCQGIgACQGAkBiIAAkBgJAYiAAJAYCQGIgACQGAkBiIAAkBgJAYiAAJAYCQGIgACQGAkBiIAAkBgJAYiAAJAYCQGIgACQGAkBiIAAkBgJAYiAAJAYCQGIgACQGAkBiIAAkBgJAYiAAJAYCQGIgACQGAkBiIAAkBgJAYiAAJAYCQGIgACQGAkBiIAAkBgJAYiAAJAYCQGIgACQGAkBiIAAkBgJAYiAAJAYCQGIgACQGAkBiIAAkBgJAYiAAJAYCQGIgACQGAkBiIAAkBgJAYiAAJAYCQGIgACQGAkBiIAAkBgJAYiAAJAYCQGIgACQGAkBiIAAkBgJAYiAAJAYCQGIgACQGAkBiIAAkBgJAYiAAJAYCQGIgACQGAkBiIAAkBgJAYiAAJAYCQGIgACQGAkBiIAAkB7hmWbr09gu6AAAAAElFTkSuQmCC';
    final pngBytes = base64Decode(png400x100B64);

    Future<ui.Image> decodeWithProvider(ResizeImage provider) async {
      final key = await provider.obtainKey(ImageConfiguration.empty);
      final completer = Completer<ui.Image>();
      final streamCompleter = provider.loadImage(
        key,
        (buf, {getTargetSize}) => PaintingBinding.instance
            .instantiateImageCodecWithSize(buf, getTargetSize: getTargetSize),
      );
      final listener = ImageStreamListener(
        (info, _) {
          if (!completer.isCompleted) completer.complete(info.image.clone());
        },
        onError: (err, st) {
          if (!completer.isCompleted) completer.completeError(err, st);
        },
      );
      streamCompleter.addListener(listener);
      try {
        return await completer.future.timeout(const Duration(seconds: 10));
      } finally {
        streamCompleter.removeListener(listener);
      }
    }

    final assetDir = Directory.systemTemp.createTempSync('ext_native_img_fit_');
    addTearDown(() {
      PaintingBinding.instance.imageCache.clear();
      if (assetDir.existsSync()) {
        try {
          assetDir.deleteSync(recursive: true);
        } on PathAccessException {
          // Windows 异步文件句柄尚未释放时忽略临时目录清理错误
        }
      }
    });
    final imgFile = File(
      '${assetDir.path}${Platform.pathSeparator}assets${Platform.pathSeparator}wide.png',
    );
    imgFile.parent.createSync(recursive: true);
    imgFile.writeAsBytesSync(pngBytes);

    const id = 'com.litang.ext.native.asset_img_fit';
    final pkg = ExtPackage(
      schemaVersion: kExtSchemaVersion,
      id: id,
      name: '图片比例保持测试',
      version: '1.0.0',
      minHostApi: kExtHostApiVersion,
      description: '',
      permissions: const <ExtPermission>{},
      uiMode: ExtUiMode.native,
      workerHtml: '<html></html>',
      uiHtml: null,
      rawEnvelopeJson: '{}',
      sha256Fingerprint: 'b' * 64,
      format: ExtPackageFormat.archive,
      workerEntryPath: 'worker.html',
      unpackedRootPath: assetDir.path,
    );
    ExtHost.instance.records.value = <ExtRecord>[
      ExtRecord(package: pkg, enabled: true, installedAt: DateTime(2026)),
    ];

    ExtHost.instance.setNativeUiStateForTesting(
      id,
      ExtNativeUiState(
        slots: <String, ExtNativePageSpec>{
          kExtNativeMainSlot: ExtNativePageSpec.fromJson(<String, dynamic>{
            'title': '比例测试',
            'blocks': <Map<String, dynamic>>[
              <String, dynamic>{
                'type': 'image',
                'asset': 'assets/wide.png',
                'size': 100,
              },
              <String, dynamic>{
                'type': 'image',
                'asset': 'assets/wide.png',
                'fullWidth': true,
              },
              <String, dynamic>{
                'type': 'image',
                'dataUri': 'data:image/png;base64,$png400x100B64',
                'fullWidth': true,
              },
              <String, dynamic>{
                'type': 'image',
                'asset': 'assets/wide.png',
                'fullWidth': true,
                'aspectRatio': 1.5,
              },
            ],
          }),
        },
      ),
    );

    tester.view.devicePixelRatio = 2.0;
    // 180px logical width ensures fullWidth cacheWidth < 400 so both FileImage
    // and MemoryImage actually downsample the 400x100 source PNG.
    tester.view.physicalSize = const Size(360, 1200);
    addTearDown(() {
      tester.view.resetDevicePixelRatio();
      tester.view.resetPhysicalSize();
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(body: ExtNativeView(pluginId: id)),
      ),
    );
    await tester.pumpAndSettle();

    final images = tester.widgetList<Image>(find.byType(Image)).toList();
    expect(images, hasLength(4));

    final fixedFileResize = images[0].image as ResizeImage;
    expect(fixedFileResize.policy, ResizeImagePolicy.fit);
    expect(fixedFileResize.imageProvider, isA<FileImage>());
    expect(fixedFileResize.width, 200);
    expect(fixedFileResize.height, 200);

    final fullFileResize = images[1].image as ResizeImage;
    expect(fullFileResize.policy, ResizeImagePolicy.fit);
    expect(fullFileResize.imageProvider, isA<FileImage>());
    expect(fullFileResize.width, isNotNull);
    expect(fullFileResize.width!, lessThan(400));
    expect(fullFileResize.height, 1040);

    final fullMemResize = images[2].image as ResizeImage;
    expect(fullMemResize.policy, ResizeImagePolicy.fit);
    expect(fullMemResize.imageProvider, isA<MemoryImage>());
    expect(fullMemResize.width, isNotNull);
    expect(fullMemResize.width!, lessThan(400));
    expect(fullMemResize.height, 1040);

    final aspectFileResize = images[3].image as ResizeImage;
    expect(aspectFileResize.policy, ResizeImagePolicy.fit);
    expect(aspectFileResize.imageProvider, isA<FileImage>());
    expect(aspectFileResize.width, isNotNull);
    expect(aspectFileResize.width!, lessThan(400));
    expect(aspectFileResize.height, isNull);

    final decodedFixed = await tester.runAsync(
      () => decodeWithProvider(fixedFileResize),
    );
    expect(decodedFixed, isNotNull);
    expect(decodedFixed!.width, 200);
    expect(decodedFixed.height, 50);
    decodedFixed.dispose();

    final decodedFullFile = await tester.runAsync(
      () => decodeWithProvider(fullFileResize),
    );
    expect(decodedFullFile, isNotNull);
    expect(decodedFullFile!.width, fullFileResize.width);
    expect(decodedFullFile.height, lessThan(100));
    expect(decodedFullFile.width / decodedFullFile.height, closeTo(4.0, 0.08));
    decodedFullFile.dispose();

    final decodedMem = await tester.runAsync(
      () => decodeWithProvider(fullMemResize),
    );
    expect(decodedMem, isNotNull);
    expect(decodedMem!.width, fullMemResize.width);
    expect(decodedMem.height, lessThan(100));
    expect(decodedMem.width / decodedMem.height, closeTo(4.0, 0.08));
    decodedMem.dispose();

    await tester.pumpWidget(const SizedBox.shrink());
    PaintingBinding.instance.imageCache.clear();
  });
}

class _PushCounterObserver extends NavigatorObserver {
  int pushCount = 0;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute != null) pushCount++;
  }
}
