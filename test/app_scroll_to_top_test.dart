import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphor_icons/phosphor_icons.dart';
import 'package:project_usst/app_palette.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/data/models.dart';
import 'package:project_usst/data/notice_source.dart';
import 'package:project_usst/pages/home_page.dart';
import 'package:project_usst/widgets/app_disclosure.dart';
import 'package:project_usst/widgets/app_scroll_list.dart';
import 'package:project_usst/widgets/app_scroll_to_top.dart';

class _ManyNoticeSource implements NoticeSource {
  const _ManyNoticeSource(this.count);

  final int count;

  @override
  Future<NoticeFeed> fetch({bool force = false}) async => NoticeFeed(
    notices: <Notice>[
      for (var i = 0; i < count; i++)
        Notice(
          dept: '教务处',
          kind: '通知',
          title: '第 $i 条通知',
          publishedAt: DateTime(2026, 11, 18).subtract(Duration(hours: i)),
        ),
    ],
  );
}

void main() {
  testWidgets('未超阈值隐藏，下拉超过阈值后以主题色圆钮浮现，点击回顶后自动收起', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final controller = ScrollController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: AppScrollList(
            controller: controller,
            scrollToTop: true,
            itemCount: 80,
            itemBuilder: (_, i) => SizedBox(height: 60, child: Text('条目 $i')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byTooltip('返回顶部'), findsNothing);

    // 滚动超过 480 阈值
    controller.jumpTo(700);
    await tester.pumpAndSettle();

    final button = find.byTooltip('返回顶部');
    expect(button, findsOneWidget);
    expect(tester.getSize(button).width, greaterThanOrEqualTo(44));
    expect(tester.getSize(button).height, greaterThanOrEqualTo(44));
    final icon = tester.widget<Icon>(
      find.byIcon(PhosphorIconsRegular.arrowLineUp),
    );
    expect(icon.color, tester.element(button).palette.usstRedText);

    // 点击返回顶部并稳定后自动收起
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(controller.offset, closeTo(0, 0.5));
    expect(find.byTooltip('返回顶部'), findsNothing);
  });

  testWidgets('深滚（> 1500px）与移除动画模式下均可一键回顶', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: AppScrollList(
            controller: controller,
            scrollToTop: true,
            itemCount: 150,
            itemBuilder: (_, i) => SizedBox(height: 60, child: Text('深条目 $i')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    controller.jumpTo(3200);
    await tester.pumpAndSettle();
    expect(find.byTooltip('返回顶部'), findsOneWidget);

    await tester.tap(find.byTooltip('返回顶部'));
    await tester.pumpAndSettle();
    expect(controller.offset, closeTo(0, 0.5));
    expect(find.byTooltip('返回顶部'), findsNothing);

    // 移除动画模式一帧直接跳回顶部
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: AppScrollList(
              controller: controller,
              scrollToTop: true,
              itemCount: 150,
              itemBuilder: (_, i) =>
                  SizedBox(height: 60, child: Text('深条目 $i')),
            ),
          ),
        ),
      ),
    );
    controller.jumpTo(2000);
    await tester.pump();
    await tester.tap(find.byTooltip('返回顶部'));
    await tester.pump();
    expect(controller.offset, 0);
  });

  testWidgets('AppDisclosureList 与信息页滚动深处均支持返回顶部', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    // AppDisclosureList
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: AppDisclosureList(
            scrollToTop: true,
            itemCount: 40,
            itemBuilder: (_, i) => AppDisclosureSection(
              index: i + 1,
              title: '章节 $i',
              children: const <Widget>[AppDisclosureRow(title: '小节')],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('返回顶部'), findsNothing);

    await tester.drag(find.byType(ListView), const Offset(0, -1200));
    await tester.pumpAndSettle();
    expect(find.byTooltip('返回顶部'), findsOneWidget);

    await tester.tap(find.byTooltip('返回顶部'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('返回顶部'), findsNothing);

    // 信息页（HomePage）
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const HomePage(source: _ManyNoticeSource(60)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('返回顶部'), findsNothing);

    await tester.drag(find.byType(ListView), const Offset(0, -1400));
    await tester.pumpAndSettle();
    expect(find.byTooltip('返回顶部'), findsOneWidget);

    await tester.tap(find.byTooltip('返回顶部'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('返回顶部'), findsNothing);
    expect(find.text('第 0 条通知'), findsOneWidget);
  });

  testWidgets('滚过阈值后切换 enabled/threshold 及列表缩短时安全收起且不报错', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);

    Widget buildApp({
      required bool enabled,
      required double threshold,
      required int itemCount,
    }) {
      return MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: AppScrollToTop(
            controller: controller,
            enabled: enabled,
            threshold: threshold,
            child: ListView.builder(
              controller: controller,
              itemCount: itemCount,
              itemBuilder: (_, i) => SizedBox(height: 60, child: Text('项 $i')),
            ),
          ),
        ),
      );
    }

    await tester.pumpWidget(
      buildApp(enabled: true, threshold: 480, itemCount: 80),
    );
    await tester.pumpAndSettle();

    controller.jumpTo(700);
    await tester.pumpAndSettle();
    expect(find.byTooltip('返回顶部'), findsOneWidget);

    // build 期更新 threshold 高于当前滚动位置 -> 不应触发 setState during build
    await tester.pumpWidget(
      buildApp(enabled: true, threshold: 900, itemCount: 80),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byTooltip('返回顶部'), findsNothing);

    // 调回 threshold 重新显示后，再把 enabled 切为 false
    await tester.pumpWidget(
      buildApp(enabled: true, threshold: 480, itemCount: 80),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('返回顶部'), findsOneWidget);

    await tester.pumpWidget(
      buildApp(enabled: false, threshold: 480, itemCount: 80),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byTooltip('返回顶部'), findsNothing);

    // 重新启用并滚至 700 后，列表条目缩短至一屏内，按钮通过 ScrollMetricsNotification 收起
    await tester.pumpWidget(
      buildApp(enabled: true, threshold: 480, itemCount: 80),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('返回顶部'), findsOneWidget);

    await tester.pumpWidget(
      buildApp(enabled: true, threshold: 480, itemCount: 3),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byTooltip('返回顶部'), findsNothing);
  });

  testWidgets('动画播放途中开启移除动画时立即落位且不抛异常', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);

    Widget buildHost(bool reduce) => MediaQuery(
      data: MediaQueryData(disableAnimations: reduce),
      child: MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: AppScrollList(
            controller: controller,
            scrollToTop: true,
            itemCount: 80,
            itemBuilder: (_, i) => SizedBox(height: 60, child: Text('条目 $i')),
          ),
        ),
      ),
    );

    await tester.pumpWidget(buildHost(false));
    await tester.pumpAndSettle();

    controller.jumpTo(700);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    // 动画尚未结束时系统切为移除动画
    await tester.pumpWidget(buildHost(true));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byTooltip('返回顶部'), findsOneWidget);
  });
}
