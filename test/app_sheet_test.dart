import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/app_tokens.dart';
import 'package:project_usst/widgets/app_overlays.dart';

Widget host(void Function(BuildContext) onTap) => MaterialApp(
  theme: AppTheme.light(),
  home: Scaffold(
    body: Builder(
      builder: (context) => Center(
        child: ElevatedButton(
          onPressed: () => onTap(context),
          child: const Text('open'),
        ),
      ),
    ),
  ),
);

void _useCompactViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('默认白底、顶部圆角 20，并自带手柄', (tester) async {
    _useCompactViewport(tester);
    await tester.pumpWidget(
      host((context) {
        showAppSheet<void>(
          context: context,
          builder: (_) =>
              const SizedBox(height: 120, child: Center(child: Text('内容'))),
        );
      }),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    final sheet = tester.widget<BottomSheet>(find.byType(BottomSheet));
    final shape = sheet.shape! as RoundedRectangleBorder;
    expect(
      shape.borderRadius,
      const BorderRadius.vertical(top: Radius.circular(AppRadius.xxl)),
    );
    expect(find.byType(AppSheetGrabber), findsOneWidget);
    expect(find.text('内容'), findsOneWidget);
  });

  testWidgets('showGrabber: false 时不自带手柄（DraggableScrollableSheet 场景）', (
    tester,
  ) async {
    _useCompactViewport(tester);
    await tester.pumpWidget(
      host((context) {
        showAppSheet<void>(
          context: context,
          showGrabber: false,
          builder: (_) =>
              const SizedBox(height: 120, child: Center(child: Text('内容'))),
        );
      }),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byType(AppSheetGrabber), findsNothing);
  });

  testWidgets('手柄是 36×5 的小横条', (tester) async {
    _useCompactViewport(tester);
    await tester.pumpWidget(
      host((context) {
        showAppSheet<void>(
          context: context,
          builder: (_) => const SizedBox(height: 120),
        );
      }),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    final box = find.descendant(
      of: find.byType(AppSheetGrabber),
      matching: find.byType(Container),
    );
    final size = tester.getSize(box.first);
    expect(size.width, 36);
    expect(size.height, 5);
  });
}
