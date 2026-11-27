import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/app_tokens.dart';
import 'package:project_usst/data/lms/todo_api.dart';
import 'package:project_usst/pages/life/widgets/life_course_card.dart';
import 'package:project_usst/widgets/app_pressable.dart';

/// 课程卡右上角的「一网畅学 / 学习通」切换胶囊。
///
/// 两条外观约定都踩过坑：
///  1) 它在**右上角**，且不会因为标题长/字号大被挤到第二行；
///  2) 它是胶囊形，按下时那层柔光必须也是胶囊——`AppPressable` 不传
///     `borderRadius` 时柔光是**直角矩形**，压在胶囊上会露出四个角，
///     看起来像"点了以后多了个方框"。
void main() {
  List<LmsCourseInfo> courses() => <LmsCourseInfo>[
    const LmsCourseInfo(
      id: '1',
      name: '高等数学（下）',
      teacher: '张老师',
      termCode: '2026-2027-1',
    ),
  ];

  Widget host({bool showChaoxing = false, List<LmsCourseInfo>? list}) =>
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          backgroundColor: const Color(0xFFF2F2F5),
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: LifeCourseCard(
              courseInfos: list ?? courses(),
              onOpenCourse: (_) {},
              coursesLoading: false,
              coursesError: null,
              showChaoxingCourses: showChaoxing,
              onToggleSource: () {},
              onRetry: () {},
              onLoginChaoxing: () {},
            ),
          ),
        ),
      );

  /// 切换胶囊：包着「一网畅学 / 学习通」文字的 AppPressable
  Finder switchFinder() =>
      find.ancestor(of: find.text('一网畅学'), matching: find.byType(AppPressable));

  testWidgets('胶囊在右上角：右边缘贴齐卡片内边距，且在第一行', (tester) async {
    await tester.pumpWidget(host());
    await tester.pumpAndSettle();

    final pill = tester.getRect(switchFinder());
    final title = tester.getRect(find.text('课程信息'));
    final card = tester.getRect(find.byType(LifeCourseCard));

    // 和标题同一行
    expect(pill.center.dy, closeTo(title.center.dy, 6));
    // 比标题靠右很多（钉在右上角，不是排在标题后面）
    expect(pill.left, greaterThan(title.right));
    // 右边缘贴齐卡片内边距（卡片 padding 是 16）
    expect(pill.right, closeTo(card.right - 16, 1.5));
    // 上边缘靠近卡片顶部（第一行，不是第二行）
    expect(pill.top - card.top, lessThan(40));
  });

  testWidgets('切源按钮形状 + 按下柔光都是 sm 圆角矩形（不能是直角方框）', (tester) async {
    await tester.pumpWidget(host());
    await tester.pumpAndSettle();

    // 在外层 AppPressable 之前，找到承载按钮底色的那个 Container
    final box = tester.widgetList<Container>(
      find.descendant(of: switchFinder(), matching: find.byType(Container)),
    );
    final capsule = box.firstWhere(
      (c) =>
          c.decoration is BoxDecoration &&
          (c.decoration! as BoxDecoration).color != null,
    );
    final decoration = capsule.decoration! as BoxDecoration;
    expect(
      decoration.borderRadius,
      BorderRadius.circular(AppRadius.sm),
      reason: '卡内切源按钮应为 sm 圆角矩形',
    );

    final pressable = tester.widget<AppPressable>(switchFinder());
    expect(
      pressable.borderRadius,
      BorderRadius.circular(AppRadius.sm),
      reason: '柔光层必须按同一个圆角裁，否则按下会露出直角方框',
    );
  });

  testWidgets('按下出现柔光，抬起消失', (tester) async {
    await tester.pumpWidget(host());
    await tester.pumpAndSettle();

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('一网畅学')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 220));

    final glow = tester
        .widgetList<DecoratedBox>(find.byType(DecoratedBox))
        .where((d) => d.position == DecorationPosition.foreground)
        .map((d) => d.decoration)
        .whereType<BoxDecoration>()
        .toList();
    expect(glow, isNotEmpty, reason: '按下要有柔光');
    expect(
      glow.first.borderRadius,
      BorderRadius.circular(AppRadius.sm),
      reason: '柔光的圆角要跟按钮一致',
    );

    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('学习通模式：文案换成学习通，仍然在右上角', (tester) async {
    await tester.pumpWidget(host(showChaoxing: true));
    await tester.pumpAndSettle();

    expect(find.text('学习通'), findsOneWidget);
    expect(find.text('一网畅学'), findsNothing);
    final pill = tester.getRect(
      find.ancestor(of: find.text('学习通'), matching: find.byType(AppPressable)),
    );
    final title = tester.getRect(find.text('课程信息'));
    expect(pill.center.dy, closeTo(title.center.dy, 6));
  });
  testWidgets('切源时胶囊宽度不变（不做宽度动画，避免"撑开再缩回"）', (tester) async {
    var showChaoxing = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          backgroundColor: const Color(0xFFF2F2F5),
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: StatefulBuilder(
              builder: (context, setState) => LifeCourseCard(
                courseInfos: courses(),
                onOpenCourse: (_) {},
                coursesLoading: false,
                coursesError: null,
                showChaoxingCourses: showChaoxing,
                onToggleSource: () => setState(() => showChaoxing = true),
                onRetry: () {},
                onLoginChaoxing: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 胶囊本体：AnimatedContainer 的祖先 AppPressable（两态都在树上，finder 稳定）
    Finder pill() => find
        .ancestor(
          of: find.byType(AnimatedContainer),
          matching: find.byType(AppPressable),
        )
        .first;

    final before = tester.getSize(pill()).width;
    await tester.tap(find.text('一网畅学'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    final mid = tester.getSize(pill()).width;
    await tester.pumpAndSettle();
    final after = tester.getSize(pill()).width;

    expect(mid, closeTo(before, 0.5), reason: '过渡中宽度不该被撑开');
    expect(after, closeTo(before, 0.5), reason: '切换后宽度应与原来一致');
  });

  testWidgets('桌面端支持翻页按钮与鼠标滚轮横向滚动课程卡片', (tester) async {
    tester.view.physicalSize = const Size(420, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final many = <LmsCourseInfo>[
      for (var i = 1; i <= 8; i++)
        LmsCourseInfo(
          id: '$i',
          name: '课程 $i',
          teacher: '教师 $i',
          termCode: '2026-2027-1',
        ),
    ];

    await tester.pumpWidget(host(list: many));
    await tester.pumpAndSettle();

    expect(find.text('课程 8'), findsNothing);
    expect(find.byTooltip('向右滚动'), findsOneWidget);

    await tester.tap(find.byTooltip('向右滚动'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('向左滚动'), findsOneWidget);

    final listCenter = tester.getCenter(find.byType(ListView));
    // 普通纵向滚轮不应劫持横向条带
    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: listCenter,
        scrollDelta: const Offset(0, 1200),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('课程 8'), findsNothing);

    // 按住 Shift + 滚轮可横向滚动
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    try {
      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: listCenter,
          scrollDelta: const Offset(0, 1200),
        ),
      );
      await tester.pumpAndSettle();
    } finally {
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    }
    expect(find.text('课程 8'), findsOneWidget);

    // 原生横向滚轮可滚回起点
    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: listCenter,
        scrollDelta: const Offset(-1200, 0),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('课程 1'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('桌面端开启移除动画时点击翻页箭头不抛断言且直接滚动', (tester) async {
    tester.view.physicalSize = const Size(420, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final many = <LmsCourseInfo>[
      for (var i = 1; i <= 8; i++)
        LmsCourseInfo(
          id: '$i',
          name: '课程 $i',
          teacher: '教师 $i',
          termCode: '2026-2027-1',
        ),
    ];

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: host(list: many),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('课程 8'), findsNothing);
    await tester.tap(find.byTooltip('向右滚动'));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byTooltip('向左滚动'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('桌面端容器从宽变窄再变宽时左右箭头按 ScrollMetrics 自动显隐', (tester) async {
    tester.view.physicalSize = const Size(1200, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final list = <LmsCourseInfo>[
      for (var i = 1; i <= 4; i++)
        LmsCourseInfo(
          id: '$i',
          name: '课程 $i',
          teacher: '教师 $i',
          termCode: '2026-2027-1',
        ),
    ];

    await tester.pumpWidget(host(list: list));
    await tester.pumpAndSettle();
    expect(find.byTooltip('向右滚动'), findsNothing);

    tester.view.physicalSize = const Size(380, 600);
    await tester.pumpAndSettle();
    expect(find.byTooltip('向右滚动'), findsOneWidget);

    tester.view.physicalSize = const Size(1200, 600);
    await tester.pumpAndSettle();
    expect(find.byTooltip('向右滚动'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
