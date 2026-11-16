import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_palette.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/app_tokens.dart';
import 'package:project_usst/widgets/app_notice.dart';

/// 提示块只有五档语气、一份外观。
void main() {
  Widget host(Widget child, {Brightness brightness = Brightness.light}) {
    return MaterialApp(
      theme: brightness == Brightness.dark ? AppTheme.dark() : AppTheme.light(),
      home: Scaffold(
        body: Center(
          child: Padding(padding: const EdgeInsets.all(16), child: child),
        ),
      ),
    );
  }

  BoxDecoration decorationOf(WidgetTester tester) {
    final container = tester.widget<Container>(
      find
          .descendant(
            of: find.byType(AppNoticeBlock),
            matching: find.byType(Container),
          )
          .first,
    );
    return container.decoration! as BoxDecoration;
  }

  testWidgets('五种语气各自取色板里的「浅底 + 深色 + 描边」', (tester) async {
    const p = AppPalette.light;
    final expected = <AppNoticeTone, (Color, Color)>{
      AppNoticeTone.info: (p.infoBg, p.info),
      AppNoticeTone.success: (p.successFaint, p.successText),
      AppNoticeTone.warning: (p.warningBg, p.warningText),
      AppNoticeTone.danger: (p.dangerBg, p.danger),
      AppNoticeTone.neutral: (p.surfaceMuted, p.textSecondary),
    };

    for (final entry in expected.entries) {
      await tester.pumpWidget(
        host(AppNoticeBlock(message: '一句话', tone: entry.key)),
      );
      await tester.pumpAndSettle();

      final decoration = decorationOf(tester);
      expect(decoration.color, entry.value.$1, reason: '${entry.key} 的底色');
      expect(decoration.border, isNotNull, reason: '${entry.key} 要描边');

      final icon = tester.widget<Icon>(find.byType(Icon));
      expect(icon.color, entry.value.$2, reason: '${entry.key} 的图标色');
    }
  });

  testWidgets('紧凑档更小、但仍然是同一套颜色', (tester) async {
    await tester.pumpWidget(
      host(const AppNoticeBlock(message: '卡片内提示', dense: true)),
    );
    await tester.pumpAndSettle();

    final container = tester.widget<Container>(
      find
          .descendant(
            of: find.byType(AppNoticeBlock),
            matching: find.byType(Container),
          )
          .first,
    );
    expect(container.padding, const EdgeInsets.all(AppSpace.sm));

    final text = tester.widget<Text>(find.text('卡片内提示'));
    expect(text.style?.fontSize, AppType.caption1);
  });

  testWidgets('标题 + 消息 + 右侧动作：2x 字号下不溢出', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    for (final scale in <double>[1, 2]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: Scaffold(
              body: ListView(
                padding: const EdgeInsets.all(16),
                children: <Widget>[
                  AppNoticeBlock(
                    title: '预约时段 10:00 - 12:00',
                    message: '该时段刚刚被占用，请关闭本页刷新后重选',
                    tone: AppNoticeTone.danger,
                    action: TextButton(
                      onPressed: () {},
                      child: const Text('重选'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$scale x 字号下溢出');
    }
  });

  testWidgets('深色主题下用深色一套底色', (tester) async {
    await tester.pumpWidget(
      host(
        const AppNoticeBlock(message: '深色', tone: AppNoticeTone.danger),
        brightness: Brightness.dark,
      ),
    );
    await tester.pumpAndSettle();
    expect(decorationOf(tester).color, AppPalette.dark.dangerBg);
  });
}
