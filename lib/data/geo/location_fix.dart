import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

/// 一次地图定位的结果（已按精度加权平均，**尚未**套 `MapCalibration`）。
@immutable
class LocationFix {
  const LocationFix({
    required this.latitude,
    required this.longitude,
    required this.accuracy,
    this.heading = 0,
    this.measuredAt,
  });

  final double latitude;
  final double longitude;

  /// 这次取点里最好的一次精度（米）
  final double accuracy;

  /// 朝向（度）；0 表示系统没给
  final double heading;

  /// 采样时间（用系统上次位置时它可能是几分钟前）
  final DateTime? measuredAt;
}

/// 取定位被挡住的原因。
///
/// 分成三种是因为三个分支要做的事不一样：永久禁用要去应用设置、没开服务要去
/// 位置设置、这次拒绝只能提示。文案在这里定，页面只负责弹出来。
enum LocationBlockerKind {
  /// 权限被永久拒绝：只能去应用设置里开
  permissionForever,

  /// 这次没给（用户点了拒绝）
  permissionDenied,

  /// 系统定位服务（GPS 开关）没开
  serviceDisabled,
}

@immutable
class LocationBlocker {
  const LocationBlocker(this.kind, this.message);

  final LocationBlockerKind kind;

  /// 可以直接展示给用户的一句话
  final String message;
}

/// 地图页取坐标的唯一入口。
///
/// 把「权限 → 系统开关 → 上次位置 → 加权采样 → 纯 GPS 兜底」这一套从
/// `map_page` 里搬出来。它不做任何 UI：要提示什么、要不要跳设置页，由
/// [check] 和 [openSettings] 交给页面决定。
///
/// 和 `RadarLocationService` 的区别是取舍不同，不是重复实现：
///   * 雷达签到要一次**够准**的坐标（精度不够就得说"去室外"），
///   * 地图定位要**快**（先把上次位置画出来，再在 2.5 s 内补一次加权平均）。
class MapLocationFixer {
  MapLocationFixer._();

  /// 采样预算：在这个时间内尽量取点，够准就提前结束
  static const Duration fixBudget = Duration(milliseconds: 2500);

  /// 流里一个点都没有时，退回纯 GPS 的等待上限
  static const Duration gpsFallbackBudget = Duration(seconds: 5);

  /// 系统缓存的"上次位置"最多能有多旧（再旧就不该画在地图上）
  static const Duration maxCachedAge = Duration(minutes: 5);

  /// 精度差于这个值（米）就认为不可用
  static const double maxUsableAccuracy = 100;

  /// 精度好于这个值（米）就提前收工，不再等满预算
  static const double goodEnoughAccuracy = 15;

