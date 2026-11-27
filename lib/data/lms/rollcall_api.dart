import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import '../app_exception.dart';
import '../auth/cas_client.dart';
import 'device_id.dart';
import 'rollcall_model.dart';
import 'rollcall_qr.dart';
import 'rollcall_result.dart';

export 'rollcall_model.dart';
export 'rollcall_qr.dart';
export 'rollcall_result.dart';

/// 一网畅学签到接口。
class RollcallApi {
  RollcallApi(this.client);

  final CasClient client;

  static const String host = '1906.usst.edu.cn';
  static const String _base = 'https://$host';

  /// 拉取「正在进行中」的签到（周末/无课时返回空列表）。
  ///
  /// 按数据层契约（`AppException`）：返回空列表只表示「确实没有进行中的签到」；
  /// 登录失效 / 网络失败 / 拿到 HTML 页面都必须抛，不能伪装成空。
  Future<List<Rollcall>> fetchOngoing() async {
    final Response<dynamic> resp;
    try {
      resp = await client.getApi(
        Uri.parse('$_base/api/radar/rollcalls?api_version=1.1.0'),
      );
    } catch (e) {
      final isServer =
          e is DioException &&
          e.type == DioExceptionType.badResponse &&
          (e.response?.statusCode ?? 0) >= 500;
      throw AppException(
        isServer ? AppFailure.server : AppFailure.network,
        isServer ? '一网畅学服务暂时不可用，请稍后重试' : '签到信息拉取失败，请检查网络',
        e,
      );
    }
    final status = resp.statusCode ?? 0;
    if (status == 401 || status == 403) {
      throw const AppException(AppFailure.auth, '一网畅学登录已失效，请重新登录后重试');
    }
    if (status < 200 || status >= 300) {
      throw AppException(AppFailure.server, '签到信息拉取失败（HTTP $status）');
    }
    final raw = resp.data ?? '';
    final text = raw.trim();
    if (text.startsWith('<')) {
      // 拿到的是 HTML（登录页 / 错误页），说明会话已经失效
      throw const AppException(AppFailure.auth, '一网畅学登录已失效，请重新登录后重试');
    }
    final dynamic decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException catch (e) {
      throw AppException(AppFailure.parse, '签到信息返回数据无法解析，请稍后重试', e);
    }
    final items = decoded is Map ? decoded['rollcalls'] : decoded;
    if (items is! List ||
        items.any((item) => item is! Map) ||
        (decoded is Map && decoded['success'] == false)) {
      throw const AppException(AppFailure.parse, '签到列表缺失或不完整，请稍后重试');
    }
    final records = parseOngoing(raw);
    if (records.length != items.length) {
      throw const AppException(AppFailure.parse, '签到记录不完整，请稍后重试');
    }
    return records;
  }

  /// 数字口令签到。
  ///
  /// 服务端要的是 `{"deviceId": ..., "numberCode": ...}`；
  /// 之前发的是 `{"code": ...}`，字段名不对，所以永远签不上。
  Future<SignResult> answerNumber(Rollcall rollcall, String code) async {
    final deviceId = await TronDeviceId.get();
    return _put(
      '/api/rollcall/${rollcall.id}/answer_number_rollcall',
      <String, dynamic>{'deviceId': deviceId, 'numberCode': code.trim()},
    );
  }

  /// 自主签到（self_registration）。
  ///
  /// 官方网页端就是发一个空的 `{}`：这种点名没有口令、没有坐标、也没有二维码，
  /// 只要点到就能签上。参考 auto-Tronclass 的 `self_registration_runtime`。
  Future<SignResult> answerSelfRegistration(Rollcall rollcall) async {
    return _put(
      '/api/rollcall/${rollcall.id}/answer_self_registration_rollcall',
      const <String, dynamic>{},
    );
  }

