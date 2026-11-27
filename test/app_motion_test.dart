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
    expect(AppMotion.pressScaleRow, lessThan(1));
    expect(AppMotion.appearScale, lessThan(1));
    // toast 的停留/去重窗口也在这一层（它不是动画，但同样是"观感值"）
    expect(AppMotion.toast, const Duration(milliseconds: 1800));
    expect(AppMotion.toastDedupe, lessThan(AppMotion.toast));
    // 扫码光带是常驻提示，比对一次状态切换慢一档
    expect(AppMotion.scanSweep, greaterThan(AppMotion.base));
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

    testWidgets('推入新页时是淡入（和切 tab 同一种语言），不再是滑动', (tester) async {
      await tester.pumpWidget(app());
      await tester.tap(find.text('go'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));

      // 不该再出现 Cupertino 那套整屏滑动
      expect(find.byType(CupertinoPageTransition), findsNothing);

      // 新页在淡入：opacity 从 0 往 1 收敛
      double pageOpacity() => tester
          .widgetList<FadeTransition>(
            find.ancestor(
              of: find.text('second'),
              matching: find.byType(FadeTransition),
            ),
          )
          .map((f) => f.opacity.value)
          .reduce((a, b) => a < b ? a : b);

      final early = pageOpacity();
      expect(early, greaterThan(0));
      expect(early, lessThan(1), reason: '开始时应该是半透明的');

      await tester.pump(const Duration(milliseconds: 180));
      expect(pageOpacity(), greaterThan(early));

      await tester.pumpAndSettle();
      expect(find.text('second'), findsOneWidget);
      expect(pageOpacity(), 1);
    });

    testWidgets('系统移除动画时直接切页，不套转场', (tester) async {
      await tester.pumpWidget(app(reduceMotion: true));
      await tester.tap(find.text('go'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      expect(find.byType(SlideTransition), findsNothing);
      expect(
        find.ancestor(
          of: find.text('second'),
          matching: find.byType(FadeTransition),
        ),
        findsNothing,
      );
      expect(find.text('second'), findsOneWidget);
    });
  });

  testWidgets('AppMotion.curve 在正向/反向状态动态切换曲线', (tester) async {
    final controller = AnimationController(
      vsync: const TestVSync(),
      duration: AppMotion.quick,
    );
    addTearDown(controller.dispose);

    final curved = AppMotion.curve(controller);
    controller.forward();
    controller.value = 0.5;
    expect(curved.value, closeTo(AppMotion.standard.transform(0.5), 1e-6));

    controller.reverse();
    controller.value = 0.5;
    expect(curved.value, closeTo(AppMotion.exit.transform(0.5), 1e-6));
  });
}
