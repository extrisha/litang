import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/data/campus_labels.dart';
import 'package:project_usst/data/map_trace.dart';
import 'package:project_usst/pages/map/widgets/map_dialogs.dart';

void main() {
  Widget host(void Function(BuildContext context) onPressed) => MaterialApp(
    theme: AppTheme.light(),
    home: Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: FilledButton(
            onPressed: () => onPressed(context),
            child: const Text('打开'),
          ),
        ),
      ),
    ),
  );

  testWidgets('showCalibrationConfirmDialog 返回用户的确认或取消结果', (tester) async {
    bool? result;
    await tester.pumpWidget(
      host((ctx) async {
        result = await showCalibrationConfirmDialog(
          ctx,
          snapMeters: 4.2,
          offsetMeters: 28.4,
        );
      }),
    );

    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    expect(find.text('校准定位偏移'), findsOneWidget);
    expect(find.textContaining('偏离你点的位置约 4 米'), findsOneWidget);
    expect(find.textContaining('相差约 28 米'), findsOneWidget);

    await tester.tap(find.text('校准'));
    await tester.pumpAndSettle();
    expect(result, isTrue);

    result = null;
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(result, isFalse);
  });

  testWidgets('showTraceDraftDialog 返回恢复/保存/丢弃动作', (tester) async {
    TraceDraftAction? action;
    await tester.pumpWidget(
      host((ctx) async {
        action = await showTraceDraftDialog(ctx, pointCount: 18);
      }),
    );

    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    expect(find.text('恢复未完成记录（18 个点）'), findsOneWidget);
    await tester.tap(find.text('继续记录'));
    await tester.pumpAndSettle();
    expect(action, TraceDraftAction.resume);

    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存这一段'));
    await tester.pumpAndSettle();
    expect(action, TraceDraftAction.save);

    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('丢弃草稿'));
    await tester.pumpAndSettle();
    expect(action, TraceDraftAction.discard);
  });

  testWidgets('showTraceModeDialog 返回步行或骑行模式', (tester) async {
    TraceMode? mode;
    await tester.pumpWidget(
      host((ctx) async {
        mode = await showTraceModeDialog(ctx);
      }),
    );

    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    expect(find.text('这次怎么走？'), findsOneWidget);
    await tester.tap(find.text('步行'));
    await tester.pumpAndSettle();
    expect(mode, TraceMode.walk);

    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('骑行'));
    await tester.pumpAndSettle();
    expect(mode, TraceMode.bike);
  });

  testWidgets('showBuildingPickerDialog 空列表直接返回 null，非空时可选中目标建筑', (
    tester,
  ) async {
    CampusLabel? picked = const CampusLabel(
      name: '哨兵',
      anchor: Offset.zero,
      lat: 0,
      lng: 0,
    );
    const candidates = <({CampusLabel label, int meters})>[
      (
        label: CampusLabel(
          name: '第一教学楼',
          anchor: Offset(0.4, 0.5),
          lat: 31.29,
          lng: 121.55,
        ),
        meters: 15,
      ),
      (
        label: CampusLabel(
          name: '图文信息中心',
          anchor: Offset(0.43, 0.25),
          lat: 31.297,
          lng: 121.550,
        ),
        meters: 48,
      ),
    ];

    var useEmpty = true;
    await tester.pumpWidget(
      host((ctx) async {
        picked = await showBuildingPickerDialog(
          ctx,
          title: '选择起点建筑',
          candidates: useEmpty ? const [] : candidates,
        );
      }),
    );

    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    expect(picked, isNull);
    expect(find.text('选择起点建筑'), findsNothing);

    useEmpty = false;
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    expect(find.text('选择起点建筑'), findsOneWidget);
    expect(find.text('15 m'), findsOneWidget);
    await tester.tap(find.text('图文信息中心'));
    await tester.pumpAndSettle();
    expect(picked?.name, '图文信息中心');
  });
}
