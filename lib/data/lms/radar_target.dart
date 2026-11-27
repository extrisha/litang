import '../geo/coordinate_utils.dart';

/// 一次雷达签到要上报的坐标（已换算成 GCJ-02）。
class RadarTarget {
  const RadarTarget({
    required this.latitude,
    required this.longitude,
    required this.accuracy,
    this.label = '',
  });

  /// 已换算成 GCJ-02 的纬度。
  final double latitude;

  /// 已换算成 GCJ-02 的经度。
  final double longitude;

  final double accuracy;

  /// 可选说明。
  final String label;
}

/// 默认上报精度（米）。
const double kRadarDefaultAccuracy = 15.0;

/// 将设备 WGS-84 定位转换为 GCJ-02 雷达签到目标。
RadarTarget? resolveDeviceRadarTarget(DeviceLocation? devicePosition) {
  if (devicePosition == null) return null;
  final (gcjLat, gcjLng) = CoordinateUtils.wgs84ToGcj02(
    devicePosition.latitude,
    devicePosition.longitude,
  );
  final accuracy = devicePosition.accuracy;
  return RadarTarget(
    latitude: gcjLat,
    longitude: gcjLng,
    accuracy: (accuracy != null && accuracy > 0)
        ? accuracy
        : kRadarDefaultAccuracy,
  );
}

/// 设备定位快照（避免直接依赖 geolocator 的 Position 方便单测）。
class DeviceLocation {
  const DeviceLocation({
    required this.latitude,
    required this.longitude,
    this.accuracy,
    this.timestamp,
  });

  /// WGS-84 纬度。
  final double latitude;

  /// WGS-84 经度。
  final double longitude;

  /// 米。
  final double? accuracy;
  final DateTime? timestamp;
}
