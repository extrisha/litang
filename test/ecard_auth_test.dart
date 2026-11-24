import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/auth/cas_client.dart';
import 'package:project_usst/data/auth/jwgl_auth.dart';
import 'package:project_usst/data/auth/session_store.dart';
import 'package:project_usst/data/ecard/ecard_auth.dart';
import 'package:project_usst/data/ecard/ecard_config.dart';
import 'package:project_usst/data/ecard/ecard_models.dart';
import 'package:project_usst/data/ecard/ecard_session_store.dart';

const String _testSpki3072 =
    'MIIBojANBgkqhkiG9w0BAQEFAAOCAY8AMIIBigKCAYEAx7gRmxEksdeuu6nkjs6D'
    'FVV3VSIpVPqfcGegmV8nKuRBWxQAmWYYuNNWvKlv0h816ttnBkZeZJbdHTjRg8yJ'
    'CPAPLn98mnfqcK60667B/WbjLUPeEM97gTmVYlYwABLNA1axGwpc4Nkm+Pd1nhxo'
    'CY1kG5U3Z/S9Oewk/zFqftojjdWozXvHB2gZReV5lgNiKCw/QVcYwGBqmfbAo+gb'
    '/cv740mJ6JmXw/x024eRAmbP7Mm5KkWUhkpoh3JF5//OikP61nUn6vcyiKHYWoFc'
    'l46T7sIdvWcJtu1dQEz0YQGaYEtt2DjgQOTW+90hl3V85PGomk2zYT/OeQHGuzGF'
    'f+1RFM7i6S/X3uI+Cx6WVXShIMadxlMNq3JNtvmtRZ4/NigG/hzCrrFb0qSVVojg'
    '/u5rLTyXj6QWrjtbRereUFegoGjf011WPrFKZ/S0ikBY4mPoKQeg6kLZv2iDQiVd'
    'sKbttbJ8DXFsW4WUj1fO83Mmpypm6T2rn0nhY/zbo/SFAgMBAAE=';

class _MemoryEcardStore extends EcardSessionStore {
  EcardStoredSession? stored;

  @override
  Future<EcardStoredSession?> load() async => stored;

  @override
  Future<void> save(EcardStoredSession session) async {
    stored = session;
  }

  @override
  Future<void> clear() async {
    stored = null;
  }
}

class _MemorySessionStore extends SessionStore {
  @override
  Future<StoredSession?> load() async => null;

  @override
  Future<void> save(
    CasClient client, {
    required String username,
    String? password,
  }) async {}

  @override
  Future<String> loadUsername() async => '';

  @override
  Future<void> clear() async {}
}

class _FakeCasClient extends CasClient {
  _FakeCasClient() : super();

  @override
  Future<bool> checkSession() async => true;
}

class _FakeJwglAuth extends JwglAuth {
  _FakeJwglAuth({required this.fakeClient, required this.fakeStudentId})
    : super.forTesting(_MemorySessionStore(), clientFactory: (_) => fakeClient);

  final CasClient fakeClient;
  String fakeStudentId;
  bool loggedInOverride = true;
  Future<void> Function()? onRestore;

  @override
  bool get isLoggedIn => fakeStudentId.isNotEmpty && loggedInOverride;

  @override
  String? get studentId => fakeStudentId.isEmpty ? null : fakeStudentId;

  @override
  String get activeAccount => fakeStudentId;

  @override
  CasClient? get client => isLoggedIn ? fakeClient : null;

  @override
  Future<void> restore() async {
    final fn = onRestore;
    if (fn != null) {
      await fn();
    } else {
      loggedInOverride = true;
    }
  }

  @override
  Future<bool> ensureSession() async => isLoggedIn;
}

