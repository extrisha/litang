import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_palette.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/app_tokens.dart';
import 'package:project_usst/widgets/app_surfaces.dart';

Widget _host(Widget child, {double textScale = 1, ThemeData? theme}) {
  return MaterialApp(
    theme: theme ?? AppTheme.light(),
    home: MediaQuery(
      data: MediaQueryData(
        size: const Size(390, 844),
        textScaler: TextScaler.linear(textScale),
      ),
      child: Scaffold(body: Center(child: child)),
    ),
  );
}

void main() {
  testWidgets('默认是 36 见方、圆角 sm、图标取边长一半', (tester) async {
    await tester.pumpWidget(_host(const AppIconBadge(icon: Icons.place)));

    final box = tester.getSize(find.byType(AppIconBadge));
    expect(box, const Size(36, 36));

    final icon = tester.widget<Icon>(find.byType(Icon));
    expect(icon.size, 18);

    final decoration =
        tester
                .widget<Container>(
                  find.descendant(
                    of: find.byType(AppIconBadge),
                    matching: find.byType(Container),
                  ),
                )
                .decoration
            as BoxDecoration;
    expect(decoration.borderRadius, BorderRadius.circular(AppRadius.sm));
  });

  testWidgets('六档语气各自取 palette 的「底 + 前景」对', (tester) async {
    const p = AppPalette.light;
    final expected = <AppIconTone, (Color, Color)>{
      AppIconTone.brand: (p.redTint, p.usstRedText),
      AppIconTone.info: (p.infoBg, p.info),
      AppIconTone.success: (p.successFaint, p.successText),
      AppIconTone.warning: (p.warningFaint, p.warningText),
      AppIconTone.danger: (p.dangerBg, p.danger),
      AppIconTone.neutral: (p.surfaceMuted, p.textSecondary),
    };

    for (final tone in AppIconTone.values) {
      await tester.pumpWidget(
        _host(AppIconBadge(icon: Icons.place, tone: tone)),
      );
      final decoration =
          tester
                  .widget<Container>(
                    find.descendant(
                      of: find.byType(AppIconBadge),
                      matching: find.byType(Container),
                    ),
                  )
                  .decoration
              as BoxDecoration;
      final icon = tester.widget<Icon>(find.byType(Icon));
      expect(decoration.color, expected[tone]!.$1, reason: '$tone 的底色');
      expect(icon.color, expected[tone]!.$2, reason: '$tone 的前景色');
    }
  });

  testWidgets('文字档在 2x 字号下等比缩小，不撑破方块', (tester) async {
    await tester.pumpWidget(
      _host(
        const AppIconBadge(label: 'PDF', tone: AppIconTone.info),
        textScale: 2,
      ),
    );

    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(AppIconBadge)), const Size(36, 36));
    // 文字被 FittedBox 收进方块：文字自身的布局尺寸仍按 2x 算，但外面套了缩放
    expect(
      find.descendant(
        of: find.byType(AppIconBadge),
        matching: find.byType(FittedBox),
      ),
      findsOneWidget,
    );
  });

  testWidgets('深色主题下取深色 palette', (tester) async {
    await tester.pumpWidget(
      _host(const AppIconBadge(icon: Icons.place), theme: AppTheme.dark()),
    );

    final icon = tester.widget<Icon>(find.byType(Icon));
    expect(icon.color, AppPalette.dark.usstRedText);
  });
}
