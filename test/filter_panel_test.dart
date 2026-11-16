import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/app_tokens.dart';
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
    expect(find.byIcon(Icons.check), findsOneWidget);
    expect(find.byIcon(Icons.star), findsOneWidget);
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
      final rows = find.byType(InkWell);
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
        matching: find.byType(Scrollbar),
      );
      if (finder.evaluate().isEmpty) return false;
      return tester.widget<Scrollbar>(finder.first).thumbVisibility ?? false;
    }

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
          .ancestor(of: find.byType(Scrollbar), matching: find.byType(Padding))
          .first,
    );
    expect((padded.padding as EdgeInsets).top, AppSpace.xs);
    expect((padded.padding as EdgeInsets).bottom, AppSpace.xs);
  });
}
