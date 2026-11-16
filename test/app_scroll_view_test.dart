import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/app_tokens.dart';
import 'package:project_usst/widgets/app_scroll_list.dart';

/// sliver 版滚动壳（空教室 / 全校排课 / 培养计划 / 空间预约）。
///
/// 这四个页面原来直接用 `CustomScrollView`：手机端**没有滑条**（框架只给桌面端
/// 补），桌面端是框架默认的 6px 灰条。换成 `AppScrollView` 之后和 `AppScrollList`
/// 同一套皮肤、同一套物理。
void main() {
  Future<void> host(WidgetTester tester, {int count = 100}) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: AppScrollView(
            slivers: <Widget>[
              SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, i) => Text('条目 $i'),
                  childCount: count,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('手机端也挂一根（框架只给桌面端补）', (tester) async {
    await host(tester);
    expect(find.byType(RawScrollbar), findsOneWidget);
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    expect(position.maxScrollExtent, greaterThan(0), reason: 'sliver 列表要真的能滚');
  });

  testWidgets('轨道到顶到底：== 滚动视口', (tester) async {
    await host(tester);
    expect(
      tester.getRect(find.byType(RawScrollbar)),
      tester.getRect(find.byType(CustomScrollView)),
      reason: '页面级滚动没有卡片壳，滑条贴屏幕右缘走完整段',
    );
  });

  testWidgets('皮肤是 AppScrollbar 那一套（细、0 间隙、最短 24）', (tester) async {
    await host(tester);
    final theme = tester.widget<ScrollbarTheme>(find.byType(ScrollbarTheme));
    expect(
      theme.data.thickness?.resolve(<WidgetState>{}),
      AppScrollbar.thickness,
    );
    expect(theme.data.crossAxisMargin, AppScrollbar.inset);
    expect(theme.data.mainAxisMargin, AppScrollbar.inset);
    expect(theme.data.minThumbLength, AppScrollbar.minThumbLength);
  });

  testWidgets('桌面端也只有一根（框架那根被关掉）', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      await host(tester);
      expect(find.byType(RawScrollbar), findsOneWidget);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('滑条能拖：内部自建 controller，且只拖一层', (tester) async {
    await host(tester);
    final bar = tester.widget<RawScrollbar>(find.byType(RawScrollbar));
    expect(bar.controller, isNotNull, reason: '没有 controller 滑条只能看不能拖');
    final controller = bar.controller!;
    controller.jumpTo(controller.position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(controller.offset, greaterThan(0));
  });
}
