import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_palette.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/app_tokens.dart';
import 'package:project_usst/main.dart';

/// 页面「外壳」的一致性：导航栏、底部 tab bar、AppBar。
///
/// 这几处以前各页各写一遍：四个页面自己把 AppBar 改成 `p.bg`、其余页面吃
/// 主题的白底；底部导航吃 M3 默认的 colorScheme 派生色（选中图标是偏紫的
/// `onSecondaryContainer`）。现在统一收在主题里，这里钉住。
void main() {
  group('AppBar', () {
    test('和页面同色、不叠 M3 的 primary tint', () {
      final bar = AppTheme.light().appBarTheme;
      expect(bar.backgroundColor, AppColors.bg);
      // 有 tint 时，内容滚到栏下面会把白栏染成淡红（成绩页下拉就是这个观感）
      expect(bar.surfaceTintColor, Colors.transparent);
      expect(bar.elevation, 0);
      expect(bar.scrolledUnderElevation, 0);
    });

    test('标题是 18/w700，不是 M3 的 22/w400', () {
      final title = AppTheme.light().appBarTheme.titleTextStyle;
      expect(title?.fontSize, AppType.title3);
      expect(title?.fontWeight, FontWeight.w700);
    });
  });

  group('底部导航', () {
    test('选中/未选中都取色板，不再吃 colorScheme 派生色', () {
      final nav = AppTheme.light().navigationBarTheme;
      expect(nav.backgroundColor, AppColors.card);
      // 方案 A 默认皮肤启用彩色胶囊指示器，兜底取主色浅底
      expect(nav.indicatorColor, AppPalette.light.redTint);

      Color iconColor({required bool selected}) => nav.iconTheme!
          .resolve(
            selected ? <WidgetState>{WidgetState.selected} : <WidgetState>{},
          )!
          .color!;
      expect(iconColor(selected: true), AppPalette.light.usstRedText);
      expect(iconColor(selected: false), AppColors.textSecondary);

      final label = nav.labelTextStyle!.resolve(<WidgetState>{})!;
      expect(label.fontSize, AppType.caption2);
    });

    testWidgets('五个 tab 在 1x / 2x 字号下都不溢出', (tester) async {
      for (final scale in <double>[1, 2]) {
        tester.view.physicalSize = const Size(390 * 3, 844 * 3);
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(scale)),
              child: Scaffold(
                body: const SizedBox.expand(),
                bottomNavigationBar: AppBottomNav(index: 2, onSelected: (_) {}),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$scale x 字号下底部导航溢出');
        final barBox = tester.getSize(find.byType(NavigationBar));
        if (scale == 1) {
          expect(barBox.height, 60);
        } else {
          expect(barBox.height, greaterThan(60));
          final labelRect = tester.getRect(find.text('信息'));
          expect(labelRect.height, greaterThanOrEqualTo(10 * scale * 0.9));
        }
      }
    });
  });
}
