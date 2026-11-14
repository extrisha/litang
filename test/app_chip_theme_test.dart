import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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
        BorderRadius.circular(AppRadius.sm),
      ),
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
}
