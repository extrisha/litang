import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/data/walk_graph.dart';
import 'package:project_usst/pages/map_page.dart';

void main() {
  testWidgets('地图页能渲染底图并显示搜索入口', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: MapPage()));
    await tester.pump();

    expect(find.text('校园地图'), findsOneWidget);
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
}
