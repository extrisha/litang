import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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
}
