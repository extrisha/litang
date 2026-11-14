import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/widgets/app_motion.dart';
import 'package:project_usst/widgets/app_routes.dart';

void main() {
  Route<void> routeFor(TargetPlatform platform) {
    debugDefaultTargetPlatformOverride = platform;
    try {
      return appRoute<void>((_) => const SizedBox.shrink());
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  }

  test('Apple 平台走 Cupertino 路由，其他平台保持 Material', () {
    expect(routeFor(TargetPlatform.iOS), isA<AppCupertinoPageRoute<void>>());
    expect(routeFor(TargetPlatform.macOS), isA<AppCupertinoPageRoute<void>>());
    // Android 的系统返回手势就吃屏幕边缘，不能再叠 Flutter 的拖拽手势
    expect(routeFor(TargetPlatform.android), isA<MaterialPageRoute<void>>());
    expect(
      routeFor(TargetPlatform.windows),
      isNot(isA<AppCupertinoPageRoute<void>>()),
    );
  });

  test('Cupertino 路由的转场时长按 iOS 的 350ms，而不是框架默认 500ms', () {
    final route = AppCupertinoPageRoute<void>(
      builder: (_) => const SizedBox.shrink(),
    );
    expect(route.transitionDuration, AppMotion.page);
    expect(route.transitionDuration, const Duration(milliseconds: 350));
  });

  testWidgets('Apple 平台开了「移除动画」就直接切页，不套转场', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      Widget? result;
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: Builder(
              builder: (context) {
                const child = SizedBox.shrink(key: ValueKey<String>('page'));
                result = AppCupertinoPageRoute<void>(builder: (_) => child)
                    .buildTransitions(
                      context,
                      const AlwaysStoppedAnimation<double>(0.5),
                      const AlwaysStoppedAnimation<double>(0.0),
                      child,
                    );
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      expect(result, isNotNull);
      expect(
        (result! as SizedBox).key,
        const ValueKey<String>('page'),
        reason: '降级时应该原样返回 child，而不是包一层 SlideTransition',
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
