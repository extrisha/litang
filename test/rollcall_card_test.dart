import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/data/chaoxing/chaoxing_client.dart';
import 'package:project_usst/data/sign/sign_target.dart';
import 'package:project_usst/pages/life/widgets/rollcall_card.dart';
import 'package:project_usst/widgets/app_scroll_list.dart';

/// 签到卡：高度只留**一条**签到，多出来的走右侧滚动条。
///
/// 之前是全部铺开——两条就顶下去一大截，而正常情况下同一时段只有一门课在签到。
void main() {
  ChaoxingActivity activity(String id) => ChaoxingActivity(
    id: id,
    name: '签到$id',
    activeType: '2',
    status: 1,
    signCode: '',
    courseName: '课程$id',
    courseId: 'c$id',
    classId: 'k$id',
  );

  Future<void> host(
    WidgetTester tester,
    int count, {
    double textScale = 1,
  }) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        // 放进 ListView：卡片高度按内容算（真实页面就是列表里的一张卡）
        home: Scaffold(
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: <Widget>[
              RollcallCard(
                targets: <SignTarget>[
                  for (var i = 0; i < count; i++)
                    SignTarget.fromActivity(activity('$i')),
                ],
                error: null,
                refreshing: false,
                onRetry: () {},
                onSign: (_) {},
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  ScrollController controllerOf(WidgetTester tester) =>
      tester.widget<AppScrollList>(find.byType(AppScrollList)).controller!;

  bool barVisible(WidgetTester tester) =>
      tester.widget<RawScrollbar>(find.byType(RawScrollbar)).thumbVisibility ??
      false;

  testWidgets('一条签到：不滚动、不出滑条', (tester) async {
    await host(tester, 1);
    expect(find.text('课程0'), findsOneWidget);

    final controller = controllerOf(tester);
    expect(controller.position.maxScrollExtent, 0, reason: '一条不该有滚动量');

    final bar = tester.widget<RawScrollbar>(find.byType(RawScrollbar));
    expect(
      bar.thumbVisibility ?? false,
      isFalse,
      reason: '一条签到挂滑条是纯噪音（不常显时传 null）',
    );
  });

  testWidgets('三条签到：内容限高在一条左右，能滚并常显滑条', (tester) async {
    await host(tester, 3);

    final controller = controllerOf(tester);
    expect(
      controller.position.maxScrollExtent,
      greaterThan(0),
      reason: '三条必须能滚',
    );

    // 视口高度被限制住（84）：第二条只露一小截
    final viewport = tester.getSize(find.byType(AppScrollList));
    expect(viewport.height, lessThanOrEqualTo(84));

    final bar = tester.widget<RawScrollbar>(find.byType(RawScrollbar));
    expect(bar.thumbVisibility, isTrue);
  });

  testWidgets('卡片整体高度：一条时明显小于两条', (tester) async {
    await host(tester, 1);
    final oneCard = tester.getSize(find.byType(RollcallCard)).height;

    await host(tester, 3);
    final threeCard = tester.getSize(find.byType(RollcallCard)).height;

    // 多条时视口固定 84（一条 + 露一小截当"还有"的提示），所以最多高 ~14
    expect(threeCard - oneCard, lessThan(20), reason: '条数增加不该把卡片撑高（内容自己滚）');
  });

  testWidgets('字号变大：一条也可能溢出，滑条跟着出现（不只看条数）', (tester) async {
    await host(tester, 1);
    expect(barVisible(tester), isFalse, reason: '1x 下一条装得下');

    // 同一个 State 换字号：只认 itemCount 的话这里不会重量，滑条就永远不出现
    await host(tester, 1, textScale: 2);
    expect(barVisible(tester), isTrue, reason: '2x 下这一行比 84 高，必须能滚、且滑条常显');
  });

  testWidgets('签到列表自己滑不动时，拖动交给页面（不把整页锁住）', (tester) async {
    // 签到卡也是嵌在页面列表里的第二个纵向滚动视图。只有一条签到 / 已经滑到底时
    // 它自己没得滚，但手势仍然判给它——不交接的话，手指落在签到卡上整页就死了。
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        scrollBehavior: AppTheme.scrollBehavior(),
        home: Scaffold(
          body: ListView(
            physics: kAppListPhysics,
            padding: const EdgeInsets.all(16),
            children: <Widget>[
              const SizedBox(height: 600),
              RollcallCard(
                targets: <SignTarget>[SignTarget.fromActivity(activity('0'))],
                error: null,
                refreshing: false,
                onRetry: () {},
                onSign: (_) {},
              ),
              const SizedBox(height: 900),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final page = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    page.jumpTo(300);
    await tester.pumpAndSettle();
    expect(controllerOf(tester).position.maxScrollExtent, 0, reason: '一条签到滚不动');

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('课程0')),
    );
    await gesture.moveBy(const Offset(0, 40));
    await tester.pump();
    final moved = page.pixels;
    await gesture.up();
    await tester.pumpAndSettle();

    expect(moved, lessThan(300), reason: '自己滚不动就把位移交给页面');
    expect(controllerOf(tester).position.pixels, 0, reason: '列表自己不越界');
  });
}
