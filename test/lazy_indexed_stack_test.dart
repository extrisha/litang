import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/widgets/lazy_indexed_stack.dart';

class _Page extends StatefulWidget {
  const _Page(this.id, this.initialized, this.disposed);
  final int id;
  final List<int> initialized;
  final List<int> disposed;
  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  int count = 0;
  @override
  void initState() {
    super.initState();
    widget.initialized.add(widget.id);
  }

  @override
  void dispose() {
    widget.disposed.add(widget.id);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: () => setState(() => count++),
    child: Text('${widget.id}:$count'),
  );
}

void main() {
  testWidgets('只初始化选中页，来回切换保留状态，离开后正常销毁', (tester) async {
    final initialized = <int>[];
    final disposed = <int>[];
    final pages = List.generate(5, (i) => _Page(i, initialized, disposed));
    Widget view(int index) => MaterialApp(
      home: Scaffold(
        body: LazyIndexedStack(index: index, children: pages),
      ),
    );
    await tester.pumpWidget(view(2));
    expect(initialized, [2]);
    await tester.tap(find.text('2:0'));
    await tester.pump();
    await tester.pumpWidget(view(0));
    expect(initialized, [2, 0]);
    expect(disposed, isEmpty);
    await tester.pumpWidget(view(2));
    expect(find.text('2:1'), findsOneWidget);
    expect(initialized, [2, 0]);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(disposed.toSet(), {0, 2});
    expect(tester.takeException(), isNull);
  });

  testWidgets('切页是交叉淡化，不是硬切', (tester) async {
    final pages = List.generate(3, (i) => _Page(i, <int>[], <int>[]));
    Widget view(int index, {bool reduceMotion = false}) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduceMotion),
        child: Scaffold(
          body: LazyIndexedStack(index: index, children: pages),
        ),
      ),
    );

    /// 屏上每个页面的不透明度（按页面内文字的祖先 Opacity 取）
    Map<String, double> opacities() {
      final result = <String, double>{};
      for (final label in <String>['0:0', '1:0', '2:0']) {
        final finder = find.text(label);
        if (finder.evaluate().isEmpty) continue;
        result[label] = tester
            .widget<Opacity>(
              find.ancestor(of: finder, matching: find.byType(Opacity)).first,
            )
            .opacity;
      }
      return result;
    }

    await tester.pumpWidget(view(0));
    await tester.pumpWidget(view(1));
    await tester.pumpAndSettle();

    // 切回 0：0 从 0 淡入、1 从 1 淡出
    await tester.pumpWidget(view(0));
    await tester.pump(const Duration(milliseconds: 100));
    final mid = opacities();
    expect(mid['0:0'], greaterThan(0), reason: '新页应该正在淡入');
    expect(mid['0:0'], lessThan(1));
    expect(mid['1:0'], greaterThan(0), reason: '旧页应该正在淡出');
    expect(mid['1:0'], lessThan(1));

    // 动画结束后旧页必须彻底不可见（否则会盖住新页）
    await tester.pumpAndSettle();
    final done = opacities();
    expect(done['0:0'], 1);
    expect(done['1:0'], 0);

    // 系统开了「移除动画」：直接硬切，没有中间态
    await tester.pumpWidget(view(1, reduceMotion: true));
    await tester.pump();
    final reduced = opacities();
    expect(reduced['1:0'], 1);
    expect(reduced['0:0'], 0);
  });

  testWidgets('隐藏 Tab 被 ExcludeFocus 与 ExcludeSemantics 隔离，Tab 键不穿透', (
    tester,
  ) async {
    final pages = <Widget>[
      Center(
        child: TextButton(onPressed: () {}, child: const Text('第0页按钮')),
      ),
      Center(
        child: TextButton(onPressed: () {}, child: const Text('第1页按钮')),
      ),
    ];

    Widget host(int index) => MaterialApp(
      home: Scaffold(
        body: LazyIndexedStack(index: index, children: pages),
      ),
    );

    await tester.pumpWidget(host(0));
    await tester.pumpAndSettle();
    await tester.pumpWidget(host(1));
    await tester.pumpAndSettle();

    // 多次按 Tab：焦点只能在当前页内流转，绝不能落入第 0 页的按钮
    for (var i = 0; i < 4; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final primary = FocusManager.instance.primaryFocus;
      final ctx = primary?.context;
      final inPage0 =
          ctx != null &&
          find
              .ancestor(
                of: find.byElementPredicate((e) => e == ctx),
                matching: find.text('第0页按钮'),
              )
              .evaluate()
              .isNotEmpty;
      expect(inPage0, isFalse, reason: 'Tab 键不能穿透到隐藏 Tab');
    }

    final excludeFocusWidgets = tester.widgetList<ExcludeFocus>(
      find.descendant(
        of: find.byType(LazyIndexedStack),
        matching: find.byType(ExcludeFocus),
      ),
    );
    expect(excludeFocusWidgets.where((w) => w.excluding).length, 1);

    final excludeSemanticsWidgets = tester.widgetList<ExcludeSemantics>(
      find.descendant(
        of: find.byType(LazyIndexedStack),
        matching: find.byType(ExcludeSemantics),
      ),
    );
    expect(excludeSemanticsWidgets.where((w) => w.excluding).length, 1);
  });
}
