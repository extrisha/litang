import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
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
}
