import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_palette.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/pages/today/models/course_theme.dart';

Widget _host(Widget child, {required ThemeData theme}) {
  return MaterialApp(
    theme: theme,
    home: Scaffold(body: child),
  );
}

void main() {
  test('浅色 palette 就是 AppColors 的值（老代码不用改）', () {
    const p = AppPalette.light;
    expect(p.bg, AppColors.bg);
    expect(p.card, AppColors.card);
    expect(p.textPrimary, AppColors.textPrimary);
    expect(p.textSecondary, AppColors.textSecondary);
    expect(p.border, AppColors.border);
    expect(p.surfaceMuted, AppColors.surfaceMuted);
    expect(p.usstRed, AppColors.usstRed);
    expect(p.pressOverlay, AppColors.pressOverlay);
  });

  test('深色 palette 在面/字/线上与浅色相反', () {
    const light = AppPalette.light;
    const dark = AppPalette.dark;
    // 底色更暗、文字更亮
    expect(dark.bg.computeLuminance(), lessThan(light.bg.computeLuminance()));
    expect(
      dark.textPrimary.computeLuminance(),
      greaterThan(light.textPrimary.computeLuminance()),
    );
    // 卡片要比页面底色亮一档，否则卡片看不出边界
    expect(
      dark.card.computeLuminance(),
      greaterThan(dark.bg.computeLuminance()),
    );
    // 深色下按压反馈是"变亮"，浅色下是"变暗"
    expect(dark.pressOverlay, isNot(light.pressOverlay));
  });

  test('深色下正文与卡片的对比度够用（≥ 7:1，AAA 正文）', () {
    const p = AppPalette.dark;
    final l1 = p.textPrimary.computeLuminance();
    final l2 = p.card.computeLuminance();
    final contrast = (l1 > l2)
        ? (l1 + 0.05) / (l2 + 0.05)
        : (l2 + 0.05) / (l1 + 0.05);
    expect(contrast, greaterThan(7));
  });

  test('两套主题都把 palette 挂进 extensions', () {
    expect(AppTheme.light().extension<AppPalette>(), same(AppPalette.light));
    expect(AppTheme.dark().extension<AppPalette>(), same(AppPalette.dark));
  });

  test('浅色主题的输出与重构前等价（抽查框架组件）', () {
    final theme = AppTheme.light();
    expect(theme.scaffoldBackgroundColor, AppColors.bg);
    expect(theme.appBarTheme.backgroundColor, AppColors.card);
    expect(theme.chipTheme.selectedColor, AppColors.usstRed);
    expect(theme.dividerTheme.color, AppColors.divider);
    expect(theme.highlightColor, AppColors.pressOverlay);
  });

  testWidgets('浅色主题下 context.palette 是浅色', (tester) async {
    await tester.pumpWidget(
      _host(
        Builder(
          builder: (context) {
            expect(context.palette.bg, AppPalette.light.bg);
            return const SizedBox();
          },
        ),
        theme: AppTheme.light(),
      ),
    );
  });

  testWidgets('深色主题下 context.palette 是深色', (tester) async {
    await tester.pumpWidget(
      _host(
        Builder(
          builder: (context) {
            expect(context.palette.bg, AppPalette.dark.bg);
            expect(context.palette.card, AppPalette.dark.card);
            return const SizedBox();
          },
        ),
        theme: AppTheme.dark(),
      ),
    );
  });

  // -------------------------------------------------------------------------
  // 课程配色是「数据」，不能套 palette（套了所有课就同色了），
  // 深色变体是从浅色的 accent 色相派生的。
  // -------------------------------------------------------------------------
  group('课程配色的深色变体', () {
    test('与浅色一一对应，且保留了各自的色相', () {
      expect(coursePalettesDark.length, coursePalettes.length);
      final hues = <double>{};
      for (var i = 0; i < coursePalettes.length; i++) {
        final light = HSLColor.fromColor(coursePalettes[i].accent);
        final dark = HSLColor.fromColor(coursePalettesDark[i].accent);
        expect(dark.hue, closeTo(light.hue, 1), reason: '第 $i 套色相被改了');
        hues.add(dark.hue.roundToDouble());
      }
      // 16 套不该坍缩成少数几个色相
      expect(hues.length, greaterThan(10));
    });

    test('深色的课程块底暗、字亮，白字压上去可读', () {
      for (final theme in coursePalettesDark) {
        expect(theme.bg.computeLuminance(), lessThan(0.1), reason: '课块底色不够暗');
        expect(
          theme.text.computeLuminance(),
          greaterThan(0.4),
          reason: '课块文字不够亮',
        );
      }
    });

    test('按 brightness 取不同的色板', () {
      expect(coursePalettesFor(Brightness.light), same(coursePalettes));
      expect(coursePalettesFor(Brightness.dark), same(coursePalettesDark));
    });
  });
}
