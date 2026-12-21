import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_palette.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/widgets/app_data_image.dart';

void main() {
  const png1x1 =
      'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';

  testWidgets('AppDataImage 渲染合法 Data URI 并支持 background 与点击回调', (
    tester,
  ) async {
    var tapped = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          body: Center(
            child: AppDataImage(
              dataUri: png1x1,
              size: 160,
              background: AppDataImageBackground.light,
              semanticLabel: '测试二维码',
              onTap: () => tapped = true,
            ),
          ),
        ),
      ),
    );

    expect(find.byType(Image), findsOneWidget);
    final coloredBox = tester.widget<ColoredBox>(
      find.descendant(
        of: find.byType(AppDataImage),
        matching: find.byType(ColoredBox),
      ),
    );
    expect(coloredBox.color, Colors.white);
    expect(find.bySemanticsLabel('测试二维码'), findsOneWidget);

    await tester.tap(find.byType(AppDataImage));
    await tester.pump();
    expect(tapped, isTrue);
  });

  testWidgets('AppDataImage 三态背景在深浅主题下渲染正确底色', (tester) async {
    Future<Color> bgColorFor({
      required ThemeData theme,
      required AppDataImageBackground bg,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: Center(
              child: AppDataImage(dataUri: png1x1, size: 80, background: bg),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final box = tester.widget<ColoredBox>(
        find.descendant(
          of: find.byType(AppDataImage),
          matching: find.byType(ColoredBox),
        ),
      );
      return box.color;
    }

    final lightTheme = AppTheme.light();
    final darkTheme = AppTheme.dark();

    expect(
      await bgColorFor(theme: darkTheme, bg: AppDataImageBackground.light),
      Colors.white,
    );
    expect(
      await bgColorFor(theme: lightTheme, bg: AppDataImageBackground.dark),
      AppPalette.light.hud,
    );
    expect(
      await bgColorFor(theme: lightTheme, bg: AppDataImageBackground.auto),
      AppPalette.light.surfaceSubtle,
    );
    expect(
      await bgColorFor(theme: darkTheme, bg: AppDataImageBackground.auto),
      AppPalette.dark.surfaceSubtle,
    );
  });

  testWidgets('AppDataImage 对非法、非 base64 或超长 Data URI 回退显示错误提示', (
    tester,
  ) async {
    final huge = 'data:image/png;base64,${'A' * (384 * 1024 + 1)}';
    for (final bad in <String>[
      '',
      'https://example.com/a.png',
      'data:image/png,rawtext',
      'data:image/png;base64,!!!not_base64!!!',
      huge,
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: AppDataImage(dataUri: bad, errorText: '图片无效'),
          ),
        ),
      );
      expect(find.byType(Image), findsNothing, reason: '非法输入不应构造 Image');
      expect(find.text('图片无效'), findsOneWidget);
    }
  });
}
