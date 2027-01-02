import 'dart:ui' show Tristate;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/widgets/app_motion.dart';
import 'package:project_usst/widgets/app_pressable.dart';

/// AppPressable 是"按下反馈"这一层的地基：星标 chip、校园页作业行、课程卡都用它。
/// 这里锁死四件事：
///   1) 按下会叠一层**以手指为圆心的柔光**（Material state layer 那形状），
///      圆心跟着触点，[AppMotion.pressTintStops] 段单调衰减——按左、按右、
///      按中间都成立；
///   2) 柔光有**缓冲**：淡入 180ms（比 110ms 的缩放慢一档），按下不会闪一下；
///   3) 柔光层铺满整块，且包在缩放层外面；
///   4) 默认**不缩放** —— child 通常自带底色，整块缩小会让四周漏出父级底色。
void main() {
  Future<void> pumpRow(WidgetTester tester, {bool scaleContent = false}) async {
    // 缩放只套内容：早先 `AppPressable(scale:)` 整块缩会漏出父级底色，
    // 现在由 `PressScaleContent` 承担（调用方用 builder 传给 pressed）。
    final content = Container(
      height: 56,
      color: const Color(0xFFF9FAFB),
      alignment: Alignment.center,
      child: const Text('一行'),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 300,
              child: ColoredBox(
                color: Colors.white,
                child: AppPressable(
                  onTap: () {},
                  borderRadius: BorderRadius.circular(10),
                  builder: scaleContent
                      ? (context, pressed) => PressScaleContent(
                          pressed: pressed,
                          scale: 0.96,
                          child: content,
                        )
                      : null,
                  child: scaleContent ? null : content,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// 柔光层：`DecoratedBox(position: foreground)`。
  BoxDecoration? tint(WidgetTester tester, [Finder? scope]) {
    final boxes = tester.widgetList<DecoratedBox>(
      find.descendant(
        of: scope ?? find.byType(AppPressable),
        matching: find.byType(DecoratedBox),
      ),
    );
    for (final box in boxes) {
      if (box.position == DecorationPosition.foreground &&
          box.decoration is BoxDecoration) {
        return box.decoration as BoxDecoration;
      }
    }
    return null;
  }

  RadialGradient? gradient(WidgetTester tester) =>
      tint(tester)?.gradient as RadialGradient?;

  /// 在 [dx] 处按下（返回手势，调用方负责 `up()`）。[advance] 是按下后推进的时长。
  ///
  /// 注意要先 `pump()` 一帧再 `pump(时长)`：Ticker 的起点是在**第一次 tick**
  /// 才记下来的，只 pump 一次长时长会拿到 elapsed=0（柔光还停在 0）。
  Future<TestGesture> pressAt(
    WidgetTester tester,
    double dx, {
    Duration advance = const Duration(milliseconds: 250),
  }) async {
    final rect = tester.getRect(find.byType(AppPressable));
    final gesture = await tester.startGesture(
      Offset(rect.left + dx, rect.center.dy),
    );
    await tester.pump();
    if (advance > Duration.zero) await tester.pump(advance);
    return gesture;
  }

  Future<void> release(WidgetTester tester, TestGesture gesture) async {
    await gesture.up();
    await tester.pumpAndSettle();
  }

  testWidgets('按下才出现柔光，抬起淡出到没有；默认不缩放', (tester) async {
    await pumpRow(tester);
    expect(tint(tester), isNull);

    final gesture = await pressAt(tester, 150);
    final g = gradient(tester);
    expect(g, isNotNull);
    // 圆心最深、最外圈最淡，且中间单调衰减（不是三段折线）
    expect(g!.colors.first.a, closeTo(AppMotion.pressTintStrong, 0.001));
    expect(g.colors.last.a, closeTo(AppMotion.pressTintWeak, 0.001));
    expect(g.colors.length, AppMotion.pressTintStops);
    for (var i = 1; i < g.colors.length; i++) {
      expect(
        g.colors[i].a,
        lessThanOrEqualTo(g.colors[i - 1].a),
        reason: '第 $i 段不该比上一段更深（衰减要单调）',
      );
    }

    // 默认没有缩放层：自带底色的块缩了会漏底
    expect(
      find.descendant(
        of: find.byType(AppPressable),
        matching: find.byType(AnimatedScale),
      ),
      findsNothing,
    );

    await release(tester, gesture);
    expect(tint(tester), isNull, reason: '抬手要淡干净，不能留一层灰');
  });

  testWidgets('柔光圆心跟着按下的位置走：左 / 中 / 右都能触发', (tester) async {
    await pumpRow(tester);

    var gesture = await pressAt(tester, 30);
    var g = gradient(tester)!;
    expect(
      (g.center as Alignment).x,
      closeTo(30 / 300 * 2 - 1, 0.02),
      reason: '按左边，圆心在左',
    );
    await release(tester, gesture);

    gesture = await pressAt(tester, 150);
    g = gradient(tester)!;
    expect((g.center as Alignment).x, closeTo(0, 0.02), reason: '按中间，圆心在中间');
    await release(tester, gesture);

    gesture = await pressAt(tester, 270);
    g = gradient(tester)!;
    expect(
      (g.center as Alignment).x,
      closeTo(270 / 300 * 2 - 1, 0.02),
      reason: '按右边，圆心在右',
    );
    await release(tester, gesture);
  });

  testWidgets('柔光有缓冲：按下 60ms 时还没到最深，180ms 后才到位', (tester) async {
    await pumpRow(tester);

    final gesture = await pressAt(
      tester,
      150,
      advance: const Duration(milliseconds: 60),
    );
    final early = gradient(tester)!.colors.first.a;
    expect(early, greaterThan(0), reason: '按下要立刻开始涨');
    expect(early, lessThan(AppMotion.pressTintStrong), reason: '不是一下就到底');

    await tester.pump(AppMotion.pressTintIn);
    expect(
      gradient(tester)!.colors.first.a,
      closeTo(AppMotion.pressTintStrong, 0.002),
    );
    await release(tester, gesture);
  });

  testWidgets('柔光层铺满整块，缩放只套在内容上', (tester) async {
    await pumpRow(tester, scaleContent: true);
    final gesture = await pressAt(tester, 150);

    final scale = tester
        .widget<AnimatedScale>(
          find
              .descendant(
                of: find.byType(AppPressable),
                matching: find.byType(AnimatedScale),
              )
              .first,
        )
        .scale;
    expect(scale, 0.96);

    // 柔光层是整块尺寸（不跟着内容一起缩），否则两侧会露白边
    final decorated = find
        .descendant(
          of: find.byType(AppPressable),
          matching: find.byWidgetPredicate(
            (w) =>
                w is DecoratedBox &&
                w.position == DecorationPosition.foreground,
          ),
        )
        .first;
    expect(tester.getSize(decorated).width, 300);

    await release(tester, gesture);
  });

  testWidgets('按住后手指横移，圆心跟着走（不重启动画，也不重建内容）', (tester) async {
    var builds = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 300,
              child: AppPressable(
                onTap: () {},
                builder: (context, pressed) {
                  builds++;
                  return Container(
                    height: 56,
                    color: const Color(0xFFF9FAFB),
                    alignment: Alignment.center,
                    child: const Text('一行'),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final rect = tester.getRect(find.byType(AppPressable));
    final buildsBeforePress = builds;

    final gesture = await tester.startGesture(
      Offset(rect.left + 40, rect.center.dy),
    );
    await tester.pump();
    final buildsAfterPress = builds;
    expect(
      buildsAfterPress - buildsBeforePress,
      lessThanOrEqualTo(1),
      reason: '按下只该重建一次（pressed 变了）',
    );

    // 让淡入跑到位再读圆心（柔光在 t=0 时还不存在）
    await tester.pump(const Duration(milliseconds: 250));
    final before = (gradient(tester)!.center as Alignment).x;

    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(20, 0));
      await tester.pump();
    }
    final after = (gradient(tester)!.center as Alignment).x;

    expect(after, greaterThan(before), reason: '圆心要跟着手指往右走');
    // 这条是性能契约：10 次移动不重建内容（高亮层自己走 ValueNotifier）
    expect(builds, buildsAfterPress, reason: '滑动只重绘高亮，不该重建 builder');
    expect(
      gradient(tester)!.colors.first.a,
      closeTo(AppMotion.pressTintStrong, 0.002),
      reason: '移动不该把淡入重来一遍',
    );

    await release(tester, gesture);
  });

  // ---------------------------------------------------------------------------
  // PressableCard：底色固定 + 整块柔光 + 只缩内容
  //
  // 这组用例是从原来的 `PressableScale`（缩放整个 child，会把父级底色从两侧
  // 露出来）搬过来的：入口格、快捷工具、待办行、课程卡都改成它了。
  // ---------------------------------------------------------------------------
  group('PressableCard', () {
    Widget host(Widget child, {bool reduceMotion = false}) => MaterialApp(
      theme: AppTheme.light(),
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduceMotion),
        child: Scaffold(body: Center(child: child)),
      ),
    );

    double scaleOf(WidgetTester tester) =>
        tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale;

    Widget card({bool enabled = true, VoidCallback? onTap}) => PressableCard(
      enabled: enabled,
      borderRadius: 14,
      padding: const EdgeInsets.all(12),
      onTap: onTap ?? () {},
      child: const SizedBox(width: 120, height: 60),
    );

    testWidgets('按下只缩内容、抬起回弹', (tester) async {
      await tester.pumpWidget(host(card()));

      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(PressableCard)),
      );
      await tester.pump(const Duration(milliseconds: 60));
      expect(scaleOf(tester), lessThan(1));
      // 底色那一层不跟着缩：卡片尺寸不变，所以背后不会露出白边
      expect(tester.getSize(find.byType(PressableCard)).width, greaterThan(0));

      await gesture.up();
      await tester.pumpAndSettle();
      expect(scaleOf(tester), 1);
    });

    testWidgets('点击回调仍然能触发（Listener 不抢手势）', (tester) async {
      var tapped = 0;
      await tester.pumpWidget(host(card(onTap: () => tapped++)));

      await tester.tap(find.byType(PressableCard));
      await tester.pumpAndSettle();
      expect(tapped, 1);
    });

    testWidgets('系统开了「移除动画」就不缩放', (tester) async {
      await tester.pumpWidget(host(card(), reduceMotion: true));

      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(PressableCard)),
      );
      await tester.pump(const Duration(milliseconds: 60));
      expect(scaleOf(tester), 1);
      await gesture.up();
    });

    testWidgets('enabled=false 时不响应按压', (tester) async {
      await tester.pumpWidget(host(card(enabled: false)));

      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(PressableCard)),
      );
      await tester.pump(const Duration(milliseconds: 60));
      expect(scaleOf(tester), 1);
      await gesture.up();
    });

    testWidgets('按下途中被禁用会复位，不会卡在缩小状态', (tester) async {
      await tester.pumpWidget(host(card()));
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(PressableCard)),
      );
      await tester.pump(const Duration(milliseconds: 60));
      expect(scaleOf(tester), lessThan(1));

      // 转圈、鉴权失败这类场景：抬起事件不会再进来，
      // 必须由 AppPressable.didUpdateWidget 强制复位
      await tester.pumpWidget(host(card(enabled: false)));
      await tester.pumpAndSettle();
      expect(scaleOf(tester), 1);
      expect(
        tint(tester, find.byType(PressableCard)),
        isNull,
        reason: '被禁用后柔光也要立刻清掉',
      );
      await gesture.up();
    });
  });
  group('外边距不属于卡片', () {
    Widget host(Widget child) => MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(body: Center(child: child)),
    );

    testWidgets('点卡片之间的空隙不触发 onTap（margin 在可点区之外）', (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        host(
          Column(
            children: <Widget>[
              PressableCard(
                key: const ValueKey('card'),
                margin: const EdgeInsets.only(bottom: 24),
                padding: const EdgeInsets.all(16),
                onTap: () => taps++,
                child: const Text('卡片内容'),
              ),
            ],
          ),
        ),
      );

      final card = tester.getRect(find.byKey(const ValueKey('card')));

      // 卡片下方 12px：还在 margin 里，不该算这张卡
      await tester.tapAt(Offset(card.center.dx, card.bottom + 12));
      await tester.pumpAndSettle();
      expect(taps, 0, reason: '空隙属于列表、不属于卡片');

      await tester.tapAt(card.center);
      await tester.pumpAndSettle();
      expect(taps, 1);
    });

    testWidgets('可点区 = 卡面：AppPressable 不含外边距', (tester) async {
      await tester.pumpWidget(
        host(
          PressableCard(
            key: const ValueKey('card'),
            margin: const EdgeInsets.only(bottom: 24),
            padding: const EdgeInsets.all(16),
            onTap: () {},
            child: const Text('卡片内容'),
          ),
        ),
      );

      // PressableCard 整块（含 margin）比内部的 AppPressable 高一个 margin：
      // 命中与柔光都以 AppPressable 为界，正好是卡面本身。
      final outer = tester.getRect(find.byKey(const ValueKey('card')));
      final pressable = tester.getRect(find.byType(AppPressable));
      expect(pressable.height, closeTo(outer.height - 24, 0.5));
      expect(pressable.width, closeTo(outer.width, 0.5));
    });

    testWidgets('在列表里按住并纵向拖动滚动时，按下态立刻取消', (tester) async {
      var lastPressed = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: ListView.builder(
              itemCount: 20,
              itemBuilder: (context, index) => AppPressable(
                onTap: () {},
                builder: (context, pressed) {
                  if (index == 0) lastPressed = pressed;
                  return SizedBox(
                    height: 64,
                    child: Center(child: Text('条目 $index')),
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final gesture = await tester.startGesture(
        tester.getCenter(find.text('条目 0')),
      );
      await tester.pump();
      expect(lastPressed, isTrue, reason: '按下时进入 pressed');

      await gesture.moveBy(const Offset(0, -120));
      await tester.pump();
      expect(lastPressed, isFalse, reason: '列表开始滚动后必须取消 pressed');

      await release(tester, gesture);
    });

    testWidgets('桌面端支持 Tab 聚焦与 Enter / Space 触发', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        var tapped = 0;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: Center(
                child: AppPressable(
                  onTap: () => tapped++,
                  child: const SizedBox(
                    width: 120,
                    height: 44,
                    child: Center(child: Text('可聚焦按钮')),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(tapped, 1);

        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pump();
        expect(tapped, 2);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('嵌套 AppPressable：按下内层按钮不触发外层柔光与缩放', (tester) async {
      var outerPressed = false;
      var innerPressed = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Center(
              child: AppPressable(
                key: const ValueKey('outer'),
                onTap: () {},
                builder: (context, pressed) {
                  outerPressed = pressed;
                  return SizedBox(
                    width: 240,
                    height: 80,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: AppPressable(
                        key: const ValueKey('inner'),
                        onTap: () {},
                        builder: (context, inner) {
                          innerPressed = inner;
                          return const SizedBox(
                            width: 44,
                            height: 44,
                            child: Center(child: Text('收藏')),
                          );
                        },
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('inner'))),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(innerPressed, isTrue);
      expect(outerPressed, isFalse, reason: '内层按钮认领后外层卡片不该进入 pressed');

      await release(tester, gesture);
    });

    testWidgets('AppPressable.isolateParent：按下子按钮不触发外层 AppPressable', (
      tester,
    ) async {
      var outerPressed = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Center(
              child: AppPressable(
                onTap: () {},
                builder: (context, pressed) {
                  outerPressed = pressed;
                  return SizedBox(
                    width: 240,
                    height: 80,
                    child: Center(
                      child: AppPressable.isolateParent(
                        child: ElevatedButton(
                          onPressed: () {},
                          child: const Text('子操作'),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final gesture = await tester.startGesture(
        tester.getCenter(find.text('子操作')),
      );
      await tester.pump();
      expect(outerPressed, isFalse);
      await release(tester, gesture);
    });

    testWidgets('多指触控：第二指抬起不影响第一指保持 pressed', (tester) async {
      var pressedState = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Center(
              child: AppPressable(
                onTap: () {},
                builder: (context, pressed) {
                  pressedState = pressed;
                  return const SizedBox(width: 200, height: 60);
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final rect = tester.getRect(find.byType(AppPressable));
      final g1 = await tester.startGesture(
        Offset(rect.left + 40, rect.center.dy),
      );
      await tester.pump();
      expect(pressedState, isTrue);

      final g2 = await tester.startGesture(
        Offset(rect.right - 40, rect.center.dy),
      );
      await tester.pump();
      await g2.up();
      await tester.pump();
      expect(pressedState, isTrue, reason: '第二指抬起不该提前清掉第一指的按压态');

      await g1.up();
      await tester.pumpAndSettle();
      expect(pressedState, isFalse);
    });

    testWidgets('手指拖出控件边界外时自动取消 pressed 并淡出柔光', (tester) async {
      var pressedState = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Center(
              child: AppPressable(
                onTap: () {},
                builder: (context, pressed) {
                  pressedState = pressed;
                  return const SizedBox(width: 120, height: 48);
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(AppPressable)),
      );
      await tester.pump();
      expect(pressedState, isTrue);

      await gesture.moveBy(const Offset(0, 100));
      await tester.pumpAndSettle();
      expect(pressedState, isFalse, reason: '拖出控件外扩容差后应取消 pressed');
      expect(tint(tester), isNull);

      await gesture.up();
    });

    testWidgets('禁用态保留 Tooltip 与 Semantics，桌面 highlight: false 保留焦点环', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(
            body: Center(
              child: AppPressable(
                enabled: false,
                tooltip: '不可预约时段',
                child: SizedBox(width: 120, height: 44, child: Text('已约')),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byTooltip('不可预约时段'), findsOneWidget);
      final sem = tester.getSemantics(find.byType(AppPressable));
      expect(sem.flagsCollection.isButton, isTrue);
      expect(sem.flagsCollection.isEnabled, isNot(Tristate.isTrue));

      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: Center(
                child: AppPressable(
                  highlight: false,
                  onTap: () {},
                  child: const SizedBox(
                    width: 120,
                    height: 44,
                    child: Text('无高亮按钮'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        final box = tint(tester);
        expect(box, isNotNull, reason: 'highlight: false 时桌面键盘焦点框仍应绘制');
        expect(box!.border, isNotNull);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('桌面端 focusable 从 true 变为 false 时立即清除焦点边框', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        Widget buildHost({required bool focusable}) => MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Center(
              child: AppPressable(
                focusable: focusable,
                onTap: () {},
                child: const SizedBox(
                  width: 120,
                  height: 44,
                  child: Text('焦点按钮'),
                ),
              ),
            ),
          ),
        );

        await tester.pumpWidget(buildHost(focusable: true));
        await tester.pumpAndSettle();

        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(tint(tester)?.border, isNotNull);

        await tester.pumpWidget(buildHost(focusable: false));
        await tester.pump();
        expect(tint(tester)?.border, isNull);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('抬手淡出途中被禁用时立即清零柔光，不残留半透明前景', (tester) async {
      Widget buildHost({required bool enabled}) => MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Center(
            child: AppPressable(
              enabled: enabled,
              onTap: () {},
              child: const SizedBox(
                width: 120,
                height: 48,
                child: Text('按压按钮'),
              ),
            ),
          ),
        ),
      );

      await tester.pumpWidget(buildHost(enabled: true));
      await tester.pumpAndSettle();

      final gesture = await pressAt(tester, 60);
      expect(tint(tester), isNotNull);

      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(tint(tester), isNotNull, reason: '淡出途中柔光尚未完全消失');

      await tester.pumpWidget(buildHost(enabled: false));
      await tester.pump();
      expect(tint(tester), isNull, reason: '禁用后淡出动画应立即清零');
    });

    testWidgets('按住边缘外重复相同归一化位置移动时，不重复触发高亮层重建', (tester) async {
      await pumpRow(tester);
      var paintBuilds = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 200,
                child: AppPressable(
                  onTap: () {},
                  child: Builder(
                    builder: (_) {
                      paintBuilds++;
                      return const SizedBox(height: 50, child: Text('测试'));
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final rect = tester.getRect(find.byType(AppPressable));
      // 在左边缘内侧（dx=0），再在 slop 内往左微移（localPosition.dx < 0，clamp 后仍为 0）
      final gesture = await tester.startGesture(
        Offset(rect.left + 1, rect.center.dy),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      final before = paintBuilds;

      await gesture.moveTo(Offset(rect.left - 2, rect.center.dy));
      await tester.pump();
      await gesture.moveTo(Offset(rect.left - 4, rect.center.dy));
      await tester.pump();
      expect(paintBuilds, before);

      await release(tester, gesture);
    });

    testWidgets('桌面端同样具备跟手径向柔光与内容内收按压反馈', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        await pumpRow(tester, scaleContent: true);
        final gesture = await pressAt(tester, 150);

        final g = gradient(tester);
        expect(g, isNotNull, reason: '桌面端按下也应呈现跟手径向柔光');
        expect(g!.colors.first.a, closeTo(AppMotion.pressTintStrong, 0.002));

        final scale = tester
            .widget<AnimatedScale>(
              find
                  .descendant(
                    of: find.byType(AppPressable),
                    matching: find.byType(AnimatedScale),
                  )
                  .first,
            )
            .scale;
        expect(scale, 0.96, reason: '桌面端按下也应同步内容内收');

        await release(tester, gesture);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });
}
