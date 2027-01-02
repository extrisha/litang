import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphor_icons/phosphor_icons.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/data/models.dart';
import 'package:project_usst/pages/home/widgets/notice_row.dart';
import 'package:project_usst/widgets/app_motion.dart';

/// 首页通知行的两处**外观**约定（按下动画是另一回事）：
///   1) 左侧 3px 类型色条由外层 `clipBehavior` 按圆角裁掉 —— 否则卡片圆角处
///      会露出两个直角；
///   2) 按下时只缩内容，色条不缩 —— 否则色条内缩一两像素，左边出现白缝。
///
/// 这两条都是"看起来只是差一点点"的问题，靠眼睛很难复查，所以钉成测试。
void main() {
  Widget host(Widget child) => MaterialApp(
    theme: AppTheme.light(),
    home: Scaffold(
      body: Padding(padding: const EdgeInsets.all(16), child: child),
    ),
  );

  final notice = Notice(
    dept: '教务处',
    title: '关于开展 2026 年秋季学期期中教学检查的通知',
    kind: '通知',
  );

  /// 承载色条的那层 Container：带 left Border 的装饰
  Finder barFinder() => find.byWidgetPredicate(
    (w) =>
        w is Container &&
        w.decoration is BoxDecoration &&
        (w.decoration! as BoxDecoration).border is Border &&
        ((w.decoration! as BoxDecoration).border! as Border).left.width == 3,
  );

  testWidgets('卡片按圆角裁边，色条是 3px 的左边框', (tester) async {
    await tester.pumpWidget(host(NoticeRow(notice: notice, onTap: () {})));
    await tester.pumpAndSettle();

    expect(barFinder(), findsOneWidget);

    // 外层容器必须裁边，且带圆角
    final clipped = tester
        .widgetList<Container>(find.byType(Container))
        .where(
          (c) =>
              c.clipBehavior == Clip.antiAlias && c.decoration is BoxDecoration,
        );
    expect(clipped, isNotEmpty, reason: '色条要顺着圆角被裁掉，不能露直角');
    final decoration = clipped.first.decoration! as BoxDecoration;
    expect(decoration.borderRadius, isNotNull);
  });

  testWidgets('按下只缩内容，色条不跟着缩', (tester) async {
    await tester.pumpWidget(host(NoticeRow(notice: notice, onTap: () {})));
    await tester.pumpAndSettle();

    final beforeBar = tester.getRect(barFinder());

    final gesture = await tester.startGesture(
      tester.getCenter(find.text(notice.title)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));

    // 内容确实在缩
    final scale = tester
        .widgetList<AnimatedScale>(find.byType(AnimatedScale))
        .map((w) => w.scale)
        .where((s) => s < 1);
    expect(scale, isNotEmpty, reason: '按下应当缩内容');

    // 色条尺寸不变（不在缩放层里面）
    final afterBar = tester.getRect(barFinder());
    expect(afterBar.left, closeTo(beforeBar.left, 0.01));
    expect(afterBar.width, closeTo(beforeBar.width, 0.01));
    expect(
      find.ancestor(of: barFinder(), matching: find.byType(PressScaleContent)),
      findsNothing,
      reason: '色条不能在缩放层里，否则按下时左边露白缝',
    );

    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('点整行触发 onTap（不只是文字）', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      host(NoticeRow(notice: notice, onTap: () => taps++)),
    );
    await tester.pumpAndSettle();

    // 点最右侧（时间/箭头那一列），整行也该响应
    await tester.tap(find.byIcon(PhosphorIconsRegular.caretRight));
    await tester.pumpAndSettle();
    expect(taps, 1);
  });
}
