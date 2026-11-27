import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:project_usst/widgets/app_motion.dart';
import 'package:project_usst/widgets/app_spinner.dart';
import 'package:project_usst/widgets/async_state.dart';

void main() {
  Future<void> pump(WidgetTester tester, AsyncStateView view) {
    return tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: Center(child: view)),
      ),
    );
  }

  testWidgets('加载中显示转圈，不显示空态文案', (tester) async {
    await pump(
      tester,
      const AsyncStateView(loading: true, emptyText: '还没有排名数据'),
    );
    expect(find.byType(AppSpinner), findsOneWidget);
    expect(find.text('还没有排名数据'), findsNothing);
  });

  testWidgets('慢查询可以带一行 loadingText，其余状态不显示它', (tester) async {
    await pump(
      tester,
      const AsyncStateView(loading: true, loadingText: '正在查询全校排课库…'),
    );
    expect(find.text('正在查询全校排课库…'), findsOneWidget);

    await pump(tester, const AsyncStateView(emptyText: '没有结果'));
    // MotionSwitcher 的交叉淡化要跑完，旧文案才真正离场
    await tester.pumpAndSettle();
    expect(find.text('正在查询全校排课库…'), findsNothing);
  });

  testWidgets('有错误时显示错误文案和重试按钮', (tester) async {
    var retried = 0;
    await pump(
      tester,
      AsyncStateView(
        error: '获取排名失败，请稍后重试',
        emptyText: '还没有排名数据',
        onRetry: () => retried++,
      ),
    );
    // 错误优先于空态：绝不能把失败显示成「没有数据」
    expect(find.text('获取排名失败，请稍后重试'), findsOneWidget);
    expect(find.text('还没有排名数据'), findsNothing);

    await tester.tap(find.text('重试'));
    expect(retried, 1);
  });

  testWidgets('既没加载也没错误时显示空态，且没有重试按钮', (tester) async {
    await pump(tester, const AsyncStateView(emptyText: '还没有排名数据'));
    expect(find.text('还没有排名数据'), findsOneWidget);
    expect(find.text('重试'), findsNothing);
    expect(find.byType(AppSpinner), findsNothing);
  });

  testWidgets('三个参数都不给时什么都不渲染', (tester) async {
    await pump(tester, const AsyncStateView());
    expect(find.byType(Text), findsNothing);
  });

  testWidgets('什么都不渲染时也过一层 MotionSwitcher', (tester) async {
    // 否则「加载中 → 页面自己画正文」这条最常见的路径会硬切
    await pump(tester, const AsyncStateView());
    expect(find.byType(MotionSwitcher), findsOneWidget);
  });

  testWidgets('错误但没有 onRetry 时不显示按钮', (tester) async {
    await pump(tester, const AsyncStateView(error: '出错了'));
    expect(find.text('出错了'), findsOneWidget);
    expect(find.text('重试'), findsNothing);
  });

  testWidgets('第二动作：重试和兜底按钮同时显示且各自可点', (tester) async {
    var retried = 0;
    var openedWeb = 0;
    await pump(
      tester,
      AsyncStateView(
        error: '没取到作业详情',
        onRetry: () => retried++,
        secondaryLabel: '在网页中打开',
        onSecondary: () => openedWeb++,
      ),
    );

    expect(find.text('重试'), findsOneWidget);
    expect(find.text('在网页中打开'), findsOneWidget);

    await tester.tap(find.text('重试'));
    expect(retried, 1);
    expect(openedWeb, 0);

    await tester.tap(find.text('在网页中打开'));
    expect(openedWeb, 1);
  });

  testWidgets('只给 onSecondary 不给 label 时不渲染第二按钮与空 Wrap', (tester) async {
    await pump(tester, AsyncStateView(error: '出错了', onSecondary: () {}));
    // 没有 label 就没有可点的按钮，不应该出现空白按钮或空 Wrap
    expect(find.byType(OutlinedButton), findsNothing);
    expect(find.byType(FilledButton), findsNothing);
    expect(find.byType(Wrap), findsNothing);
  });

  testWidgets('空态也能带一个动作（重置筛选 / 清除搜索）', (tester) async {
    var reset = 0;
    await pump(
      tester,
      AsyncStateView(
        emptyText: '当前筛选条件下暂无研讨空间',
        secondaryLabel: '重置筛选条件',
        onSecondary: () => reset++,
      ),
    );

    expect(find.text('当前筛选条件下暂无研讨空间'), findsOneWidget);
    expect(find.text('重置筛选条件'), findsOneWidget);
    expect(
      find.byType(OutlinedButton),
      findsOneWidget,
      reason: '空态动作用描边按钮；错误态的兜底动作才是实心',
    );

    await tester.tap(find.text('重置筛选条件'));
    expect(reset, 1);
  });

  testWidgets('空态不给 secondaryLabel 时不渲染按钮', (tester) async {
    await pump(
      tester,
      const AsyncStateView(emptyText: '还没有数据', onSecondary: _noop),
    );
    expect(find.text('还没有数据'), findsOneWidget);
    expect(find.byType(OutlinedButton), findsNothing);
  });
}

void _noop() {}
