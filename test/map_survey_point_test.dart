import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/data/cache_store.dart';
import 'package:project_usst/data/map_survey_point.dart';
import 'package:project_usst/pages/map/widgets/map_survey_sheet.dart';

void main() {
  setUp(() {
    MapSurveyPoints.memoryOnlyForTesting = true;
    CacheStore.directoryOverride = () async =>
        throw StateError('memory-only survey fixture');
    CacheStore.clearMemory();
  });

  tearDown(() async {
    await MapSurveyPoints.clear();
    MapSurveyPoints.memoryOnlyForTesting = false;
    CacheStore.directoryOverride = null;
    CacheStore.clearMemory();
  });

  test('StationaryGpsFilter 对离群跳点做中位数滤波并过滤无效精度', () {
    expect(StationaryGpsFilter.summarize(const []), isNull);
    expect(
      StationaryGpsFilter.summarize(const [
        (lat: 31.294, lng: 121.551, accuracy: 0),
        (lat: 31.294, lng: 121.551, accuracy: 80),
      ]),
      isNull,
    );

    final summary = StationaryGpsFilter.summarize(const [
      (lat: 31.29400, lng: 121.55100, accuracy: 6),
      (lat: 31.29401, lng: 121.55101, accuracy: 5),
      (lat: 31.29402, lng: 121.55102, accuracy: 7),
      // 单点 100+ m 离群跳点不应拉偏中位数
      (lat: 31.29520, lng: 121.55220, accuracy: 20),
      (lat: 31.29401, lng: 121.55101, accuracy: 4),
    ]);
    expect(summary, isNotNull);
    expect(summary!.count, 5);
    expect(summary.accuracy, 4);
    expect(summary.lat, closeTo(31.29401, 1e-6));
    expect(summary.lng, closeTo(121.55101, 1e-6));
  });

  test('MapSurveyPoint 序列化与 MapSurveyPoints 增删导清', () async {
    final p = MapSurveyPoint(
      id: '1',
      kind: SurveyPointKind.stairs,
      lat: 31.2941,
      lng: 121.5512,
      accuracy: 4.5,
      samplesCount: 12,
      spreadMeters: 2.1,
      building: '第一教学楼',
      note: '东侧约10级台阶',
      savedAt: DateTime(2026, 11, 22, 10),
    );
    final restored = MapSurveyPoint.fromJson(p.toJson());
    expect(restored, isNotNull);
    expect(restored!.kind, SurveyPointKind.stairs);
    expect(restored.building, '第一教学楼');
    expect(restored.note, '东侧约10级台阶');

    expect(MapSurveyPoint.fromJson({...p.toJson(), 'accuracy': 0}), isNull);

    await MapSurveyPoints.add(p);
    expect(MapSurveyPoints.count, 1);

    final exported = MapSurveyPoints.exportText();
    final lines = exported.trim().split('\n');
    expect(lines, hasLength(3));
    expect(lines.first, contains('台阶 1'));
    final jsonLine = jsonDecode(lines.last) as Map<String, dynamic>;
    expect(jsonLine['kind'], 'stairs');
    expect(jsonLine['coordinateSystem'], 'WGS84');

    await MapSurveyPoints.removeAt(0);
    expect(MapSurveyPoints.count, 0);
  });

  testWidgets('showMapSurveyPointSheet 支持选择类型、填写备注并保存采样点', (tester) async {
    MapSurveyPoint? result;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Builder(
          builder: (context) => Scaffold(
            body: FilledButton(
              onPressed: () async {
                result = await showMapSurveyPointSheet(
                  context,
                  initialFix: const LatLng(31.2941, 121.5512),
                  initialAccuracy: 6,
                  initialFixAt: DateTime.now(),
                );
              },
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('台阶'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), '东侧6级台阶');
    await tester.pump();

    await tester.tap(find.text('保存采样点'));
    await tester.pumpAndSettle();

    expect(result, isNotNull);
    expect(result!.kind, SurveyPointKind.stairs);
    expect(result!.note, '东侧6级台阶');
    expect(result!.lat, closeTo(31.2941, 1e-6));
    expect(result!.accuracy, 6);
  });
}
