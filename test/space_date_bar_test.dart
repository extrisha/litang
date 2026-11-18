import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_palette.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/data/date_format.dart';
import 'package:project_usst/widgets/app_choice_chip.dart';
import 'package:project_usst/widgets/space_date_bar.dart';

/// 两页共用的日期条：只有三天（今天 / 明天 / 后天），一次点中。
///
/// 日历按钮已经去掉——服务端能约的就这三天，打开 14 天的选择器只会让人
/// 选到一个不可约的日子。
void main() {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final tomorrow = today.add(const Duration(days: 1));

  Widget host(Widget child) => MaterialApp(
    theme: AppTheme.light(),
    home: Scaffold(
      body: Padding(padding: const EdgeInsets.all(16), child: child),
    ),
  );

  testWidgets('三个日期都在，日期数字只挂在选中的那颗上', (tester) async {
    await tester.pumpWidget(host(SpaceDateBar(date: today, onChanged: (_) {})));

    expect(find.text('今天'), findsOneWidget);
    expect(find.text('明天'), findsOneWidget);
    expect(find.text('后天'), findsOneWidget);

    // 选中今天 → 只有今天带日期数字
    expect(find.text(DateFmt.md(today)), findsOneWidget);
    expect(find.text(DateFmt.md(tomorrow)), findsNothing);

    // 选中的 chip 用 redTintBg（浅红底）
    final selected = tester.widget<AnimatedContainer>(
      find
          .ancestor(
            of: find.text('今天'),
            matching: find.byType(AnimatedContainer),
          )
          .first,
    );
    expect(
      (selected.decoration! as BoxDecoration).color,
      AppPalette.light.redTintBg,
    );
  });

  testWidgets('点「明天」回调明天；点当前选中的那天不回调', (tester) async {
    DateTime? picked;
    await tester.pumpWidget(
      host(SpaceDateBar(date: today, onChanged: (d) => picked = d)),
    );

    await tester.tap(find.text('今天'));
    expect(picked, isNull, reason: '同一天不该触发回调');

    await tester.tap(find.text('明天'));
    expect(picked, isNotNull);
    expect(DateFmt.md(picked!), DateFmt.md(tomorrow));
  });

  testWidgets('没有日历按钮（只有三天，不该给一个更大的范围）', (tester) async {
    await tester.pumpWidget(host(SpaceDateBar(date: today, onChanged: (_) {})));
    expect(find.byIcon(Icons.edit_calendar_rounded), findsNothing);
    expect(find.byTooltip('选择其他日期'), findsNothing);
  });

  testWidgets('2x 字号下横向滚动，不溢出', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: SpaceDateBar(date: today, onChanged: (_) {}),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
  testWidgets('expanded：三颗等分占满父级（不留右侧空白）', (tester) async {
    await tester.pumpWidget(
      host(
        SizedBox(
          width: 320,
          child: SpaceDateBar(date: today, onChanged: (_) {}, expanded: true),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 三颗 chip 平分 320（减去两个 8 的间隔）
    final chips = find.byType(AppChoiceChip);
    expect(chips, findsNWidgets(3));
    final width = tester.getSize(chips.first).width;
    expect(width, closeTo((320 - 16) / 3, 1.5));

    final last = tester.getSize(chips.last);
    expect(last.width, closeTo(width, 1.5));

    // 整条也铺满：最右一颗的右边缘贴到 320
    final lastRect = tester.getRect(chips.last);
    final barRect = tester.getRect(find.byType(SpaceDateBar));
    expect(lastRect.right, closeTo(barRect.right, 1.5));
  });
}
