import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/app_exception.dart';
import 'package:project_usst/data/auth/cas_client.dart';
import 'package:project_usst/data/auth/jwgl_auth.dart';
import 'package:project_usst/data/auth/session_store.dart';
import 'package:project_usst/data/ecard/ecard_api.dart';
import 'package:project_usst/data/ecard/ecard_auth.dart';
import 'package:project_usst/data/ecard/ecard_config.dart';
import 'package:project_usst/data/ecard/ecard_models.dart';
import 'package:project_usst/data/ecard/ecard_session_store.dart';

class _StubStore extends EcardSessionStore {
  @override
  Future<EcardStoredSession?> load() async => null;
  @override
  Future<void> save(EcardStoredSession session) async {}
  @override
  Future<void> clear() async {}
}

class _StubSessionStore extends SessionStore {
  @override
  Future<StoredSession?> load() async => null;
  @override
  Future<void> save(
    CasClient c, {
    required String username,
    String? password,
  }) async {}
  @override
  Future<String> loadUsername() async => '';
  @override
  Future<void> clear() async {}
}

class _StubJwgl extends JwglAuth {
  _StubJwgl() : super.forTesting(_StubSessionStore());
  @override
  bool get isLoggedIn => false;
  @override
  String get activeAccount => '';
}

class _FakeEcardAuth extends EcardAuth {
  _FakeEcardAuth()
    : super.forTesting(
        store: _StubStore(),
        configService: EcardConfigService.forTesting(dio: Dio()),
        jwgl: _StubJwgl(),
        dio: Dio(),
      );

  int ensureCalls = 0;
  int invalidateCalls = 0;

  @override
  Future<String> ensureSwToken({bool forceRefresh = false}) async {
    ensureCalls++;
    return forceRefresh ? 'Bearer fresh' : 'Bearer initial';
  }

  @override
  Future<void> invalidateSwToken() async {
    invalidateCalls++;
  }
}

class _ApiAdapter implements HttpClientAdapter {
  _ApiAdapter(this.handler);
  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) => handler(options);

  @override
  void close({bool force = false}) {}
}

