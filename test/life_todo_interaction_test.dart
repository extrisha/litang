import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/data/lms/todo_api.dart';
import 'package:project_usst/pages/life/widgets/life_todo_card.dart';

/// 待办卡的**点击判定**与**展开动画**。
///
/// 这一块的约定很容易被改坏，而且坏法都是"看起来能用"：
///   * 行的可点区如果连内边距一起吃掉，点行内空白会进作业详情，
///     而不是展开卡片——用户想"点空白处展开"就永远点不到；
///   * 展开如果只是 `Column` 增删行，高度会"啪"地跳一下。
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
  }) {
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
    return tester.pumpWidget(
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
  }

  testWidgets('点作业行的内容 → 打开作业，且不展开卡片', (tester) async {
    final opened = <String>[];
    await pump(tester, opened: opened);
    await tester.pumpAndSettle();

    expect(find.text('作业 0'), findsOneWidget);
    expect(find.text('作业 5'), findsNothing, reason: '默认只铺 3 条');

    await tester.tap(find.text('作业 0'));
    await tester.pumpAndSettle();

    expect(opened, <String>['作业 0']);
    expect(find.text('作业 5'), findsNothing, reason: '行内点按不该顺带展开');
  });

  testWidgets('点行内边距（非内容块）→ 展开卡片，不进作业', (tester) async {
    final opened = <String>[];
    await pump(tester, opened: opened);
    await tester.pumpAndSettle();

    final titleRect = tester.getRect(find.text('作业 0'));
    // 文字左侧 6px 处：还在行的底色里，但已经在 AppPressable 之外
    await tester.tapAt(Offset(titleRect.left - 6, titleRect.center.dy));
    await tester.pumpAndSettle();

    expect(opened, isEmpty, reason: '行内边距属于"非作业内容"');
    expect(find.text('作业 5'), findsOneWidget, reason: '应当展开');
  });

  testWidgets('点标题与卡片底部留白 → 都能展开', (tester) async {
    final opened = <String>[];
    await pump(tester, opened: opened);
    await tester.pumpAndSettle();

    await tester.tap(find.text('待办事项'));
    await tester.pumpAndSettle();
    expect(find.text('作业 5'), findsOneWidget);

    // 收起再点底部留白
    await tester.tap(find.text('待办事项'));
    await tester.pumpAndSettle();
    expect(find.text('作业 5'), findsNothing);

    final rect = tester.getRect(find.byType(LifeTodoCard));
    await tester.tapAt(Offset(rect.center.dx, rect.bottom - 6));
    await tester.pumpAndSettle();

    expect(opened, isEmpty);
    expect(find.text('作业 5'), findsOneWidget, reason: '底部留白也算非内容区');
  });

  testWidgets('展开/收起有高度过渡（不是一帧到位）', (tester) async {
    final opened = <String>[];
    await pump(tester, opened: opened);
    await tester.pumpAndSettle();

    expect(find.byType(AnimatedSize), findsOneWidget);

    final collapsed = tester.getSize(find.byType(LifeTodoCard)).height;
    await tester.tap(find.text('待办事项'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    final mid = tester.getSize(find.byType(LifeTodoCard)).height;
    await tester.pumpAndSettle();
    final expanded = tester.getSize(find.byType(LifeTodoCard)).height;

    expect(mid, greaterThan(collapsed), reason: '动画中应已经长高');
    expect(mid, lessThan(expanded), reason: '动画中还没到最终高度');
  });

  testWidgets('系统移除动画时不挂 AnimatedSize（也不报断言）', (tester) async {
    final opened = <String>[];
    await pump(tester, opened: opened, reduceMotion: true);
    await tester.pumpAndSettle();

    expect(find.byType(AnimatedSize), findsNothing);
    await tester.tap(find.text('待办事项'));
    await tester.pumpAndSettle();
    expect(find.text('作业 5'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
