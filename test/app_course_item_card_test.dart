import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphor_icons/phosphor_icons.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/widgets/app_course_item_card.dart';

/// 课程详情里「作业 / 考试」那一条卡片：学习通和一网畅学共用一份。
///
/// 之前是四份实现（两个平台 × 作业/考试），字段位置各不相同，考试卡上还各挂
/// 一个用不上的图标块；这里钉住统一后的结构：
///   * 标题 / 副标题 / 状态 | 时间 三段；
///   * 没有前置图标；
///   * 能点进去的那类（考试、讨论）才带右侧箭头。
void main() {
  Future<void> host(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: <Widget>[child],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('三段结构：标题 / 副标题 / 状态|时间', (tester) async {
    await host(
      tester,
      AppCourseItemCard(
        title: '第二章计算作业',
        subtitle: '完成第二章习题 1-12',
        status: '未交',
        time: '2026-10-25 21:59',
        onTap: () {},
      ),
    );

    expect(find.text('第二章计算作业'), findsOneWidget);
    expect(find.text('完成第二章习题 1-12'), findsOneWidget);
    expect(find.text('未交'), findsOneWidget);
    expect(find.text('2026-10-25 21:59'), findsOneWidget);

    // 状态在左、时间在右、同一行
    final status = tester.getRect(find.text('未交'));
    final time = tester.getRect(find.text('2026-10-25 21:59'));
    expect(status.left, lessThan(time.left), reason: '状态在左、时间在右');
    expect((status.center.dy - time.center.dy).abs(), lessThan(3));

    // 副标题在标题下面
    expect(
      tester.getRect(find.text('完成第二章习题 1-12')).top,
      greaterThan(tester.getRect(find.text('第二章计算作业')).bottom),
    );
  });

  testWidgets('没有前置图标（图标块挤标题、没有信息量）', (tester) async {
    await host(
      tester,
      AppCourseItemCard(
        title: '期末考试',
        status: '已结束 · 88 分',
        time: '剩余 0 天',
        chevron: true,
        onTap: () {},
      ),
    );

    expect(find.byType(Icon), findsOneWidget, reason: '只剩右侧那个箭头');
    expect(find.byIcon(PhosphorIconsRegular.caretRight), findsOneWidget);
    expect(find.byIcon(PhosphorIconsRegular.clipboardText), findsNothing);
  });

  testWidgets('不带 chevron 的类型没有箭头；空字段不占位', (tester) async {
    await host(tester, AppCourseItemCard(title: '只有标题的作业', onTap: () {}));

    expect(find.byType(Icon), findsNothing);
    expect(find.byType(AppCourseItemCard), findsOneWidget);
    // 只有标题：卡片高度接近一行标题 + 上下内边距（12*2）
    final height = tester.getSize(find.byType(AppCourseItemCard)).height;
    expect(height, lessThan(56), reason: '没有副标题/状态时不铺空行');
  });

  testWidgets('状态颜色由调用方给（未交红、有分数绿）', (tester) async {
    await host(
      tester,
      AppCourseItemCard(
        title: '第三章作业',
        status: '已完成 · 92 分',
        statusColor: AppTheme.light().colorScheme.error,
        onTap: () {},
      ),
    );

    final text = tester.widget<Text>(find.text('已完成 · 92 分'));
    expect(text.style?.color, AppTheme.light().colorScheme.error);
  });

  testWidgets('整卡可点：点标题就进详情', (tester) async {
    var tapped = 0;
    await host(tester, AppCourseItemCard(title: '点击测试', onTap: () => tapped++));

    await tester.tap(find.text('点击测试'));
    await tester.pumpAndSettle();
    expect(tapped, 1);
  });

  testWidgets('超长状态与超长时间同行时保持间距且不溢出', (tester) async {
    await host(
      tester,
      AppCourseItemCard(
        title: '高数期中测试',
        status: '已完成 · 95.5 分 · 含附加分说明文案很长很长很长',
        time: '2026-01-05 09:00 ~ 2026-01-05 11:30',
        onTap: () {},
      ),
    );

    final statusRect = tester.getRect(find.textContaining('已完成 · 95.5 分'));
    final timeRect = tester.getRect(find.textContaining('2026-01-05'));
    expect(timeRect.left - statusRect.right, greaterThanOrEqualTo(7.5));
    expect(tester.takeException(), isNull);
  });
}