  /// 权限与系统开关检查。
  ///
  /// 返回 null = 可以继续取点；否则是被挡住的原因（页面弹 [LocationBlocker.message]，
  /// 需要跳设置的调 [openSettings]）。
  static Future<LocationBlocker?> check({bool prompt = true}) async {
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied && prompt) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.deniedForever) {
      return const LocationBlocker(
        LocationBlockerKind.permissionForever,
        '定位权限已被永久禁用，请在系统设置中允许',
      );
    }
    if (permission == LocationPermission.denied) {
      return const LocationBlocker(
        LocationBlockerKind.permissionDenied,
        '未授予位置权限，无法获取实时定位',
      );
    }
    if (!await Geolocator.isLocationServiceEnabled()) {
      return const LocationBlocker(
        LocationBlockerKind.serviceDisabled,
        '系统定位服务未开启',
      );
    }
    return null;
  }

  /// 该不该跳系统设置页、跳哪一个。
  static Future<void> openSettings(LocationBlocker blocker) async {
    switch (blocker.kind) {
      case LocationBlockerKind.permissionForever:
        await Geolocator.openAppSettings();
      case LocationBlockerKind.serviceDisabled:
        await Geolocator.openLocationSettings();
      case LocationBlockerKind.permissionDenied:
        // 这次拒绝：没有可跳的页面，下次再问
        break;
    }
  }

  /// 系统缓存的上次位置；太旧或精度太差时返回 null。
  static bool isUsable(Position p) {
    final age = DateTime.now().difference(p.timestamp);
    return !age.isNegative &&
        age <= maxCachedAge &&
        p.accuracy.isFinite &&
        p.accuracy > 0 &&
        p.accuracy <= maxUsableAccuracy;
  }

  /// 取一次"上次位置"（用于先画出点，再等精定位刷新）。
  static Future<LocationFix?> lastKnown() async {
    try {
      final last = await Geolocator.getLastKnownPosition();
      if (last == null || !isUsable(last)) return null;
      return LocationFix(
        latitude: last.latitude,
        longitude: last.longitude,
        accuracy: last.accuracy,
        heading: last.heading,
        measuredAt: last.timestamp,
      );
    } catch (e) {
      debugPrint('[map] 读取最近定位失败: ${e.runtimeType}');
      return null;
    }
  }

  /// 快速定位：订阅定位流（融合定位会先吐一个 Wi-Fi/基站粗定位），
  /// 在 [fixBudget] 内取精度最好的一批点做加权平均；够准就立刻收工。
  /// 流里完全没点时才退回一次纯 GPS 请求（最多再等 [gpsFallbackBudget]）。
  ///
  /// 超时不能压太短：室内首次定位经常要 10 s 以上，之前 6 s 硬超时会导致
  /// 直接拿不到点。
  static Future<LocationFix?> collect() async {
    final samples = <Position>[];
    final completer = Completer<LocationFix?>();
    StreamSubscription<Position>? sub;
    Timer? timer;

    void finish() {
      if (completer.isCompleted) return;
      timer?.cancel();
      sub?.cancel();
      if (samples.isEmpty) {
        completer.complete(null);
        return;
      }
      // 按精度加权平均：越准的点权重越大，抵消随机抖动
      var weightSum = 0.0;
      var lat = 0.0;
      var lng = 0.0;
      for (final p in samples) {
        final w = 1.0 / math.max(p.accuracy, 1.0);
        weightSum += w;
        lat += p.latitude * w;
        lng += p.longitude * w;
      }
      final best = samples.map((p) => p.accuracy).reduce(math.min);
      completer.complete(
        LocationFix(
          latitude: lat / weightSum,
          longitude: lng / weightSum,
          accuracy: best,
          heading: samples.last.heading,
          measuredAt: samples.last.timestamp,
        ),
      );
    }

    try {
      sub =
          Geolocator.getPositionStream(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.high,
              distanceFilter: 0,
            ),
          ).listen(
            (p) {
              if (!p.latitude.isFinite ||
                  !p.longitude.isFinite ||
                  !p.accuracy.isFinite ||
                  p.accuracy <= 0 ||
                  p.accuracy > maxUsableAccuracy) {
                return;
              }
              samples.add(p);
              if (p.accuracy <= goodEnoughAccuracy) finish();
            },
            onError: (Object e) {
              debugPrint('[map] 定位流异常，准备回退纯 GPS: ${e.runtimeType}');
              finish();
            },
            cancelOnError: false,
          );
      timer = Timer(fixBudget, finish);
    } catch (e) {
      debugPrint('[map] 启动定位流失败，尝试纯 GPS 兜底: ${e.runtimeType}');
      finish();
    }

    final streamed = await completer.future;
    if (streamed != null) return streamed;

    // 流里一个点都没有：可能是融合定位不可用，退回纯 GPS 再试一次
    final fallback = await _tryGps();
    if (fallback == null ||
        !fallback.latitude.isFinite ||
        !fallback.longitude.isFinite ||
        !fallback.accuracy.isFinite ||
        fallback.accuracy <= 0 ||
        fallback.accuracy > maxUsableAccuracy) {
      return null;
    }
    return LocationFix(
      latitude: fallback.latitude,
      longitude: fallback.longitude,
      accuracy: fallback.accuracy,
      heading: fallback.heading,
      measuredAt: fallback.timestamp,
    );
  }

  /// 纯 GPS（系统 LocationManager）兜底，用于没有 GMS / 融合定位超时。
  static Future<Position?> _tryGps() async {
    try {
      final settings = defaultTargetPlatform == TargetPlatform.android
          ? AndroidSettings(
              accuracy: LocationAccuracy.high,
              timeLimit: gpsFallbackBudget,
              forceLocationManager: true,
            )
          : const LocationSettings(
              accuracy: LocationAccuracy.high,
              timeLimit: gpsFallbackBudget,
            );
      return await Geolocator.getCurrentPosition(locationSettings: settings);
    } catch (e) {
      debugPrint('[map] 纯 GPS 兜底失败: ${e.runtimeType}');
      return null;
    }
  }
}
