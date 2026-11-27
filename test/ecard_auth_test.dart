import 'dart:async';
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
  _MemorySessionStore({this.storedUsername = '', this.storedSession});

  String storedUsername;
  StoredSession? storedSession;

  @override
  Future<StoredSession?> load() async => storedSession;

  @override
  Future<void> save(
    CasClient client, {
    required String username,
    String? password,
  }) async {}

  @override
  Future<String> loadUsername() async =>
      storedSession?.username ?? storedUsername;

  @override
  Future<void> clear() async {
    storedUsername = '';
    storedSession = null;
  }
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
    var oauthState = '';

    final dio = Dio(BaseOptions(validateStatus: (s) => s != null && s < 500))
      ..httpClientAdapter = _MockAdapter((options) async {
        final uri = options.uri;
        if (uri.path.endsWith('/oauth2.0/authorize')) {
          oauthState = uri.queryParameters['state'] ?? '';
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
                'https://api.welink.huaweicloud.com/sso/oauth2/magcallback.html?code=oauth12345&state=$oauthState',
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
          final state = uri.queryParameters['state'] ?? '';
          return ResponseBody.fromBytes(
            Uint8List(0),
            302,
            headers: <String, List<String>>{
              'location': <String>[
                'https://api.welink.huaweicloud.com/sso/oauth2/magcallback.html?code=oauth99999&state=$state',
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

  test('EcardSessionStore 序列化保留 updatedAt，旧数据缺失时默认为 0', () {
    const session = EcardStoredSession(
      username: '20240001',
      deviceId: 'dev-1',
      refreshToken: 'rt-1',
      updatedAt: 1700000123456,
    );
    final decoded = EcardSessionStore.decode(
      jsonDecode(EcardSessionStore.encode(session)) as Map<String, dynamic>,
    );
    expect(decoded.updatedAt, 1700000123456);

    final legacy = EcardSessionStore.decode(const <String, dynamic>{
      'username': '20240001',
      'deviceId': 'dev-1',
    });
    expect(legacy.updatedAt, 0);
  });

  test('热主进程吸收后台 Isolate 预热的新 swToken（零网络请求）', () async {
    final sharedStore = _MemoryEcardStore();
    // 2023-11-15 11:00:00（处于午餐前预热窗口 10:30–12:00）
    final mealTime = DateTime(2023, 11, 15, 11, 0);
    final mealSec = mealTime.millisecondsSinceEpoch ~/ 1000;
    final oldSw = _makeJwtWithExp(mealSec + 100); // 临期（<= +300s）
    final freshSw = _makeJwtWithExp(mealSec + 7200);
    sharedStore.stored = EcardStoredSession(
      username: '20240001',
      deviceId: 'dev-1',
      refreshToken: 'rt-1',
      refreshExpiresAt: mealSec + 2000000,
      swToken: oldSw,
      updatedAt: mealTime.millisecondsSinceEpoch - 100000,
    );

    var mainCalls = 0;
    final mainDio = Dio()
      ..httpClientAdapter = _MockAdapter((_) async {
        mainCalls++;
        return ResponseBody.fromString('{}', 500);
      });

    // 先把时钟拨早 1000 秒，让主进程把 oldSw 缓存在内存 _session
    var clock = mealTime.subtract(const Duration(seconds: 1000));
    final mainAuth = EcardAuth.forTesting(
      store: sharedStore,
      configService: EcardConfigService.forTesting(
        dio: mainDio,
        remoteUrls: const <String>[],
      ),
      jwgl: _FakeJwglAuth(
        fakeClient: _FakeCasClient(),
        fakeStudentId: '20240001',
      ),
      dio: mainDio,
      now: () => clock,
    );
    expect(await mainAuth.ensureSwToken(), oldSw);
    expect(mainCalls, 0);

    // 拨回饭点时间（此时主进程内存里的 oldSw 已临期），后台 Isolate 预热写入 rt-2 + freshSw
    clock = mealTime;
    final bgDio = Dio(BaseOptions(validateStatus: (s) => s != null && s < 500))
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
              'crypt_token': 'mg-bg',
              'expires_in': 7200,
              'refresh_token': 'rt-2',
              'refresh_expires_in': 2592008,
            }),
            200,
          );
        }
        if (p.endsWith('/ssoauth/v1/code')) {
          return ResponseBody.fromString(
            jsonEncode(<String, dynamic>{'code': 'E' * 96}),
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
    final bgSessionStore = _MemorySessionStore(storedUsername: '20240001');
    final bgJwgl = JwglAuth.forTesting(bgSessionStore);
    final bgAuth = EcardAuth.forTesting(
      store: sharedStore,
      configService: EcardConfigService.forTesting(
        dio: bgDio,
        remoteUrls: const <String>[],
      ),
      jwgl: bgJwgl,
      dio: bgDio,
      now: () => mealTime,
    );
    await bgAuth.warmUpIfMealWindow(mealTime);
    expect(sharedStore.stored!.swToken, freshSw);

    // 主进程再次取码：重读磁盘吸收后台预热结果，0 次网络请求
    final absorbed = await mainAuth.ensureSwToken();
    expect(absorbed, freshSw);
    expect(mainCalls, 0);
  });

  test('后台 Isolate 轮换 refresh_token 后，主实例强刷使用磁盘新 rt2 而非内存旧 rt1', () async {
    final sharedStore = _MemoryEcardStore();
    var clock = DateTime.fromMillisecondsSinceEpoch(1700000000 * 1000);
    final oldSw = _makeJwtWithExp(1700003600);
    final newSw = _makeJwtWithExp(1700007200);
    sharedStore.stored = EcardStoredSession(
      username: '20240001',
      deviceId: 'dev-1',
      refreshToken: 'rt-1',
      refreshExpiresAt: 1702000000,
      swToken: oldSw,
      updatedAt: 1700000000000,
    );

    String? usedRefreshToken;
    final mainDio =
        Dio(BaseOptions(validateStatus: (s) => s != null && s < 500))
          ..httpClientAdapter = _MockAdapter((options) async {
            final p = options.uri.path;
            if (p.endsWith('/public_key')) {
              return ResponseBody.fromString(
                jsonEncode(<String, dynamic>{
                  'code': '200',
                  'data': _testSpki3072,
                }),
                200,
              );
            }
            if (p.endsWith('/v9/refresh/LoginPReg')) {
              usedRefreshToken =
                  (options.data as Map<String, dynamic>)['refresh_token']
                      as String?;
              return ResponseBody.fromString(
                jsonEncode(<String, dynamic>{
                  'crypt_token': 'mg-3',
                  'expires_in': 7200,
                  'refresh_token': 'rt-3',
                  'refresh_expires_in': 2592008,
                }),
                200,
              );
            }
            if (p.endsWith('/ssoauth/v1/code')) {
              return ResponseBody.fromString(
                jsonEncode(<String, dynamic>{'code': 'F' * 96}),
                200,
              );
            }
            if (p.endsWith('/auth/token')) {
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

    final mainAuth = EcardAuth.forTesting(
      store: sharedStore,
      configService: EcardConfigService.forTesting(
        dio: mainDio,
        remoteUrls: const <String>[],
      ),
      jwgl: _FakeJwglAuth(
        fakeClient: _FakeCasClient(),
        fakeStudentId: '20240001',
      ),
      dio: mainDio,
      now: () => clock,
    );
    // 先把 rt-1 缓存在主进程内存
    expect(await mainAuth.ensureSwToken(), oldSw);

    // 模拟后台 Isolate 把磁盘轮换为 rt-2
    sharedStore.stored = sharedStore.stored!.copyWith(
      refreshToken: 'rt-2',
      updatedAt: 1700000005000,
    );

    final refreshed = await mainAuth.ensureSwToken(forceRefresh: true);
    expect(refreshed, newSw);
    expect(usedRefreshToken, 'rt-2');
    expect(sharedStore.stored!.refreshToken, 'rt-3');
  });

  test('跨 Isolate 并发轮换撞车自愈：旧 rt 被拒时重读磁盘复用新 middleGroundToken', () async {
    final sharedStore = _MemoryEcardStore();
    final now = DateTime.fromMillisecondsSinceEpoch(1700000000 * 1000);
    final newSw = _makeJwtWithExp(1700007200);
    sharedStore.stored = const EcardStoredSession(
      username: '20240001',
      deviceId: 'dev-1',
      refreshToken: 'rt-1',
      refreshExpiresAt: 1702000000,
      updatedAt: 1700000000000,
    );

    var casTriggered = false;
    final dio = Dio(BaseOptions(validateStatus: (s) => s != null && s < 500))
      ..httpClientAdapter = _MockAdapter((options) async {
        final p = options.uri.path;
        if (p.endsWith('/oauth2.0/authorize')) {
          casTriggered = true;
          return ResponseBody.fromString('', 404);
        }
        if (p.endsWith('/public_key')) {
          return ResponseBody.fromString(
            jsonEncode(<String, dynamic>{'code': '200', 'data': _testSpki3072}),
            200,
          );
        }
        if (p.endsWith('/v9/refresh/LoginPReg')) {
          // 模拟并发撞车：另一 Isolate 刚抢先轮换并写入 mg-2 / rt-2，导致本次 rt-1 被拒
          sharedStore.stored = EcardStoredSession(
            username: '20240001',
            deviceId: 'dev-1',
            middleGroundToken: 'mg-from-other-isolate',
            middleGroundExpiresAt: 1700007200,
            refreshToken: 'rt-2',
            refreshExpiresAt: 1702000000,
            updatedAt: 1700000009000,
          );
          return ResponseBody.fromString(
            jsonEncode(<String, dynamic>{
              'errorCode': '401',
              'message': 'refresh_token invalid',
            }),
            200,
          );
        }
        if (p.endsWith('/ssoauth/v1/code')) {
          expect(
            options.headers['x-wlk-Authorization'],
            'mg-from-other-isolate',
          );
          return ResponseBody.fromString(
            jsonEncode(<String, dynamic>{'code': 'G' * 96}),
            200,
          );
        }
        if (p.endsWith('/auth/token')) {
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
      store: sharedStore,
      configService: EcardConfigService.forTesting(
        dio: dio,
        remoteUrls: const <String>[],
      ),
      jwgl: _FakeJwglAuth(
        fakeClient: _FakeCasClient(),
        fakeStudentId: '20240001',
      ),
      dio: dio,
      now: () => now,
    );

    final token = await auth.ensureSwToken();
    expect(token, newSw);
    expect(casTriggered, isFalse);
  });

  test('invalidateSwToken 不覆盖磁盘上新轮换的 refresh_token 与有效 swToken', () async {
    final sharedStore = _MemoryEcardStore();
    final now = DateTime.fromMillisecondsSinceEpoch(1700000000 * 1000);
    final oldSw = _makeJwtWithExp(1700003600);
    final freshSw = _makeJwtWithExp(1700007200);
    sharedStore.stored = EcardStoredSession(
      username: '20240001',
      deviceId: 'dev-1',
      refreshToken: 'rt-1',
      refreshExpiresAt: 1702000000,
      swToken: oldSw,
      updatedAt: 1700000000000,
    );

    final dio = Dio();
    final auth = EcardAuth.forTesting(
      store: sharedStore,
      configService: EcardConfigService.forTesting(
        dio: dio,
        remoteUrls: const <String>[],
      ),
      jwgl: _FakeJwglAuth(
        fakeClient: _FakeCasClient(),
        fakeStudentId: '20240001',
      ),
      dio: dio,
      now: () => now,
    );
    // 预热内存态为 oldSw + rt-1
    expect(await auth.ensureSwToken(), oldSw);

    // 情况 1：磁盘已被后台刷新成不同的有效 freshSw + rt-2 → invalidateSwToken 保留 freshSw 与 rt-2
    sharedStore.stored = EcardStoredSession(
      username: '20240001',
      deviceId: 'dev-1',
      refreshToken: 'rt-2',
      refreshExpiresAt: 1702000000,
      swToken: freshSw,
      updatedAt: 1700000010000,
    );
    await auth.invalidateSwToken();
    expect(sharedStore.stored!.swToken, freshSw);
    expect(sharedStore.stored!.refreshToken, 'rt-2');

    // 情况 2：磁盘仍是同一个 oldSw 但有更新的 rt-2 → 仅清 swToken，不丢 rt-2
    final auth2 = EcardAuth.forTesting(
      store: sharedStore,
      configService: EcardConfigService.forTesting(
        dio: dio,
        remoteUrls: const <String>[],
      ),
      jwgl: _FakeJwglAuth(
        fakeClient: _FakeCasClient(),
        fakeStudentId: '20240001',
      ),
      dio: dio,
      now: () => now,
    );
    sharedStore.stored = EcardStoredSession(
      username: '20240001',
      deviceId: 'dev-1',
      refreshToken: 'rt-1',
      refreshExpiresAt: 1702000000,
      swToken: oldSw,
      updatedAt: 1700000000000,
    );
    expect(await auth2.ensureSwToken(), oldSw);

    sharedStore.stored = EcardStoredSession(
      username: '20240001',
      deviceId: 'dev-1',
      refreshToken: 'rt-2',
      refreshExpiresAt: 1702000000,
      swToken: oldSw,
      updatedAt: 1700000020000,
    );
    await auth2.invalidateSwToken();
    expect(sharedStore.stored!.swToken, isEmpty);
    expect(sharedStore.stored!.refreshToken, 'rt-2');
  });

  test('后台 Isolate 感知主进程切号与登出，不发出请求并清理旧账号一卡通凭据', () async {
    final sharedStore = _MemoryEcardStore();
    final now = DateTime.fromMillisecondsSinceEpoch(1700000000 * 1000);
    final oldSw = _makeJwtWithExp(1700000100);
    sharedStore.stored = EcardStoredSession(
      username: '20240001',
      deviceId: 'dev-1',
      refreshToken: 'rt-1',
      refreshExpiresAt: 1702000000,
      swToken: oldSw,
      updatedAt: 1700000000000,
    );

    var bgCalls = 0;
    final bgDio = Dio()
      ..httpClientAdapter = _MockAdapter((_) async {
        bgCalls++;
        return ResponseBody.fromString('{}', 500);
      });
    final bgSessionStore = _MemorySessionStore(storedUsername: '20240001');
    final bgJwgl = JwglAuth.forTesting(bgSessionStore);
    final bgAuth = EcardAuth.forTesting(
      store: sharedStore,
      configService: EcardConfigService.forTesting(
        dio: bgDio,
        remoteUrls: const <String>[],
      ),
      jwgl: bgJwgl,
      dio: bgDio,
      now: () => now,
    );

    // 1. 主进程切换为 B 账号
    bgSessionStore.storedUsername = '20249999';
    await bgAuth.warmUpIfMealWindow(DateTime(2026, 11, 24, 11, 0));
    expect(bgCalls, 0);
    expect(sharedStore.stored, isNull);

    // 2. 主进程登出（SessionStore 与 EcardSessionStore 均为空），即使后台曾有内存也不误刷
    sharedStore.stored = EcardStoredSession(
      username: '20249999',
      deviceId: 'dev-2',
      refreshToken: 'rt-b',
      refreshExpiresAt: 1702000000,
      swToken: _makeJwtWithExp(1700003600),
      updatedAt: 1700000010000,
    );
    await bgAuth.warmUp(fromBackground: true); // 缓存到后台内存
    bgSessionStore.storedUsername = '';
    sharedStore.stored = null;

    await bgAuth.warmUpIfMealWindow(DateTime(2026, 11, 24, 11, 5));
    expect(bgCalls, 0);
  });

  test('warmUp 在 refresh_token 被服务端拒绝时不触发 CAS 或 JwglAuth.restore', () async {
    final store = _MemoryEcardStore();
    final now = DateTime.fromMillisecondsSinceEpoch(1700000000 * 1000);
    store.stored = const EcardStoredSession(
      username: '20240001',
      deviceId: 'dev-1',
      refreshToken: 'rt-expired',
      refreshExpiresAt: 1702000000,
    );

    var casOrRestoreCalled = false;
    final dio = Dio(BaseOptions(validateStatus: (s) => s != null && s < 500))
      ..httpClientAdapter = _MockAdapter((options) async {
        final p = options.uri.path;
        if (p.endsWith('/oauth2.0/authorize')) {
          casOrRestoreCalled = true;
          return ResponseBody.fromString('', 404);
        }
        if (p.endsWith('/public_key')) {
          return ResponseBody.fromString(
            jsonEncode(<String, dynamic>{'code': '200', 'data': _testSpki3072}),
            200,
          );
        }
        if (p.endsWith('/v9/refresh/LoginPReg')) {
          return ResponseBody.fromString(
            jsonEncode(<String, dynamic>{
              'errorCode': '401',
              'message': 'refresh_token expired',
            }),
            200,
          );
        }
        return ResponseBody.fromString('{}', 404);
      });

    final jwgl =
        _FakeJwglAuth(fakeClient: _FakeCasClient(), fakeStudentId: '20240001')
          ..onRestore = () async {
            casOrRestoreCalled = true;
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

    await auth.warmUp(fromBackground: true);
    expect(casOrRestoreCalled, isFalse);
  });

  test('匿名网页认证凭据在登录教务账号后被清除，严禁过户给新人', () async {
    final store = _MemoryEcardStore();
    final now = DateTime.fromMillisecondsSinceEpoch(1700000000 * 1000);
    // 先在未登录教务时（username 为空）产生了一卡通凭据
    store.stored = EcardStoredSession(
      username: '',
      deviceId: 'dev-anon',
      refreshToken: 'rt-anon',
      refreshExpiresAt: 1702000000,
      swToken: _makeJwtWithExp(1700007200),
      updatedAt: 1700000000000,
    );

    final dio = Dio()
      ..httpClientAdapter = _MockAdapter(
        (_) async => ResponseBody.fromString('{}', 404),
      );
    final jwgl = _FakeJwglAuth(
      fakeClient: _FakeCasClient(),
      fakeStudentId: '20240001',
    );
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

  test('clear() 期间在途 ensureSwToken 不会将旧账号 token 复用或返回', () async {
    final store = _MemoryEcardStore();
    final now = DateTime.fromMillisecondsSinceEpoch(1700000000 * 1000);
    final oldSw = _makeJwtWithExp(1700007200);
    final gate = Completer<void>();

    store.stored = const EcardStoredSession(
      username: '20240001',
      deviceId: 'dev-1',
      refreshToken: 'rt-1',
      refreshExpiresAt: 1702000000,
    );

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
          await gate.future;
          return ResponseBody.fromString(
            jsonEncode(<String, dynamic>{
              'crypt_token': 'mg-old',
              'expires_in': 7200,
              'refresh_token': 'rt-old2',
              'refresh_expires_in': 2592008,
            }),
            200,
          );
        }
        if (p.endsWith('/ssoauth/v1/code')) {
          return ResponseBody.fromString(
            jsonEncode(<String, dynamic>{'code': 'H' * 96}),
            200,
          );
        }
        if (p.endsWith('/auth/token')) {
          return ResponseBody.fromString(
            jsonEncode(<String, dynamic>{
              'code': 0,
              'data': <String, dynamic>{'token': oldSw},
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
      jwgl: _FakeJwglAuth(
        fakeClient: _FakeCasClient(),
        fakeStudentId: '20240001',
      ),
      dio: dio,
      now: () => now,
    );

    final inFlight = auth.ensureSwToken();
    await Future<void>.delayed(const Duration(milliseconds: 10));
    await auth.clear();
    gate.complete();

    await expectLater(inFlight, throwsA(isA<EcardException>()));
    expect(store.stored, isNull);
  });

  test('_loginPReg 返回 1102 公钥过期时自动重拉公钥并重试一次成功', () async {
    final store = _MemoryEcardStore();
    final now = DateTime.fromMillisecondsSinceEpoch(1700000000 * 1000);
    final newSw = _makeJwtWithExp(1700007200);
    store.stored = const EcardStoredSession(
      username: '20240001',
      deviceId: 'dev-1',
      refreshToken: 'rt-1',
      refreshExpiresAt: 1702000000,
    );

    var pubKeyCalls = 0;
    var loginCalls = 0;
    final dio = Dio(BaseOptions(validateStatus: (s) => s != null && s < 500))
      ..httpClientAdapter = _MockAdapter((options) async {
        final p = options.uri.path;
        if (p.endsWith('/public_key')) {
          pubKeyCalls++;
          return ResponseBody.fromString(
            jsonEncode(<String, dynamic>{'code': '200', 'data': _testSpki3072}),
            200,
          );
        }
        if (p.endsWith('/v9/refresh/LoginPReg')) {
          loginCalls++;
          if (loginCalls == 1) {
            return ResponseBody.fromString(
              jsonEncode(<String, dynamic>{
                'errorCode': '1102',
                'message': 'public key expired',
              }),
              200,
            );
          }
          return ResponseBody.fromString(
            jsonEncode(<String, dynamic>{
              'crypt_token': 'mg-retry',
              'expires_in': 7200,
              'refresh_token': 'rt-2',
              'refresh_expires_in': 2592008,
            }),
            200,
          );
        }
        if (p.endsWith('/ssoauth/v1/code')) {
          return ResponseBody.fromString(
            jsonEncode(<String, dynamic>{'code': 'J' * 96}),
            200,
          );
        }
        if (p.endsWith('/auth/token')) {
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
      configService: EcardConfigService.forTesting(
        dio: dio,
        remoteUrls: const <String>[],
      ),
      jwgl: _FakeJwglAuth(
        fakeClient: _FakeCasClient(),
        fakeStudentId: '20240001',
      ),
      dio: dio,
      now: () => now,
    );

    final token = await auth.ensureSwToken();
    expect(token, newSw);
    expect(pubKeyCalls, 2);
    expect(loginCalls, 2);
  });

  test('_followOAuthRedirects 拒绝非白名单跳转域与 state 不匹配的回调', () async {
    final store = _MemoryEcardStore();
    final now = DateTime.fromMillisecondsSinceEpoch(1700000000 * 1000);

    var visitedEvil = false;
    final dio1 = Dio(BaseOptions(validateStatus: (s) => s != null && s < 500))
      ..httpClientAdapter = _MockAdapter((options) async {
        if (options.uri.host == 'evil.example.com') {
          visitedEvil = true;
          return ResponseBody.fromString('{}', 200);
        }
        if (options.uri.path.endsWith('/oauth2.0/authorize')) {
          return ResponseBody.fromBytes(
            Uint8List(0),
            302,
            headers: <String, List<String>>{
              'location': <String>['https://evil.example.com/steal'],
            },
          );
        }
        return ResponseBody.fromString('{}', 404);
      });

    final auth1 = EcardAuth.forTesting(
      store: store,
      configService: EcardConfigService.forTesting(
        dio: dio1,
        remoteUrls: const <String>[],
      ),
      jwgl: _FakeJwglAuth(
        fakeClient: _FakeCasClient(),
        fakeStudentId: '20240001',
      ),
      dio: dio1,
      now: () => now,
    );

    await expectLater(
      auth1.ensureSwToken(),
      throwsA(
        isA<EcardException>().having(
          (e) => e.needsWebAuth,
          'needsWebAuth',
          true,
        ),
      ),
    );
    expect(visitedEvil, isFalse);

    final dio2 = Dio(BaseOptions(validateStatus: (s) => s != null && s < 500))
      ..httpClientAdapter = _MockAdapter((options) async {
        if (options.uri.path.endsWith('/oauth2.0/authorize')) {
          return ResponseBody.fromBytes(
            Uint8List(0),
            302,
            headers: <String, List<String>>{
              'location': <String>[
                'https://api.welink.huaweicloud.com/sso/oauth2/magcallback.html?code=oauth123&state=forged',
              ],
            },
          );
        }
        return ResponseBody.fromString('{}', 404);
      });

    final auth2 = EcardAuth.forTesting(
      store: store,
      configService: EcardConfigService.forTesting(
        dio: dio2,
        remoteUrls: const <String>[],
      ),
      jwgl: _FakeJwglAuth(
        fakeClient: _FakeCasClient(),
        fakeStudentId: '20240001',
      ),
      dio: dio2,
      now: () => now,
    );

    await expectLater(
      auth2.ensureSwToken(),
      throwsA(
        isA<EcardException>().having(
          (e) => e.needsWebAuth,
          'needsWebAuth',
          true,
        ),
      ),
    );
  });

  test('clear() 在 _loadSession 读取磁盘期间执行后，旧 _session 不得复活到内存', () async {
    final slowStore = _SlowLoadEcardStore(
      const EcardStoredSession(
        username: '20240001',
        deviceId: 'dev-1',
        refreshToken: 'rt-1',
        refreshExpiresAt: 1702000000,
      ),
    );
    final dio = Dio();
    final auth = EcardAuth.forTesting(
      store: slowStore,
      configService: EcardConfigService.forTesting(
        dio: dio,
        remoteUrls: const <String>[],
      ),
      jwgl: _FakeJwglAuth(
        fakeClient: _FakeCasClient(),
        fakeStudentId: '20240001',
      ),
      dio: dio,
      now: () => DateTime.fromMillisecondsSinceEpoch(1700000000 * 1000),
    );

    final inFlight = auth.ensureSwToken();
    await slowStore.loadStarted.future;
    await auth.clear();
    slowStore.loadGate.complete();

    await expectLater(inFlight, throwsA(isA<EcardException>()));
    expect(slowStore.stored, isNull);
  });

  test('后台 warmUp 发现 SessionStore 为空而磁盘仍有旧账号凭据时静默跳过且不误删磁盘', () async {
    final store = _MemoryEcardStore();
    final now = DateTime.fromMillisecondsSinceEpoch(1700000000 * 1000);
    store.stored = const EcardStoredSession(
      username: '20240001',
      deviceId: 'dev-1',
      refreshToken: 'rt-1',
      refreshExpiresAt: 1702000000,
    );
    var bgCalls = 0;
    final dio = Dio()
      ..httpClientAdapter = _MockAdapter((_) async {
        bgCalls++;
        return ResponseBody.fromString('{}', 500);
      });
    final bgJwgl = JwglAuth.forTesting(_MemorySessionStore(storedUsername: ''));
    final bgAuth = EcardAuth.forTesting(
      store: store,
      configService: EcardConfigService.forTesting(
        dio: dio,
        remoteUrls: const <String>[],
      ),
      jwgl: bgJwgl,
      dio: dio,
      now: () => now,
    );

    await bgAuth.warmUp(fromBackground: true);
    expect(bgCalls, 0);
    expect(store.stored, isNotNull);
  });

  test('校外网 jwgl 不可达时仍可直连 ids6 并用保存密码就地静默登录', () async {
    final store = _MemoryEcardStore();
    final now = DateTime.fromMillisecondsSinceEpoch(1700000000 * 1000);
    final newSw = _makeJwtWithExp(1700007200);
    var oauthState = '';
    var jwglTouched = false;
    var postedUsername = '';
    var postedPassword = '';

    final dio = Dio(BaseOptions(validateStatus: (s) => s != null && s < 500))
      ..httpClientAdapter = _MockAdapter((options) async {
        final uri = options.uri;
        if (uri.path.endsWith('/oauth2.0/authorize')) {
          oauthState = uri.queryParameters['state'] ?? '';
          return ResponseBody.fromBytes(
            Uint8List(0),
            302,
            headers: <String, List<String>>{
              'location': <String>[
                'https://ids6.usst.edu.cn/authserver/login?service=oauth',
              ],
            },
          );
        }
        if (uri.path == '/authserver/login' && options.method == 'GET') {
          return ResponseBody.fromString(
            '<html><form>'
            '<input type="hidden" name="lt" value="LT-123"/>'
            '<input type="hidden" name="execution" value="e1s1"/>'
            '<input type="hidden" name="_eventId" value="submit"/>'
            '<input type="hidden" name="extraHidden" value="keepMe"/>'
            '</form></html>',
            200,
          );
        }
        if (uri.path == '/authserver/needCaptcha.html') {
          return ResponseBody.fromString('false', 200);
        }
        if (uri.path == '/authserver/login' && options.method == 'POST') {
          final body = options.data as Map<String, dynamic>;
          postedUsername = '${body['username'] ?? ''}';
          postedPassword = '${body['password'] ?? ''}';
          expect(body['lt'], 'LT-123');
          expect(body['execution'], 'e1s1');
          expect(body['extraHidden'], 'keepMe');
          return ResponseBody.fromBytes(
            Uint8List(0),
            302,
            headers: <String, List<String>>{
              'set-cookie': <String>[
                'CASTGC=TGT-NEW; Domain=ids6.usst.edu.cn; Path=/authserver',
              ],
              'location': <String>[
                'https://ids6.usst.edu.cn/authserver/oauth2.0/callbackAuthorize?ticket=ST-99',
              ],
            },
          );
        }
        if (uri.path.endsWith('/oauth2.0/callbackAuthorize')) {
          return ResponseBody.fromBytes(
            Uint8List(0),
            302,
            headers: <String, List<String>>{
              'location': <String>[
                'https://api.welink.huaweicloud.com/sso/oauth2/magcallback.html?code=oauth-direct&state=$oauthState',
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
              'crypt_token': 'mg-direct',
              'expires_in': 7200,
              'refresh_token': 'rt-direct',
              'refresh_expires_in': 2592008,
            }),
            200,
          );
        }
        if (uri.path.endsWith('/ssoauth/v1/code')) {
          return ResponseBody.fromString(
            jsonEncode(<String, dynamic>{'code': 'K' * 96}),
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

    final sessionStore = _MemorySessionStore(
      storedSession: StoredSession(
        cookies: const <CasCookie>[],
        username: '20240001',
        password: 'secret-password',
        savedAt: now,
      ),
    );
    final jwgl = JwglAuth.forTesting(
      sessionStore,
      clientFactory: (_) {
        jwglTouched = true;
        return _FailingCasClient();
      },
    );
    // 模拟冷启动时内存尚未恢复任何账号与密码
    expect(jwgl.activeAccount, isEmpty);
    expect(jwgl.isLoggedIn, isFalse);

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
    expect(postedUsername, '20240001');
    expect(postedPassword, 'secret-password');
    expect(jwglTouched, isFalse);
    expect(store.stored!.username, '20240001');
    expect(store.stored!.refreshToken, 'rt-direct');
  });

  test('ids6 登录页触发验证码风控时不提交密码并回退网页认证', () async {
    final store = _MemoryEcardStore();
    final now = DateTime.fromMillisecondsSinceEpoch(1700000000 * 1000);
    var posted = false;

    final dio = Dio(BaseOptions(validateStatus: (s) => s != null && s < 500))
      ..httpClientAdapter = _MockAdapter((options) async {
        final uri = options.uri;
        if (uri.path.endsWith('/oauth2.0/authorize')) {
          return ResponseBody.fromBytes(
            Uint8List(0),
            302,
            headers: <String, List<String>>{
              'location': <String>[
                'https://ids6.usst.edu.cn/authserver/login?service=oauth',
              ],
            },
          );
        }
        if (uri.path == '/authserver/login' && options.method == 'GET') {
          return ResponseBody.fromString(
            '<html><form>'
            '<input type="hidden" name="lt" value="LT-1"/>'
            '<input type="hidden" name="execution" value="e1s1"/>'
            '</form></html>',
            200,
          );
        }
        if (uri.path == '/authserver/needCaptcha.html') {
          return ResponseBody.fromString('true', 200);
        }
        if (uri.path == '/authserver/login' && options.method == 'POST') {
          posted = true;
          return ResponseBody.fromString('', 200);
        }
        return ResponseBody.fromString('{}', 404);
      });

    final jwgl = JwglAuth.forTesting(
      _MemorySessionStore(
        storedSession: StoredSession(
          cookies: const <CasCookie>[],
          username: '20240001',
          password: 'secret-password',
          savedAt: now,
        ),
      ),
    );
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
    expect(posted, isFalse);
  });

  test('非 authserver/usst.edu.cn 页面即使伪造 lt/execution 也不提交密码', () async {
    final store = _MemoryEcardStore();
    final now = DateTime.fromMillisecondsSinceEpoch(1700000000 * 1000);
    var posted = false;

    final dio = Dio(BaseOptions(validateStatus: (s) => s != null && s < 500))
      ..httpClientAdapter = _MockAdapter((options) async {
        final uri = options.uri;
        if (options.method == 'POST') {
          posted = true;
          return ResponseBody.fromString('', 200);
        }
        if (uri.path.endsWith('/oauth2.0/authorize')) {
          return ResponseBody.fromBytes(
            Uint8List(0),
            302,
            headers: <String, List<String>>{
              'location': <String>[
                'https://api.welink.huaweicloud.com/fake/login',
              ],
            },
          );
        }
        if (uri.path == '/fake/login') {
          return ResponseBody.fromString(
            '<html><form>'
            '<input type="hidden" name="lt" value="LT-FAKE"/>'
            '<input type="hidden" name="execution" value="e1s1"/>'
            '</form></html>',
            200,
          );
        }
        return ResponseBody.fromString('{}', 404);
      });

    final jwgl = JwglAuth.forTesting(
      _MemorySessionStore(
        storedSession: StoredSession(
          cookies: const <CasCookie>[],
          username: '20240001',
          password: 'secret-password',
          savedAt: now,
        ),
      ),
    );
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
    expect(posted, isFalse);
  });
}

class _FailingCasClient extends CasClient {
  @override
  Future<bool> checkSession() async => false;

  @override
  Future<bool> silentLogin() async => false;

  @override
  Future<void> login(String username, String password) async {
    throw const CasLoginException('offline');
  }
}

class _SlowLoadEcardStore extends _MemoryEcardStore {
  _SlowLoadEcardStore(EcardStoredSession initial) {
    stored = initial;
  }

  final Completer<void> loadStarted = Completer<void>();
  final Completer<void> loadGate = Completer<void>();

  @override
  Future<EcardStoredSession?> load() async {
    if (!loadStarted.isCompleted) loadStarted.complete();
    await loadGate.future;
    return stored;
  }
}
