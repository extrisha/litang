import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/data/chaoxing/chaoxing_client.dart';
import 'package:project_usst/data/lms/todo_api.dart';
import 'package:project_usst/pages/life/widgets/life_todo_card.dart';

/// 校园页两处按压反馈的回归测试：
///   * 按下必须叠一层方向性渐变（靠手指那侧深、另一侧淡）；
///   * 缩放的只有内容（AnimatedScale 在底色 Container 的**里面**），
///     底色块本身不缩 —— 否则四周会露出卡片白底（白边）。
void main() {
  Future<void> pumpCard(WidgetTester tester, Widget card) async {
    tester.view.physicalSize = const Size(390 * 3, 600 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: <Widget>[card],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('待办行：按下变暗，且只缩内容', (tester) async {
    final todo = LmsTodo(
      id: 1,
      courseId: 1,
      title: '测试作业',
      courseName: '测试课程',
      type: 'homework',
      deadline: DateTime.now().add(const Duration(days: 2)),
    );
    await pumpCard(
      tester,
      LifeTodoCard(
        todos: <LmsTodo>[todo],
        cxWorks: const <ChaoxingWork>[],
        onOpenTodo: (_) {},
        onOpenCxWork: (_) {},
      ),
    );

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('测试作业')),
    );
    // 先一帧让 Ticker 记下起点，再推进时长（否则 elapsed 还是 0，高亮停在透明）
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    // 按下时的高亮层（AppPressable 的 foregroundDecorated 柔光渐变）
    final gradients = tester
        .widgetList<DecoratedBox>(find.byType(DecoratedBox))
        .where((w) => w.position == DecorationPosition.foreground)
        .map((w) => (w.decoration as BoxDecoration).gradient)
        .whereType<Gradient>()
        .toList();
    expect(gradients, isNotEmpty, reason: '按下应当出现高亮渐变');
    final lift = gradients.first as RadialGradient;
    expect(lift.colors.first.a, greaterThan(lift.colors.last.a));

    // 缩放层必须包着内容，且缩放值是可感知的 0.97
    final scale = tester
        .widgetList<AnimatedScale>(find.byType(AnimatedScale))
        .map((w) => w.scale)
        .where((s) => s < 1)
        .toList();
    expect(scale, isNotEmpty, reason: '按下应当缩内容');
    expect(scale.first, closeTo(0.97, 0.001));

    // 内容在底色块里面（底色不受缩放影响）。
    // 表面可能是带 BoxDecoration 的 Container（旧写法），也可能是
    // Material + RoundedRectangleBorder（PressableCard 现在用这个，
    // 卡片里放 ListTile 才不会有 ink 报错），两种都算数。
    expect(
      find.ancestor(
        of: find.byType(AnimatedScale),
        matching: find.byWidgetPredicate(
          (w) =>
              (w is Container && w.decoration is BoxDecoration) ||
              (w is Material && w.shape is RoundedRectangleBorder),
        ),
      ),
      findsWidgets,
      reason: '缩放层应在带底色的表面内部，背景才不会被缩',
    );

    await gesture.up();
    await tester.pumpAndSettle();
  });
}
