import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/app_tokens.dart';
import 'package:project_usst/data/ext/ext_models.dart';
import 'package:project_usst/data/ext/ext_native_ui_models.dart';
import 'package:project_usst/data/ext/ext_store.dart';
import 'package:project_usst/pages/ext/ext_native_view.dart';
import 'package:project_usst/pages/ext/ext_view_page.dart';
import 'package:project_usst/services/ext/ext_bridge.dart';
import 'package:project_usst/services/ext/ext_host.dart';
import 'package:project_usst/services/webview_env.dart';
import 'package:project_usst/widgets/app_choice_chip.dart';
import 'package:project_usst/widgets/app_segmented_control.dart';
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
          'title': '理评',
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

    expect(find.text('理评'), findsOneWidget);
    expect(find.text('监控中'), findsOneWidget);
    expect(find.text('开启监控'), findsOneWidget);
    expect(find.text('高等数学'), findsOneWidget);

    // 样式规范断言：顶栏标题为 AppType.title3、全宽 segmented、status_card 图标徽章与指标条、筛选栏与 select 行统一用 AppChoiceChip (AppRadius.md)
    final headerTitle = tester.widget<Text>(find.text('理评'));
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
          'title': '理评',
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
}
