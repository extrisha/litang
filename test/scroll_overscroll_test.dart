import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/widgets/app_scroll_list.dart';

/// 越界反馈：`ClampingScrollPhysics` 的滚动视图要能"压缩一下"。
///
/// 之前只有 Android 有（`MaterialScrollBehavior` 默认在 Android 装
/// `StretchingOverscrollIndicator`），iOS 上等于"拉到头什么也不发生"——
/// 待办模块用 Clamping（不能把内容拽出去），所以它在 iOS 上完全没有越界反馈。
void main() {
  Future<void> host(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        // 关键：宿主必须用全站那套 behavior，否则测的是 Material 默认值
        scrollBehavior: AppTheme.scrollBehavior(),
        home: Scaffold(
          body: AppScrollList(
            physics: const ClampingScrollPhysics(),
            itemCount: 30,
            itemBuilder: (context, i) => SizedBox(
              height: 44,
              child: Text('第 $i 行', key: ValueKey<int>(i)),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('Android：Clamping 的列表挂着拉伸指示器', (tester) async {
    await host(tester);
    expect(find.byType(StretchingOverscrollIndicator), findsOneWidget);
  });

  testWidgets('iOS：同样有拉伸指示器（不再"拉了没反应"）', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      await host(tester);
      expect(
        find.byType(StretchingOverscrollIndicator),
        findsOneWidget,
        reason: 'iOS 默认不装指示器，必须由 _AppScrollBehavior 显式给',
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('拉到头时内容位移仍然是 Clamping（不许被拽走）', (tester) async {
    await host(tester);
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;

    // 往上"拉过头"：Clamping 下 pixels 不许变成负数
    position.jumpTo(0);
    await tester.pump();
    expect(position.pixels, 0);

    await tester.drag(find.byType(ListView), const Offset(0, 200));
    await tester.pump();
    expect(position.pixels, 0, reason: 'Clamping 到顶就是硬停');
  });

  testWidgets('平台物理与越界分发：移动端 Bouncing + 拉伸，桌面端 Clamping 且无拉伸', (tester) async {
    Future<void> pumpDefault(TargetPlatform platform) async {
      debugDefaultTargetPlatformOverride = platform;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          scrollBehavior: AppTheme.scrollBehavior(),
          home: Scaffold(
            body: AppScrollList(
              itemCount: 30,
              itemBuilder: (context, i) =>
                  SizedBox(height: 44, child: Text('第 $i 行')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    for (final mobile in <TargetPlatform>[
      TargetPlatform.android,
      TargetPlatform.iOS,
    ]) {
      await pumpDefault(mobile);
      final ctx = tester.element(find.byType(ListView));
      expect(
        AppTheme.scrollBehavior().getScrollPhysics(ctx),
        isA<BouncingScrollPhysics>(),
        reason: '$mobile 应使用 BouncingScrollPhysics',
      );
      expect(
        find.byType(StretchingOverscrollIndicator),
        findsOneWidget,
        reason: '$mobile 应保留 StretchingOverscrollIndicator',
      );
      debugDefaultTargetPlatformOverride = null;
    }

    for (final desktop in <TargetPlatform>[
      TargetPlatform.windows,
      TargetPlatform.linux,
      TargetPlatform.macOS,
    ]) {
      await pumpDefault(desktop);
      final ctx = tester.element(find.byType(ListView));
      expect(
        AppTheme.scrollBehavior().getScrollPhysics(ctx),
        isA<ClampingScrollPhysics>(),
        reason: '$desktop 应使用 ClampingScrollPhysics',
      );
      expect(
        find.byType(StretchingOverscrollIndicator),
        findsNothing,
        reason: '$desktop 桌面端应禁用拉伸变形',
      );
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
