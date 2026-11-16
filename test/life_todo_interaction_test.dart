import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/data/lms/todo_api.dart';
import 'package:project_usst/pages/life/widgets/life_todo_card.dart';

/// 待办卡的交互模型（和「学习通课程详情」的章节展开同一套）：
///
///   * **点标题行**（含右侧箭头）→ 剩下的几行往下长出来 / 收回；
///   * **点作业行**（整行，含内边距）→ 打开作业详情；
///   * 卡片自身**不再是按钮**：行间空隙、底部留白点了不响应。
///
/// 断言用卡片高度而不是"文字在不在树上"：SizeTransition 要求多出来的行始终
/// 构建（收起态要有过渡起点），文字一直在树里，只是被裁在 0 高度里。
void main() {
  List<LmsTodo> todos(int n) => <LmsTodo>[
    for (var i = 0; i < n; i++)
      LmsTodo(
        id: i,
        title: '作业 $i',
        courseId: 1,
        courseName: '课程 $i',
        type: 'homework',
        deadline: DateTime.now().add(Duration(days: i + 1)),
      ),
  ];

  Future<void> pump(
    WidgetTester tester, {
    required List<String> opened,
    bool reduceMotion = false,
  }) async {
    Widget card = LifeTodoCard(
      todos: todos(6),
      cxWorks: const [],
      onOpenTodo: (t) => opened.add(t.title),
      onOpenCxWork: (_) {},
    );
    if (reduceMotion) {
      card = MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: card,
      );
    }
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: card,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  double cardHeight(WidgetTester tester) =>
      tester.getSize(find.byType(LifeTodoCard)).height;

  testWidgets('点作业行（含内边距）→ 打开作业，卡片不展开', (tester) async {
    final opened = <String>[];
    await pump(tester, opened: opened);
    final collapsed = cardHeight(tester);

    final titleRect = tester.getRect(find.text('作业 0'));
    for (final point in <Offset>[
      titleRect.center, // 正中
      Offset(titleRect.left - 6, titleRect.center.dy), // 左内边距
      Offset(titleRect.center.dx, titleRect.top - 6), // 上内边距
      Offset(titleRect.center.dx, titleRect.bottom + 6), // 下内边距
    ]) {
      opened.clear();
      await tester.tapAt(point);
      await tester.pumpAndSettle();
      expect(opened, <String>['作业 0'], reason: '整行都是"打开作业"的热区');
      expect(cardHeight(tester), closeTo(collapsed, 0.5), reason: '不该展开');
    }
  });

  testWidgets('点标题行 → 展开；再点 → 收起', (tester) async {
    final opened = <String>[];
    await pump(tester, opened: opened);
    final collapsed = cardHeight(tester);

    await tester.tap(find.text('待办事项'));
    await tester.pumpAndSettle();
    final expanded = cardHeight(tester);
    expect(expanded, greaterThan(collapsed), reason: '点标题行往下展开');
    expect(opened, isEmpty);

    await tester.tap(find.text('待办事项'));
    await tester.pumpAndSettle();
    expect(cardHeight(tester), closeTo(collapsed, 0.5));
  });

  testWidgets('卡片空白（行间空隙 / 底部留白）不再响应', (tester) async {
    final opened = <String>[];
    await pump(tester, opened: opened);
    final collapsed = cardHeight(tester);

    // 用「行」的矩形算空隙（文字矩形比行小一圈，拿它算会落回行内部）
    final row0 = tester.getRect(find.byKey(const ValueKey('todo-row-tron_0')));
    final row1 = tester.getRect(find.byKey(const ValueKey('todo-row-tron_1')));
    expect(row1.top, greaterThan(row0.bottom), reason: '两行之间确实有空隙');
    await tester.tapAt(Offset(row1.center.dx, (row0.bottom + row1.top) / 2));
    await tester.pumpAndSettle();
    expect(cardHeight(tester), closeTo(collapsed, 0.5), reason: '行间空隙无热区');
    expect(opened, isEmpty);

    final cardRect = tester.getRect(find.byType(LifeTodoCard));
    await tester.tapAt(Offset(cardRect.center.dx, cardRect.bottom - 6));
    await tester.pumpAndSettle();
    expect(cardHeight(tester), closeTo(collapsed, 0.5), reason: '底部留白无热区');
    expect(opened, isEmpty, reason: '整卡不再可点');
  });

  testWidgets('展开有中间帧：高度与透明度一起过渡', (tester) async {
    final opened = <String>[];
    await pump(tester, opened: opened);
    final collapsed = cardHeight(tester);

    final sizeTransitions = find.byType(SizeTransition);
    expect(sizeTransitions, findsWidgets, reason: '多出来的那截靠它进场');
    expect(
      find.descendant(
        of: sizeTransitions.first,
        matching: find.byType(FadeTransition),
      ),
      findsOneWidget,
      reason: '高度和透明度一起进场才有缓冲感',
    );

    await tester.tap(find.text('待办事项'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final mid = cardHeight(tester);
    await tester.pumpAndSettle();
    final expanded = cardHeight(tester);

    expect(mid, greaterThan(collapsed), reason: '动画中应已经长高');
    expect(mid, lessThan(expanded), reason: '动画中还没到最终高度');
  });

  testWidgets('系统移除动画时一帧到终态', (tester) async {
    final opened = <String>[];
    await pump(tester, opened: opened, reduceMotion: true);
    final collapsed = cardHeight(tester);

    await tester.tap(find.text('待办事项'));
    await tester.pump();
    expect(cardHeight(tester), greaterThan(collapsed));
    expect(tester.takeException(), isNull);
  });

  testWidgets('条目不超过 3 条时没有展开入口（不显示箭头）', (tester) async {
    final opened = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: LifeTodoCard(
              todos: todos(2),
              cxWorks: const [],
              onOpenTodo: (t) => opened.add(t.title),
              onOpenCxWork: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(SizeTransition), findsNothing);
    // 没有展开入口：点标题行什么也不会发生
    final before = cardHeight(tester);
    await tester.tap(find.text('待办事项'));
    await tester.pumpAndSettle();
    expect(cardHeight(tester), closeTo(before, 0.5));
  });
}
