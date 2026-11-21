import 'dart:ui';

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../campus_labels.dart';
import '../campus_places.dart';
import '../campus_shapes.dart';
import '../campus_tiles.dart';

/// 军工路 516 号校区底图中心点与默认缩放常量。
const LatLng kCampusCenter = LatLng(31.29407, 121.55139);
const double kMapInitialZoom = 17.2;
const double kMapFocusZoom = 18.3;
const double kMapMinZoom = 15.0;
const double kMapMaxZoom = 19.4;

/// 低于该缩放不显示任何文字标签，整幅图保持干净。
const double kMapLabelMinZoom = 15.5;

/// 可拖动范围：只框住校区主体，不含海报顶部的标题条和四周留白。
final LatLngBounds kCampusBounds = LatLngBounds(
  const LatLng(31.288508, 121.546787),
  const LatLng(31.299634, 121.555999),
);

/// 整张海报（4500×5350）的经纬度外包范围，用于归一化坐标与建筑轮廓吸附。
final LatLngBounds kCampusPosterBounds = () {
  var south = 90.0;
  var north = -90.0;
  var west = 180.0;
  var east = -180.0;
  for (final tile in kCampusTiles) {
    if (tile.south < south) south = tile.south;
    if (tile.north > north) north = tile.north;
    if (tile.west < west) west = tile.west;
    if (tile.east > east) east = tile.east;
  }
  return LatLngBounds(LatLng(south, west), LatLng(north, east));
}();

/// 校园地图纯地理与几何计算：边界限制、地标解析、建筑角点吸附、近邻排序。
class CampusMapGeometry {
  CampusMapGeometry._();

  static const Distance distance = Distance();

  /// 把手势拖动的相机中心限制在校区主体范围内。
  static LatLng clampToCampusBounds(LatLng center) => LatLng(
    center.latitude.clamp(kCampusBounds.south, kCampusBounds.north),
    center.longitude.clamp(kCampusBounds.west, kCampusBounds.east),
  );

  /// 按精确名称查找官方地标；找不到返回 null。
  static CampusLabel? labelByName(String name) {
    for (final label in kCampusLabels) {
      if (label.name == name) return label;
    }
    return null;
  }

  /// 把课表里的教室 / 地点实体解析到地图标签。
  static CampusLabel? resolvePlace(CampusPlace place) {
    final direct = labelByName(place.name);
    if (direct != null) return direct;

    final byRoom = placeForRoom(place.name);
    if (byRoom != null) {
      final hit = labelByName(byRoom.name);
      if (hit != null) return hit;
    }

    CampusLabel? best;
    var bestDistance = 0.06; // 归一化坐标，约为图幅的 6%
    for (final label in kCampusLabels) {
      final d = (label.anchor - place.anchor).distance;
      if (d < bestDistance) {
        bestDistance = d;
        best = label;
      }
    }
    return best;
  }

  /// 点击地图时命中半径 [maxMeters] 内最近的地标。
  static CampusLabel? findNearbyLabel(LatLng point, {double maxMeters = 32.0}) {
    CampusLabel? best;
    var bestDistance = maxMeters;
    for (final label in kCampusLabels) {
      final d = distance.as(
        LengthUnit.Meter,
        point,
        LatLng(label.lat, label.lng),
      );
      if (d < bestDistance) {
        bestDistance = d;
        best = label;
      }
    }
    return best;
  }

  /// 把标定点吸附到最近的建筑轮廓顶点（约 12 m 内），比"门口"等模糊位置更稳。
  static LatLng snapToBuildingCorner(LatLng point) {
    final b = kCampusPosterBounds;
    final nx = (point.longitude - b.west) / (b.east - b.west);
    final ny = (b.north - point.latitude) / (b.north - b.south);
    if (nx < 0 || nx > 1 || ny < 0 || ny > 1) return point;

    var bestDistance = 0.012; // 归一化阈值，约 45 px / 11 m
    Offset? best;
    for (final shape in kCampusShapes) {
      for (final vertex in shape.points) {
        final d = (vertex - Offset(nx, ny)).distance;
        if (d < bestDistance) {
          bestDistance = d;
          best = vertex;
        }
      }
    }
    if (best == null) return point;
    return LatLng(
      b.north - best.dy * (b.north - b.south),
      b.west + best.dx * (b.east - b.west),
    );
  }

  /// 按距离升序列出距离 [point] 最近的最多 [limit] 个地标（含近似米数）。
  static List<({CampusLabel label, int meters})> nearestBuildings(
    LatLng point, {
    int limit = 8,
  }) {
    final scored = <({CampusLabel label, int meters})>[
      for (final label in kCampusLabels)
        (
          label: label,
          meters: distance
              .as(LengthUnit.Meter, point, LatLng(label.lat, label.lng))
              .round(),
        ),
    ]..sort((a, b) => a.meters.compareTo(b.meters));
    return scored.take(limit).toList();
  }

  /// 格式化参考点（当前位置或自定义起点）到目标建筑的直线距离提示。
  static String formatDistanceTo(
    LatLng userLocation,
    CampusLabel target, {
    String prefix = '距您约',
  }) {
    final meters = distance.as(
      LengthUnit.Meter,
      userLocation,
      LatLng(target.lat, target.lng),
    );
    return meters >= 1000
        ? '$prefix ${(meters / 1000).toStringAsFixed(1)} km'
        : '$prefix ${meters.toStringAsFixed(0)} 米';
  }
}
