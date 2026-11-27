import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_palette.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/app_tokens.dart';

Widget _host(Widget child) {
  return MaterialApp(
    theme: AppTheme.light(),
    home: Scaffold(body: Center(child: child)),
  );
}

void main() {
  // -------------------------------------------------------------------------
  // 选项 chip 的皮肤统一在主题里，调用点不再各写一套
  // （迁移前 5 处 ChoiceChip 各自 inline 重写 selectedColor / shape / padding，
  // 圆角与选中色各不相同，M3 的选中动画也因此各走各的）。
  // -------------------------------------------------------------------------
  test('chip 皮肤来自主题，不是页面里的 inline 参数', () {
    final chip = AppTheme.light().chipTheme;
    expect(chip.selectedColor, AppColors.usstRed);
    expect(chip.backgroundColor, AppColors.surfaceMuted);
    expect(chip.showCheckmark, isFalse);
    expect(
      chip.shape,
      isA<RoundedRectangleBorder>().having(
        (s) => s.borderRadius,
        'borderRadius',
        BorderRadius.circular(AppRadius.md),
      ),
    );
    expect(
      AppTheme.light().floatingActionButtonTheme.shape,
      isA<CircleBorder>(),
    );
  });

  testWidgets('选中的 ChoiceChip 自动用白字，未选中用主文字色', (tester) async {
    Future<Color?> labelColor({required bool selected}) async {
      await tester.pumpWidget(
        _host(
          ChoiceChip(
            label: const Text('第 3 周'),
            selected: selected,
            onSelected: (_) {},
          ),
        ),
      );
      final rich = tester.widgetList<RichText>(
        find.descendant(
          of: find.byType(ChoiceChip),
          matching: find.byType(RichText),
        ),
      );
      return rich.first.text.style?.color;
    }

    expect(await labelColor(selected: true), Colors.white);
    expect(await labelColor(selected: false), AppColors.textPrimary);
  });

  test('裸 Divider 也走统一的 0.6px 细线', () {
    final divider = AppTheme.light().dividerTheme;
    expect(divider.color, AppColors.divider);
    expect(divider.thickness, lessThan(1));
  });

  // -------------------------------------------------------------------------
  // 框架组件族：这些组件的默认皮肤来自 ThemeData，不写就会回到 M3 的 16/12
  // 字号与 colorScheme 派生色，和全站自绘组件不是一张脸。
  // -------------------------------------------------------------------------
  group('框架组件族也走同一套 token', () {
    test('ListTile 标题 14 / 副标题 11，比 M3 默认小一码', () {
      final tile = AppTheme.light().listTileTheme;
      expect(tile.titleTextStyle?.fontSize, AppType.body);
      expect(tile.subtitleTextStyle?.fontSize, AppType.caption1);
      expect(tile.subtitleTextStyle?.color, AppColors.textSecondary);
    });

    test('TabBar 的选中标签与指示器都走色板', () {
      final tab = AppTheme.light().tabBarTheme;
      // 标签是文字 → usstRedText；指示条是实心色块 → usstRed
      expect(tab.labelColor, AppPalette.light.usstRedText);
      expect(tab.indicatorColor, AppColors.usstRed);
      expect(tab.dividerColor, Colors.transparent);
    });

    test('光标与选中底色来自主色', () {
      final selection = AppTheme.light().textSelectionTheme;
      expect(selection.cursorColor, AppColors.usstRed);
      expect(selection.selectionColor, isNotNull);
    });

    test('输入框不设边框，免得盖掉各页自带的 InputDecoration', () {
      final input = AppTheme.light().inputDecorationTheme;
      expect(input.border, InputBorder.none);
      expect(input.hintStyle?.color, AppColors.textMuted);
    });

    test('Dialog / BottomSheet 无阴影，圆角走 token', () {
      final theme = AppTheme.light();
      expect(theme.dialogTheme.elevation, 0);
      expect(theme.bottomSheetTheme.elevation, 0);
      expect(
        (theme.bottomSheetTheme.shape! as RoundedRectangleBorder).borderRadius,
        const BorderRadius.vertical(top: Radius.circular(AppRadius.xxl)),
      );
    });

    test('日期选择器头部是主色，不是 M3 派生的浅色', () {
      final picker = AppTheme.light().datePickerTheme;
      expect(picker.headerBackgroundColor, AppColors.usstRed);
      expect(picker.headerForegroundColor, Colors.white);
    });

    test('TextButton 浅色与深色前景色均使用 usstRedText 且字号走 callout', () {
      for (final (theme, expectedColor) in <(ThemeData, Color)>[
        (AppTheme.light(), AppPalette.light.usstRedText),
        (AppTheme.dark(), AppPalette.dark.usstRedText),
      ]) {
        final style = theme.textButtonTheme.style!;
        expect(style.foregroundColor?.resolve(<WidgetState>{}), expectedColor);
        expect(
          style.textStyle?.resolve(<WidgetState>{})?.fontSize,
          AppType.callout,
        );
      }
    });

    test('OutlinedButton 浅色与深色前景色均使用 usstRedText', () {
      for (final (theme, expectedColor) in <(ThemeData, Color)>[
        (AppTheme.light(), AppPalette.light.usstRedText),
        (AppTheme.dark(), AppPalette.dark.usstRedText),
      ]) {
        final style = theme.outlinedButtonTheme.style!;
        expect(style.foregroundColor?.resolve(<WidgetState>{}), expectedColor);
      }
    });

    test('深色下 Switch 与 Slider 圆点与深色卡片底色对比度 ≥ 4.5:1', () {
      double contrast(Color a, Color b) {
        final la = a.computeLuminance();
        final lb = b.computeLuminance();
        final hi = la > lb ? la : lb;
        final lo = la > lb ? lb : la;
        return (hi + 0.05) / (lo + 0.05);
      }

      final dark = AppTheme.dark();
      final switchThumb = dark.switchTheme.thumbColor!.resolve(
        <WidgetState>{},
      )!;
      final sliderThumb = dark.sliderTheme.thumbColor!;
      expect(
        contrast(switchThumb, AppPalette.dark.card),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        contrast(sliderThumb, AppPalette.dark.card),
        greaterThanOrEqualTo(4.5),
      );
    });

    testWidgets('非 Windows 平台不将微软雅黑排在 fontFamilyFallback 首位', (tester) async {
      final theme = AppTheme.light();
      final fallback = theme.appBarTheme.titleTextStyle?.fontFamilyFallback;
      expect(fallback, isNotNull);
      expect(fallback!.first, isNot('Microsoft YaHei UI'));
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  });
}
