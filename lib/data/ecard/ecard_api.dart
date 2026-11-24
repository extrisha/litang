import 'package:dio/dio.dart';

import '../app_exception.dart';
import '../http/api_client.dart';
import 'ecard_auth.dart';
import 'ecard_config.dart';
import 'ecard_models.dart';

/// 学校一卡通业务接口：消费二维码与月度消费流水。
class EcardApi {
  EcardApi({EcardAuth? auth, EcardConfigService? configService, Dio? dio})
    : _auth = auth ?? EcardAuth.instance,
      _configService = configService ?? EcardConfigService.instance,
      _dio = dio ?? ApiClient.dio;

  static final EcardApi instance = EcardApi();

  static final RegExp _monthPattern = RegExp(r'^\d{4}-\d{2}$');
  static final RegExp _authErrorPattern = RegExp(
    r'登录|过期|失效|授权|未认证|token',
    caseSensitive: false,
  );

  static bool _looksAuthFailure(int? bizCode, String message) =>
      bizCode == -2 || _authErrorPattern.hasMatch(message);

  final EcardAuth _auth;
  final EcardConfigService _configService;
  final Dio _dio;

  /// 获取动态消费二维码文本；遇到会话失效会自动清空 `sw-Authorization` 重试一次。
  Future<EcardQrData> fetchQrCode({
    EcardQrMode mode = EcardQrMode.offline,
  }) async {
    final config = await _configService.resolve();
    final path = mode == EcardQrMode.offline ? '/qrcode/offline' : '/qrcode/h5';

    for (var attempt = 0; attempt < 2; attempt++) {
      final swToken = await _auth.ensureSwToken(forceRefresh: attempt == 1);
      final Response<dynamic> resp;
      try {
        resp = await _dio.get<dynamic>(
          '${config.ecardApiBase}$path',
          options: Options(
            responseType: ResponseType.plain,
            headers: <String, String>{
              'Content-Type': 'application/json',
              'sw-Authorization': swToken,
            },
          ),
        );
      } catch (e) {
        throw EcardException(AppFailure.network, '消费码获取失败，请检查网络连接', cause: e);
      }

      final status = resp.statusCode ?? 0;
      if (status == 401 || status == 403) {
        await _auth.invalidateSwToken();
        if (attempt == 0) continue;
        throw const EcardException(AppFailure.auth, '一卡通会话已过期，请重新认证');
      }

      final map = decodeEcardJsonMap(resp.data);
      if (map == null) {
        throw const EcardException(AppFailure.parse, '一卡通接口返回格式异常，请稍后重试');
      }

      final bizCode = (map['code'] as num?)?.toInt();
      if (bizCode == 0) {
        final qr = parseEcardQrText(map);
        if (qr.isEmpty) {
          throw const EcardException(AppFailure.parse, '消费码内容为空，请重试');
        }
        return EcardQrData(qrcode: qr, mode: mode, fetchedAt: DateTime.now());
      }

      final msg = (map['message'] as String?) ?? '请稍后重试';
      final isAuth = _looksAuthFailure(bizCode, msg);
      if (attempt == 0 && isAuth) {
        await _auth.invalidateSwToken();
        continue;
      }
      throw EcardException(
        isAuth ? AppFailure.auth : AppFailure.server,
        '消费码获取失败：$msg',
      );
    }
    throw const EcardException(AppFailure.unknown, '消费码获取失败，请稍后重试');
  }

  /// 按月拉取一卡通消费流水（[yearMonth] 格式为 `yyyy-MM`，如 `2026-11`）。
  Future<EcardMonthlyTransactions> fetchMonthlyTransactions(
    String yearMonth,
  ) async {
    final month = yearMonth.trim();
    if (!_monthPattern.hasMatch(month)) {
      throw const EcardException(AppFailure.parse, '月份格式无效');
    }
    final config = await _configService.resolve();

    for (var attempt = 0; attempt < 2; attempt++) {
      final swToken = await _auth.ensureSwToken(forceRefresh: attempt == 1);
      final Response<dynamic> resp;
      try {
        resp = await _dio.get<dynamic>(
          '${config.ecardApiBase}/user/transdtl',
          queryParameters: <String, String>{'m': month},
          options: Options(
            responseType: ResponseType.plain,
            headers: <String, String>{
              'Content-Type': 'text/plain',
              'sw-Authorization': swToken,
            },
          ),
        );
      } catch (e) {
        throw EcardException(AppFailure.network, '消费流水拉取失败，请检查网络连接', cause: e);
      }

      final status = resp.statusCode ?? 0;
      if (status == 401 || status == 403) {
        await _auth.invalidateSwToken();
        if (attempt == 0) continue;
        throw const EcardException(AppFailure.auth, '一卡通会话已过期，请重新认证');
      }

      final map = decodeEcardJsonMap(resp.data);
      if (map == null) {
        throw const EcardException(AppFailure.parse, '消费流水返回格式异常，请稍后重试');
      }

      final bizCode = (map['code'] as num?)?.toInt();
      if (bizCode == 0) {
        final parsed = parseEcardMonthlyTransactions(month, map);
        if (parsed == null) {
          throw const EcardException(AppFailure.parse, '消费流水解析失败，请稍后重试');
        }
        return parsed;
      }

      if (bizCode == -2 && attempt == 0) {
        await _auth.invalidateSwToken();
        continue;
      }
      final msg = (map['message'] as String?) ?? '请稍后重试';
      throw EcardException(
        bizCode == -2 ? AppFailure.auth : AppFailure.server,
        '消费流水查询失败：$msg',
      );
    }
    throw const EcardException(AppFailure.unknown, '消费流水查询失败，请稍后重试');
  }
}
