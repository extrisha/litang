import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import 'cache_store.dart';

/// 实地采样点类型（用于回填 `walk_graph.json` 与 TPS 配准核验）。
enum SurveyPointKind {
  entrance('入口', 'entrance'),
  stairs('台阶', 'stairs'),
  ramp('坡道', 'ramp'),
  barrier('封路', 'barrier'),
  shortcut('捷径', 'shortcut'),
  gcp('校验点', 'gcp');

  const SurveyPointKind(this.label, this.value);

  final String label;
  final String value;

  static SurveyPointKind fromValue(String? value) {
    for (final kind in values) {
      if (kind.value == value) return kind;
    }
    return SurveyPointKind.entrance;
  }
}

/// 一条实地采样点记录（原始 WGS-84 坐标）。
@immutable
class MapSurveyPoint {
  const MapSurveyPoint({
    required this.id,
    required this.kind,
    required this.lat,
    required this.lng,
    required this.accuracy,
    required this.samplesCount,
    required this.spreadMeters,
    required this.savedAt,
    this.building,
    this.note,
  });

  final String id;
  final SurveyPointKind kind;
  final double lat;
  final double lng;
  final double accuracy;
  final int samplesCount;
  final double spreadMeters;
  final String? building;
  final String? note;
  final DateTime savedAt;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'kind': kind.value,
    'coordinateSystem': 'WGS84',
    'lat': lat,
    'lng': lng,
    'accuracy': accuracy,
    'samplesCount': samplesCount,
    'spreadMeters': spreadMeters,
    if (building != null && building!.isNotEmpty) 'building': building,
    if (note != null && note!.isNotEmpty) 'note': note,
    'at': savedAt.toIso8601String(),
  };

  static MapSurveyPoint? fromJson(Map<String, dynamic> json) {
    double? number(Object? v) => v is num ? v.toDouble() : null;
    final lat = number(json['lat']);
    final lng = number(json['lng']);
    final accuracy = number(json['accuracy']);
    final samplesCount = json['samplesCount'] is num
        ? (json['samplesCount'] as num).toInt()
        : 1;
    final spreadMeters = number(json['spreadMeters']) ?? 0;
    if (lat == null ||
        lng == null ||
        accuracy == null ||
        !lat.isFinite ||
        !lng.isFinite ||
        !accuracy.isFinite ||
        !spreadMeters.isFinite ||
        lat.abs() > 90 ||
        lng.abs() > 180 ||
        accuracy <= 0 ||
        samplesCount < 1 ||
        spreadMeters < 0) {
      return null;
    }
    final building = json['building']?.toString().trim();
    final note = json['note']?.toString().trim();
    return MapSurveyPoint(
      id:
          json['id']?.toString() ??
          '${lat.toStringAsFixed(6)},${lng.toStringAsFixed(6)}',
      kind: SurveyPointKind.fromValue(json['kind']?.toString()),
      lat: lat,
      lng: lng,
      accuracy: accuracy,
      samplesCount: samplesCount,
      spreadMeters: spreadMeters,
      building: building == null || building.isEmpty ? null : building,
      note: note == null || note.isEmpty ? null : note,
      savedAt:
          DateTime.tryParse(json['at']?.toString() ?? '') ?? DateTime.now(),
    );
  }
}

/// 静止采样中位数滤波：抗单点离群跳点，返回中位数坐标与散布统计。
class StationaryGpsFilter {
  StationaryGpsFilter._();

  static const Distance _distance = Distance();

