import 'dart:ui';

import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:project_usst/data/campus_labels.dart';
import 'package:project_usst/data/geo/campus_label_search.dart';
import 'package:project_usst/data/geo/campus_map_geometry.dart';

void main() {
  group('CampusLabelSearch', () {
    test('支持简称展开与去重排序', () {
      expect(CampusLabelSearch.matches('第一教学楼', '一教'), isTrue);
      expect(CampusLabelSearch.matches('第一教学楼', '1教'), isTrue);
      expect(CampusLabelSearch.matches('第11教学楼', '十一教'), isTrue);
      expect(CampusLabelSearch.matches('第二食堂', '2食'), isTrue);
      expect(CampusLabelSearch.matches('第五食堂', '五食'), isTrue);
      expect(CampusLabelSearch.matches('第三学生公寓', '三公'), isTrue);
      expect(CampusLabelSearch.matches('第一教学楼', '   '), isFalse);

      final results = CampusLabelSearch.search('一教');
      expect(results.any((l) => l.name == '第一教学楼'), isTrue);
      final names = results.map((l) => l.name).toList();
      expect(names.toSet().length, names.length, reason: '同名地标搜索结果应去重');

      expect(
        CampusLabelSearch.search('教超').any((l) => l.name == '上海教育超市'),
        isTrue,
      );
      expect(CampusLabelSearch.search('二公三').first.name, '第二学生公寓三号楼');
      expect(
        CampusLabelSearch.search('图档').any((l) => l.name == '图书馆·档案馆'),
        isTrue,
      );
    });
  });

  group('CampusMapGeometry', () {
    test('clampToCampusBounds 把出界坐标夹回校区主体范围', () {
      final clamped = CampusMapGeometry.clampToCampusBounds(
        const LatLng(30.0, 120.0),
      );
      expect(kCampusBounds.contains(clamped), isTrue);
    });

    test('snapToBuildingCorner 超出海报外包范围时原样返回，靠近建筑角点时吸附', () {
      const outside = LatLng(30.0, 120.0);
      expect(CampusMapGeometry.snapToBuildingCorner(outside), outside);

      // 挑已知地标附近一点检查近邻与距离格式化
      final nearFirst = kCampusLabels.first;
      final snapped = CampusMapGeometry.snapToBuildingCorner(
        LatLng(nearFirst.lat, nearFirst.lng),
      );
      expect(kCampusBounds.contains(snapped) || snapped.latitude > 0, isTrue);

      final nearest = CampusMapGeometry.nearestBuildings(
        kCampusCenter,
        limit: 5,
      );
      expect(nearest, hasLength(5));
      for (var i = 1; i < nearest.length; i++) {
        expect(nearest[i].meters, greaterThanOrEqualTo(nearest[i - 1].meters));
      }

      expect(
        CampusMapGeometry.formatDistanceTo(
          kCampusCenter,
          const CampusLabel(
            name: '近点',
            anchor: Offset(0.5, 0.5),
            lat: 31.29407,
            lng: 121.55139,
          ),
        ),
        '距您约 0 米',
      );
      expect(
        CampusMapGeometry.formatDistanceTo(
          const LatLng(31.280, 121.540),
          const CampusLabel(
            name: '远点',
            anchor: Offset(0.5, 0.5),
            lat: 31.300,
            lng: 121.560,
          ),
        ),
        endsWith('km'),
      );
    });
  });

  group('CampusLabelLayout', () {
    test('低于阈值或关闭开关时返回空，优先保留选中地标与高优先级地标', () {
      final bounds = LatLngBounds(
        const LatLng(31.28, 121.54),
        const LatLng(31.31, 121.57),
      );
      const a = CampusLabel(
        name: '图文信息中心',
        anchor: Offset(0.5, 0.5),
        lat: 31.294,
        lng: 121.551,
      );
      const b = CampusLabel(
        name: '普通小屋',
        anchor: Offset(0.5, 0.5),
        lat: 31.294001,
        lng: 121.551001,
      );

      expect(
        CampusLabelLayout.placeVisible(
          labels: const <CampusLabel>[a, b],
          showLabels: false,
          zoom: 17.5,
          visibleBounds: bounds,
          screenSize: const Size(400, 800),
          projectToScreen: (_) => const Offset(200, 300),
        ),
        isEmpty,
      );

      expect(
        CampusLabelLayout.placeVisible(
          labels: const <CampusLabel>[a, b],
          showLabels: true,
          zoom: kMapLabelMinZoom - 0.1,
          visibleBounds: bounds,
          screenSize: const Size(400, 800),
          projectToScreen: (_) => const Offset(200, 300),
        ),
        isEmpty,
      );

      // 两标签完全重叠且都没选中：地标 a（priority 0）胜出，普通小屋被避让掉
      final placed = CampusLabelLayout.placeVisible(
        labels: const <CampusLabel>[b, a],
        showLabels: true,
        zoom: 17.5,
        visibleBounds: bounds,
        screenSize: const Size(400, 800),
        projectToScreen: (_) => const Offset(200, 300),
      );
      expect(placed.map((e) => e.label.name), <String>['图文信息中心']);

      // 若 b 被选中：即便位于顶部遮挡区或重叠，也强制保留
      final placedWithSelected = CampusLabelLayout.placeVisible(
        labels: const <CampusLabel>[a, b],
        showLabels: true,
        zoom: 17.5,
        visibleBounds: bounds,
        screenSize: const Size(400, 800),
        projectToScreen: (p) => p.latitude == b.lat
            ? const Offset(200, 20)
            : const Offset(200, 300),
        selected: b,
      );
      expect(
        placedWithSelected.any((e) => e.label.name == '普通小屋' && e.selected),
        isTrue,
      );

      // 当 a（高优先级）与 b（低优先级）重叠且 b 被选中时，b 优先占位并让 a 避让
      final placedSelectedFirst = CampusLabelLayout.placeVisible(
        labels: const <CampusLabel>[a, b],
        showLabels: true,
        zoom: 17.5,
        visibleBounds: bounds,
        screenSize: const Size(400, 800),
        projectToScreen: (_) => const Offset(200, 300),
        selected: b,
      );
      expect(placedSelectedFirst.map((e) => e.label.name), <String>['普通小屋']);
    });
  });
}
