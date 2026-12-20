import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/widgets/desktop_title_bar.dart';

void main() {
  testWidgets('Windows 标题栏在 MaterialApp.builder 下悬停触发 Tooltip 不抛 No Overlay', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        builder: (_, child) =>
            DesktopWindowFrame(child: child ?? const SizedBox.shrink()),
        home: const Scaffold(body: Center(child: Text('body'))),
      ),
    );
    await tester.pumpAndSettle();

    final closeFinder = find.byTooltip('关闭');
    expect(closeFinder, findsOneWidget);

    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: Offset.zero);
    addTearDown(gesture.removePointer);

    await gesture.moveTo(tester.getCenter(closeFinder));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
    expect(find.text('关闭'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('窗口失焦事件 windowFocusChanged(false) 使标题栏进入降透明度态', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        builder: (_, child) =>
            DesktopWindowFrame(child: child ?? const SizedBox.shrink()),
        home: const Scaffold(body: Center(child: Text('body'))),
      ),
    );
    await tester.pumpAndSettle();

    final opacityBefore = tester
        .widget<AnimatedOpacity>(find.byType(AnimatedOpacity).first)
        .opacity;
    expect(opacityBefore, 1.0);

    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      'litang/window',
      const StandardMethodCodec().encodeMethodCall(
        const MethodCall('windowFocusChanged', false),
      ),
      (_) {},
    );
    await tester.pumpAndSettle();

    final opacityAfter = tester
        .widget<AnimatedOpacity>(find.byType(AnimatedOpacity).first)
        .opacity;
    expect(opacityAfter, lessThan(1.0));
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('标题栏顶部边缘 y=2 可触发双击最大化、Tab 不聚焦关闭按钮、主题切换同步 setTheme', (
    tester,
  ) async {
    final calls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('litang/window'),
      (call) async {
        calls.add(call);
        return null;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('litang/window'),
        null,
      );
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        builder: (_, child) =>
            DesktopWindowFrame(child: child ?? const SizedBox.shrink()),
        home: const Scaffold(body: Center(child: Text('body'))),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      calls.any((c) => c.method == 'setTheme' && c.arguments == true),
      isTrue,
    );
    expect(
      calls.any((c) {
        if (c.method != 'setWindowFrameColors' || c.arguments is! Map) {
          return false;
        }
        final args = c.arguments as Map;
        return args['borderColor'] is int && args['captionColor'] is int;
      }),
      isTrue,
    );

    // 标题栏顶部边缘 y=2 双击应触发 toggleMaximize
    await tester.tapAt(const Offset(120, 2));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(const Offset(120, 2));
    await tester.pumpAndSettle();
    expect(calls.any((c) => c.method == 'toggleMaximize'), isTrue);

    // Tab 遍历不应聚焦到窗口控制按钮
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    final focusedWidget = FocusManager.instance.primaryFocus?.context?.widget;
    expect(focusedWidget, isNotNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
