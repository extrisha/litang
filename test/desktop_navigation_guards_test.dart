import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/gestures.dart' show kBackMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/data/notice_source.dart';
import 'package:project_usst/main.dart';
import 'package:project_usst/pages/home_page.dart';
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
}
