import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/app_tokens.dart';
import 'package:project_usst/widgets/app_chevron.dart';
import 'package:project_usst/widgets/app_disclosure.dart';
import 'package:project_usst/widgets/app_motion.dart';
import 'package:project_usst/widgets/app_surfaces.dart';

/// 课程章节的折叠分区（`AppDisclosureSection`）：学习通和一网畅学共用的一份。
///
/// 之前两个页面各写一套 `ExpansionTile`（序号块/标题/计数三处都不一样，且行
/// 没有按压反馈），这里钉住统一后的行为：
///   * 标题行可点、有按压反馈；行也可点、有按压反馈；
///   * 收起态的行点不到（SizeTransition 裁到 0 高度）；
///   * 展开和收回同一档时长 + 对称曲线；
///   * 列表的上下留白在滚动视图**外面**（桌面滑条轨道才能和第一张卡片对齐）。
void main() {
  /// 单张分区卡要挂在可滚动的宿主里：`Scaffold.body` 直接给 `Column` 的是
  /// 定高的约束，卡片会被拉满整屏（高度恒为视口高，量不出展开与否）。
  Future<void> hostSection(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpace.md),
            child: child,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// 宿主 + 点开标题行。
  ///
  /// 生产代码里进课程不再自动展开第一个分区，所以测试也走「点击」这条路——
  /// 之前那个只有测试在用的 `initiallyExpanded` 参数已经删了。
  Future<void> hostExpanded(WidgetTester tester, Widget child) async {
    await hostSection(tester, child);
    await tester.tap(find.byType(AppChevronFlip).first);
    await tester.pumpAndSettle();
  }

  Future<void> hostList(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(body: child),
      ),
    );
    await tester.pumpAndSettle();
  }

  AppDisclosureSection section({
    void Function(String title)? onOpen,
    String? number,
    String? meta,
  }) {
    return AppDisclosureSection(
      index: 1,
      title: '第一单元 绪论',
      countLabel: '3 个章节',
      children: <Widget>[
        for (var i = 0; i < 3; i++)
          AppDisclosureRow(
            number: number,
            meta: meta,
            title: '小节 $i',
            onTap: onOpen == null ? null : () => onOpen('小节 $i'),
          ),
      ],
    );
  }

  double sectionHeight(WidgetTester tester) =>
      tester.getSize(find.byType(AppDisclosureSection)).height;

  testWidgets('标题行：序号 + 标题 + 「N 个章节」+ 箭头', (tester) async {
    await hostExpanded(tester, section());
    expect(find.text('1'), findsOneWidget, reason: '序号块');
    expect(find.text('第一单元 绪论'), findsOneWidget);
    expect(find.text('3 个章节'), findsOneWidget);
    expect(find.byType(AppChevronFlip), findsOneWidget);
    expect(find.text('小节 0'), findsOneWidget);
  });

  testWidgets('点标题行展开/收起；行只在展开时能点', (tester) async {
    final opened = <String>[];
    await hostSection(tester, section(onOpen: opened.add));
    final collapsed = sectionHeight(tester);

    // 收起态：行根本不在树上（更彻底地"点不到"，也不再白布局）
    expect(find.text('小节 1'), findsNothing, reason: '收起态的行被摘掉了，既看不见也点不到');

    await tester.tap(find.text('第一单元 绪论'));
    await tester.pumpAndSettle();
    expect(sectionHeight(tester), greaterThan(collapsed));
    expect(find.text('小节 1'), findsOneWidget);

    await tester.tap(find.text('小节 1'));
    await tester.pumpAndSettle();
    expect(opened, <String>['小节 1']);

    await tester.tap(find.text('第一单元 绪论'));
    await tester.pumpAndSettle();
    expect(sectionHeight(tester), closeTo(collapsed, 0.5));
  });

  testWidgets('标题行和行都有按压反馈：柔光 + 只缩内容', (tester) async {
    await hostExpanded(tester, section(onOpen: (_) {}));

    Future<void> press(Finder target) async {
      final gesture = await tester.startGesture(tester.getCenter(target));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      final gradients = tester
          .widgetList<DecoratedBox>(find.byType(DecoratedBox))
          .where((w) => w.position == DecorationPosition.foreground)
          .map((w) => (w.decoration as BoxDecoration).gradient)
          .whereType<Gradient>()
          .toList();
      expect(gradients, isNotEmpty, reason: '按下应当出现柔光（原来这两个平台都没有）');
      final scale = tester
          .widgetList<AnimatedScale>(find.byType(AnimatedScale))
          .map((w) => w.scale)
          .where((s) => s < 1)
          .toList();
      expect(scale, isNotEmpty);
      expect(scale.first, closeTo(AppMotion.pressScaleRow, 0.001));
      await gesture.up();
      await tester.pumpAndSettle();
    }

    // 先按行、再按标题行：抬手那一下就是一次点击——标题行的点击会收起面板，
    // 收起之后行就被裁到 0 高度、点不到了。
    await press(find.text('小节 0'));
    await press(find.text('第一单元 绪论'));
  });

  testWidgets('展开和收回一样快（同一档时长 + 对称曲线）', (tester) async {
    await hostSection(tester, section());
    final collapsed = sectionHeight(tester);

    await tester.tap(find.text('第一单元 绪论'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    final openMid = sectionHeight(tester);
    await tester.pumpAndSettle();
    final expanded = sectionHeight(tester);

    await tester.tap(find.text('第一单元 绪论'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    final closeMid = sectionHeight(tester);
    await tester.pumpAndSettle();

    final span = expanded - collapsed;
    final openProgress = (openMid - collapsed) / span;
    final closeProgress = (expanded - closeMid) / span;
    expect(openProgress, closeTo(0.5, 0.08));
    expect(
      openProgress,
      closeTo(closeProgress, 0.05),
      reason: '面板原来用 easeOut：正向"一下就开"、反向回放"慢半拍"',
    );
  });

  testWidgets('两个平台的行元信息落在同一格：序号 / 类型标签 / 状态图标', (tester) async {
    await hostExpanded(
      tester,
      AppDisclosureSection(
        index: 2,
        title: '模块二',
        countLabel: '2 个章节',
        children: <Widget>[
          AppDisclosureRow(
            number: '2.1',
            title: '学习通的章节',
            statusIcon: const Icon(Icons.check_circle, size: 16),
          ),
          AppDisclosureRow(
            title: '一网畅学的内容',
            meta: '视频',
            statusIcon: const Icon(Icons.radio_button_unchecked, size: 16),
          ),
        ],
      ),
    );

    expect(find.text('2.1'), findsOneWidget);
    expect(find.text('学习通的章节'), findsOneWidget);
    expect(find.text('视频'), findsOneWidget);
    expect(find.byType(AppTag), findsOneWidget, reason: '类型标签只给带 meta 的那行');
    // 两行都带状态图标
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    expect(find.byIcon(Icons.radio_button_unchecked), findsOneWidget);
  });

  testWidgets('目录是一整块面板：滑条轨道 == 卡片内框', (tester) async {
    await hostList(
      tester,
      AppDisclosureList(
        itemCount: 6,
        itemBuilder: (context, i) => AppDisclosureSection(
          index: i + 1,
          title: '单元 ${i + 1}',
          countLabel: '2 个章节',
          children: <Widget>[AppDisclosureRow(title: '小节 ${i + 1}.1')],
        ),
      ),
    );

    final list = tester.widget<ListView>(find.byType(ListView));
    expect(
      list.padding,
      EdgeInsets.zero,
      reason: '面板自己不设内边距：轨道要等于卡片内框，滑条长度才等于视口占比',
    );

    // 面板：白底 + 卡片圆角 + 裁剪（圆角把滑条两端切掉 = "嵌进去"）
    final panel = tester.widget<Material>(
      find
          .ancestor(of: find.byType(ListView), matching: find.byType(Material))
          .first,
    );
    expect(panel.clipBehavior, Clip.antiAlias);
    expect(panel.borderRadius, BorderRadius.circular(AppRadius.card));

    // 页面留白在面板外面（页面底色上那圈缝）
    final pagePadding = tester.widget<Padding>(
      find
          .ancestor(
            of: find.byType(Material).last,
            matching: find.byType(Padding),
          )
          .first,
    );
    expect(pagePadding.padding, AppDisclosureList.pageInsets);
  });

  testWidgets('桌面端：滑条嵌在卡片里，贴右边 0 间隙，长度按视口占比', (tester) async {
    // 桌面端由 `MaterialScrollBehavior.buildScrollbar` 自动补纵向滑条，轨道就是
    // 滚动视口。要让滑条"嵌在卡片里"而不是"压在卡片上/悬在卡片外"，只有一条路：
    // 面板自己不设内边距、列表 padding 为 0，轨道 == 卡片内框，圆角再把两端裁掉。
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      await hostList(
        tester,
        AppDisclosureList(
          itemCount: 30,
          itemBuilder: (context, i) => AppDisclosureSection(
            index: i + 1,
            title: '单元 ${i + 1}',
            countLabel: '2 个章节',
            children: <Widget>[AppDisclosureRow(title: '小节 ${i + 1}.1')],
          ),
        ),
      );

      final scrollbar = find.byType(RawScrollbar);
      expect(scrollbar, findsOneWidget, reason: '面板自己挂的那根（不是框架自动补的）');
      final track = tester.getRect(scrollbar);
      final viewport = tester.getRect(find.byType(ListView));
      expect(track, viewport, reason: '轨道 == 滚动视口 == 卡片内框');

      final theme = tester.widget<ScrollbarTheme>(find.byType(ScrollbarTheme));
      expect(
        theme.data.crossAxisMargin,
        AppScrollbar.inset,
        reason: '横向贴边：滑条压在卡片最右端',
      );
      expect(
        theme.data.mainAxisMargin,
        AppScrollbar.cardInset,
        reason:
            '上下各缩 12：贴着卡片顶/底边会被圆角把头尾切掉，'
            '缩进来正好和第一行/最后一行的文字对齐',
      );
      expect(theme.data.thickness?.resolve(<WidgetState>{}), 3);
      expect(theme.data.minThumbLength, AppScrollbar.minThumbLength);

      // 视口比内容矮 → 真的有得滚，滑条才有长度可言
      final position = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      expect(position.maxScrollExtent, greaterThan(0));
      expect(
        position.viewportDimension,
        lessThan(position.maxScrollExtent + position.viewportDimension),
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('手机端也有滑条（框架只在桌面端自动补，面板得自己挂）', (tester) async {
    // 这一条故意不开 `debugDefaultTargetPlatformOverride`：测试默认平台是 Android，
    // 而 `MaterialScrollBehavior` 只给桌面端补 Scrollbar——面板要是靠框架那根，
    // 手机上就永远没有滑条。
    await hostList(
      tester,
      AppDisclosureList(
        itemCount: 30,
        itemBuilder: (context, i) => AppDisclosureSection(
          index: i + 1,
          title: '单元 ${i + 1}',
          countLabel: '2 个章节',
          children: <Widget>[AppDisclosureRow(title: '小节 ${i + 1}.1')],
        ),
      ),
    );

    expect(
      find.byType(RawScrollbar),
      findsOneWidget,
      reason: '面板自己挂的那一根，跟平台无关',
    );
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    expect(position.maxScrollExtent, greaterThan(0));
  });

  testWidgets('章节少的课：面板收缩到内容，展开分区时面板跟着长', (tester) async {
    // 3 个分区 × 2 行：内容远不满一屏。之前面板被拉满整屏，底下拖一大片空白。
    await hostList(
      tester,
      AppDisclosureList(
        itemCount: 3,
        itemBuilder: (context, i) => AppDisclosureSection(
          index: i + 1,
          title: '单元 ${i + 1}',
          countLabel: '2 个章节',
          children: <Widget>[
            AppDisclosureRow(title: '小节 ${i + 1}.1'),
            AppDisclosureRow(title: '小节 ${i + 1}.2'),
          ],
        ),
      ),
    );

    double panelHeight() => tester
        .getSize(
          find.descendant(
            of: find.byType(AppDisclosureList),
            matching: find.byType(Material),
          ),
        )
        .height;
    final viewport = tester.getSize(find.byType(Scaffold)).height;

    final collapsed = panelHeight();
    expect(
      collapsed,
      lessThan(viewport - 40),
      reason: '内容不满一屏时，面板底部收缩到最后一行，而不是拉满整屏',
    );
    expect(
      collapsed,
      closeTo(tester.getSize(find.byType(ListView)).height, 0.5),
      reason: '面板高度 == 列表内容高度（shrinkWrap）',
    );

    // 展开第一个分区 → 面板变高；再收起 → 回到原高度
    await tester.tap(find.text('单元 1'));
    await tester.pumpAndSettle();
    expect(panelHeight(), greaterThan(collapsed));
    await tester.tap(find.text('单元 1'));
    await tester.pumpAndSettle();
    expect(panelHeight(), closeTo(collapsed, 0.5));
  });

  testWidgets('放进 TabBarView 也会收缩（紧约束下 Align 兜住）', (tester) async {
    // 之前只在 `Scaffold(body:)` 里测过——那里给的是松约束，缩得回去。
    // 真机上 TabBarView 给子页的是**紧约束**（整屏高），Material 被拉满，
    // `shrinkWrap` 白写：章节少的课就是一整块白纸 + 没有滑条。
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: DefaultTabController(
          length: 2,
          child: Scaffold(
            appBar: AppBar(
              bottom: const TabBar(
                tabs: <Widget>[
                  Tab(text: '章节'),
                  Tab(text: '作业'),
                ],
              ),
            ),
            body: TabBarView(
              children: <Widget>[
                AppDisclosureList(
                  itemCount: 3,
                  itemBuilder: (context, i) => AppDisclosureSection(
                    index: i + 1,
                    title: '单元 ${i + 1}',
                    countLabel: '2 个章节',
                    children: <Widget>[
                      AppDisclosureRow(title: '小节 ${i + 1}.1'),
                    ],
                  ),
                ),
                const Center(child: Text('作业')),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final panel = tester.getSize(
      find.descendant(
        of: find.byType(AppDisclosureList),
        matching: find.byType(Material),
      ),
    );
    expect(
      panel.height,
      closeTo(tester.getSize(find.byType(ListView)).height, 0.5),
      reason: '面板高度 == 内容高度',
    );
    expect(
      panel.height,
      lessThan(tester.getSize(find.byType(TabBarView)).height - 100),
      reason: '3 个折叠的分区撑不满一屏，面板不该被拉满',
    );
  });

  testWidgets('行副标题：描述 / 附件名，最多两行', (tester) async {
    await hostExpanded(
      tester,
      AppDisclosureSection(
        index: 1,
        title: '模块一',
        countLabel: '2 个章节',
        children: <Widget>[
          AppDisclosureRow(
            title: '第1章 电路分析的基本定律',
            subtitle: '第1章  电路分析的基本定律.pdf',
            meta: '资料',
          ),
          const AppDisclosureRow(title: '没有副标题的一行'),
        ],
      ),
    );

    final subtitle = find.text('第1章  电路分析的基本定律.pdf');
    expect(subtitle, findsOneWidget, reason: '单个附件时副标题就是文件名');
    final text = tester.widget<Text>(subtitle);
    expect(text.maxLines, 2);
    expect(
      tester.getRect(subtitle).top,
      greaterThan(tester.getRect(find.text('第1章 电路分析的基本定律')).bottom),
      reason: '副标题在标题下面，不是并排',
    );
  });

  testWidgets('外部控制 expanded=true 时自动展开章节，行支持二级就地展开', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(
          body: AppDisclosureSection(
            index: 1,
            title: '第一章',
            expanded: true,
            children: <Widget>[
              AppDisclosureRow(
                title: '1.1 课件',
                expandable: true,
                expanded: true,
                expandedChild: Text('内联附件：讲义.pdf'),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('1.1 课件'), findsOneWidget);
    expect(find.text('内联附件：讲义.pdf'), findsOneWidget);
  });
}
