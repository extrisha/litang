import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/gestures.dart' show kBackMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/data/notice_source.dart';
import 'package:project_usst/main.dart';
import 'package:project_usst/pages/home_page.dart';
import 'package:project_usst/pages/simple_web_page.dart';
import 'package:project_usst/pages/today_page.dart';
import 'package:project_usst/widgets/app_overlays.dart';
import 'package:project_usst/widgets/app_refresh.dart';
import 'package:project_usst/widgets/app_routes.dart';
import 'package:project_usst/widgets/desktop_title_bar.dart';

void main() {
  testWidgets('根弹窗开启时按 F5 不触发底层嵌套路由的 AppRefreshView 刷新', (tester) async {
    var refreshes = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        navigatorKey: appNavigatorKey,
        home: Scaffold(
          body: Navigator(
            onGenerateRoute: (_) => appRoute<void>(
              (_) => AppRefreshView(
                onRefresh: () async => refreshes++,
                child: ListView(
                  children: const <Widget>[
                    SizedBox(height: 100, child: Text('body')),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 未弹窗时 F5 触发刷新
    await tester.sendKeyEvent(LogicalKeyboardKey.f5);
    await tester.pumpAndSettle();
    expect(refreshes, 1);

    // 弹出根弹窗后 F5 不应穿透到底层刷新
    final rootCtx = appNavigatorKey.currentContext!;
    showAppDialog<void>(
      context: rootCtx,
      builder: (_) => const Material(child: Text('根弹窗')),
    );
    await tester.pumpAndSettle();
    expect(find.text('根弹窗'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.f5);
    await tester.pumpAndSettle();
    expect(refreshes, 1);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('DesktopWindowFrame 鼠标侧键可关闭根弹窗', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    DesktopWindowFrame.onBackPressed = () {
      final nav = appNavigatorKey.currentState;
      if (nav != null && nav.canPop()) {
        nav.maybePop();
        return true;
      }
      return false;
    };
    addTearDown(() => DesktopWindowFrame.onBackPressed = null);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        navigatorKey: appNavigatorKey,
        builder: (_, child) =>
            DesktopWindowFrame(child: child ?? const SizedBox.shrink()),
        home: const Scaffold(body: Center(child: Text('home'))),
      ),
    );
    await tester.pumpAndSettle();

    showAppDialog<void>(
      context: appNavigatorKey.currentContext!,
      builder: (_) => const Center(child: Material(child: Text('侧键测试弹窗'))),
    );
    await tester.pumpAndSettle();
    expect(find.text('侧键测试弹窗'), findsOneWidget);

    final gesture = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
      buttons: kBackMouseButton,
    );
    await gesture.addPointer(location: const Offset(400, 400));
    await gesture.down(const Offset(400, 400));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(find.text('侧键测试弹窗'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('HomePage 按 Ctrl+F 聚焦搜索框', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: HomePage(source: const DemoNoticeSource()),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
      isFalse,
    );

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();

    expect(
      tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
      isTrue,
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('根弹窗开启或带额外修饰键时，SimpleWebPage 不劫持 F5 / Ctrl+R', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        navigatorKey: appNavigatorKey,
        home: Scaffold(
          body: Navigator(
            onGenerateRoute: (_) => appRoute<void>(
              (_) => const SimpleWebPage(
                title: '测试网页',
                url: 'https://www.usst.edu.cn/',
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    // 顶层无弹窗时，F5 与 Ctrl+R 被 SimpleWebPage 消费
    expect(await tester.sendKeyEvent(LogicalKeyboardKey.f5), isTrue);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    try {
      expect(await tester.sendKeyDownEvent(LogicalKeyboardKey.keyR), isTrue);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyR);
    } finally {
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    }

    // Shift+F5 带额外修饰键，不应被消费
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    try {
      expect(await tester.sendKeyDownEvent(LogicalKeyboardKey.f5), isFalse);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.f5);
    } finally {
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    }

    showAppDialog<void>(
      context: appNavigatorKey.currentContext!,
      builder: (_) => const Material(child: Text('网页根弹窗')),
    );
    await tester.pumpAndSettle();

    // 根弹窗开启后，F5 不应被底层 SimpleWebPage 消费
    expect(await tester.sendKeyEvent(LogicalKeyboardKey.f5), isFalse);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('RootScaffold 下 Ctrl+Shift+Esc / Alt+Esc 不误关闭弹窗，裸 Esc 正常关闭', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        navigatorKey: appNavigatorKey,
        home: const RootScaffold(),
      ),
    );
    await tester.pumpAndSettle();

    showAppDialog<void>(
      context: appNavigatorKey.currentContext!,
      builder: (_) => const Material(child: Text('Esc测试弹窗')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Esc测试弹窗'), findsOneWidget);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    try {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
    } finally {
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    }
    await tester.pumpAndSettle();
    expect(find.text('Esc测试弹窗'), findsOneWidget);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    try {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
    } finally {
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    }
    await tester.pumpAndSettle();
    expect(find.text('Esc测试弹窗'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Esc测试弹窗'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 21));
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('TodayPage 下 Shift+ArrowRight 不误翻周', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(body: TodayPage()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    try {
      expect(
        await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight),
        isFalse,
      );
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
    } finally {
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    }
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
