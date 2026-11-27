import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/widgets/app_spinner.dart';
import 'package:project_usst/widgets/blocking_progress.dart';

/// 阻塞遮罩的关闭契约。
///
/// 这里锁死两件事：
///   1. 任务**瞬间**完成时也要关掉遮罩（路由还没 build 就不能靠 dialog context）；
///   2. 关的是遮罩自己，不能把栈顶别的页面弹掉。
///
/// 不能用 `pumpAndSettle`：`AppSpinner` 是无限旋转，永远 settle 不了。
void main() {
  Future<BuildContext> host(WidgetTester tester, {VoidCallback? onTap}) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (ctx) {
            context = ctx;
            return Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: onTap,
                  child: const Text('behind'),
                ),
              ),
            );
          },
        ),
      ),
    );
    return context;
  }

  Future<void> pumpFrames(WidgetTester tester, {int frames = 8}) async {
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('瞬时完成的任务不会留下不可取消的遮罩', (tester) async {
    var tapped = 0;
    final context = await host(tester, onTap: () => tapped++);

    final running = runWithBlockingProgress<void>(context, '处理中…', () async {});
    await pumpFrames(tester);
    await running;
    await pumpFrames(tester, frames: 4);

    expect(find.text('处理中…'), findsNothing, reason: '遮罩没被关掉');

    await tester.tap(find.text('behind'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(tapped, 1, reason: '背后的页面被残留的遮罩挡住了');
  });

  testWidgets('任务进行中显示遮罩，完成后消失', (tester) async {
    final context = await host(tester);
    final gate = Completer<void>();

    final running = runWithBlockingProgress<void>(
      context,
      '正在登录…',
      () => gate.future,
    );
    await pumpFrames(tester, frames: 4);
    expect(find.text('正在登录…'), findsOneWidget);
    expect(find.byType(AppSpinner), findsWidgets);

    gate.complete();
    await running;
    // 淡出约 300ms：多推几帧等路由真正离场
    await pumpFrames(tester);
    expect(find.text('正在登录…'), findsNothing);
  });

  testWidgets('任务抛异常：遮罩照样关掉，异常照常往上抛', (tester) async {
    final context = await host(tester);

    Object? caught;
    final running =
        runWithBlockingProgress<void>(
          context,
          '处理中…',
          () async => throw StateError('boom'),
        ).catchError((Object e) {
          caught = e;
        });
    await pumpFrames(tester);
    await running;
    await pumpFrames(tester, frames: 4);

    expect(caught, isA<StateError>());
    expect(find.text('处理中…'), findsNothing);
  });

  testWidgets('并发调用不会叠出两个遮罩', (tester) async {
    final context = await host(tester);
    final gate = Completer<int>();

    final a = runWithBlockingProgress<int>(context, '处理中…', () => gate.future);
    final b = runWithBlockingProgress<int>(context, '处理中…', () => gate.future);
    await pumpFrames(tester, frames: 4);
    expect(find.text('处理中…'), findsOneWidget);

    gate.complete(1);
    expect(await a, 1);
    expect(await b, 1);
    await pumpFrames(tester);
    expect(find.text('处理中…'), findsNothing);
  });

  testWidgets('遮罩不在栈顶时只摘掉自己，不弹别人的页面', (tester) async {
    final context = await host(tester);
    final gate = Completer<void>();

    final running = runWithBlockingProgress<void>(
      context,
      '处理中…',
      () => gate.future,
    );
    await pumpFrames(tester, frames: 4);

    // 任务期间用户又开了别的页面：遮罩不再是栈顶
    final navigator = Navigator.of(context);
    navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Center(child: Text('详情页'))),
      ),
    );
    await pumpFrames(tester, frames: 4);
    expect(find.text('详情页'), findsOneWidget);

    gate.complete();
    await running;
    await pumpFrames(tester, frames: 4);

    // 详情页必须还在（旧实现会把它 pop 掉）
    expect(find.text('详情页'), findsOneWidget);
    expect(find.text('处理中…'), findsNothing);
  });

  testWidgets('桌面端 maybePop（Esc）不会关闭不可取消的阻塞遮罩', (tester) async {
    final context = await host(tester);
    final gate = Completer<void>();

    final running = runWithBlockingProgress<void>(
      context,
      '处理中…',
      () => gate.future,
    );
    await pumpFrames(tester, frames: 4);
    expect(find.text('处理中…'), findsOneWidget);

    final popped = await Navigator.of(context, rootNavigator: true).maybePop();
    await pumpFrames(tester, frames: 2);
    expect(popped, isTrue);
    expect(find.text('处理中…'), findsOneWidget);

    gate.complete();
    await running;
    await pumpFrames(tester);
    expect(find.text('处理中…'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('360dp 窄屏 + 2x 大字号 + 长提示文案不溢出', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    late BuildContext rootCtx;
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
          child: Builder(
            builder: (ctx) {
              rootCtx = ctx;
              return const Scaffold(body: SizedBox.shrink());
            },
          ),
        ),
      ),
    );
    final gate = Completer<void>();
    final running = runWithBlockingProgress<void>(
      rootCtx,
      '正在同步免密凭据并打开校园空间预约网页端，请稍候…',
      () => gate.future,
    );
    await pumpFrames(tester, frames: 4);
    expect(tester.takeException(), isNull);

    gate.complete();
    await running;
    await pumpFrames(tester, frames: 4);
    expect(tester.takeException(), isNull);
  });

  testWidgets('showAppDialogRoute 同步抛错后全局锁会复位，不永久卡死', (tester) async {
    late BuildContext orphanCtx;
    await tester.pumpWidget(
      Builder(
        builder: (ctx) {
          orphanCtx = ctx;
          return const SizedBox.shrink();
        },
      ),
    );

    await expectLater(
      runWithBlockingProgress<void>(orphanCtx, '无导航器…', () async {}),
      throwsA(isA<FlutterError>()),
    );

    final validCtx = await host(tester);
    final gate = Completer<void>();
    final running = runWithBlockingProgress<void>(
      validCtx,
      '恢复正常…',
      () => gate.future,
    );
    await pumpFrames(tester, frames: 4);
    expect(find.text('恢复正常…'), findsOneWidget);

    gate.complete();
    await running;
    await pumpFrames(tester);
    expect(find.text('恢复正常…'), findsNothing);
  });
}
