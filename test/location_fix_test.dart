import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:project_usst/data/geo/location_fix.dart';

/// 构造一个"刚刚测到"的 Position
Position _position({
  double accuracy = 10,
  Duration age = Duration.zero,
  double heading = 0,
}) {
  return Position(
    longitude: 121.55,
    latitude: 31.29,
    timestamp: DateTime.now().subtract(age),
    accuracy: accuracy,
    altitude: 0,
    altitudeAccuracy: 0,
    heading: heading,
    headingAccuracy: 0,
    speed: 0,
    speedAccuracy: 0,
  );
}

void main() {
  group('上次位置能不能用', () {
    test('新鲜且精度够：可用', () {
      expect(MapLocationFixer.isUsable(_position()), isTrue);
    });

    test('太旧（超过 5 分钟）：不可用', () {
      expect(
        MapLocationFixer.isUsable(_position(age: const Duration(minutes: 6))),
        isFalse,
      );
    });

    test('精度差于 100 米：不可用', () {
      expect(MapLocationFixer.isUsable(_position(accuracy: 101)), isFalse);
      expect(MapLocationFixer.isUsable(_position(accuracy: 100)), isTrue);
    });

    test('精度非正或非有限值：不可用', () {
      expect(MapLocationFixer.isUsable(_position(accuracy: 0)), isFalse);
      expect(MapLocationFixer.isUsable(_position(accuracy: -1)), isFalse);
      expect(
        MapLocationFixer.isUsable(_position(accuracy: double.nan)),
        isFalse,
      );
    });

    test('时间戳在未来（设备时间被改过）：不可用', () {
      expect(
        MapLocationFixer.isUsable(_position(age: const Duration(minutes: -1))),
        isFalse,
      );
    });
  });

  test('取点预算与阈值是常量，不再散在页面里', () {
    // 这几个数字原来写在 map_page 的私有常量/方法里，改一处要翻两个文件
    expect(MapLocationFixer.fixBudget, const Duration(milliseconds: 2500));
    expect(MapLocationFixer.gpsFallbackBudget, const Duration(seconds: 5));
    expect(MapLocationFixer.maxCachedAge, const Duration(minutes: 5));
    expect(MapLocationFixer.maxUsableAccuracy, 100);
    expect(MapLocationFixer.goodEnoughAccuracy, 15);
  });
}
