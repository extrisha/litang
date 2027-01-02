import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphor_icons/phosphor_icons.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/app_tokens.dart';
import 'package:project_usst/widgets/app_pressable.dart';
import 'package:project_usst/widgets/filter_panel.dart';

const List<FilterOption> _items = <FilterOption>[
  FilterOption(value: 'all', label: '全部学院', selected: true),
  FilterOption(value: 'cs', label: '计算机学院'),
  FilterOption(value: 'me', label: '机械学院', starred: true),
];

Future<String? Function()> mount(
  WidgetTester tester, {
  bool searchable = false,
  List<FilterOption> items = _items,
}) async {
  final key = GlobalKey();
  String? picked;
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: ElevatedButton(
              key: key,
              onPressed: () async {
                picked = await showFilterPanel(
                  context: context,
                  anchorKey: key,
                  items: items,
                  searchable: searchable,
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  return () => picked;
}

void main() {
  testWidgets('打开后列出全部选项，选中项打勾', (tester) async {
    await mount(tester);
    await tester.pumpAndSettle();

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('全部学院'), findsOneWidget);
    expect(find.text('计算机学院'), findsOneWidget);
    expect(find.text('机械学院'), findsOneWidget);
    expect(find.byIcon(PhosphorIconsRegular.check), findsOneWidget);
    expect(find.byIcon(PhosphorIconsFill.star), findsOneWidget);
  });

  testWidgets('点选项返回值并关闭', (tester) async {
    final read = await mount(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('计算机学院'));
    await tester.pumpAndSettle();

    expect(read(), 'cs');
    expect(find.text('计算机学院'), findsNothing);
  });

  testWidgets('点面板外面返回 null 并关闭', (tester) async {
    final read = await mount(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // 面板锚在中间按钮下方，点左上角就是「外面」
    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();

    expect(read(), isNull);
    expect(find.text('计算机学院'), findsNothing);
  });

  testWidgets('面板宽度与锚点严格一致', (tester) async {
    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: SizedBox(
                width: 160,
                height: 40,
                child: ElevatedButton(
                  key: key,
                  onPressed: () => showFilterPanel(
                    context: context,
                    anchorKey: key,
                    items: _items,
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(tester.getSize(find.byType(FilterPanel)).width, 160);
  });

  testWidgets('高度按 maxRows 截断，超出部分靠滚动', (tester) async {
    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: SizedBox(
                width: 200,
                height: 40,
                child: ElevatedButton(
                  key: key,
                  onPressed: () => showFilterPanel(
                    context: context,
                    anchorKey: key,
                    maxRows: 4,
                    items: <FilterOption>[
                      for (var i = 0; i < 10; i++)
                        FilterOption(value: '$i', label: '项 $i'),
                    ],
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // 4 行 × 44 + 上下 padding 8
    expect(
      tester.getSize(find.byType(FilterPanel)).height,
      closeTo(4 * 44 + 8, 1),
    );
    // 最后一项在视口外（需要滚动才看得到）
    expect(find.text('项 9'), findsNothing);
  });

  testWidgets('可搜索时按关键字过滤，无匹配给文案', (tester) async {
    await mount(tester, searchable: true, items: _items);
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '机械');
    await tester.pumpAndSettle();
    expect(find.text('机械学院'), findsOneWidget);
    expect(find.text('计算机学院'), findsNothing);

    await tester.enterText(find.byType(TextField), '不存在的学院');
    await tester.pumpAndSettle();
    expect(find.text('没有匹配的项'), findsOneWidget);
  });
  testWidgets('紧凑档：行高从 44/54 收到 38/48，面板整体变矮', (tester) async {
    Future<double> panelHeight({required bool dense}) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 220,
                height: 400,
                child: FilterPanel(
                  dense: dense,
                  items: const <FilterOption>[
                    FilterOption(value: 'a', label: '全部场馆', secondary: '3 间'),
                    FilterOption(value: 'b', label: '湛恩', secondary: '2 间'),
                  ],
                  onPick: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // 只量两行的高度（面板本身被外层 400 撑满）
      final rows = find.byType(AppPressable);
      final first = tester.getRect(rows.first);
      final last = tester.getRect(rows.last);
      return last.bottom - first.top;
    }

    final normal = await panelHeight(dense: false);
    final compact = await panelHeight(dense: true);

    expect(normal, closeTo(88, 1), reason: '两行各 44（1x 下两行文字仍落在 minHeight 里）');
    expect(compact, closeTo(76, 1), reason: '两行各 38');
    expect(compact, lessThan(normal));
  });
  group('统一的行数规则（kFilterPanelRows）', () {
    Future<void> open(
      WidgetTester tester,
      int count, {
      List<FilterOption>? items,
    }) async {
      final key = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Builder(
              builder: (context) => Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 200,
                  height: 40,
                  child: ElevatedButton(
                    key: key,
                    onPressed: () => showFilterPanel(
                      context: context,
                      anchorKey: key,
                      items:
                          items ??
                          <FilterOption>[
                            for (var i = 0; i < count; i++)
                              FilterOption(value: '$i', label: '项 $i'),
                          ],
                    ),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    bool scrollbarAlwaysVisible(WidgetTester tester) {
      final finder = find.descendant(
        of: find.byType(FilterPanel),
        matching: find.byType(RawScrollbar),
      );
      if (finder.evaluate().isEmpty) return false;
      return tester.widget<RawScrollbar>(finder.first).thumbVisibility ?? false;
    }

    testWidgets('滑条用全站皮肤：3px、纯黑、缩进按行高算', (tester) async {
      await open(tester, 20);
      // 面板外面还有 MaterialApp 默认的 ScrollbarTheme（字段全 null），
      // 所以按"有没有 thickness"认我们自己那层
      final theme = tester
          .widgetList<ScrollbarTheme>(find.byType(ScrollbarTheme))
          .firstWhere((w) => w.data.thickness != null);
      expect(
        theme.data.thickness?.resolve(<WidgetState>{}),
        AppScrollbar.thickness,
        reason: '不显式给就吃框架默认：Android 4px / iOS 8px，和别处对不上',
      );
      // 行高 44、文字块 ~18 → 缩进 ~13（紧凑档 38 的行各自算，不写死 12）
      expect(
        theme.data.mainAxisMargin,
        closeTo(13, 1.5),
        reason: '缩进 =（行高 − 文字块高）/ 2',
      );
      expect(theme.data.minThumbLength, AppScrollbar.minThumbLength);
      expect(
        theme.data.thumbColor?.resolve(<WidgetState>{}),
        isNot(equals(const Color(0x80000000))),
        reason: '不要再回到 onSurface 50% 那种灰',
      );
    });

    testWidgets('条数少于上限：高度正好等于内容，且不挂常显滑条', (tester) async {
      await open(tester, 3);

      expect(
        tester.getSize(find.byType(FilterPanel)).height,
        closeTo(3 * 44 + 8, 1),
        reason: '有几条就多高，底部不该留空',
      );
      expect(scrollbarAlwaysVisible(tester), isFalse, reason: '不滚动就别画滑条');
      expect(find.text('项 2'), findsOneWidget);
    });

    testWidgets('条数多于上限：固定上限高度，右侧常显滑条', (tester) async {
      await open(tester, 20);

      expect(
        tester.getSize(find.byType(FilterPanel)).height,
        closeTo(kFilterPanelRows * 44 + 8, 1),
        reason: '超出上限就固定高度',
      );
      expect(scrollbarAlwaysVisible(tester), isTrue);
      expect(find.text('项 19'), findsNothing, reason: '靠滚动才能看到');
    });

    testWidgets('默认上限就是 kFilterPanelRows（各页面不再各传一个数）', (tester) async {
      expect(kFilterPanelRows, 6);
      await open(tester, kFilterPanelRows + 5);
      expect(
        tester.getSize(find.byType(FilterPanel)).height,
        closeTo(kFilterPanelRows * 44 + 8, 1),
      );
    });

    testWidgets('锚点靠屏幕底部：高度被夹矮，但仍算"可滚"并常显滑条', (tester) async {
      // 600 高的屏，锚点在 y=400、高 40 → 只剩 ~142 可用（比 5 项的内容 228 矮）
      tester.view.physicalSize = const Size(300, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final key = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Builder(
              builder: (context) => Align(
                alignment: Alignment.topLeft,
                child: Padding(
                  padding: const EdgeInsets.only(top: 400),
                  child: SizedBox(
                    width: 200,
                    height: 40,
                    child: ElevatedButton(
                      key: key,
                      onPressed: () => showFilterPanel(
                        context: context,
                        anchorKey: key,
                        items: <FilterOption>[
                          for (var i = 0; i < 5; i++)
                            FilterOption(value: '$i', label: '项 $i'),
                        ],
                      ),
                      child: const Text('open'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      final height = tester.getSize(find.byType(FilterPanel)).height;
      expect(height, lessThan(5 * 44 + 8), reason: '被剩余空间夹矮了，不是 5 行的满高');
      expect(
        scrollbarAlwaysVisible(tester),
        isTrue,
        reason: '内容比视口高就是可滚，滑条要常显——不能按 maxRows 那一档判',
      );
    });
  });
  testWidgets('滑条轨道和第一行对齐：上下内边距在滚动视图外面', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 220,
              height: 300,
              child: FilterPanel(
                scrollable: true,
                items: <FilterOption>[
                  for (var i = 0; i < 20; i++)
                    FilterOption(value: '$i', label: '项 $i'),
                ],
                onPick: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final list = tester.widget<ListView>(find.byType(ListView));
    expect(
      list.padding,
      EdgeInsets.zero,
      reason:
          '内边距留在 ListView.padding 里会被算进滚动视口，'
          '滚到顶时滑条头比第一行高 4px',
    );

    final padded = tester.widget<Padding>(
      find
          .ancestor(
            of: find.byType(RawScrollbar),
            matching: find.byType(Padding),
          )
          .first,
    );
    expect((padded.padding as EdgeInsets).top, AppSpace.xs);
    expect((padded.padding as EdgeInsets).bottom, AppSpace.xs);
  });

  testWidgets('锚点贴近屏底时 top 自动上抬，面板不溢出底边', (tester) async {
    tester.view.physicalSize = const Size(390, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomLeft,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: SizedBox(
                width: 180,
                height: 40,
                child: ElevatedButton(
                  key: key,
                  onPressed: () => showFilterPanel(
                    context: key.currentContext!,
                    anchorKey: key,
                    items: _items,
                  ),
                  child: const Text('靠底触发'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('靠底触发'));
    await tester.pumpAndSettle();

    final rect = tester.getRect(find.byType(FilterPanel));
    expect(rect.bottom, lessThanOrEqualTo(600 - 12 + 0.1));
  });

  testWidgets('搜索忽略大小写且匹配副标题', (tester) async {
    await mount(
      tester,
      searchable: true,
      items: const <FilterOption>[
        FilterOption(value: 'a', label: 'CS101', secondary: '计算机学院'),
        FilterOption(value: 'b', label: 'ME201', secondary: '机械学院'),
      ],
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'cs101');
    await tester.pumpAndSettle();
    expect(find.text('CS101'), findsOneWidget);
    expect(find.text('ME201'), findsNothing);

    await tester.enterText(find.byType(TextField), '机械');
    await tester.pumpAndSettle();
    expect(find.text('ME201'), findsOneWidget);
    expect(find.text('CS101'), findsNothing);
  });

  testWidgets('桌面端支持 Esc 关闭且不误关底层页、支持方向键加回车选中', (tester) async {
    final read = await mount(tester);
    await tester.pumpAndSettle();

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byType(FilterPanel), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(FilterPanel), findsNothing);
    expect(find.text('open'), findsOneWidget);
    expect(read(), isNull);

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(read(), 'cs');
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('软键盘弹出时面板动态避让且不被关闭', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Builder(
            builder: (context) => Align(
              alignment: const Alignment(0, 0.2),
              child: SizedBox(
                width: 220,
                height: 40,
                child: ElevatedButton(
                  key: key,
                  onPressed: () => showFilterPanel(
                    context: context,
                    anchorKey: key,
                    searchable: true,
                    items: <FilterOption>[
                      for (var i = 0; i < 12; i++)
                        FilterOption(value: '$i', label: '选项 $i'),
                    ],
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byType(FilterPanel), findsOneWidget);

    tester.view.viewInsets = const FakeViewPadding(bottom: 340);
    await tester.pumpAndSettle();

    expect(find.byType(FilterPanel), findsOneWidget);
    final rect = tester.getRect(find.byType(FilterPanel));
    expect(rect.bottom, lessThanOrEqualTo(844 - 340 - 12 + 0.5));
  });

  testWidgets('桌面端方向键下移越过视口时自动滚动跟随并可回车选中', (tester) async {
    final key = GlobalKey();
    String? picked;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Builder(
            builder: (context) => Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 220,
                height: 40,
                child: ElevatedButton(
                  key: key,
                  onPressed: () async {
                    picked = await showFilterPanel(
                      context: context,
                      anchorKey: key,
                      maxRows: 4,
                      items: <FilterOption>[
                        for (var i = 0; i < 15; i++)
                          FilterOption(value: '$i', label: '选项 $i'),
                      ],
                    );
                  },
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('选项 8'), findsNothing);
    for (var i = 0; i < 9; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
    }
    expect(find.text('选项 8'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(picked, '8');
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('下拉面板退场阶段走 AppMotion.exit 非对称曲线', (tester) async {
    await mount(tester);
    await tester.pumpAndSettle();

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('计算机学院'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final fade = tester.widget<FadeTransition>(
      find
          .ancestor(
            of: find.byType(FilterPanel),
            matching: find.byType(FadeTransition),
          )
          .first,
    );
    expect(fade.opacity.value, lessThan(0.5));
    await tester.pumpAndSettle();
  });

  testWidgets('单次改变窗口尺寸后下拉面板自动关闭', (tester) async {
    tester.view.physicalSize = const Size(960, 680);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await mount(tester);
    await tester.pumpAndSettle();

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byType(FilterPanel), findsOneWidget);

    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpAndSettle();

    expect(find.byType(FilterPanel), findsNothing);
  });

  testWidgets('桌面端可搜索面板中搜索框聚焦时仍支持方向键与回车选中，以及 Esc 关闭', (tester) async {
    final read = await mount(tester, searchable: true);
    await tester.pumpAndSettle();

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byType(FilterPanel), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(read(), 'cs');

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byType(FilterPanel), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(FilterPanel), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('窄锚点展开时自动按最长选项文本扩宽，右侧锚点向右边缘对齐', (tester) async {
    tester.view.physicalSize = const Size(420, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topRight,
            child: Padding(
              padding: const EdgeInsets.only(top: 40, right: 20),
              child: SizedBox(
                width: 88,
                height: 34,
                child: ElevatedButton(
                  key: key,
                  onPressed: () => showFilterPanel(
                    context: key.currentContext!,
                    anchorKey: key,
                    items: const <FilterOption>[
                      FilterOption(
                        value: '',
                        label: '按教室/课程名自动匹配',
                        selected: true,
                      ),
                      FilterOption(
                        value: 'b_1100_jt',
                        label: '1100申阶梯·体育活动中心',
                        secondary: '军工路1100号',
                      ),
                    ],
                  ),
                  child: const Text('选楼'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final anchorRect = tester.getRect(find.byKey(key));
    await tester.tap(find.byKey(key));
    await tester.pumpAndSettle();

    final panelRect = tester.getRect(find.byType(FilterPanel));
    expect(panelRect.width, greaterThan(anchorRect.width));
    expect(panelRect.right, closeTo(anchorRect.right, 0.5));
  });

  testWidgets('可搜索面板默认不自动聚焦搜索框，点开不弹键盘仍可手动输入过滤', (tester) async {
    await mount(tester, searchable: true, items: _items);
    await tester.pumpAndSettle();

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    final textField = tester.widget<TextField>(find.byType(TextField));
    expect(textField.autofocus, isFalse);
    expect(textField.focusNode?.hasFocus, isFalse);

    await tester.enterText(find.byType(TextField), '机械');
    await tester.pumpAndSettle();
    expect(find.text('机械学院'), findsOneWidget);
    expect(find.text('计算机学院'), findsNothing);
  });
}
