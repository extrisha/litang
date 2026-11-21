import 'dart:ui';

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../campus_labels.dart';
import '../campus_places.dart';
import '../place_search.dart';
import 'campus_map_geometry.dart';

/// 校园地点搜索匹配（支持「一教 / 二食 / 三公 / 教超 / 二公三」等简称展开与去重）。
class CampusLabelSearch {
  CampusLabelSearch._();

  static final RegExp _sportsShortPattern = RegExp(
    r'^([0-9]{1,2}|[一二三四五六七八九十]{1,3})操(.*)$',
  );

  static String _expandSportsShort(String query) {
    final m = _sportsShortPattern.firstMatch(query.trim());
    if (m == null) return '';
    return '第${m.group(1)!}运动场${m.group(2) ?? ''}';
  }

  static int? _scoreLabel(String name, String query, List<String> needles) {
    int? top;
    for (final needle in needles) {
      final s = scorePlaceName(name, needle);
      if (s != null && (top == null || s > top)) top = s;
    }
    if (top != null) return top;

    final sports = _expandSportsShort(query);
    if (sports.isNotEmpty) {
      final norm = normalizePlaceText(sports);
      if (norm.isNotEmpty) {
        return scorePlaceName(name, norm);
      }
    }
    return null;
  }

  /// 判断地点名 [name] 是否命中查询词 [query]。
  static bool matches(String name, String query) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return false;
    final needles = expandPlaceQuery(trimmed);
    return _scoreLabel(name, trimmed, needles) != null;
  }

  /// 搜索最多 [limit] 个地标：按名称去重、相关度优先，并前置教室号精确反查。
  static List<CampusLabel> search(String rawQuery, {int limit = 8}) {
    final query = rawQuery.trim();
    if (query.isEmpty) return const <CampusLabel>[];

    final needles = expandPlaceQuery(query);
    if (needles.isEmpty) return const <CampusLabel>[];

    // 同名不同楼在地图上各留一个标签，搜索列表里只保留分数最高的一条
    final best = <String, ({CampusLabel label, int score})>{};
    for (final l in kCampusLabels) {
      final score = _scoreLabel(l.name, query, needles);
      if (score == null) continue;
      final prev = best[l.name];
      if (prev == null || score > prev.score) {
        best[l.name] = (label: l, score: score);
      }
    }

    final scored = best.values.toList()
      ..sort((a, b) {
        final byScore = b.score.compareTo(a.score);
        if (byScore != 0) return byScore;
        return a.label.name.length.compareTo(b.label.name.length);
      });
    final matchesList = <CampusLabel>[for (final e in scored) e.label];

    final direct = placeForRoom(query);
    if (direct != null) {
      final hit = CampusMapGeometry.labelByName(direct.name);
      if (hit != null && !matchesList.any((m) => m.name == hit.name)) {
        matchesList.insert(0, hit);
      }
    }
    return matchesList.take(limit).toList();
  }
}

/// 经屏幕空间避让算法选出的一个可绘制地标。
class PlacedCampusLabel {
  const PlacedCampusLabel({
    required this.label,
    required this.point,
    required this.width,
    required this.selected,
  });

  final CampusLabel label;
  final LatLng point;
  final double width;
  final bool selected;
}

/// 地标重要度与屏幕空间贪心避让排布。
class CampusLabelLayout {
  CampusLabelLayout._();

  static const double chipHeight = 20.0;

  /// 校级地标：缩小时优先保住它们。
  static const Set<String> landmarks = <String>{
    '图文信息中心',
    '大礼堂',
    '第一教学楼',
    '第三教学楼',
    '第四教学楼（逸兴楼）',
    '综合楼',
    '卓越楼',
    '北区运动场',
    '南区运动场',
    '第一食堂',
    '第二食堂',
    '国合楼（中德国际学院）',
    '军工路516号校门（正门）',
    '体育健身中心',
    '音乐堂',
    '思晏堂',
    '大草坪',
    '沪江文化园',
    '红塔（沪江大学水塔）',
    '先进制造大楼',
  };

  static bool isMajor(String name) =>
      name.contains('教学楼') ||
      name.contains('食堂') ||
      name.contains('公寓') ||
      name.contains('宿舍') ||
      name.contains('校门') ||
      name.contains('运动场') ||
      name.contains('图书馆') ||
      name.contains('图文');

  static int priority(CampusLabel label) {
    if (landmarks.contains(label.name)) return 0;
    if (isMajor(label.name)) return 1;
    return 2;
  }

  static bool isSame(CampusLabel a, CampusLabel b) =>
      a.name == b.name && a.lat == b.lat && a.lng == b.lng;

  /// 刚过显示阈值时的半透明渐显比例（0..1），避免缩放时突然跳出。
  static double fadeOpacity(double zoom) =>
      ((zoom - kMapLabelMinZoom) / 0.35).clamp(0.0, 1.0);

  /// 在可视区内按重要度优先贪心放置地标，互斥碰撞；选中地标始终保留。
  static List<PlacedCampusLabel> placeVisible({
    required List<CampusLabel> labels,
    required bool showLabels,
    required double zoom,
    required LatLngBounds visibleBounds,
    required Size screenSize,
    required Offset Function(LatLng point) projectToScreen,
    CampusLabel? selected,
    int maxCount = 90,
  }) {
    if (!showLabels || zoom < kMapLabelMinZoom) {
      return const <PlacedCampusLabel>[];
    }

    // 顶部搜索栏与底部按钮/详情卡会盖住地图，避开这些区域放标签
    final viewport = Rect.fromLTRB(
      8,
      116,
      screenSize.width - 8,
      screenSize.height - 96,
    );
    final candidates =
        <CampusLabel>[
          for (final l in labels)
            if (visibleBounds.contains(LatLng(l.lat, l.lng))) l,
        ]..sort((a, b) {
          final aSelected = selected != null && isSame(selected, a);
          final bSelected = selected != null && isSame(selected, b);
          if (aSelected != bSelected) return aSelected ? -1 : 1;
          final p = priority(a).compareTo(priority(b));
          if (p != 0) return p;
          return a.name.length.compareTo(b.name.length);
        });

    final gap = zoom >= 18.2 ? 1.0 : 3.0;
    final taken = <Rect>[];
    final placed = <PlacedCampusLabel>[];
    for (final label in candidates) {
      final isSelected = selected != null && isSame(selected, label);
      final point = LatLng(label.lat, label.lng);
      final offset = projectToScreen(point);
      final width = 14.0 + label.name.length * 9.4;

      // 位置固定钉在锚点上，挤不下就整体让位（宁可少显示一个）
      final rect = Rect.fromCenter(
        center: offset,
        width: width,
        height: chipHeight,
      );
      if (!isSelected) {
        if (!viewport.overlaps(rect)) continue;
        if (taken.any((t) => t.overlaps(rect.inflate(gap)))) continue;
      }
      taken.add(rect);
      placed.add(
        PlacedCampusLabel(
          label: label,
          point: point,
          width: width,
          selected: isSelected,
        ),
      );
      if (placed.length >= maxCount) break;
    }
    return placed;
  }
}
