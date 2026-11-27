import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/data/campus_labels.dart';
import 'package:project_usst/data/walk_graph.dart';
import 'package:project_usst/pages/map/widgets/map_action_buttons.dart';
import 'package:project_usst/pages/map/widgets/map_search_panel.dart';
import 'package:project_usst/pages/map_page.dart';

void main() {
  testWidgets('地图页能渲染底图并显示搜索入口', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: MapPage()));
    await tester.pump();

    expect(find.text('校园地图'), findsOneWidget);
    expect(find.bySemanticsLabel('校园地图画布'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('搜索“一教”能命中第一教学楼', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: MapPage()));
    await tester.pump();

    await tester.enterText(find.byType(TextField), '一教');
    await tester.pump();

    expect(find.text('第一教学楼'), findsWidgets);
  });

  testWidgets('支持“从这里出发”设起点并规划到目标建筑的步行路线', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.runAsync(WalkGraph.load);
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light(), home: const MapPage()),
    );
    await tester.pump();

    await tester.enterText(find.byType(TextField), '一教');
    await tester.pump();
    await tester.tap(find.text('第一教学楼').first);
    await tester.pump();

    expect(find.text('从这里出发'), findsOneWidget);
    await tester.tap(find.text('从这里出发'));
    await tester.pump();

    expect(find.text('起点：第一教学楼'), findsOneWidget);
    expect(find.text('取消起点'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '三教');
    await tester.pump();
    await tester.tap(find.text('第三教学楼').first);
    await tester.pump();

    expect(find.textContaining('从 第一教学楼 出发'), findsOneWidget);

    await tester.tap(find.byTooltip('取消起点'));
    await tester.pump();
    expect(find.text('起点：第一教学楼'), findsNothing);
  });

  testWidgets('MapActionButtons 定位键长按不被 Tooltip 吞噬，单击正常定位', (tester) async {
    var locateCalls = 0;
    var longPressCalls = 0;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Center(
            child: MapActionButtons(
              showSurveyTools: false,
              recording: false,
              traceBusy: false,
              draftLoading: false,
              locating: false,
              hasUserLocation: false,
              onAddSurveyPoint: () {},
              onRecord: () {},
              onLocate: () => locateCalls++,
              onLocateLongPress: () => longPressCalls++,
            ),
          ),
        ),
      ),
    );

    final locateFinder = find.byTooltip('定位到当前位置');
    expect(locateFinder, findsOneWidget);

    await tester.longPress(locateFinder);
    await tester.pumpAndSettle();
    expect(longPressCalls, 1);
    expect(locateCalls, 0);

    await tester.tap(locateFinder);
    await tester.pumpAndSettle();
    expect(locateCalls, 1);
    expect(longPressCalls, 1);
  });

  testWidgets('MapSearchResultsPanel 受 maxHeight 约束且可滚动', (tester) async {
    final labels = <CampusLabel>[
      for (var i = 0; i < 20; i++)
        CampusLabel(
          name: '测试地点 $i',
          anchor: const Offset(0.5, 0.5),
          lat: 31.29 + i * 0.0001,
          lng: 121.55,
        ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topCenter,
            child: MapSearchResultsPanel(
              results: labels,
              maxHeight: 200,
              onTapLabel: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      tester.getSize(find.byType(MapSearchResultsPanel)).height,
      lessThanOrEqualTo(200),
    );
    expect(find.text('测试地点 19'), findsNothing);
    await tester.drag(find.byType(ListView), const Offset(0, -1200));
    await tester.pumpAndSettle();
    expect(find.text('测试地点 19'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('MapPage 宽泛搜索在键盘弹出下不溢出，点空白地图收起搜索', (tester) async {
    tester.view.physicalSize = const Size(390, 640);
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light(), home: const MapPage()),
    );
    await tester.pump();

    await tester.enterText(find.byType(TextField), '楼');
    await tester.pump();

    expect(find.byType(MapSearchResultsPanel), findsOneWidget);
    final panelRect = tester.getRect(find.byType(MapSearchResultsPanel));
    expect(panelRect.bottom, lessThanOrEqualTo(640 - 260));
    expect(tester.takeException(), isNull);

    // 点选地图底部空白区域收起搜索结果
    await tester.tapAt(const Offset(20, 360));
    await tester.pump();
    expect(find.byType(MapSearchResultsPanel), findsNothing);
  });
}