class _MockAdapter implements HttpClientAdapter {
  _MockAdapter(this.handler);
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

String _makeJwtWithExp(int exp) {
  final header = base64Url
      .encode(utf8.encode('{"alg":"HS512"}'))
      .replaceAll('=', '');
  final payload = base64Url
      .encode(utf8.encode('{"exp":$exp}'))
      .replaceAll('=', '');
  return 'Bearer $header.$payload.sig';
}

void main() {
  test('upgradeCasUrl 升级 http://*.usst.edu.cn 并剥离显式 80 端口', () {
    final withPort = Uri.parse(
      'http://ids6.usst.edu.cn:80/authserver/oauth2.0/callbackAuthorize?ticket=abc',
    );
    final upgraded = upgradeCasUrl(withPort);
    expect(upgraded.scheme, 'https');
    expect(upgraded.hasPort, isFalse);
    expect(
      upgraded.toString(),
      'https://ids6.usst.edu.cn/authserver/oauth2.0/callbackAuthorize?ticket=abc',
    );
  });

  test('parseJwtExp 正确解析 Bearer JWT exp', () {
    expect(
      EcardSessionStore.parseJwtExp(_makeJwtWithExp(1800000000)),
      1800000000,
    );
    expect(EcardSessionStore.parseJwtExp('invalid'), 0);
  });

  test('热路径：sw-Authorization 未过期时零网络请求直接返回', () async {
    final store = _MemoryEcardStore();
    final now = DateTime.fromMillisecondsSinceEpoch(1700000000 * 1000);
    store.stored = EcardStoredSession(
      username: '20240001',
      deviceId: 'dev-1',
      swToken: _makeJwtWithExp(1700003600),
    );
    var calls = 0;
    final dio = Dio()
      ..httpClientAdapter = _MockAdapter((_) async {
        calls++;
        return ResponseBody.fromString('{}', 500);
      });
    final jwgl = _FakeJwglAuth(
      fakeClient: _FakeCasClient(),
      fakeStudentId: '20240001',
    );
    final auth = EcardAuth.forTesting(
      store: store,
      configService: EcardConfigService.forTesting(dio: dio),
      jwgl: jwgl,
      dio: dio,
      now: () => now,
    );

    final token = await auth.ensureSwToken();
    expect(token, store.stored!.swToken);
    expect(calls, 0);
  });

  test('30 天 refresh_token 滚动续期 + 并发单飞锁', () async {
    final store = _MemoryEcardStore();
    final now = DateTime.fromMillisecondsSinceEpoch(1700000000 * 1000);
    store.stored = const EcardStoredSession(
      username: '20240001',
      deviceId: 'dev-1',
      middleGroundToken: 'old-mg',
      middleGroundExpiresAt: 1699999000,
      refreshToken: 'rt-1',
      refreshExpiresAt: 1702000000,
    );

    var refreshCalls = 0;
    var codeCalls = 0;
    var tokenCalls = 0;
    final newSw = _makeJwtWithExp(1700007200);

    final dio = Dio(BaseOptions(validateStatus: (s) => s != null && s < 500))
      ..httpClientAdapter = _MockAdapter((options) async {
        final path = options.uri.path;
        if (path.endsWith('/public_key')) {
          return ResponseBody.fromString(
            jsonEncode(<String, dynamic>{'code': '200', 'data': _testSpki3072}),
            200,
          );
        }
        if (path.endsWith('/v9/refresh/LoginPReg')) {
          refreshCalls++;
          await Future<void>.delayed(const Duration(milliseconds: 20));
          return ResponseBody.fromString(
            jsonEncode(<String, dynamic>{
              'crypt_token': 'new-mg-36',
              'expires_in': 7200,
              'refresh_token': 'rt-2',
              'refresh_expires_in': 2592008,
            }),
            200,
          );
        }
        if (path.endsWith('/ssoauth/v1/code')) {
          codeCalls++;
          return ResponseBody.fromString(
            jsonEncode(<String, dynamic>{'code': 'A' * 96}),
            200,
          );
        }
        if (path.endsWith('/auth/token')) {
          tokenCalls++;
          return ResponseBody.fromString(
            jsonEncode(<String, dynamic>{
              'code': 0,
              'data': <String, dynamic>{'token': newSw},
            }),
            200,
          );
        }
        return ResponseBody.fromString('{}', 404);
      });

    final auth = EcardAuth.forTesting(
      store: store,
      configService: EcardConfigService.forTesting(dio: dio),
      jwgl: _FakeJwglAuth(
        fakeClient: _FakeCasClient(),
        fakeStudentId: '20240001',
      ),
      dio: dio,
      now: () => now,
    );

    // 并发调用应只触发一轮换票
    final results = await Future.wait<String>(<Future<String>>[
      auth.ensureSwToken(),
      auth.ensureSwToken(),
    ]);
    expect(results, <String>[newSw, newSw]);
    expect(refreshCalls, 1);
    expect(codeCalls, 1);
    expect(tokenCalls, 1);
    expect(store.stored!.refreshToken, 'rt-2');
    expect(store.stored!.swToken, newSw);
  });

  test('CAS 静默走 OAuth2 拦截 code 完成登录', () async {
    final store = _MemoryEcardStore();
    final now = DateTime.fromMillisecondsSinceEpoch(1700000000 * 1000);
    final newSw = _makeJwtWithExp(1700007200);

    final dio = Dio(BaseOptions(validateStatus: (s) => s != null && s < 500))
      ..httpClientAdapter = _MockAdapter((options) async {
        final uri = options.uri;
        if (uri.path.endsWith('/oauth2.0/authorize')) {
          return ResponseBody.fromBytes(
            Uint8List(0),
            302,
            headers: <String, List<String>>{
              'location': <String>[
                'http://ids6.usst.edu.cn:80/authserver/oauth2.0/callbackAuthorize?ticket=ST-123',
              ],
            },
          );
        }
        if (uri.path.endsWith('/oauth2.0/callbackAuthorize')) {
          expect(uri.scheme, 'https');
          expect(uri.hasPort, isFalse);
          return ResponseBody.fromBytes(
            Uint8List(0),
            302,
            headers: <String, List<String>>{
              'location': <String>[
                'https://api.welink.huaweicloud.com/sso/oauth2/magcallback.html?code=oauth12345&state=s1',
              ],
            },
          );
        }
        if (uri.path.endsWith('/public_key')) {
          return ResponseBody.fromString(
            jsonEncode(<String, dynamic>{'code': '200', 'data': _testSpki3072}),
            200,
          );
        }
        if (uri.path.endsWith('/v9/callback/LoginPReg')) {
          return ResponseBody.fromString(
            jsonEncode(<String, dynamic>{
              'crypt_token': 'mg-cas',
              'expires_in': 7200,
              'refresh_token': 'rt-cas',
              'refresh_expires_in': 2592008,
            }),
            200,
          );
        }
        if (uri.path.endsWith('/ssoauth/v1/code')) {
          return ResponseBody.fromString(
            jsonEncode(<String, dynamic>{'code': 'B' * 96}),
            200,
          );
        }
        if (uri.path.endsWith('/auth/token')) {
          return ResponseBody.fromString(
            jsonEncode(<String, dynamic>{
              'code': 0,
              'data': <String, dynamic>{'token': newSw},
            }),
            200,
          );
        }
        return ResponseBody.fromString('{}', 404);
      });

    final auth = EcardAuth.forTesting(
      store: store,
      configService: EcardConfigService.forTesting(dio: dio),
      jwgl: _FakeJwglAuth(
        fakeClient: _FakeCasClient(),
        fakeStudentId: '20240001',
      ),
      dio: dio,
      now: () => now,
    );

    final token = await auth.ensureSwToken();
    expect(token, newSw);
    expect(store.stored!.username, '20240001');
    expect(store.stored!.refreshToken, 'rt-cas');
  });

  test('未登录教务且无本地会话时抛 needsWebAuth=true；换号自动作废旧凭据', () async {
    final store = _MemoryEcardStore();
    final now = DateTime.fromMillisecondsSinceEpoch(1700000000 * 1000);
    store.stored = EcardStoredSession(
      username: '20240001',
      deviceId: 'dev-1',
      swToken: _makeJwtWithExp(1700007200),
    );
    final dio = Dio()
      ..httpClientAdapter = _MockAdapter(
        (_) async => ResponseBody.fromString('{}', 404),
      );
    final jwgl = _FakeJwglAuth(
      fakeClient: _FakeCasClient(),
      fakeStudentId: '20249999', // 切换成另一个学号
    );
    final auth = EcardAuth.forTesting(
      store: store,
      configService: EcardConfigService.forTesting(dio: dio),
      jwgl: jwgl,
      dio: dio,
      now: () => now,
    );

    await expectLater(
      auth.ensureSwToken(),
      throwsA(
        isA<EcardException>().having(
          (e) => e.needsWebAuth,
          'needsWebAuth',
          true,
        ),
      ),
    );
    expect(store.stored, isNull);
  });

  test('冷启动 JwglAuth 尚未完成 restore 时等待其恢复再静默授权，不误弹 WebView', () async {
    final store = _MemoryEcardStore();
    final now = DateTime.fromMillisecondsSinceEpoch(1700000000 * 1000);
    final newSw = _makeJwtWithExp(1700007200);
    var restoreCalls = 0;

    final dio = Dio(BaseOptions(validateStatus: (s) => s != null && s < 500))
      ..httpClientAdapter = _MockAdapter((options) async {
        final uri = options.uri;
        if (uri.path.endsWith('/oauth2.0/authorize')) {
          return ResponseBody.fromBytes(
            Uint8List(0),
            302,
            headers: <String, List<String>>{
              'location': <String>[
                'https://api.welink.huaweicloud.com/sso/oauth2/magcallback.html?code=oauth99999&state=s1',
              ],
            },
          );
        }
        if (uri.path.endsWith('/public_key')) {
          return ResponseBody.fromString(
            jsonEncode(<String, dynamic>{'code': '200', 'data': _testSpki3072}),
            200,
          );
        }
        if (uri.path.endsWith('/v9/callback/LoginPReg')) {
          return ResponseBody.fromString(
            jsonEncode(<String, dynamic>{
              'crypt_token': 'mg-cold',
              'expires_in': 7200,
              'refresh_token': 'rt-cold',
              'refresh_expires_in': 2592008,
            }),
            200,
          );
        }
        if (uri.path.endsWith('/ssoauth/v1/code')) {
          return ResponseBody.fromString(
            jsonEncode(<String, dynamic>{'code': 'C' * 96}),
            200,
          );
        }
        if (uri.path.endsWith('/auth/token')) {
          return ResponseBody.fromString(
            jsonEncode(<String, dynamic>{
              'code': 0,
              'data': <String, dynamic>{'token': newSw},
            }),
            200,
          );
        }
        return ResponseBody.fromString('{}', 404);
      });

    final jwgl = _FakeJwglAuth(
      fakeClient: _FakeCasClient(),
      fakeStudentId: '20240001',
    )..loggedInOverride = false;
    jwgl.onRestore = () async {
      restoreCalls++;
      await Future<void>.delayed(const Duration(milliseconds: 10));
      jwgl.loggedInOverride = true;
    };

    final auth = EcardAuth.forTesting(
      store: store,
      configService: EcardConfigService.forTesting(
        dio: dio,
        remoteUrls: const <String>[],
      ),
      jwgl: jwgl,
      dio: dio,
      now: () => now,
    );

    final token = await auth.ensureSwToken();
    expect(token, newSw);
    expect(restoreCalls, 1);
  });

  test('warmUp：有有效 refreshToken 且 swToken 过期时静默预热；无会话时静默 no-op', () async {
    final store = _MemoryEcardStore();
    final now = DateTime.fromMillisecondsSinceEpoch(1700000000 * 1000);
    final freshSw = _makeJwtWithExp(1700007200);
    final dio = Dio(BaseOptions(validateStatus: (s) => s != null && s < 500))
      ..httpClientAdapter = _MockAdapter((options) async {
        final p = options.uri.path;
        if (p.endsWith('/public_key')) {
          return ResponseBody.fromString(
            jsonEncode(<String, dynamic>{'code': '200', 'data': _testSpki3072}),
            200,
          );
        }
        if (p.endsWith('/v9/refresh/LoginPReg')) {
          return ResponseBody.fromString(
            jsonEncode(<String, dynamic>{
              'crypt_token': 'mg-warm',
              'expires_in': 7200,
              'refresh_token': 'rt-warm2',
              'refresh_expires_in': 2592008,
            }),
            200,
          );
        }
        if (p.endsWith('/ssoauth/v1/code')) {
          return ResponseBody.fromString(
            jsonEncode(<String, dynamic>{'code': 'D' * 96}),
            200,
          );
        }
        if (p.endsWith('/auth/token')) {
          return ResponseBody.fromString(
            jsonEncode(<String, dynamic>{
              'code': 0,
              'data': <String, dynamic>{'token': freshSw},
            }),
            200,
          );
        }
        return ResponseBody.fromString('{}', 404);
      });

    final auth = EcardAuth.forTesting(
      store: store,
      configService: EcardConfigService.forTesting(
        dio: dio,
        remoteUrls: const <String>[],
      ),
      jwgl: _FakeJwglAuth(fakeClient: _FakeCasClient(), fakeStudentId: ''),
      dio: dio,
      now: () => now,
    );

    await auth.warmUp();
    expect(store.stored, isNull);

    await auth.clear();
    store.stored = const EcardStoredSession(
      username: '20240001',
      deviceId: 'dev-1',
      refreshToken: 'rt-warm1',
      refreshExpiresAt: 1702000000,
    );
    await auth.warmUp();
    expect(store.stored!.swToken, freshSw);
  });
}