void main() {
  test('fetchQrCode 正常取码与 401 自动刷新重试', () async {
    final auth = _FakeEcardAuth();
    var calls = 0;
    final dio = Dio(BaseOptions(validateStatus: (s) => s != null && s < 500))
      ..httpClientAdapter = _ApiAdapter((options) async {
        calls++;
        expect(options.uri.path, endsWith('/qrcode/offline'));
        if (calls == 1) {
          return ResponseBody.fromString(
            '{"code":-2,"message":"expired"}',
            401,
          );
        }
        expect(options.headers['sw-Authorization'], 'Bearer fresh');
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'code': 0,
            'data': <String, dynamic>{'qrcode': 'QR-DATA-105'},
          }),
          200,
        );
      });

    final api = EcardApi(
      auth: auth,
      configService: EcardConfigService.forTesting(
        dio: dio,
        remoteUrls: const <String>[],
      ),
      dio: dio,
    );

    final qr = await api.fetchQrCode();
    expect(qr.qrcode, 'QR-DATA-105');
    expect(auth.invalidateCalls, 1);
    expect(auth.ensureCalls, 2);
  });

  test('fetchQrCode 失败必抛 AppException（不返回空）', () async {
    final auth = _FakeEcardAuth();
    final dio = Dio()
      ..httpClientAdapter = _ApiAdapter(
        (_) async => ResponseBody.fromString('<html>error</html>', 200),
      );
    final api = EcardApi(
      auth: auth,
      configService: EcardConfigService.forTesting(
        dio: dio,
        remoteUrls: const <String>[],
      ),
      dio: dio,
    );

    await expectLater(api.fetchQrCode(), throwsA(isA<AppException>()));
  });

  test('fetchQrCode 遇到非鉴权服务端错误不误清 swToken，只发 1 次请求直接抛 AppException', () async {
    final auth = _FakeEcardAuth();
    var calls = 0;
    final dio = Dio(BaseOptions(validateStatus: (s) => s != null && s < 500))
      ..httpClientAdapter = _ApiAdapter((_) async {
        calls++;
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{'code': 500, 'message': '服务繁忙'}),
          200,
        );
      });
    final api = EcardApi(
      auth: auth,
      configService: EcardConfigService.forTesting(
        dio: dio,
        remoteUrls: const <String>[],
      ),
      dio: dio,
    );

    await expectLater(api.fetchQrCode(), throwsA(isA<AppException>()));
    expect(calls, 1);
    expect(auth.invalidateCalls, 0);
  });

  test('fetchMonthlyTransactions：正常账单、合法空月（cnt=0）、失败抛 AppException', () async {
    final auth = _FakeEcardAuth();
    final dio = Dio(BaseOptions(validateStatus: (s) => s != null && s < 500))
      ..httpClientAdapter = _ApiAdapter((options) async {
        expect(options.headers['Content-Type'], 'text/plain');
        final m = options.uri.queryParameters['m'];
        if (m == '2026-11') {
          return ResponseBody.fromString(
            jsonEncode(<String, dynamic>{
              'code': 0,
              'data': <String, dynamic>{
                'cnt': 2,
                'dtls': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'transname': '食堂消费',
                    'tradetype': 2,
                    'amount': 12.5,
                    'termname': '一食堂二楼',
                    'transtime': '2026-11-24 12:10:00',
                  },
                  <String, dynamic>{
                    'transname': '微信充值',
                    'tradetype': 1,
                    'amount': 100.0,
                    'termname': '在线充值',
                    'transtime': '2026-11-20 09:00:00',
                  },
                ],
              },
            }),
            200,
          );
        }
        if (m == '2026-10') {
          return ResponseBody.fromString(
            jsonEncode(<String, dynamic>{
              'code': 0,
              'data': <String, dynamic>{'cnt': 0, 'dtls': <dynamic>[]},
            }),
            200,
          );
        }
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{'code': 500, 'message': 'server error'}),
          200,
        );
      });

    final api = EcardApi(
      auth: auth,
      configService: EcardConfigService.forTesting(
        dio: dio,
        remoteUrls: const <String>[],
      ),
      dio: dio,
    );

    final nov = await api.fetchMonthlyTransactions('2026-11');
    expect(nov.items.length, 2);
    expect(nov.items[0].formattedAmount, '-12.50');
    expect(nov.items[1].formattedAmount, '+100.00');
    expect(nov.totalExpense, 12.5);
    expect(nov.totalIncome, 100.0);

    final oct = await api.fetchMonthlyTransactions('2026-10');
    expect(oct.items, isEmpty);

    await expectLater(
      api.fetchMonthlyTransactions('2026-09'),
      throwsA(isA<AppException>()),
    );
  });

  test('fetchMonthlyTransactions 遇到含失效文案的错误码自动清 token 重试并归类 auth', () async {
    final auth = _FakeEcardAuth();
    var calls = 0;
    final dio = Dio(BaseOptions(validateStatus: (s) => s != null && s < 500))
      ..httpClientAdapter = _ApiAdapter((_) async {
        calls++;
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'code': 40100,
            'message': 'token 已过期，请重新登录',
          }),
          200,
        );
      });

    final api = EcardApi(
      auth: auth,
      configService: EcardConfigService.forTesting(
        dio: dio,
        remoteUrls: const <String>[],
      ),
      dio: dio,
    );

    await expectLater(
      api.fetchMonthlyTransactions('2026-11'),
      throwsA(
        isA<EcardException>().having(
          (e) => e.failure,
          'failure',
          AppFailure.auth,
        ),
      ),
    );
    expect(calls, 2);
    expect(auth.invalidateCalls, 1);
  });
}
