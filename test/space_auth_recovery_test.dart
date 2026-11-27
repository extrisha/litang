import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/app_exception.dart';
import 'package:project_usst/data/auth/cas_client.dart';
import 'package:project_usst/data/auth/jwgl_auth.dart';
import 'package:project_usst/data/auth/session_store.dart';
import 'package:project_usst/data/ext/ext_models.dart';
import 'package:project_usst/data/jwc/space_booking_api.dart';
import 'package:project_usst/widgets/auth_gate.dart';

/// 模拟「网关把过期 token 判成 400」：第一次拉房间返回 400，
/// 重新登录之后的第二次返回正常数据。
class _SequencedCasClient extends CasClient {
  int roomsCalls = 0;
  int authorizeCalls = 0;
  int tokenCalls = 0;

  Response<String> _json(Uri uri, int status, Object body) => Response<String>(
    requestOptions: RequestOptions(path: uri.toString()),
    statusCode: status,
    data: body is String ? body : jsonEncode(body),
  );

  @override
  Future<Response<String>> getApi(
    Uri uri, {
    Map<String, String>? headers,
  }) async {
    final key = uri.toString();

    if (key.contains('oauth/v1/authorize')) {
      authorizeCalls++;
      return Response<String>(
        requestOptions: RequestOptions(
          path:
              'https://libspace.usst.edu.cn/student/studentIndex?code=code-$authorizeCalls',
        ),
        statusCode: 200,
        data: '<html>redirect</html>',
      );
    }
    if (key.contains('userAccount/accessToken')) {
      tokenCalls++;
      return _json(uri, 200, <String, dynamic>{
        'accessToken': 'token-$tokenCalls',
        'expires': 7200,
      });
    }
    if (key.contains('room/mRooms')) {
      roomsCalls++;
      if (roomsCalls == 1) {
        return _json(uri, 400, <String, dynamic>{'message': 'token invalid'});
      }
      return _json(uri, 200, <String, dynamic>{'data': <dynamic>[]});
    }
    return _json(uri, 404, '');
  }

  @override
  Future<Response<String>> postApi(
    Uri uri,
    Map<String, String> data, {
    String? referer,
    Map<String, String> extraHeaders = const <String, String>{},
  }) async {
    if (uri.toString().contains('oauth/v1/user')) {
      return _json(uri, 200, <String, dynamic>{'userId': 'student-1'});
    }
    return _json(uri, 404, '');
  }
}