  static ({
    double lat,
    double lng,
    double accuracy,
    int count,
    double spreadMeters,
  })?
  summarize(List<({double lat, double lng, double accuracy})> samples) {
    final valid = <({double lat, double lng, double accuracy})>[
      for (final s in samples)
        if (s.lat.isFinite &&
            s.lng.isFinite &&
            s.lat.abs() <= 90 &&
            s.lng.abs() <= 180 &&
            s.accuracy.isFinite &&
            s.accuracy > 0 &&
            s.accuracy <= 50)
          s,
    ];
    if (valid.isEmpty) return null;

    final lats = valid.map((s) => s.lat).toList()..sort();
    final lngs = valid.map((s) => s.lng).toList()..sort();
    final medLat = _median(lats);
    final medLng = _median(lngs);
    final center = LatLng(medLat, medLng);

    var bestAccuracy = valid.first.accuracy;
    var spreadSum = 0.0;
    for (final s in valid) {
      if (s.accuracy < bestAccuracy) bestAccuracy = s.accuracy;
      spreadSum += _distance.as(LengthUnit.Meter, center, LatLng(s.lat, s.lng));
    }

    return (
      lat: medLat,
      lng: medLng,
      accuracy: bestAccuracy,
      count: valid.length,
      spreadMeters: spreadSum / valid.length,
    );
  }

  static double _median(List<double> sorted) {
    final mid = sorted.length ~/ 2;
    if (sorted.length.isOdd) return sorted[mid];
    return (sorted[mid - 1] + sorted[mid]) / 2;
  }
}

/// 本地保存的实地采样点列表（入口、台阶、封路、校验点等）。
class MapSurveyPoints {
  MapSurveyPoints._();

  static const String _key = 'map.survey.points.v1';
  static const int _maxPoints = 500;
  static List<MapSurveyPoint> _points = <MapSurveyPoint>[];
  static Future<void>? _operations;
  @visibleForTesting
  static bool memoryOnlyForTesting = false;

  static List<MapSurveyPoint> get points => List.unmodifiable(_points);
  static int get count => _points.length;

  static Future<void> _queue(Future<void> Function() operation) {
    late final Future<void> future;
    future = (_operations ?? Future<void>.value())
        .then((_) => operation(), onError: (Object _) => operation())
        .whenComplete(() {
          if (identical(_operations, future)) _operations = null;
        });
    _operations = future;
    return future;
  }

  static Future<void> load() => _queue(() async {
    final entry = await CacheStore.read(_key);
    final raw = entry?.data;
    if (raw is! List) {
      _points = <MapSurveyPoint>[];
      return;
    }
    _points = raw
        .whereType<Map>()
        .map((e) => MapSurveyPoint.fromJson(Map<String, dynamic>.from(e)))
        .whereType<MapSurveyPoint>()
        .toList();
  });

  static Future<void> add(MapSurveyPoint point) => _queue(() async {
    if (MapSurveyPoint.fromJson(point.toJson()) == null) return;
    var next = <MapSurveyPoint>[..._points, point];
    if (next.length > _maxPoints) {
      next = next.sublist(next.length - _maxPoints);
    }
    await _save(next);
  });

  static Future<void> removeAt(int index) => _queue(() async {
    if (index < 0 || index >= _points.length) return;
    await _save(<MapSurveyPoint>[..._points]..removeAt(index));
  });

  static Future<void> clear() => _queue(() async {
    await CacheStore.remove(_key, requirePersistence: !memoryOnlyForTesting);
    _points = <MapSurveyPoint>[];
  });

  static Future<void> _save(List<MapSurveyPoint> points) async {
    final data = points.map((p) => p.toJson()).toList();
    await CacheStore.write(
      _key,
      data,
      requirePersistence: !memoryOnlyForTesting,
    );
    _points = points;
  }

  static String exportText() {
    if (_points.isEmpty) return '（还没有采集点）';
    final counts = <SurveyPointKind, int>{};
    for (final p in _points) {
      counts[p.kind] = (counts[p.kind] ?? 0) + 1;
    }
    final summary = <String>[
      for (final kind in SurveyPointKind.values)
        if ((counts[kind] ?? 0) > 0) '${kind.label} ${counts[kind]}',
    ].join(' / ');
    final buffer = StringBuffer()
      ..writeln('【校园地图采集点】共 ${_points.length} 个（$summary）')
      ..writeln('jsonl');
    for (final p in _points) {
      buffer.writeln(jsonEncode(p.toJson()));
    }
    return buffer.toString();
  }
}
