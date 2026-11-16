import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/pages/today_page.dart';

/// 「今日」页右上角的动作现在是同一个小胶囊（浅灰底、胶囊圆角、最小高度 32）。
///
/// 「回到本周」只在非本周出现，而周次状态由页面自己持有、测试里没法直接摆成
/// "非本周"，所以这里锁定**地图那颗**的规格——两个动作由同一个 `_headerAction`
/// 画出来，规格只有一处。
void main() {
  testWidgets('页头动作是 32 高的小胶囊，不是裸 IconButton', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light(), home: const TodayPage()),
    );
    await tester.pump(const Duration(milliseconds: 300));

    final mapAction = find.byTooltip('校园地图');
    expect(mapAction, findsOneWidget);

    // 旧实现的 IconButton 是 48×48；现在的胶囊最小 32 高
    expect(tester.getSize(mapAction).height, 32);

    // 不再是 IconButton（那会带一层 48 的热区和 Material 的圆形水波）
    expect(
      find.descendant(of: mapAction, matching: find.byType(IconButton)),
      findsNothing,
    );
  });
}
