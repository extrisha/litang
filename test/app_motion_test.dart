import 'package:flutter/cupertino.dart' show CupertinoPageTransition;
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/widgets/app_motion.dart';

Widget _host(Widget child, {bool reduceMotion = false}) {
  return MaterialApp(
    theme: AppTheme.light(),
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: reduceMotion),
      child: Scaffold(body: Center(child: child)),
    ),
  );
}

double _scale(WidgetTester tester) =>
    tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale;

/// 可命中的最小壳：`PressableScale` 的 `Listener` 走 `deferToChild`，
/// 纯 `SizedBox` 收不到指针事件，用例会「空跑通过」。
class _HitTarget extends StatelessWidget {
  const _HitTarget();

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(
      color: Colors.white,
      child: SizedBox(width: 120, height: 60),
    );
  }
}

void main() {
  test('主题里所有平台都走统一转场（iOS 观感）', () {
    final theme = AppTheme.light();
    const platforms = <TargetPlatform>[
      TargetPlatform.android,
      TargetPlatform.iOS,
      TargetPlatform.macOS,
      TargetPlatform.windows,
      TargetPlatform.linux,
      TargetPlatform.fuchsia,
    ];
    for (final platform in platforms) {
      expect(
        theme.pageTransitionsTheme.builders[platform],
        isA<AppPageTransitionsBuilder>(),
        reason: '$platform 应该走统一转场，不该各平台各一套',
      );
    }
  });

  group('PressableScale', () {
    testWidgets('按下缩小，抬起回弹', (tester) async {
      await tester.pumpWidget(
        _host(
          PressableScale(
            child: Material(
              color: Colors.white,
              child: InkWell(
                onTap: () {},
                child: const SizedBox(width: 120, height: 60),
              ),
            ),
          ),
        ),
      );

      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(PressableScale)),
      );
      await tester.pump(const Duration(milliseconds: 60));
      expect(_scale(tester), lessThan(1));

      await gesture.up();
      await tester.pumpAndSettle();
      expect(_scale(tester), 1);
    });

    testWidgets('点击回调仍然能触发（不抢手势）', (tester) async {
      var tapped = 0;
      await tester.pumpWidget(
        _host(
          PressableScale(
            child: Material(
              color: Colors.white,
              child: InkWell(
                onTap: () => tapped++,
                child: const SizedBox(width: 120, height: 60),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byType(InkWell));
      await tester.pumpAndSettle();
      expect(tapped, 1);
    });

    testWidgets('系统开了「移除动画」就不缩放', (tester) async {
      await tester.pumpWidget(
        _host(PressableScale(child: const _HitTarget()), reduceMotion: true),
      );

      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(PressableScale)),
      );
      await tester.pump(const Duration(milliseconds: 60));
      expect(_scale(tester), 1);
      await gesture.up();
    });

    testWidgets('enabled=false 时不响应按压', (tester) async {
      await tester.pumpWidget(
        _host(const PressableScale(enabled: false, child: _HitTarget())),
      );

      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(PressableScale)),
      );
      await tester.pump(const Duration(milliseconds: 60));
      expect(_scale(tester), 1);
      await gesture.up();
    });

    testWidgets('按下途中被禁用会复位，不会卡在缩小状态', (tester) async {
      Widget build(bool enabled) =>
          _host(PressableScale(enabled: enabled, child: const _HitTarget()));

      await tester.pumpWidget(build(true));
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(PressableScale)),
      );
      await tester.pump(const Duration(milliseconds: 60));
      expect(_scale(tester), lessThan(1));

      // 转圈、鉴权失败这类场景：抬起事件被 _setPressed 丢掉，必须由
      // didUpdateWidget 强制复位，否则永久缩在 pressedScale 上
      await tester.pumpWidget(build(false));
      await tester.pumpAndSettle();
      expect(_scale(tester), 1);
      await gesture.up();
    });
  });

  test('按压反馈改成 iOS 的高亮，不再用水波纹/火花', () {
    expect(AppTheme.light().splashFactory, NoSplash.splashFactory);
  });

  testWidgets('滚动物理：手机与 Apple 平台回弹，桌面保留默认', (tester) async {
    // MaterialApp 里的 platform 是从 defaultTargetPlatform 解析的，
    // 所以用框架自己的 override 来模拟各平台
    Future<ScrollPhysics?> physicsFor(TargetPlatform platform) async {
      debugDefaultTargetPlatformOverride = platform;
      try {
        ScrollPhysics? result;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Builder(
              builder: (context) {
                result = AppTheme.scrollBehavior().getScrollPhysics(context);
                return const SizedBox.shrink();
              },
            ),
          ),
        );
        return result;
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    }

    expect(
      await physicsFor(TargetPlatform.android),
      isA<BouncingScrollPhysics>(),
    );
    expect(await physicsFor(TargetPlatform.iOS), isA<BouncingScrollPhysics>());
    // 鼠标滚轮下回弹很怪，桌面保留各自默认
    expect(
      await physicsFor(TargetPlatform.windows),
      isNot(isA<BouncingScrollPhysics>()),
    );
  });

  test('动效参数按 iOS 档位统一，别处不要另写字面量', () {
    expect(AppMotion.quick, const Duration(milliseconds: 200));
    expect(AppMotion.base, const Duration(milliseconds: 300));
    expect(AppMotion.press, const Duration(milliseconds: 110));
    // 曲线：入场走 iOS push 那条，进入/退出各一条，别再混 Material 强调曲线
    expect(AppMotion.entrance, Curves.fastLinearToSlowEaseIn);
    expect(AppMotion.standard, Curves.easeOut);
    expect(AppMotion.exit, Curves.easeIn);
    expect(AppMotion.pressScale, lessThan(1));
    expect(AppMotion.appearScale, lessThan(1));
  });

  group('MotionSwitcher', () {
    testWidgets('换 key 时旧内容淡出、新内容进入', (tester) async {
      Widget build(String value) => _host(
        MotionSwitcher(child: Text(value, key: ValueKey<String>(value))),
      );

      await tester.pumpWidget(build("A"));
      await tester.pumpAndSettle();
      expect(find.text("A"), findsOneWidget);

      await tester.pumpWidget(build("B"));
      // 动画中：两段内容同时在场
      await tester.pump(const Duration(milliseconds: 80));
      expect(find.text("A"), findsOneWidget);
      expect(find.text("B"), findsOneWidget);

      await tester.pumpAndSettle();
      expect(find.text("A"), findsNothing);
      expect(find.text("B"), findsOneWidget);
    });

    testWidgets('系统移除动画时立刻切换', (tester) async {
      Widget build(String value) => _host(
        MotionSwitcher(child: Text(value, key: ValueKey<String>(value))),
        reduceMotion: true,
      );

      await tester.pumpWidget(build("A"));
      await tester.pumpWidget(build("B"));
      await tester.pump();
      expect(find.text("A"), findsNothing);
      expect(find.text("B"), findsOneWidget);
    });

    testWidgets('默认是 iOS 的纯淡入淡出，不带位移', (tester) async {
      await tester.pumpWidget(
        _host(
          const MotionSwitcher(child: Text("A", key: ValueKey<String>("A"))),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(SlideTransition), findsNothing);
      expect(find.byType(FadeTransition), findsWidgets);
    });

    testWidgets('slide: true 时才补上浮位移', (tester) async {
      await tester.pumpWidget(
        _host(
          const MotionSwitcher(
            slide: true,
            child: Text("A", key: ValueKey<String>("A")),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(SlideTransition), findsOneWidget);
    });
  });

  testWidgets('MotionAppear 入场结束停在原位', (tester) async {
    await tester.pumpWidget(_host(const MotionAppear(child: Text("hi"))));
    await tester.pumpAndSettle();
    expect(find.text("hi"), findsOneWidget);
  });

  group('MotionAppear', () {
    double opacityOf(WidgetTester tester) =>
        tester.widget<Opacity>(find.byType(Opacity).first).opacity;

    testWidgets('delay 期间保持不可见，随后淡入到 1', (tester) async {
      await tester.pumpWidget(
        _host(
          const MotionAppear(
            delay: Duration(milliseconds: 100),
            child: Text("hi"),
          ),
        ),
      );

      // Interval 起点 = 100 / (100 + 300)：延迟段内 value 恒为 0
      await tester.pump(const Duration(milliseconds: 50));
      expect(opacityOf(tester), 0);

      // iOS 观感是「放大到位」：起点停在 appearScale，而不是位移入场
      final transform = tester.widget<Transform>(
        find
            .descendant(
              of: find.byType(MotionAppear),
              matching: find.byType(Transform),
            )
            .first,
      );
      expect(
        // 读矩阵 x 分量：getMaxScaleOnAxis 会把 z 轴的 1.0 也算成最大值
        transform.transform.entry(0, 0),
        closeTo(AppMotion.appearScale, 0.001),
      );

      await tester.pumpAndSettle();
      expect(opacityOf(tester), 1);
    });

    testWidgets('scale: false 时只淡入，不缩放（整屏遮罩用）', (tester) async {
      await tester.pumpWidget(
        _host(
          const MotionAppear(
            scale: false,
            child: SizedBox(width: 40, height: 40),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      // 首帧应该是半透明、且没有 Transform：整屏纯色缩放会露出四条边
      expect(
        find.descendant(
          of: find.byType(MotionAppear),
          matching: find.byType(Transform),
        ),
        findsNothing,
      );
      expect(opacityOf(tester), lessThan(1));
      await tester.pumpAndSettle();
      expect(opacityOf(tester), 1);
    });

    testWidgets('系统移除动画时延迟也一起跳过', (tester) async {
      await tester.pumpWidget(
        _host(
          const MotionAppear(
            delay: Duration(milliseconds: 100),
            child: Text("hi"),
          ),
          reduceMotion: true,
        ),
      );
      await tester.pump();
      expect(opacityOf(tester), 1);
    });
  });

  group('AppPageTransitionsBuilder（真实推页）', () {
    Widget app({bool reduceMotion = false}) {
      return MaterialApp(
        theme: AppTheme.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(disableAnimations: reduceMotion),
          child: child ?? const SizedBox.shrink(),
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const Scaffold(body: Text('second')),
                  ),
                ),
                child: const Text('go'),
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('推入新页时是 iOS 转场：新页从右滑入', (tester) async {
      await tester.pumpWidget(app());
      await tester.tap(find.text('go'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));

      // 直接证明用的是框架的 iOS 转场本体（含顶部投影那层）
      expect(find.byType(CupertinoPageTransition), findsOneWidget);
      expect(find.byType(DecoratedBoxTransition), findsWidgets);

      // 取正位移那层（secondary 那层恒为 0），看在往 0 收敛
      double maxDx() => tester
          .widgetList<SlideTransition>(find.byType(SlideTransition))
          .map((s) => s.position.value.dx)
          .reduce((a, b) => a > b ? a : b);

      final first = maxDx();
      expect(first, greaterThan(0), reason: '新页应该从右侧（dx > 0）滑入');

      await tester.pump(const Duration(milliseconds: 180));
      expect(maxDx(), lessThan(first));

      await tester.pumpAndSettle();
      expect(find.text('second'), findsOneWidget);
      expect(maxDx(), 0);
    });

    testWidgets('系统移除动画时直接切页，不套转场', (tester) async {
      await tester.pumpWidget(app(reduceMotion: true));
      await tester.tap(find.text('go'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      expect(find.byType(SlideTransition), findsNothing);
      expect(find.text('second'), findsOneWidget);
    });
  });
}
