import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/data/chaoxing/chaoxing_client.dart';
import 'package:project_usst/data/chaoxing/chaoxing_course_detail.dart';
import 'package:project_usst/data/lms/todo_api.dart';
import 'package:project_usst/pages/life/widgets/life_todo_card.dart';
import 'package:project_usst/widgets/app_chevron.dart';
import 'package:project_usst/widgets/app_scroll_list.dart';

/// 待办卡的交互模型：
///
///   * **右上角那颗箭头**（`AppChevronButton`，44dp 热区）→ 展开 / 收起，
///     反馈只有箭头翻转本身（没有按下柔光）；
///   * **点标题行不再展开**：标题的语义是"这张卡是什么"，不是"点我展开"；
///   * **点作业行**（整行，含内边距）→ 打开作业详情；
///   * 行间空隙、底部留白点了不响应。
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
    double textScale = 1,
    bool appScrollBehavior = false,
    int count = 6,
  }) async {
    Widget card = LifeTodoCard(
      todos: todos(count),
      cxWorks: const [],
      onOpenTodo: (t) => opened.add(t.title),
      onOpenCxWork: (_) {},
    );
    if (reduceMotion || textScale != 1) {
      card = MediaQuery(
        data: MediaQueryData(
          disableAnimations: reduceMotion,
          textScaler: TextScaler.linear(textScale),
        ),
        child: card,
      );
    }
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        // 有些断言要还原真机的滚动物理（全站是 Bouncing）
        scrollBehavior: appScrollBehavior ? AppTheme.scrollBehavior() : null,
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

  /// 箭头当前的旋转值（0 = 朝下/收起，0.5 = 朝上/展开）。
  ///
  /// 读 `RotationTransition.turns` 而不是 `AnimatedRotation.turns`：前者是
  /// **动画中的实际值**，后者只是目标值，钉不住"有没有真的在播"。
  double chevronTurns(WidgetTester tester) => tester
      .widget<RotationTransition>(
        find.descendant(
          of: find.byType(AppChevronFlip),
          matching: find.byType(RotationTransition),
        ),
      )
      .turns
      .value;

  /// 卡片自己那个滚动视口的位置。
  ///
  /// 外层页面也有一个 `Scrollable`（宿主是 `SingleChildScrollView`），所以不能
  /// 按"第几个"取，得按 `LifeTodoCard` 内部找。
  ScrollPosition cardPosition(WidgetTester tester) => tester
      .state<ScrollableState>(
        find.descendant(
          of: find.byType(LifeTodoCard),
          matching: find.byType(Scrollable),
        ),
      )
      .position;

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

  testWidgets('点右上角箭头 → 展开；再点 → 收起', (tester) async {
    final opened = <String>[];
    await pump(tester, opened: opened);
    final collapsed = cardHeight(tester);

    await tester.tap(find.byType(AppChevronButton));
    await tester.pumpAndSettle();
    final expanded = cardHeight(tester);
    expect(expanded, greaterThan(collapsed), reason: '点箭头往下展开');
    expect(opened, isEmpty);

    await tester.tap(find.byType(AppChevronButton));
    await tester.pumpAndSettle();
    expect(cardHeight(tester), closeTo(collapsed, 0.5));
    expect(opened, isEmpty);
  });

  testWidgets('标题行不再是展开入口（只有右上角那颗箭头是）', (tester) async {
    final opened = <String>[];
    await pump(tester, opened: opened);
    final collapsed = cardHeight(tester);

    await tester.tap(find.text('待办事项'));
    await tester.pumpAndSettle();
    expect(cardHeight(tester), closeTo(collapsed, 0.5), reason: '标题点了不展开');

    // 计数也在标题行上，同样不响应
    await tester.tap(find.text('6 项'));
    await tester.pumpAndSettle();
    expect(cardHeight(tester), closeTo(collapsed, 0.5));

    // 展开态下点标题行也不该收起
    await tester.tap(find.byType(AppChevronButton));
    await tester.pumpAndSettle();
    final expanded = cardHeight(tester);
    await tester.tap(find.text('待办事项'));
    await tester.pumpAndSettle();
    expect(cardHeight(tester), closeTo(expanded, 0.5));
    expect(opened, isEmpty);
  });

  testWidgets('箭头没有按下柔光：点它只翻转', (tester) async {
    final opened = <String>[];
    await pump(tester, opened: opened);

    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(AppChevronButton)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    final tint = tester
        .widgetList<DecoratedBox>(find.byType(DecoratedBox))
        .where((w) => w.position == DecorationPosition.foreground)
        .toList();
    expect(tint, isEmpty, reason: '展开按钮不该叠按下光影');
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('展开和收回一样快（同一档时长 + 对称曲线）', (tester) async {
    final opened = <String>[];
    await pump(tester, opened: opened);
    final collapsed = cardHeight(tester);

    await tester.tap(find.byType(AppChevronButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    final openMid = cardHeight(tester);
    await tester.pumpAndSettle();
    final expanded = cardHeight(tester);

    await tester.tap(find.byType(AppChevronButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    final closeMid = cardHeight(tester);
    await tester.pumpAndSettle();

    final span = expanded - collapsed;
    final openProgress = (openMid - collapsed) / span;
    final closeProgress = (expanded - closeMid) / span;
    expect(
      openProgress,
      closeTo(0.5, 0.08),
      reason: '240ms 的 easeInOut 在 120ms 时正好一半',
    );
    expect(
      openProgress,
      closeTo(closeProgress, 0.05),
      reason:
          '两个方向同一时刻的进度必须一致。'
          '原先用 easeOut 正向播、反向回放同一条曲线：展开看着一下就开，收回慢半拍',
    );
  });

  testWidgets('箭头每次点击都翻（第二次点也有动画，不是跳过去）', (tester) async {
    final opened = <String>[];
    await pump(tester, opened: opened);
    expect(chevronTurns(tester), 0);

    // 第一次：展开
    await tester.tap(find.byType(AppChevronButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    final opening = chevronTurns(tester);
    expect(opening, greaterThan(0));
    expect(opening, lessThan(0.5), reason: '80ms 时还没翻到位，说明真的在播');
    await tester.pumpAndSettle();
    expect(chevronTurns(tester), closeTo(0.5, 0.001));

    // 第二次：收起。之前这里不播动画（第一下点完就"哑"了）
    await tester.tap(find.byType(AppChevronButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    final closing = chevronTurns(tester);
    expect(closing, lessThan(0.5), reason: '第二次点击也必须从 0.5 往回翻');
    expect(closing, greaterThan(0), reason: '80ms 时还没翻回去，说明真的在播');
    await tester.pumpAndSettle();
    expect(chevronTurns(tester), closeTo(0, 0.001));
  });

  testWidgets('长按箭头也只翻一次（Tooltip 不抢点击）', (tester) async {
    final opened = <String>[];
    await pump(tester, opened: opened);
    final collapsed = cardHeight(tester);

    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(AppChevronButton)),
    );
    // 按住 700ms：`Tooltip` 默认的 longPress 识别器到 500ms 就会宣胜、
    // 把 onTap 判负 —— 那时候"按住再松手"根本不会展开，用户看到的就是
    // "长按之后箭头要再点一下才动、而且翻得慢"。
    await tester.pump(const Duration(milliseconds: 700));
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(chevronTurns(tester), greaterThan(0), reason: '抬手后立刻开始翻');
    expect(chevronTurns(tester), lessThan(0.5), reason: '和单点一样，80ms 时没翻完');
    await tester.pumpAndSettle();
    expect(chevronTurns(tester), closeTo(0.5, 0.001), reason: '长按也是翻一次到展开');
    expect(cardHeight(tester), greaterThan(collapsed));
  });

  testWidgets('行间空隙、标题行下面的留白都不是热区', (tester) async {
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

    // 标题行与第一条之间的那 8px 留白（滚动内容的上内边距）也不是热区
    final title = tester.getRect(find.text('待办事项'));
    await tester.tapAt(Offset(title.center.dx, (title.bottom + row0.top) / 2));
    await tester.pumpAndSettle();
    expect(opened, isEmpty, reason: '标题和第一条之间不响应');
    expect(cardHeight(tester), closeTo(collapsed, 0.5));
  });

  testWidgets('折叠态是个封顶视口：溢出、能滚、滑条只在滚动时出现', (tester) async {
    final opened = <String>[];
    await pump(tester, opened: opened);

    final bar = tester.widget<RawScrollbar>(
      find.descendant(
        of: find.byType(LifeTodoCard),
        matching: find.byType(RawScrollbar),
      ),
    );
    expect(
      bar.thumbVisibility ?? false,
      isFalse,
      reason: '不常显：滚动时才出现（一屏好几张卡各挂一根常显滑条太吵）',
    );

    final position = cardPosition(tester);
    expect(position.maxScrollExtent, greaterThan(0), reason: '折叠态下面还藏着条目');

    // 视口 = 3 条 + 第 4 条露一半：第 4 条在**视口底边**被切开，第 5 条整条在外面。
    //
    // 注意：`getRect` 拿到的是布局矩形（超出视口的部分也照样有尺寸），所以判"切没切"
    // 要和视口底边比，不能和卡片底边比（卡片底下还有一道包边）。
    final row0 = tester.getRect(find.byKey(const ValueKey('todo-row-tron_0')));
    final row3 = tester.getRect(find.byKey(const ValueKey('todo-row-tron_3')));
    final viewportBottom = row0.top + position.viewportDimension;
    expect(
      row3.top,
      lessThan(viewportBottom),
      reason: '第 4 条露出来的那一截就是"还有内容"的提示',
    );
    expect(
      row3.bottom,
      greaterThan(viewportBottom),
      reason: '第 4 条被视口底边切开（不是整条露出来）',
    );
    // 第 5 条以后不在视口里，懒构建不会创建它们——用滚动范围代替 rect 断言
    expect(
      find.byKey(const ValueKey('todo-row-tron_4')),
      findsNothing,
      reason: '视口外的行没被构建（ListView 懒加载）',
    );
    expect(
      position.maxScrollExtent,
      greaterThan(position.viewportDimension * 0.4),
      reason: '下面还压着好几条',
    );
    expect(position.viewportDimension, greaterThan(3 * (row0.height + 8) - 8));

    // 拖动卡片本身就能滚（和签到卡一致，不额外做桌面滚轮）
    await tester.drag(
      find.byKey(const ValueKey('todo-row-tron_0')),
      const Offset(0, -120),
    );
    await tester.pumpAndSettle();
    expect(cardPosition(tester).pixels, greaterThan(0));
    expect(
      tester.getRect(find.text('作业 3')).bottom,
      lessThanOrEqualTo(viewportBottom + 0.5),
      reason: '滚下来之后第 4 条的整行都在视口里了',
    );
  });

  testWidgets('桌面端也只画一根滑条（框架不会补第二根）', (tester) async {
    // 卡片自己挂了 Scrollbar；桌面端 MaterialScrollBehavior 还会自动补一根，
    // 不关掉就是两条重叠的滑条。这里量"卡片里只有一根"。
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      await pump(tester, opened: <String>[]);
      expect(
        find.descendant(
          of: find.byType(LifeTodoCard),
          matching: find.byType(RawScrollbar),
        ),
        findsOneWidget,
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('展开 = 视口抬到内容全高：溢出归零，滑条自然没得画', (tester) async {
    final opened = <String>[];
    await pump(tester, opened: opened);
    final collapsed = cardHeight(tester);
    expect(cardPosition(tester).maxScrollExtent, greaterThan(0));

    await tester.tap(find.byType(AppChevronButton));
    await tester.pumpAndSettle();

    expect(
      cardPosition(tester).maxScrollExtent,
      0,
      reason: '视口 == 内容：没有可滚的东西，滑条不需要"展开时隐藏"这套逻辑',
    );
    expect(cardHeight(tester), greaterThan(collapsed));
    expect(find.text('作业 5'), findsOneWidget);
  });

  testWidgets('展开时滚动位置复位到顶部', (tester) async {
    final opened = <String>[];
    await pump(tester, opened: opened);

    await tester.drag(
      find.byKey(const ValueKey('todo-row-tron_0')),
      const Offset(0, -120),
    );
    await tester.pumpAndSettle();
    expect(cardPosition(tester).pixels, greaterThan(0), reason: '先滚到中间');

    await tester.tap(find.byType(AppChevronButton));
    await tester.pumpAndSettle();
    expect(
      cardPosition(tester).pixels,
      0,
      reason: '不复位的话，展开后卡片一边长高一边从第 4 条开始露，看着像跳了一下',
    );
  });

  testWidgets('字号放大后折叠上限跟着长（按实测行高，不写死）', (tester) async {
    final opened = <String>[];
    await pump(tester, opened: opened);
    final normal = cardHeight(tester);
    expect(cardPosition(tester).maxScrollExtent, greaterThan(0));

    // 系统大字：行变高，折叠视口必须跟着长（写死 250 的话只剩两条多露一点）
    await pump(tester, opened: opened, textScale: 1.5);
    expect(
      cardHeight(tester),
      greaterThan(normal * 1.1),
      reason: '折叠高度按实测行高算，字号变大就一起变大',
    );
    expect(
      cardPosition(tester).maxScrollExtent,
      greaterThan(0),
      reason: '仍然有藏在下面的条目',
    );
  });

  testWidgets('滑到底：底部白边只有标题那块的一半', (tester) async {
    final opened = <String>[];
    await pump(tester, opened: opened);
    final card = tester.getRect(find.byType(LifeTodoCard));
    final topGap =
        tester.getRect(find.byKey(const ValueKey('todo-row-tron_0'))).top -
        card.top;

    await tester.drag(
      find.byKey(const ValueKey('todo-row-tron_0')),
      const Offset(0, -4000),
    );
    await tester.pumpAndSettle();

    final last = tester.getRect(find.byKey(const ValueKey('todo-row-tron_5')));
    expect(
      card.bottom - last.bottom,
      closeTo(topGap / 2, 1.5),
      reason: '底部包边取标题那块白的一半：和顶部一样高会显得卡片底下拖着一大块空',
    );
  });

  testWidgets('拉过头最多露 16px，松手回到最高处（BoundedBounce）', (tester) async {
    // 全站 Bouncing 在顶部能把内容拽出 140px；卡片视口只有 ~250px，
    // 140px 会占掉一半高度、露出大片白边，看着像"弹到下面"。
    // 所以这里用带上限的 Bouncing：跟手、滑条离线、松手回弹，但最多 16px。
    final opened = <String>[];
    await pump(tester, opened: opened, appScrollBehavior: true);

    final inner = cardPosition(tester);
    expect(inner.pixels, 0);

    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('todo-row-tron_1'))),
    );
    await gesture.moveBy(const Offset(0, 120));
    await tester.pump();
    await gesture.moveBy(const Offset(0, 200));
    await tester.pump();

    expect(inner.pixels, lessThan(0), reason: '要跟手（否则就没有"压缩"的观感了）');
    expect(
      inner.pixels,
      greaterThanOrEqualTo(-AppBoundedBouncePhysics.maxOverscrollTop - 0.5),
      reason: '越界必须有上限（顶部 32 / 底部 20），不能拽出上百像素',
    );

    await gesture.up();
    await tester.pumpAndSettle();
    expect(inner.pixels, 0, reason: '松手回到最高处');
  });

  testWidgets('待办模块用带上限的 Bouncing，不再依赖 Stretching 指示器', (tester) async {
    await pump(tester, opened: <String>[], appScrollBehavior: true);

    expect(
      tester
          .widget<AppScrollList>(
            find.descendant(
              of: find.byType(LifeTodoCard),
              matching: find.byType(AppScrollList),
            ),
          )
          .physics,
      isA<AppBoundedBouncePhysics>(),
      reason: 'Bouncing 的手感 + 16px 上限；Clamping 在卡片里做不出跟手效果',
    );
  });

  /// 真机上的样子：待办卡在**能滚的**页面列表中间，上下都有别的内容。
  ///
  /// 卡片自己的滚动视图嵌在页面列表里，是页面里的第二个纵向滚动视图——手势
  /// 竞技场只判给最里层那一个，所以"卡片滑到头以后页面还能不能接着滚"必须
  /// 在这个布局下量，套在 `SingleChildScrollView` 里量不出来。
  Future<ScrollPosition> pumpInScrollablePage(
    WidgetTester tester, {
    int count = 8,
  }) async {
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
              LifeTodoCard(
                todos: todos(count),
                cxWorks: const [],
                onOpenTodo: (_) {},
                onOpenCxWork: (_) {},
              ),
              const SizedBox(height: 900),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
  }

  testWidgets('卡片滑到顶再往下拉：位移交给页面，页面接着滚', (tester) async {
    // 原来这里页面是死的：卡片自己越界 32px 以后就不再跟手，手指还按在卡片上
    // （手势在卡片那里），页面既上不去也下不来——表现就是"这一段被锁住"。
    final page = await pumpInScrollablePage(tester);
    page.jumpTo(300);
    await tester.pumpAndSettle();

    final inner = cardPosition(tester);
    expect(inner.pixels, 0, reason: '卡片在顶');

    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('todo-row-tron_1'))),
    );
    await gesture.moveBy(const Offset(0, 40));
    await tester.pump();
    final first = page.pixels;
    await gesture.moveBy(const Offset(0, 40));
    await tester.pump();
    final second = page.pixels;
    await gesture.up();
    await tester.pumpAndSettle();

    expect(first, lessThan(300), reason: '第一下就要交给页面，不能先弹 32px 再卡住');
    expect(second, lessThan(first), reason: '还在一根手指里，页面继续跟手');
    expect(inner.pixels, 0, reason: '位移已经交给页面了，卡片自己不用再越界');
    expect(page.pixels, closeTo(second, 0.5), reason: '松手不再弹回原处（页面是真的滚过去了）');
  });

  testWidgets('卡片滑到底再往上推：位移交给页面，页面接着滚', (tester) async {
    final page = await pumpInScrollablePage(tester);
    page.jumpTo(100);
    await tester.pumpAndSettle();

    final inner = cardPosition(tester);
    inner.jumpTo(inner.maxScrollExtent);
    await tester.pumpAndSettle();

    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('todo-row-tron_4'))),
    );
    await gesture.moveBy(const Offset(0, -40));
    await tester.pump();
    final first = page.pixels;
    await gesture.moveBy(const Offset(0, -40));
    await tester.pump();
    final second = page.pixels;
    await gesture.up();
    await tester.pumpAndSettle();

    expect(first, greaterThan(100), reason: '卡片见底之后页面要接上，不能停在原地');
    expect(second, greaterThan(first));
    expect(inner.pixels, inner.maxScrollExtent, reason: '卡片停在底部，不越界');
    expect(page.pixels, closeTo(second, 0.5));
  });

  testWidgets('卡片见底后甩一下：松手之后页面继续滑（惯性也交出去）', (tester) async {
    // 只有位移交接的话，"跟手跟到一半松手"页面会立刻停住。甩动速度必须一起交，
    // 不然手掌一抬，页面就像撞墙。
    final page = await pumpInScrollablePage(tester);
    page.jumpTo(100);
    await tester.pumpAndSettle();

    final inner = cardPosition(tester);
    inner.jumpTo(inner.maxScrollExtent);
    await tester.pumpAndSettle();

    await tester.fling(
      find.byKey(const ValueKey('todo-row-tron_4')),
      const Offset(0, -60),
      1200,
    );
    final atRelease = page.pixels;
    await tester.pumpAndSettle();

    expect(atRelease, greaterThan(100), reason: '拖动阶段已经交给页面');
    expect(page.pixels, greaterThan(atRelease), reason: '松手后惯性还在页面这一侧');
    expect(inner.pixels, inner.maxScrollExtent, reason: '卡片停在自己底部，不再动');
  });

  testWidgets('展开后卡片没有溢出：拖在卡片上照样滚页面', (tester) async {
    // 展开态 `maxScrollExtent == 0`：卡片自己一点都滚不动，拖动必须整段交给页面，
    // 不然"展开以后整张卡变成一块死区"。
    final page = await pumpInScrollablePage(tester);
    page.jumpTo(300);
    await tester.pumpAndSettle();

    await tester.tap(find.byType(AppChevronButton));
    await tester.pumpAndSettle();
    expect(cardPosition(tester).maxScrollExtent, 0);

    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('todo-row-tron_1'))),
    );
    // 展开态卡片自己装不下手势（`shouldAcceptUserOffset` 判 pixels==0 且无溢出），
    // 拖动直接落到外层页面：开头那一下会被触摸 slop 吃掉，属于页面自己的手感。
    await gesture.moveBy(const Offset(0, -40));
    await tester.pump();
    await gesture.moveBy(const Offset(0, -40));
    await tester.pump();
    final moved = page.pixels;
    await gesture.up();
    await tester.pumpAndSettle();

    expect(moved, greaterThan(300), reason: '拖动交给页面');
    expect(cardPosition(tester).pixels, 0, reason: '卡片自己没得滚，也不该被拽出去');
  });

  testWidgets('页面也到顶了：卡片自己越界回弹，页面不乱动', (tester) async {
    // 交接只在"外层还有得滚"时发生；外层到顶到底就退回卡片内的越界手感，
    // 否则越界量会跑到页面上、松手没人收回。
    final page = await pumpInScrollablePage(tester);
    expect(page.pixels, 0, reason: '页面在顶');

    final inner = cardPosition(tester);
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('todo-row-tron_1'))),
    );
    await gesture.moveBy(const Offset(0, 60));
    await tester.pump();

    expect(page.pixels, 0, reason: '页面没得滚，一点都不能动');
    expect(inner.pixels, lessThan(0), reason: '卡片自己跟手越界，给"到头了"的反馈');
    expect(
      inner.pixels,
      greaterThanOrEqualTo(-AppBoundedBouncePhysics.maxOverscrollTop - 0.5),
      reason: '越界仍然有上限',
    );

    await gesture.up();
    await tester.pumpAndSettle();
    expect(inner.pixels, 0);
    expect(page.pixels, 0);
  });

  testWidgets('顶部越界后不松手直接反向往上推：先把卡片自己拉回 0，再滚页面', (tester) async {
    final page = await pumpInScrollablePage(tester);
    final inner = cardPosition(tester);

    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('todo-row-tron_1'))),
    );
    // 先往下拉出顶部越界
    await gesture.moveBy(const Offset(0, 60));
    await tester.pump();
    expect(inner.pixels, lessThan(0));
    expect(page.pixels, 0);

    // 不松手直接反向往上推一个小距离：优先消除卡片自身的越界，页面不该抢滚
    await gesture.moveBy(const Offset(0, -10));
    await tester.pump();
    expect(page.pixels, 0, reason: '卡片还在越界中，往回推必须先消化卡片自身越界，不能让页面先动');
    expect(inner.pixels, lessThanOrEqualTo(0));

    // 继续往上推，把卡片拉回 0 以后才轮到卡片/页面正常滚动
    await gesture.moveBy(const Offset(0, -80));
    await tester.pump();
    expect(inner.pixels, greaterThanOrEqualTo(0));

    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('滚到很下面再刷新，折叠高度不塌（不退回兜底行高）', (tester) async {
    // 懒构建会回收视口外的行。第一条离得足够远时（cacheExtent 之外）量不到它，
    // 如果这时退回兜底值 65，大字号下 cap 会突然按 65 算，卡片高度塌一下。
    final opened = <String>[];
    await pump(tester, opened: opened, textScale: 1.5, count: 20);
    final before = cardHeight(tester);

    await tester.drag(
      find.byKey(const ValueKey('todo-row-tron_0')),
      const Offset(0, -900),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('todo-row-tron_0')),
      findsNothing,
      reason: '第一条离视口足够远，已经被回收',
    );

    // 多一条 → didUpdateWidget → 重测（此时第一条不在树上）
    await pump(tester, opened: opened, textScale: 1.5, count: 21);
    expect(
      cardHeight(tester),
      closeTo(before, 1),
      reason: '行高沿用上一次的实测值，折叠高度不该变',
    );
  });

  testWidgets('按住行超过长按时长再拖，仍然能滚（Tooltip 不抢手势）', (tester) async {
    await pump(tester, opened: <String>[], appScrollBehavior: true);
    final position = cardPosition(tester);

    // 行带 tooltip；默认 triggerMode 是 longPress，按住 500ms 后它的识别器会
    // 赢下手势竞技场，拖动直接失效（空白处没有 tooltip，所以只有按在行上才有）。
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('todo-row-tron_1'))),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.moveBy(const Offset(0, -60));
    await tester.pump();
    final moved = position.pixels;
    await gesture.up();
    await tester.pumpAndSettle();

    expect(
      moved,
      greaterThan(0),
      reason: 'Tooltip 必须 manual，否则长按之后拖不动——就是"按在作业条上会被锁住"',
    );
  });

  testWidgets('从行上按住再拖：第一下就能滚动，不会被行"锁住"', (tester) async {
    await pump(tester, opened: <String>[], appScrollBehavior: true);
    final position = cardPosition(tester);

    // 落在作业行上按住一会儿再拖：行里的 AppPressable 只挂 tap（Listener 不进
    // 手势竞技场），不应该抢走滚动；这里钉住"第一帧就有位移"。
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('todo-row-tron_1'))),
    );
    await tester.pump(const Duration(milliseconds: 150));
    await gesture.moveBy(const Offset(0, -25));
    await tester.pump();
    final first = position.pixels;
    await gesture.moveBy(const Offset(0, -25));
    await tester.pump();
    final second = position.pixels;
    await gesture.up();
    await tester.pumpAndSettle();

    expect(
      first,
      greaterThan(0),
      reason:
          '第一下就要跟手：Bouncing 在贴边时会把"离开边界"的那一帧也阻尼掉，'
          '卡片视口小，看起来就像被锁住',
    );
    expect(second, greaterThan(first));
  });

  testWidgets('已逾期与已结束的作业、测验、考试均不进待办；剩余分钟级考试排在最前', (tester) async {
    final now = DateTime(2026, 11, 18, 12, 0);
    const course = ChaoxingCourse(
      courseId: '1',
      classId: '1',
      cpi: '1',
      name: '高等数学',
    );
    final todos = <LmsTodo>[
      LmsTodo(
        id: 1,
        title: '一网畅学过期考试',
        courseId: 1,
        courseName: '课程',
        type: 'exam',
        deadline: now.subtract(const Duration(days: 1)),
      ),
      LmsTodo(
        id: 2,
        title: '一网畅学过期测验',
        courseId: 1,
        courseName: '课程',
        type: 'quiz',
        deadline: now.subtract(const Duration(hours: 2)),
      ),
      LmsTodo(
        id: 3,
        title: '一网畅学过期作业',
        courseId: 1,
        courseName: '课程',
        type: 'homework',
        deadline: now.subtract(const Duration(days: 1)),
      ),
      LmsTodo(
        id: 4,
        title: '一网畅学待考',
        courseId: 1,
        courseName: '课程',
        type: 'exam',
        deadline: now.add(const Duration(hours: 5)),
      ),
      LmsTodo(
        id: 5,
        title: '一网畅学待完成作业',
        courseId: 1,
        courseName: '课程',
        type: 'homework',
        deadline: now.add(const Duration(days: 1, hours: 10)),
      ),
    ];
    final works = <ChaoxingWork>[
      ChaoxingWork(
        workId: 'w1',
        title: '学习通缓存过期作业',
        courseName: '高等数学',
        statusText: '未交',
        deadline: '2026-11-17 23:59',
        expired: false,
        deadlineAt: now.subtract(const Duration(hours: 12)),
        taskUrl: 'https://example.com/w1',
      ),
      ChaoxingWork(
        workId: 'w2',
        title: '学习通正常作业',
        courseName: '高等数学',
        statusText: '未交',
        deadline: '2026-11-21 12:00',
        expired: false,
        deadlineAt: now.add(const Duration(days: 3)),
        taskUrl: 'https://example.com/w2',
      ),
    ];
    final exams = <({ChaoxingCourse course, ChaoxingExam exam})>[
      (
        course: course,
        exam: const ChaoxingExam(
          id: 'a',
          title: '学习通已结束',
          status: '已结束',
          remaining: '',
        ),
      ),
      (
        course: course,
        exam: const ChaoxingExam(
          id: 'a2',
          title: '学习通已截止',
          status: '已截止',
          remaining: '',
        ),
      ),
      (
        course: course,
        exam: const ChaoxingExam(
          id: 'a3',
          title: '学习通已完成有分',
          status: '已完成',
          remaining: '剩余 1 天',
          score: '96',
        ),
      ),
      (
        course: course,
        exam: const ChaoxingExam(
          id: 'b',
          title: '学习通45分钟紧急考试',
          status: '待考',
          remaining: '剩余 45 分钟',
        ),
      ),
      (
        course: course,
        exam: const ChaoxingExam(
          id: 'c',
          title: '学习通两天后考试',
          status: '待考',
          remaining: '剩余 1 天 23 小时',
        ),
      ),
      (
        course: course,
        exam: const ChaoxingExam(
          id: 'd',
          title: '学习通无时间考试',
          status: '待考',
          remaining: '',
        ),
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: LifeTodoCard(
              todos: todos,
              cxWorks: works,
              cxExams: exams,
              now: () => now,
              onOpenTodo: (_) {},
              onOpenCxWork: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('6 项'), findsOneWidget);
    expect(find.text('一网畅学过期考试'), findsNothing);
    expect(find.text('一网畅学过期测验'), findsNothing);
    expect(find.text('一网畅学过期作业'), findsNothing);
    expect(find.text('学习通缓存过期作业'), findsNothing);
    expect(find.text('学习通已结束'), findsNothing);
    expect(find.text('学习通已截止'), findsNothing);
    expect(find.text('学习通已完成有分'), findsNothing);

    // 展开全部 6 项后再校验完整顺序：
    await tester.tap(find.byType(AppChevronButton));
    await tester.pumpAndSettle();

    // 验证剩余时间排序：45分钟考试 -> 5小时一网畅学考试 -> 1天10小时作业 -> 1天23小时考试 -> 3天作业 -> 无时间考试
    final orderedTitles = <String>[
      '学习通45分钟紧急考试',
      '一网畅学待考',
      '一网畅学待完成作业',
      '学习通两天后考试',
      '学习通正常作业',
      '学习通无时间考试',
    ];
    for (var i = 0; i < orderedTitles.length - 1; i++) {
      final top = tester.getTopLeft(find.text(orderedTitles[i])).dy;
      final nextTop = tester.getTopLeft(find.text(orderedTitles[i + 1])).dy;
      expect(
        top,
        lessThan(nextTop),
        reason: '${orderedTitles[i]} 应排在 ${orderedTitles[i + 1]} 前面',
      );
    }
  });

  testWidgets('展开动画期间滚动子树不重建（"模块闪烁"的根因）', (tester) async {
    // 之前 ScrollConfiguration / ScrollbarTheme / Scrollbar / 滚动视图都写在
    // `AnimatedBuilder.builder` 里：每帧 `copyWith` 出一个新的 ScrollBehavior，
    // 整棵滚动子树跟着重建，看起来就是模块在闪。现在只有 `ConstrainedBox`
    // 每帧换，滚动视图是同一个实例。
    final opened = <String>[];
    await pump(tester, opened: opened);

    ListView scrollView() => tester.widget<ListView>(
      find.descendant(
        of: find.byType(LifeTodoCard),
        matching: find.byType(ListView),
      ),
    );

    final before = scrollView();
    await tester.tap(find.byType(AppChevronButton));
    await tester.pump();
    // 起帧那一下会 setState（切换 physics / _animating），子树重建一次是应该的；
    // 关键是**之后每帧不能再换**——连续两帧必须是同一个实例。
    await tester.pump(const Duration(milliseconds: 40));
    final mid = scrollView();
    await tester.pump(const Duration(milliseconds: 40));
    expect(
      identical(scrollView(), mid),
      isTrue,
      reason: '动画期间每帧都换一个新的滚动视图 = 整棵滚动子树每帧重建（就是"闪"）',
    );
    expect(identical(mid, before), isFalse, reason: '起帧那一次重建是预期的');
    await tester.pumpAndSettle();
    expect(cardPosition(tester).maxScrollExtent, 0);
  });

  testWidgets('展开有中间帧：视口在长，不是瞬移', (tester) async {
    final opened = <String>[];
    await pump(tester, opened: opened);
    final collapsed = cardHeight(tester);

    await tester.tap(find.byType(AppChevronButton));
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

    await tester.tap(find.byType(AppChevronButton));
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
    expect(find.byType(AppChevronButton), findsNothing);
    // 没有展开入口：点标题行什么也不会发生
    final before = cardHeight(tester);
    await tester.tap(find.text('待办事项'));
    await tester.pumpAndSettle();
    expect(cardHeight(tester), closeTo(before, 0.5));
  });

  testWidgets('跨边界单帧大步滑到顶：卡片精准贴顶 0，超出量交给页面且不阻断惯性', (tester) async {
    final page = await pumpInScrollablePage(tester);
    page.jumpTo(300);
    await tester.pumpAndSettle();

    final inner = cardPosition(tester);
    inner.jumpTo(8);
    await tester.pumpAndSettle();

    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('todo-row-tron_1'))),
    );
    // 跨过 slop
    await gesture.moveBy(const Offset(0, 20));
    await tester.pump();
    // 单帧大步向下滑 40px（其中 8px 贴顶，剩余 ~32px 交给外层）
    await gesture.moveBy(const Offset(0, 40));
    await tester.pump();
    expect(inner.pixels, 0, reason: '卡片必须精准落到 0，不能卡在 pixels=8');
    expect(page.pixels, lessThan(300));

    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('交接拖动期间外层不产生伪 ScrollEndNotification，松手后仅触发一次', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    var outerEndCount = 0;
    final pageCtrl = ScrollController(initialScrollOffset: 300);
    addTearDown(pageCtrl.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        scrollBehavior: AppTheme.scrollBehavior(),
        home: Scaffold(
          body: NotificationListener<ScrollEndNotification>(
            onNotification: (n) {
              if (n.depth == 0) outerEndCount++;
              return false;
            },
            child: ListView(
              controller: pageCtrl,
              physics: kAppListPhysics,
              padding: const EdgeInsets.all(16),
              children: <Widget>[
                const SizedBox(height: 600),
                LifeTodoCard(
                  todos: todos(8),
                  cxWorks: const [],
                  onOpenTodo: (_) {},
                  onOpenCxWork: (_) {},
                ),
                const SizedBox(height: 900),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    outerEndCount = 0;

    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('todo-row-tron_1'))),
    );
    await gesture.moveBy(const Offset(0, 24));
    await tester.pump();
    await gesture.moveBy(const Offset(0, 30));
    await tester.pump();
    await gesture.moveBy(const Offset(0, 30));
    await tester.pump();

    expect(outerEndCount, 0, reason: '拖动未松手前外层不应收到伪 ScrollEndNotification');

    await gesture.up();
    await tester.pumpAndSettle();
    expect(outerEndCount, 1);
  });

  testWidgets('桌面端下卡片到边依然交接给外层页面，且到顶不越界回弹', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      final page = await pumpInScrollablePage(tester);
      page.jumpTo(200);
      await tester.pumpAndSettle();

      final inner = cardPosition(tester);
      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('todo-row-tron_1'))),
      );
      await gesture.moveBy(const Offset(0, 60));
      await tester.pump();
      expect(page.pixels, lessThan(200), reason: '桌面端到边也应交接外层页面');

      page.jumpTo(0);
      await tester.pump();
      await gesture.moveBy(const Offset(0, 60));
      await tester.pump();
      expect(inner.pixels, 0, reason: '桌面端页面到顶后卡片也不越界');

      await gesture.up();
      await tester.pumpAndSettle();
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