void main() {
  test('房间接口返回 400 时会作废 token、重登并重试一次', () async {
    final client = _SequencedCasClient();
    final api = SpaceBookingApi(client);

    final rooms = await api.fetchRooms();

    expect(rooms, isEmpty, reason: '重试后拿到的是空列表，不是异常');
    expect(client.roomsCalls, 2, reason: '400 之后必须重试一次');
    expect(client.authorizeCalls, 2, reason: '首次登录 + 被拒后重登');
    expect(api.accessToken, 'token-2', reason: '第二次拿到的应该是新 token');
  });

  test('作废 token 后 isTokenValid 变 false', () async {
    final client = _SequencedCasClient();
    final api = SpaceBookingApi(client);
    await api.fetchRooms();
    expect(api.isTokenValid, isTrue);

    api.invalidateToken();
    expect(api.accessToken, isNull);
    expect(api.isTokenValid, isFalse);
  });

  test('并发请求携旧 token 被拒时，后返回的旧响应复用已换到的新 token，不再二次登录或误清', () async {
    final client = _ConcurrentRejectClient();
    final api = SpaceBookingApi(client);
    // 先拿到 token-1
    await api.fetchRooms();
    expect(api.accessToken, 'token-1');

    // 两个并发 fetchRooms 同时带着 token-1 发出并同时收到 400
    final results = await Future.wait(<Future<List<SpaceRoom>>>[
      api.fetchRooms(),
      api.fetchRooms(),
    ]);

    expect(results, <List<SpaceRoom>>[<SpaceRoom>[], <SpaceRoom>[]]);
    expect(client.authorizeCalls, 2, reason: '初始 1 次 + 并发失效后仅重登 1 次');
    expect(api.accessToken, 'token-2');
    expect(api.isTokenValid, isTrue);
  });

  group('跨网切回校园网时 CAS 重定向恢复', () {
    test('jwglxt 仍在线但 CAS 重定向回登录页时，强制用保存密码重登 CAS', () async {
      var createdClients = 0;
      var loginCalls = 0;
      var silentLoginCalls = 0;

      final store = _MemSessionStore(
        StoredSession(
          username: '20260001',
          password: 'secret',
          cookies: const <CasCookie>[],
          savedAt: DateTime.now(),
        ),
      );

      final auth = JwglAuth.forTesting(
        store,
        clientFactory: (_) {
          createdClients++;
          return _CrossNetworkCasClient(
            isFresh: createdClients > 1,
            onSilentLogin: () => silentLoginCalls++,
            onLogin: () => loginCalls++,
          );
        },
      );

      // 模拟 SpaceBookingController.initAndLoad()：先跑 ensureSession()（写入 15s TTL）
      expect(await auth.ensureSession(), isTrue);

      final api = SpaceBookingApi(auth.client, auth);
      final ok = await api.ensureAuthenticated();

      expect(ok, isTrue);
      expect(api.accessToken, 'fresh-libspace-token');
      expect(api.lastLoginRequiredRelogin, isFalse);
      expect(loginCalls, 1, reason: '必须绕过 15s TTL 与 silentLogin 直接密码重登 CAS');
      expect(silentLoginCalls, 0);
    });

    test('CAS 重定向回登录页且未保存密码时，标记需要重新登录而非误报校园网', () async {
      final store = _MemSessionStore(
        StoredSession(
          username: '20260001',
          password: null,
          cookies: const <CasCookie>[],
          savedAt: DateTime.now(),
        ),
      );

      final auth = JwglAuth.forTesting(
        store,
        clientFactory: (_) => _CrossNetworkCasClient(isFresh: false),
      );

      expect(await auth.ensureSession(), isTrue);

      final api = SpaceBookingApi(auth.client, auth);
      final ok = await api.ensureAuthenticated();

      expect(ok, isFalse);
      expect(api.lastLoginRequiredRelogin, isTrue);
    });
  });

  group('错误文案与登录识别收敛', () {
    test('AppException.messageOf 统一提取 AppException 及其子类文案', () {
      expect(AppException.messageOf(SpaceBookingException('空间报错')), '空间报错');
      expect(
        AppException.messageOf(const ExtException.network('扩展报错')),
        '扩展报错',
      );
      expect(
        AppException.messageOf(StateError('raw'), fallback: '兜底文案'),
        '兜底文案',
      );
    });

    test('AuthGate.parse 识别标准与数据层登录失效文案，放过普通网络报错', () {
      expect(AuthGate.parse(AuthGate.jwgl.expiredMessage), AuthGate.jwgl);
      expect(AuthGate.parse('一网畅学登录已失效，请重新登录后重试'), AuthGate.tron);
      expect(AuthGate.parse('教务登录已失效，请重新登录'), AuthGate.jwgl);
      expect(AuthGate.parse('学习通登录已失效'), AuthGate.chaoxing);
      expect(AuthGate.parse('网络连接超时，请稍后重试'), isNull);
    });
  });
}

class _MemSessionStore extends SessionStore {
  _MemSessionStore(this.stored);

  StoredSession? stored;

  @override
  Future<StoredSession?> load() async => stored;

  @override
  Future<String> loadUsername() async => stored?.username ?? '';

  @override
  Future<void> save(
    CasClient client, {
    required String username,
    String? password,
  }) async {}

  @override
  Future<void> clear() async {
    stored = null;
  }
}

class _CrossNetworkCasClient extends CasClient {
  _CrossNetworkCasClient({
    required this.isFresh,
    this.onSilentLogin,
    this.onLogin,
  });

  final bool isFresh;
  final void Function()? onSilentLogin;
  final void Function()? onLogin;

  @override
  Future<bool> checkSession() async => true;

