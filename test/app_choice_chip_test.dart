import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_palette.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/app_tokens.dart';
import 'package:project_usst/widgets/app_choice_chip.dart';

/// 选中态 chip 只有一份实现：三档语气、两档尺寸，其余靠参数。
void main() {
  const p = AppPalette.light;

  Widget host(Widget child, {double textScale = 1}) {
    return MaterialApp(
      theme: AppTheme.light(),
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
        child: Scaffold(
          body: Center(
            child: Padding(padding: const EdgeInsets.all(16), child: child),
          ),
        ),
      ),
    );
  }

  BoxDecoration deco(WidgetTester tester) {
    final container = tester.widget<AnimatedContainer>(
      find.byType(AnimatedContainer),
    );
    return container.decoration! as BoxDecoration;
  }

  /// 文字样式挂在 chip 内部的 `AnimatedDefaultTextStyle` 上
  /// （`Text` 自己不写 style；外面 `Material` 还有一层，别抓错）
  TextStyle styleOf(WidgetTester tester, [int index = 0]) {
    final styles = tester.widgetList<AnimatedDefaultTextStyle>(
      find.descendant(
        of: find.byType(AppChoiceChip),
        matching: find.byType(AnimatedDefaultTextStyle),
      ),
    );
    return styles.elementAt(index).style;
  }

  testWidgets('brand：选中是浅红底 + 红边 + 红字，浅色未选为天蓝细框，深色未选保持卡片底', (tester) async {
    await tester.pumpWidget(
      host(const AppChoiceChip(label: '全部', selected: false)),
    );
    expect(deco(tester).color, p.surfaceMuted);
    expect(deco(tester).borderRadius, BorderRadius.circular(AppRadius.md));
    expect(styleOf(tester).color, p.textPrimary);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: const Scaffold(
          body: Center(child: AppChoiceChip(label: '全部', selected: false)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(deco(tester).color, AppPalette.dark.card);

    await tester.pumpWidget(
      host(const AppChoiceChip(label: '全部', selected: true)),
    );
    await tester.pumpAndSettle();
    expect(deco(tester).color, p.redTintBg);
    expect(deco(tester).borderRadius, BorderRadius.circular(AppRadius.md));
    expect(styleOf(tester).color, p.usstRedText);
    expect(styleOf(tester).fontWeight, FontWeight.w600);
  });

  testWidgets('success 语气：选中是浅绿底 + 绿字（开关型 chip）', (tester) async {
    await tester.pumpWidget(
      host(
        const AppChoiceChip(
          label: '隐藏占用',
          selected: true,
          tone: AppChoiceTone.success,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(deco(tester).color, p.successFaint);
    expect(styleOf(tester).color, p.successText);
  });

  testWidgets('segment 语气：未选透明、选中是白色滑块 + 投影', (tester) async {
    await tester.pumpWidget(
      host(
        const AppChoiceChip(
          label: '课程点评',
          selected: false,
          tone: AppChoiceTone.segment,
        ),
      ),
    );
    expect(deco(tester).color, Colors.transparent);
    expect(deco(tester).boxShadow, isNull);
    expect(styleOf(tester).color, p.textSecondary);

    await tester.pumpWidget(
      host(
        const AppChoiceChip(
          label: '课程点评',
          selected: true,
          tone: AppChoiceTone.segment,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(deco(tester).color, p.segmentSelected);
    expect(deco(tester).boxShadow, isNotNull);
    expect(styleOf(tester).fontWeight, FontWeight.w700);
  });

  testWidgets('紧凑档更矮、字号更小；默认档 40 高', (tester) async {
    await tester.pumpWidget(
      host(const AppChoiceChip(label: '单人间', selected: false, dense: true)),
    );
    expect(styleOf(tester).fontSize, AppType.footnote);
    final denseBox = tester.widget<AnimatedContainer>(
      find.byType(AnimatedContainer),
    );
    expect(denseBox.constraints?.minHeight, 34);

    await tester.pumpWidget(
      host(const AppChoiceChip(label: '单人间', selected: false)),
    );
    expect(styleOf(tester).fontSize, AppType.subhead);
    final normalBox = tester.widget<AnimatedContainer>(
      find.byType(AnimatedContainer),
    );
    expect(normalBox.constraints?.minHeight, 40);
  });

  testWidgets('次级小字、图标、尾部箭头、点击回调', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      host(
        AppChoiceChip(
          label: '11-15',
          secondary: '今天',
          icon: Icons.calendar_today_rounded,
          trailingIcon: Icons.arrow_drop_down_rounded,
          selected: false,
          dense: true,
          onTap: () => taps++,
        ),
      ),
    );
    expect(find.text('11-15'), findsOneWidget);
    expect(find.text('今天'), findsOneWidget);
    expect(find.byIcon(Icons.calendar_today_rounded), findsOneWidget);
    expect(find.byIcon(Icons.arrow_drop_down_rounded), findsOneWidget);

    await tester.tap(find.text('11-15'));
    expect(taps, 1);
  });

  testWidgets('centered + fitLabel：等分格子里长文案不溢出（2x 字号）', (tester) async {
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
              body: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: <Widget>[
                    for (final label in <String>[
                      '全部 (12)',
                      '单人间 (3)',
                      '1~4人 (5)',
                    ])
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: AppChoiceChip(
                            label: label,
                            selected: label.startsWith('全部'),
                            dense: true,
                            centered: true,
                            fitLabel: true,
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            onTap: () {},
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$scale x 溢出');
    }
  });

  testWidgets('深色主题下未选中是深色卡片、选中仍是深色浅底', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          body: Center(
            child: AppChoiceChip(label: '全部', selected: true, onTap: () {}),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(deco(tester).color, AppPalette.dark.redTintBg);
  });
}
