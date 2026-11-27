import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/widgets/app_refresh.dart';
import 'package:project_usst/widgets/app_scroll_list.dart';
import 'package:project_usst/widgets/app_spinner.dart';

Widget host({
  required Future<void> Function() onRefresh,
  int items = 20,
  ScrollPhysics physics = const AlwaysScrollableScrollPhysics(),
}) {
  return MaterialApp(
    home: Scaffold(
      body: AppRefreshView(
        onRefresh: onRefresh,
        child: ListView.builder(
          physics: physics,
          itemCount: items,
          itemBuilder: (context, i) =>
              SizedBox(height: 60, child: Text('item $i')),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('下拉超过阈值松手会触发刷新', (tester) async {
    var calls = 0;
    await tester.pumpWidget(
      host(
        onRefresh: () async {
          calls++;
          await Future<void>.delayed(const Duration(milliseconds: 40));
        },
      ),
    );

    // 拉到阈值（72）以上
    await tester.drag(find.byType(ListView), const Offset(0, 260));
    await tester.pump();
    expect(calls, 1, reason: '松手后应触发一次');

    await tester.pumpAndSettle();
    expect(calls, 1);
  });

  testWidgets('拉得太短不触发', (tester) async {
    var calls = 0;
    await tester.pumpWidget(host(onRefresh: () async => calls++));

    await tester.drag(find.byType(ListView), const Offset(0, 20));
    await tester.pumpAndSettle();

    expect(calls, 0);
  });

  testWidgets('刷新期间切到菊花，结束后收起', (tester) async {
    var done = false;
    await tester.pumpWidget(
      host(
        onRefresh: () async {
          await Future<void>.delayed(const Duration(milliseconds: 120));
          done = true;
        },
      ),
    );

    await tester.drag(find.byType(ListView), const Offset(0, 260));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    // 下拉时是自绘细弧，松手进入刷新后换成 iOS 菊花
    expect(find.byType(AppSpinner), findsOneWidget);

    await tester.pumpAndSettle();
    expect(done, isTrue);
    expect(find.byType(AppSpinner), findsNothing);
    // 结束后不再有下拉指示器（opacity 收到 0）
    final opacity = tester
        .widgetList<AnimatedOpacity>(find.byType(AnimatedOpacity))
        .where((o) => o.opacity == 1);
    expect(opacity, isEmpty);
  });

  testWidgets('iOS 回弹物理下也能触发（走 pixels 越界这条路）', (tester) async {
    var calls = 0;
    await tester.pumpWidget(
      host(
        onRefresh: () async => calls++,
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
      ),
    );

    await tester.drag(find.byType(ListView), const Offset(0, 300));
    // 松手后第一帧还在拖拽态，第二帧才进入回弹（ballistic）
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(calls, 1, reason: '松手后一帧内就该触发，不能等回弹动画结束');

    await tester.pumpAndSettle();
    expect(calls, 1);
  });

  testWidgets('刷新中再次下拉不会重复触发', (tester) async {
    var calls = 0;
    await tester.pumpWidget(
      host(
        onRefresh: () async {
          calls++;
          await Future<void>.delayed(const Duration(milliseconds: 200));
        },
      ),
    );

    await tester.drag(find.byType(ListView), const Offset(0, 260));
    await tester.pump();

    await tester.drag(find.byType(ListView), const Offset(0, 260));
    await tester.pump();

    await tester.pumpAndSettle();
    expect(calls, 1);
  });

  testWidgets('Windows 桌面端展示刷新按钮并可点击触发刷新', (tester) async {
    var calls = 0;
    await tester.pumpWidget(host(onRefresh: () async => calls++));

    final refreshFinder = find.byTooltip('刷新 (F5)');
    expect(refreshFinder, findsOneWidget);
    await tester.tap(refreshFinder);
    await tester.pumpAndSettle();
    expect(calls, 1);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('Windows 桌面端刷新按钮与返回顶部按钮纵向错开不重叠', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: AppRefreshView(
            onRefresh: () async {},
            child: AppScrollList(
              scrollToTop: true,
              itemCount: 80,
              itemBuilder: (_, i) =>
                  SizedBox(height: 60, child: Text('item $i')),
            ),
          ),
        ),
      ),
    );

    await tester.drag(find.byType(ListView), const Offset(0, -1200));
    await tester.pumpAndSettle();

    final refreshRect = tester.getRect(find.byTooltip('刷新 (F5)'));
    final topRect = tester.getRect(find.byTooltip('返回顶部'));
    expect(topRect.overlaps(refreshRect), isFalse);
    expect(topRect.bottom, lessThanOrEqualTo(refreshRect.top));
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('未达阈值的轻度越界松手后拉环归零隐藏', (tester) async {
    var calls = 0;
    await tester.pumpWidget(host(onRefresh: () async => calls++));

    await tester.drag(find.byType(ListView), const Offset(0, 30));
    await tester.pumpAndSettle();

    expect(calls, 0);
    final visible = tester
        .widgetList<AnimatedOpacity>(find.byType(AnimatedOpacity))
        .where((o) => o.opacity > 0);
    expect(visible, isEmpty);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('Bouncing 物理下快速甩动回顶冲进负越界不误触发刷新', (tester) async {
    var calls = 0;
    await tester.pumpWidget(
      host(
        onRefresh: () async => calls++,
        items: 40,
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
      ),
    );

    final pos = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    pos.jumpTo(500);
    await tester.pump();

    // 高速度向下甩动回顶，惯性冲进顶部负越界，但手指并未在顶部下拉过阈值
    await tester.fling(find.byType(ListView), const Offset(0, 260), 4000);
    await tester.pumpAndSettle();

    expect(calls, 0);
  });

  testWidgets('横向滚动子视图越界不触发垂直下拉刷新', (tester) async {
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppRefreshView(
            onRefresh: () async => calls++,
            child: ListView(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              children: const <Widget>[SizedBox(width: 200, child: Text('h'))],
            ),
          ),
        ),
      ),
    );

    await tester.drag(find.byType(ListView), const Offset(200, 0));
    await tester.pumpAndSettle();

    expect(calls, 0);
  });
}