  /// 二维码签到。
  ///
  /// 先按官方协议把二维码解成 `(rollcallId, data)`，提交时只发 `data`。
  /// 如果二维码本身没带 rollcallId，就用列表里的 id 兜底。
  Future<SignResult> answerQr(Rollcall rollcall, String raw) async {
    final payload = QrPayload.parse(raw);
    if (payload == null) {
      return const SignResult(
        success: false,
        message: '无法识别这个二维码，请对准老师屏幕上的签到码重试',
      );
    }
    final qrId = payload.rollcallId;
    final id = (qrId != null && qrId > 0)
        ? qrId
        : (int.tryParse(rollcall.id) ?? 0);
    if (id <= 0) {
      return const SignResult(
        success: false,
        message: '二维码里没有签到 ID，请刷新签到列表后重试',
      );
    }
    final deviceId = await TronDeviceId.get();
    return _put('/api/rollcall/$id/answer_qr_rollcall', <String, dynamic>{
      'deviceId': deviceId,
      'data': payload.data,
    });
  }

  /// 雷达签到：上报**已经换算成 GCJ-02 的签到基准点**。
  ///
  /// 坐标由 [resolveRadarTarget] 决定（教师基准点 > 教学楼基准点 > 本机定位），
  /// 调用方不要再自己转一次坐标系。
  ///
  /// 对齐 USST 参考实现 `usst-jwgl-client` 的 `answerRadarRollcall`：
  /// - 接口是 `/answer?api_version=1.76`（不是 `/position`，也不是 `/lite`）。
  /// - 请求体固定为 `deviceId / latitude / longitude / accuracy / altitude /
  ///   radarSignal: null`；USST 的雷达点名是纯坐标比对，不自己构造
  ///   `radarSignal`，需要信标的课堂参考实现也明确提示「需要教室蓝牙信号」。
  Future<SignResult> reportRadarPosition(
    Rollcall rollcall,
    double latitude,
    double longitude, {
    double? accuracy,
  }) async {
    final deviceId = await TronDeviceId.get();
    final body = buildRadarPayload(
      deviceId: deviceId,
      latitude: latitude,
      longitude: longitude,
      accuracy: accuracy,
    );
    final resp = await client.sendJson(
      Uri.parse('$_base/api/rollcall/${rollcall.id}/answer?api_version=1.76'),
      method: 'PUT',
      data: body,
    );
    return _result(resp);
  }

  /// 构造雷达请求体（公开供单测）。
  ///
  /// `altitude` 固定 10.0、`radarSignal` 固定 null，与 USST 参考实现一致；
  /// 不要额外塞 `altitudeAccuracy` / `heading` / `speed`，服务端并不需要。
  @visibleForTesting
  static Map<String, dynamic> buildRadarPayload({
    required String deviceId,
    required double latitude,
    required double longitude,
    double? accuracy,
  }) => <String, dynamic>{
    'deviceId': deviceId,
    'latitude': latitude,
    'longitude': longitude,
    'accuracy': (accuracy != null && accuracy > 0) ? accuracy : 15.0,
    'altitude': 10.0,
    'radarSignal': null,
  };

  Future<SignResult> _put(String path, Map<String, dynamic> data) async {
    final resp = await client.sendJson(
      Uri.parse('$_base$path'),
      method: 'PUT',
      data: data,
    );
    return _result(resp);
  }

  SignResult _result(Response<String> resp) {
    return parseSignResult(
      resp.statusCode ?? 0,
      resp.data ?? '',
      realUrl: resp.realUri.toString(),
    );
  }

