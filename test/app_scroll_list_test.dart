import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/app_tokens.dart';
import 'package:project_usst/widgets/app_scroll_list.dart';

/// 页面级列表的滚动壳（作业 / 考试 / 公告 / 讨论）。
///
/// 这几页之前是裸 `ListView.separated`：手机端**没有滑条**（框架只给桌面端补），
/// 桌面端是框架那根 8px 的默认条。这里钉住"自己挂一根 + 轨道到顶到底"。
void main() {
  Future<void> host(WidgetTester tester, {int count = 30}) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: AppScrollList(
            itemCount: count,
            itemBuilder: (context, i) => Text('条目 $i'),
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
    expect(position.maxScrollExtent, greaterThan(0));
  });

  testWidgets('轨道到顶到底：== 滚动视口', (tester) async {
    await host(tester);
    expect(
      tester.getRect(find.byType(RawScrollbar)),
      tester.getRect(find.byType(ListView)),
      reason: '页面级列表没有卡片壳，滑条要贴屏幕右缘走完整段',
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
    expect(
      theme.data.mainAxisMargin,
      AppSpace.lg,
      reason:
          '轨道要从第一行开始：mainAxisMargin = 面板缩进 + 列表 padding.top。'
          '之前是 0，轨道贴视口顶，滑条头比第一行高出整个 padding',
    );
    expect(theme.data.minThumbLength, AppScrollbar.minThumbLength);
  });

  testWidgets('轨道不从 MediaQuery.padding 起算（RawScrollbar.padding 必须是 0）', (
    tester,
  ) async {
    await host(tester);
    final bar = tester.widget<RawScrollbar>(find.byType(RawScrollbar));
    expect(
      bar.padding,
      EdgeInsets.zero,
      reason:
          'Scrollbar 默认拿 MediaQuery.padding 当 padding：无 AppBar 的页面里'
          '那是状态栏高度（44），轨道会整整下移一行——"第二行成了第一行"',
    );
  });

  testWidgets('桌面端也只有一根（框架那根被关掉）', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      await host(tester);
      expect(
        find.byType(RawScrollbar),
        findsOneWidget,
        reason: '不关掉 ScrollConfiguration.scrollbars 就会叠出两条',
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('条目少于视口时没有溢出（滑条自然没得画）', (tester) async {
    await host(tester, count: 2);
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    expect(position.maxScrollExtent, 0);
  });

  test('主题兜底：没套壳的滚动视图（Sliver 页面 / 桌面端自动补的那根）也是 AppScrollbar 皮肤', () {
    for (final (theme, isDark) in <(ThemeData, bool)>[
      (AppTheme.light(), false),
      (AppTheme.dark(), true),
    ]) {
      final data = theme.scrollbarTheme;
      expect(
        data.thickness?.resolve(<WidgetState>{}),
        AppScrollbar.thickness,
        reason: '框架默认 6px，全站是 3px',
      );
      expect(data.crossAxisMargin, AppScrollbar.inset);
      expect(data.mainAxisMargin, AppScrollbar.inset);
      expect(data.minThumbLength, AppScrollbar.minThumbLength);
      expect(
        data.thumbColor?.resolve(<WidgetState>{}),
        isDark ? Colors.white : Colors.black,
        reason: '深色下纯白，否则黑底上看不见',
      );
    }
  });

  testWidgets('桌面端支持 interactive 拖拽且鼠标悬停右缘时滑条变宽并常显', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      await host(tester);
      final before = tester.widget<RawScrollbar>(find.byType(RawScrollbar));
      expect(before.interactive, isTrue);
      expect(before.thickness, AppScrollbar.thickness);

      final rect = tester.getRect(find.byType(RawScrollbar));
      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);
      addTearDown(gesture.removePointer);
      await gesture.moveTo(Offset(rect.right - 4, rect.center.dy));
      await tester.pump();

      final hovered = tester.widget<RawScrollbar>(find.byType(RawScrollbar));
      expect(hovered.thickness, 8.0);
      expect(hovered.thumbVisibility, isTrue);

      // 按下后即使水平拖出右侧 16px 热区，松手前滑条仍保持加粗可见
      await gesture.down(Offset(rect.right - 4, rect.center.dy));
      await tester.pump();
      await gesture.moveTo(Offset(rect.right - 60, rect.center.dy));
      await tester.pump();
      final dragging = tester.widget<RawScrollbar>(find.byType(RawScrollbar));
      expect(dragging.thickness, 8.0);
      expect(dragging.thumbVisibility, isTrue);

      await gesture.up();
      await tester.pump();
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('页面级 AppScrollList 默认使用 DragStartBehavior.start', (tester) async {
    await host(tester);
    final listView = tester.widget<ListView>(find.byType(ListView));
    expect(listView.dragStartBehavior, DragStartBehavior.start);
  });

  testWidgets('AppScrollList.children 启用充足的有限 scrollCacheExtent 防止异构卡片导致滑条跳动', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(
          body: AppScrollList.children(
            children: <Widget>[Text('A'), Text('B')],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final listView = tester.widget<ListView>(find.byType(ListView));
    expect(
      listView.scrollCacheExtent,
      const ScrollCacheExtent.pixels(5000),
    );
  });
}
