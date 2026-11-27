import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/widgets/lazy_indexed_stack.dart';

/// 复现「底部 Tab 切不了页」：结构和 main.dart 的 RootScaffold 一致。
class _Harness extends StatefulWidget {
  const _Harness();

  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  int _index = 2;
  int _tapsOnPage = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: LazyIndexedStack(
        index: _index,
        children: <Widget>[
          _page(0, '信息页'),
          _page(1, '校园页'),
          _page(2, '今日页'),
          _page(3, '地图页'),
          _page(4, '我的页'),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const <Widget>[
          NavigationDestination(icon: Icon(Icons.feed), label: '信息'),
          NavigationDestination(icon: Icon(Icons.map), label: '校园'),
          NavigationDestination(icon: Icon(Icons.today), label: '今日'),
          NavigationDestination(icon: Icon(Icons.map_outlined), label: '地图'),
          NavigationDestination(icon: Icon(Icons.person), label: '我的'),
        ],
      ),
    );
  }

  Widget _page(int i, String label) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(label),
            TextButton(
              onPressed: () => setState(() => _tapsOnPage++),
              child: Text('$label 按钮 $_tapsOnPage'),
            ),
          ],
        ),
      ),
    );
  }
}

void main() {
  testWidgets('底部 Tab 能切页，且切过去的页面可点击', (tester) async {
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light(), home: const _Harness()),
    );
    expect(find.text('今日页'), findsOneWidget);

    // 切到「信息」
    await tester.tap(find.text('信息'));
    await tester.pumpAndSettle();
    expect(find.text('信息页'), findsOneWidget, reason: '切页后新页面应该在屏上');

    // 新页面里的按钮必须可点（IgnorePointer 没把它挡住）
    await tester.tap(find.textContaining('信息页 按钮'));
    await tester.pumpAndSettle();
    expect(find.text('信息页 按钮 1'), findsOneWidget);

    // 再切回「今日」
    await tester.tap(find.text('今日'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('今日页 按钮'));
    await tester.pumpAndSettle();
    expect(find.text('今日页 按钮 2'), findsOneWidget);
  });

  testWidgets('切走后旧页面必须真的不可见（回归：ticker 被停导致淡出冻结）', (tester) async {
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light(), home: const _Harness()),
    );

    // 先切到「信息」，让 今日(2) 与 信息(0) 都成为已访问
    await tester.tap(find.text('信息'));
    await tester.pumpAndSettle();

    // 关键断言：除了当前页，其它页面的 Opacity 都必须是 0。
    // 之前 AnimatedOpacity 被 TickerMode 停掉 ticker，旧页永远停在 1，
    // 于是新页被盖住 —— 看着像「切不了页」。
    final opacities = <String, double>{};
    for (final label in <String>['信息页', '今日页']) {
      final opacity = tester.widget<Opacity>(
        find
            .ancestor(of: find.text(label), matching: find.byType(Opacity))
            .first,
      );
      opacities[label] = opacity.opacity;
    }
    expect(opacities['信息页'], 1, reason: '当前页应当可见');
    expect(opacities['今日页'], 0, reason: '旧页面必须淡出到 0，否则会盖住新页');
  });

  testWidgets('页面里的横向滚动/PageView 在 Stack 里仍能拖动', (tester) async {
    final controller = PageController();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: LazyIndexedStack(
            index: 0,
            children: <Widget>[
              PageView(
                controller: controller,
                children: const <Widget>[
                  Center(child: Text('第 1 周')),
                  Center(child: Text('第 2 周')),
                ],
              ),
              const Center(child: Text('别的页')),
            ],
          ),
        ),
      ),
    );
    expect(find.text('第 1 周'), findsOneWidget);

    await tester.drag(find.byType(PageView), const Offset(-400, 0));
    await tester.pumpAndSettle();
    expect(controller.page?.round(), 1, reason: 'Stack + IgnorePointer 不该吞掉手势');
  });
}