  @override
  Future<bool> silentLogin() async {
    onSilentLogin?.call();
    return true;
  }

  @override
  Future<void> login(String username, String password) async {
    onLogin?.call();
  }

  @override
  Future<Response<String>> getApi(
    Uri uri, {
    Map<String, String>? headers,
  }) async {
    final key = uri.toString();
    if (key.contains('oauth/v1/authorize')) {
      if (!isFresh) {
        return Response<String>(
          requestOptions: RequestOptions(
            path: 'https://ids6.usst.edu.cn/authserver/login',
          ),
          statusCode: 200,
          data: '<input name="username"><input type="password">',
        );
      }
      return Response<String>(
        requestOptions: RequestOptions(
          path: 'https://libspace.usst.edu.cn/student/studentIndex?code=fresh-code',
        ),
        statusCode: 200,
        data: '<html>ok</html>',
      );
    }
    if (key.contains('userAccount/accessToken')) {
      return Response<String>(
        requestOptions: RequestOptions(path: key),
        statusCode: 200,
        data: jsonEncode(<String, Object>{
          'accessToken': 'fresh-libspace-token',
          'expires': 7200,
        }),
      );
    }
    return Response<String>(
      requestOptions: RequestOptions(path: key),
      statusCode: 404,
      data: '',
    );
  }

  @override
  Future<Response<String>> postApi(
    Uri uri,
    Map<String, String> data, {
    String? referer,
    Map<String, String> extraHeaders = const <String, String>{},
  }) async {
    if (uri.toString().contains('oauth/v1/user')) {
      return Response<String>(
        requestOptions: RequestOptions(path: uri.toString()),
        statusCode: 200,
        data: jsonEncode(<String, Object>{'userId': '20260001'}),
      );
    }
    return Response<String>(
      requestOptions: RequestOptions(path: uri.toString()),
      statusCode: 404,
      data: '',
    );
  }
}

class _ConcurrentRejectClient extends CasClient {
  int authorizeCalls = 0;
  int tokenCalls = 0;
  int oldTokenRejects = 0;

  Response<String> _json(Uri uri, int status, Object body) => Response<String>(
    requestOptions: RequestOptions(path: uri.toString()),
    statusCode: status,
    data: body is String ? body : jsonEncode(body),
  );

  @override
  Future<Response<String>> getApi(
    Uri uri, {
    Map<String, String>? headers,
  }) async {
    final key = uri.toString();
    if (key.contains('oauth/v1/authorize')) {
      authorizeCalls++;
      return Response<String>(
        requestOptions: RequestOptions(
          path:
              'https://libspace.usst.edu.cn/student/studentIndex?code=c-$authorizeCalls',
        ),
        statusCode: 200,
        data: '<html>ok</html>',
      );
    }
    if (key.contains('userAccount/accessToken')) {
      tokenCalls++;
      return _json(uri, 200, <String, dynamic>{
        'accessToken': 'token-$tokenCalls',
        'expires': 7200,
      });
    }
    if (key.contains('room/mRooms')) {
      final authHeader = headers?['Authorization'] ?? '';
      if (authHeader == 'token-1' && oldTokenRejects >= 1) {
        // 两次并发均携 token-1 被拒，模拟错峰返回
        await Future<void>.delayed(const Duration(milliseconds: 20));
        return _json(uri, 400, <String, dynamic>{'message': 'token invalid'});
      }
      if (authHeader == 'token-1') {
        oldTokenRejects++;
        return _json(uri, 200, <String, dynamic>{'data': <dynamic>[]});
      }
      return _json(uri, 200, <String, dynamic>{'data': <dynamic>[]});
    }
    return _json(uri, 404, '');
  }

  @override
  Future<Response<String>> postApi(
    Uri uri,
    Map<String, String> data, {
    String? referer,
    Map<String, String> extraHeaders = const <String, String>{},
  }) async {
    if (uri.toString().contains('oauth/v1/user')) {
      return _json(uri, 200, <String, dynamic>{'userId': 'student-1'});
    }
    return _json(uri, 404, '');
  }
}
