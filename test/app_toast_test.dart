import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_palette.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/widgets/app_motion.dart';
import 'package:project_usst/widgets/app_toast.dart';

Widget host() => MaterialApp(
  theme: AppTheme.light(),
  home: Scaffold(
    body: Builder(
      builder: (context) => Center(
        child: ElevatedButton(
          onPressed: () => AppToast.show(context, '课表同步完成'),
          child: const Text('toast'),
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('弹出深色浮起胶囊，内容居中', (tester) async {
    await tester.pumpWidget(host());
    await tester.tap(find.text('toast'));
    await tester.pump();

    expect(find.text('课表同步完成'), findsOneWidget);
    final snack = tester.widget<SnackBar>(find.byType(SnackBar));
    expect(snack.behavior, SnackBarBehavior.floating);
    // 兜底色就是主题里的 hud，不再另存一个色值
    expect(snack.backgroundColor, AppPalette.light.hud);
    expect(snack.elevation, 0);
    expect(
      (snack.shape! as RoundedRectangleBorder).borderRadius,
      BorderRadius.circular(12),
    );
    // 停留时长来自 AppMotion（唯一真值处），这里锁的是契约不是具体帧
    expect(snack.duration, AppMotion.toast);
    await tester.pumpAndSettle();
  });

  testWidgets('空消息不弹', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => AppToast.show(context, '   '),
              child: const Text('toast'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('toast'));
    await tester.pump();
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('短时间内同一句不重复弹（防连点刷屏）', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () {
                AppToast.show(context, '签到成功');
                AppToast.show(context, '签到成功');
              },
              child: const Text('toast'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('toast'));
    await tester.pump();
    expect(find.text('签到成功'), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('showWith 可以直接用 messenger（await 之后没有 context 时）', (tester) async {
    late ScaffoldMessengerState messenger;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Builder(
            builder: (context) {
              messenger = ScaffoldMessenger.of(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    AppToast.showWith(messenger, '已复制');
    await tester.pump();
    expect(find.text('已复制'), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('桌面端 / 宽屏下 Toast 居中限宽 360px，不拉成横跨整屏的黑条', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(host());
    await tester.tap(find.text('toast'));
    await tester.pump();

    final snack = tester.widget<SnackBar>(find.byType(SnackBar));
    expect(snack.width, 360);
    expect(snack.margin, isNull);
    await tester.pumpAndSettle();
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('已卸载的 ScaffoldMessengerState 调 showWith 不抛错且不污染去重窗口', (
    tester,
  ) async {
    late ScaffoldMessengerState staleMessenger;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Builder(
            builder: (context) {
              staleMessenger = ScaffoldMessenger.of(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );

    await tester.pumpWidget(const SizedBox.shrink());
    expect(staleMessenger.mounted, isFalse);

    AppToast.showWith(staleMessenger, '已卸载的提示');
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () => AppToast.show(context, '已卸载的提示'),
                child: const Text('toast'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('toast'));
    await tester.pump();
    expect(find.text('已卸载的提示'), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('Windows 超窄窗口（320×600）下 Toast 不强行设 360px 宽', (tester) async {
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(host());
    await tester.tap(find.text('toast'));
    await tester.pump();

    final snack = tester.widget<SnackBar>(find.byType(SnackBar));
    expect(snack.width, isNull);
    expect(snack.margin, isNotNull);
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle();
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