  /// 解析签到提交的 HTTP 响应（公开供单元测试与调试）
  static SignResult parseSignResult(
    int code,
    String body, {
    String realUrl = '',
  }) {
    Map<String, dynamic>? map;
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        map = decoded;
      }
    } catch (_) {
      // 有些成功响应是空 body / HTML
    }
    final errorCode =
        (map?['errorCode'] ?? map?['error_code'] ?? map?['code'])
            ?.toString()
            .trim()
            .toUpperCase() ??
        '';
    const radarErrors = <String, String>{
      'ROLLCALL_RADAR_OUT_OF_SCOPE': '定位超出签到范围，请靠近上课教室后重试',
      'RADAR_ROLLCALL_POSITION_INVALID': '定位坐标无效，请重新定位后重试',
      'ROLLCALL_DEVICE_ALREADY_IN_USE': '这台设备已经给其他账号签过到了',
      'RADAR_SIGNAL_INVALID_NO_SIGNAL': '本堂课开启了蓝牙信标验证，需要教室蓝牙信号支持',
    };
    if (code >= 200 && code < 300) {
      final lowerUrl = realUrl.toLowerCase();
      final looksLikeLogin =
          lowerUrl.contains('/auth/') ||
          lowerUrl.contains('passport') ||
          lowerUrl.endsWith('/login');
      // 会话失效时 Dio 会跟到登录页并拿到 200 HTML，不能当成签到成功
      if (looksLikeLogin || body.trimLeft().startsWith('<')) {
        return const SignResult(success: false, message: '登录状态已失效，请重新登录教务系统');
      }
      final rawErrorCode = map?['errorCode'] ?? map?['error_code'];
      final hasExplicitErrorCode =
          rawErrorCode != null &&
          rawErrorCode != 0 &&
          '$rawErrorCode'.trim().isNotEmpty &&
          '$rawErrorCode'.trim() != '0';
      final rawErrorField = map?['error'];
      final hasErrorMessage =
          rawErrorField != null &&
          rawErrorField != false &&
          '$rawErrorField'.trim().isNotEmpty &&
          map?['status_name'] == null;
      final hasErrorPayload =
          map != null &&
          (map['success'] == false ||
              radarErrors.containsKey(errorCode) ||
              hasExplicitErrorCode ||
              hasErrorMessage);
      if (!hasErrorPayload && (body.trim().isEmpty || map != null)) {
        final statusName = map?['status_name']?.toString();
        return SignResult(success: true, statusName: statusName);
      }
    }
    var message = '签到失败（HTTP $code）';
    if (radarErrors.containsKey(errorCode)) {
      return SignResult(success: false, message: radarErrors[errorCode]);
    }
    // 对齐参考实现：401/403 是会话失效，404 是点名已结束/关闭。
    if (code == 401 || code == 403) {
      return const SignResult(success: false, message: '登录状态已失效，请重新登录教务系统');
    }
    if (code == 404) {
      return const SignResult(success: false, message: '点名已结束或已关闭');
    }
    final rawMsg =
        (map?['message'] ?? map?['error'] ?? map?['msg'])?.toString().trim() ??
        '';
    final lowerMsg = rawMsg.toLowerCase();
    if (lowerMsg.contains('out of roll scope') ||
        lowerMsg.contains('out of scope') ||
        lowerMsg.contains('out of rollcall scope')) {
      return const SignResult(success: false, message: '定位超出签到范围，请靠近上课教室后重试');
    }
    if (lowerMsg.contains('position invalid') ||
        lowerMsg.contains('invalid position')) {
      return const SignResult(success: false, message: '定位坐标无效，请重新定位后重试');
    }
    if (lowerMsg.contains('device already in use') ||
        lowerMsg.contains('device_already_in_use')) {
      return const SignResult(success: false, message: '这台设备已经给其他账号签过到了');
    }
    if (lowerMsg.contains('no signal') || lowerMsg.contains('radar signal')) {
      return const SignResult(
        success: false,
        message: '本堂课开启了蓝牙信标验证，需要教室蓝牙信号支持',
      );
    }
    if (rawMsg.isNotEmpty) {
      message = rawMsg;
    }
    return SignResult(success: false, message: message);
  }

  /// 解析 /api/radar/rollcalls 的响应。
  static List<Rollcall> parseOngoing(String raw) {
    final text = raw.trimLeft();
    if (!text.startsWith('{') && !text.startsWith('[')) {
      return const <Rollcall>[];
    }
    try {
      final decoded = jsonDecode(text);
      final list = decoded is Map
          ? (decoded['rollcalls'] as List<dynamic>? ?? <dynamic>[])
          : (decoded is List ? decoded : const <dynamic>[]);
      final out = <Rollcall>[];
      for (final item in list) {
        if (item is Map) {
          final rollcall = Rollcall.fromJson(item.cast<String, dynamic>());
          if (rollcall != null) {
            out.add(rollcall);
          }
        }
      }
      return out;
    } catch (_) {
      return const <Rollcall>[];
    }
  }
}
