import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import 'package:project_usst/services/local_notification_hub.dart';

void main() {
  setUpAll(() {
    tz_data.initializeTimeZones();
  });

  group('LocalNotificationHub.resolveWindowsTimezoneName', () {
    test('UTC+8 命中 Asia/Shanghai', () {
      expect(
        LocalNotificationHub.resolveWindowsTimezoneName(
          const Duration(hours: 8),
        ),
        'Asia/Shanghai',
      );
    });

    test('UTC+0 命中 UTC', () {
      expect(
        LocalNotificationHub.resolveWindowsTimezoneName(Duration.zero),
        'UTC',
      );
    });

    test('UTC-5 命中 Etc/GMT+5 且偏移一致', () {
      final name = LocalNotificationHub.resolveWindowsTimezoneName(
        const Duration(hours: -5),
      );
      expect(name, 'Etc/GMT+5');
      expect(
        tz.getLocation(name).currentTimeZone.offset,
        const Duration(hours: -5),
      );
    });

    test('UTC+9 命中 Etc/GMT-9 且偏移一致', () {
      final name = LocalNotificationHub.resolveWindowsTimezoneName(
        const Duration(hours: 9),
      );
      expect(name, 'Etc/GMT-9');
      expect(
        tz.getLocation(name).currentTimeZone.offset,
        const Duration(hours: 9),
      );
    });

    test('半小时偏移 UTC+5:30 命中对应 IANA 时区', () {
      final name = LocalNotificationHub.resolveWindowsTimezoneName(
        const Duration(hours: 5, minutes: 30),
      );
      expect(
        tz.getLocation(name).currentTimeZone.offset,
        const Duration(hours: 5, minutes: 30),
      );
    });

    test('不存在的偏移兜底回退 Asia/Shanghai', () {
      expect(
        LocalNotificationHub.resolveWindowsTimezoneName(
          const Duration(minutes: 17),
        ),
        'Asia/Shanghai',
      );
    });
  });
}
