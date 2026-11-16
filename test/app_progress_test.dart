import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_palette.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/app_tokens.dart';
import 'package:project_usst/widgets/app_progress.dart';

/// 横向进度条只有一份实现：13 处各写一遍的历史（高度 2/4/5/6/8、有的自己包
/// ClipRRect、有的用 AlwaysStoppedAnimation）收敛到 [AppProgressBar]。
Widget _host(Widget child, {ThemeData? theme}) {
  return MaterialApp(
    theme: theme ?? AppTheme.light(),
    home: Scaffold(
      body: Center(child: SizedBox(width: 200, child: child)),
    ),
  );
}

LinearProgressIndicator _bar(WidgetTester tester) {
  return tester.widget<LinearProgressIndicator>(
    find.byType(LinearProgressIndicator),
  );
}

void main() {
  testWidgets('默认：2px、主色进度、surfaceMuted 轨道、最小圆角', (tester) async {
    await tester.pumpWidget(_host(const AppProgressBar()));
    await tester.pump();

    final bar = _bar(tester);
    expect(bar.minHeight, 2);
    expect(bar.color, AppPalette.light.usstRed);
    expect(bar.backgroundColor, AppPalette.light.surfaceMuted);
    expect(bar.value, isNull, reason: '不传 value 就是不确定进度');

    final clip = tester.widget<ClipRRect>(find.byType(ClipRRect));
    expect(
      clip.borderRadius,
      BorderRadius.circular(AppRadius.hairline),
      reason: '细条用最小圆角，两端才不会看着像方块',
    );
  });

  testWidgets('数据进度条：透传 value 与高度', (tester) async {
    await tester.pumpWidget(
      _host(const AppProgressBar(value: 0.42, minHeight: 8)),
    );
    await tester.pump();

    final bar = _bar(tester);
    expect(bar.value, closeTo(0.42, 0.001));
    expect(bar.minHeight, 8);
    expect(bar.color, AppPalette.light.usstRed);
  });

  testWidgets('可以换进度色（达标绿 / 危险红）', (tester) async {
    await tester.pumpWidget(
      _host(AppProgressBar(value: 1, color: AppPalette.light.success)),
    );
    await tester.pump();
    expect(_bar(tester).color, AppPalette.light.success);
  });

  testWidgets('深色下用深色的主色与轨道色', (tester) async {
    await tester.pumpWidget(
      _host(const AppProgressBar(), theme: AppTheme.dark()),
    );
    await tester.pump();

    final bar = _bar(tester);
    expect(bar.color, AppPalette.dark.usstRed);
    expect(bar.backgroundColor, AppPalette.dark.surfaceMuted);
  });
}
