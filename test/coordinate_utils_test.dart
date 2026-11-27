import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/geo/coordinate_utils.dart';

void main() {
  // 公开的 GCJ-02 参考向量（eviltransform / 高德系实现通用测试集）。
  const wgsLat = 31.1774276;
  const wgsLng = 121.5272106;
  const gcjLat = 31.17530398364597;
  const gcjLng = 121.531541859215;

  test('WGS84 转 GCJ02 命中标准参考向量', () {
    final (lat, lng) = CoordinateUtils.wgs84ToGcj02(wgsLat, wgsLng);
    expect(lat, closeTo(gcjLat, 1e-6));
    expect(lng, closeTo(gcjLng, 1e-6));
  });

  test('transformDelta 的 x/y 不能写反（写反会偏约 390 米）', () {
    final (lat, lng) = CoordinateUtils.wgs84ToGcj02(31.291731, 121.556084);
    expect(lat, lessThan(31.291731));
    expect(lng, greaterThan(121.556084));
    final distance = CoordinateUtils.distanceMeters(
      31.291731,
      121.556084,
      lat,
      lng,
    );
    expect(distance, greaterThan(300));
    expect(distance, lessThan(600));
  });

  test('境外坐标不转换', () {
    final (lat, lng) = CoordinateUtils.wgs84ToGcj02(48.8566, 2.3522);
    expect(lat, 48.8566);
    expect(lng, 2.3522);
  });

  test('GCJ02 转回 WGS84 误差在米级', () {
    final (backLat, backLng) = CoordinateUtils.gcj02ToWgs84(gcjLat, gcjLng);
    final error = CoordinateUtils.distanceMeters(
      wgsLat,
      wgsLng,
      backLat,
      backLng,
    );
    expect(error, lessThan(10));
  });

  test('两点距离：同点为 0，一教东到三教约 350 米', () {
    expect(CoordinateUtils.distanceMeters(31.29, 121.55, 31.29, 121.55), 0);
    final distance = CoordinateUtils.distanceMeters(
      31.291731,
      121.556084,
      31.294850,
      121.555663,
    );
    expect(distance, greaterThan(250));
    expect(distance, lessThan(500));
  });
}
