import 'package:flutter_test/flutter_test.dart';

import 'package:project_usst/data/lms/rollcall_api.dart';

void main() {
  group('RollcallApi.buildRadarPayload（对齐 usst-jwgl-client）', () {
    test('字段固定：accuracy 默认 15、altitude 10.0、radarSignal null', () {
      final body = RollcallApi.buildRadarPayload(
        deviceId: 'uuid',
        latitude: 31.29464,
        longitude: 121.55350,
      );
      expect(body['deviceId'], 'uuid');
      expect(body['latitude'], 31.29464);
      expect(body['longitude'], 121.55350);
      expect(body['accuracy'], 15.0);
      expect(body['altitude'], 10.0);
      expect(body.containsKey('radarSignal'), isTrue);
      expect(body['radarSignal'], isNull);
      expect(body.containsKey('altitudeAccuracy'), isFalse);
      expect(body.containsKey('heading'), isFalse);
      expect(body.containsKey('speed'), isFalse);
    });

    test('传入精度时使用实际精度，不改变其它字段', () {
      final body = RollcallApi.buildRadarPayload(
        deviceId: 'uuid',
        latitude: 31.0,
        longitude: 121.0,
        accuracy: 8.5,
      );
      expect(body['accuracy'], 8.5);
      expect(body['altitude'], 10.0);
      expect(body['radarSignal'], isNull);
    });
  });

  group('RollcallApi.parseSignResult', () {
    test('成功签到响应', () {
      final res = RollcallApi.parseSignResult(200, '{"status_name":"已签到"}');
      expect(res.success, isTrue);
      expect(res.statusName, '已签到');
    });

    test('200 响应但跟随到登录页判定为失效', () {
      final res = RollcallApi.parseSignResult(
        200,
        '<html>login</html>',
        realUrl: 'https://1906.usst.edu.cn/auth/login',
      );
      expect(res.success, isFalse);
      expect(res.message, contains('登录状态已失效'));
    });

    test('200 响应但返回 HTML 判定为登录失效', () {
      final res = RollcallApi.parseSignResult(200, '  <html>login</html>');
      expect(res.success, isFalse);
      expect(res.message, contains('登录状态已失效'));
    });

    test('200 响应但 JSON 含业务错误时判定为失败', () {
      final res1 = RollcallApi.parseSignResult(
        200,
        '{"success":false,"message":"点名已关闭"}',
      );
      expect(res1.success, isFalse);
      expect(res1.message, '点名已关闭');

      final res2 = RollcallApi.parseSignResult(
        200,
        '{"errorCode":"ROLLCALL_RADAR_OUT_OF_SCOPE"}',
      );
      expect(res2.success, isFalse);
      expect(res2.message, '定位超出签到范围，请靠近上课教室后重试');
    });

    test('401/403 提示重新登录，404 提示点名已结束', () {
      final unauth = RollcallApi.parseSignResult(401, '');
      expect(unauth.success, isFalse);
      expect(unauth.message, contains('重新登录'));

      final forbidden = RollcallApi.parseSignResult(403, '');
      expect(forbidden.message, contains('重新登录'));

      final gone = RollcallApi.parseSignResult(404, '');
      expect(gone.success, isFalse);
      expect(gone.message, contains('已结束'));
    });

    test('errorCode 触发友好提示', () {
      final res = RollcallApi.parseSignResult(
        400,
        '{"errorCode":"ROLLCALL_RADAR_OUT_OF_SCOPE"}',
      );
      expect(res.success, isFalse);
      expect(res.message, '定位超出签到范围，请靠近上课教室后重试');
    });

    test('error_code（下划线风格）兼容映射', () {
      final res = RollcallApi.parseSignResult(
        400,
        '{"error_code":"ROLLCALL_RADAR_OUT_OF_SCOPE"}',
      );
      expect(res.success, isFalse);
      expect(res.message, '定位超出签到范围，请靠近上课教室后重试');
    });

    test('英文 message/error（如 out of roll scope）转为友好中文', () {
      final res1 = RollcallApi.parseSignResult(
        400,
        '{"message":"out of roll scope"}',
      );
      expect(res1.success, isFalse);
      expect(res1.message, '定位超出签到范围，请靠近上课教室后重试');

      final res2 = RollcallApi.parseSignResult(
        400,
        '{"error":"Position out of scope"}',
      );
      expect(res2.success, isFalse);
      expect(res2.message, '定位超出签到范围，请靠近上课教室后重试');
    });

    test('蓝牙信标缺失错误映射', () {
      final res = RollcallApi.parseSignResult(
        400,
        '{"errorCode":"RADAR_SIGNAL_INVALID_NO_SIGNAL"}',
      );
      expect(res.success, isFalse);
      expect(res.message, contains('蓝牙信标验证'));
    });

    test('设备重复签到错误映射', () {
      final res = RollcallApi.parseSignResult(
        400,
        '{"error_code":"ROLLCALL_DEVICE_ALREADY_IN_USE"}',
      );
      expect(res.success, isFalse);
      expect(res.message, '这台设备已经给其他账号签过到了');
    });
  });
}
