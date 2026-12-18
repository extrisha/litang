import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/app_exception.dart';
import 'package:project_usst/data/auth/cas_client.dart';
import 'package:project_usst/data/auth/jwgl_auth.dart';
import 'package:project_usst/data/auth/session_store.dart';
import 'package:project_usst/data/ext/ext_models.dart';
import 'package:project_usst/data/http/api_client.dart';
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
  final rejectedRequests = <String, Future<Object?> Function(SpaceBookingApi)>{
    'submit': (api) => api.submitReservation(
      roomId: 'room-a',
      startTime: '2026-12-09 10:00:00',
      endTime: '2026-12-09 11:00:00',
      dictId: 3,
    ),
    'rooms': (api) => api.fetchRooms(),
    'profile': (api) => api.fetchUserProfile(),
    'purposes': (api) => api.fetchPurposes(),
    'detail': (api) =>
        api.fetchRoomReservationDetail(roomId: 'room-a', date: '2026-12-09'),
    'current': (api) => api.fetchCurrentReservations(),
    'history': (api) => api.fetchReservationHistory(),
    'search': (api) => api.searchUser('member-a'),
    'signOut': (api) => api.signOutReservation(roomId: 'room-a'),
    'afk': (api) => api.afkReservation(roomId: 'room-a'),
    'cancel': (api) => api.cancelReservation('reservation-a'),
  };
  for (final entry in rejectedRequests.entries) {
    for (final duringRecovery in [false, true]) {
      test('${entry.key} 在${duringRecovery ? "重登" : "拒绝响应"}期间切号不以 B 重放 A 请求', () async {
        final auth = JwglAuth.forTesting(_MemSessionStore(null));
        addTearDown(auth.dispose);
        final started = Completer<void>();
        final release = Completer<void>();
        addTearDown(() {
          if (!release.isCompleted) release.complete();
        });
        final requests = <String, List<RequestOptions>>{'A': [], 'B': []};
        final tokenCalls = <String, int>{'A': 0, 'B': 0};
        CasClient clientFor(String account) {
          final dio = Dio(BaseOptions(validateStatus: (_) => true));
          addTearDown(() => dio.close(force: true));
          dio.httpClientAdapter = _SpaceTransport((request) async {
            final path = request.uri.path;
            if (path.endsWith('/authorize')) {
              return ResponseBody.fromString(
                '',
                302,
                headers: {
                  'location': [
                    'https://libspace.usst.edu.cn/student/studentIndex?code=$account',
                  ],
                },
              );
            }
            if (path == '/student/studentIndex') {
              return ResponseBody.fromString('<html>ok</html>', 200);
            }
            if (path.endsWith('/accessToken')) {
              tokenCalls[account] = tokenCalls[account]! + 1;
              if (account == 'A' &&
                  duringRecovery &&
                  tokenCalls[account] == 2) {
                started.complete();
                await release.future;
              }
              return ResponseBody.fromString(
                jsonEncode({
                  'accessToken': 'token-$account-${tokenCalls[account]}',
                  'expires': 7200,
                }),
                200,
              );
            }
            if (path == '/api/oauth/v1/user') {
              return ResponseBody.fromString(
                jsonEncode({'userId': account}),
                200,
              );
            }
            requests[account]!.add(request);
            if (account == 'A') {
              if (!duringRecovery) {
                started.complete();
                await release.future;
              }
              return ResponseBody.fromString(
                '{"code":401,"success":false,"message":"token invalid"}',
                401,
              );
            }
            return ResponseBody.fromString('{"code":200,"data":[]}', 200);
          });
          return CasClient(dio: dio);
        }

        final firstClient = clientFor('A');
        await auth.adopt(firstClient, 'A', 'secret');
        final api = SpaceBookingApi(firstClient, auth);
        expect(await api.login(), isTrue);
        final operation = entry
            .value(api)
            .then<Object?>(
              (result) => result,
              onError: (Object error) {
                if (error is SpaceBookingException) return error;
                throw error;
              },
            );
        await started.future;
        expect(requests['A'], hasLength(1));
        if (entry.key == 'submit') {
          expect(requests['A']!.single.uri.queryParameters['userId'], 'A');
          expect(requests['A']!.single.method, 'POST');
        }
        await auth.adopt(clientFor('B'), 'B', 'secret');
        expect(await api.login(), isTrue);
        final newToken = api.accessToken;
        release.complete();
        final result = await operation;
        if (entry.key == 'submit') {
          expect(
            result,
            isA<ReservationResult>().having(
              (r) => r.success,
              'success',
              isFalse,
            ),
          );
        }
        expect(requests['A'], hasLength(1));
        expect(requests['B'], isEmpty, reason: 'B 的 Token 不得重放 A 的业务 URI');
        expect(tokenCalls['A'], duringRecovery ? 2 : 1);
        expect(tokenCalls['B'], 1);
        expect(api.accessToken, newToken);
        expect(api.userId, 'B');
      });
    }
  }

  test('同账号预约被拒后以新 Token 重试相同 URI 一次', () async {
    var tokenCalls = 0;
    final submissions = <RequestOptions>[];
    final dio = Dio(BaseOptions(validateStatus: (_) => true));
    addTearDown(() => dio.close(force: true));
    dio.httpClientAdapter = _SpaceTransport((request) {
      final path = request.uri.path;
      if (path.endsWith('/authorize')) {
        return ResponseBody.fromString(
          '',
          302,
          headers: {
            'location': [
              'https://libspace.usst.edu.cn/student/studentIndex?code=fresh',
            ],
          },
        );
      }
      if (path == '/student/studentIndex') {
        return ResponseBody.fromString('<html>ok</html>', 200);
      }
      if (path.endsWith('/accessToken')) {
        tokenCalls++;
        return ResponseBody.fromString(
          jsonEncode({'accessToken': 'token-$tokenCalls', 'expires': 7200}),
          200,
        );
      }
      if (path == '/api/oauth/v1/user') {
        return ResponseBody.fromString('{"userId":"A"}', 200);
      }
      submissions.add(request);
      return submissions.length == 1
          ? ResponseBody.fromString(
              '{"code":401,"message":"token invalid"}',
              401,
            )
          : ResponseBody.fromString(
              '{"code":200,"data":{"id":"reserved"}}',
              200,
            );
    });
    final auth = JwglAuth.forTesting(_MemSessionStore(null));
    addTearDown(auth.dispose);
    final client = CasClient(dio: dio);
    await auth.adopt(client, 'A', 'secret');
    final api = SpaceBookingApi(client, auth);
    final result = await api.submitReservation(
      roomId: 'room-a',
      startTime: '2026-12-09 10:00:00',
      endTime: '2026-12-09 11:00:00',
      dictId: 3,
    );
    expect(result.success, isTrue);
    expect(result.reservationId, 'reserved');
    expect(tokenCalls, 2);
    expect(submissions, hasLength(2));
    expect(submissions.first.uri, submissions.last.uri);
    expect(submissions.first.uri.queryParameters['userId'], 'A');
    expect(submissions.first.headers['Authorization'], 'token-1');
    expect(submissions.last.headers['Authorization'], 'token-2');
  });

  test('直接注入的 token 可读取资料，换号后仍隔离旧 token', () async {
    final auth = JwglAuth.forTesting(_MemSessionStore(null));
    addTearDown(auth.dispose);
    final client = _IdentityClient('account-a');
    await auth.adopt(client, 'account-a', 'secret');
    final api = SpaceBookingApi(client, auth)
      ..userId = 'account-a'
      ..accessToken = 'injected-token';
    expect((await api.fetchUserProfile())?.userId, 'account-a');
    expect(client.tokenCalls, 0);
    expect(api.accessToken, 'injected-token');
    await auth.adopt(_IdentityClient('account-b'), 'account-b', 'secret');
    expect((await api.fetchUserProfile())?.userId, 'account-b');
    expect(api.accessToken, isNot('injected-token'));
  });

  for (final failure in ['500', 'timeout', 'connection']) {
    test('一次性 code 换 Token 禁止传输层重试：$failure', () async {
      var tokenCalls = 0;
      final dio = ApiClient.scoped();
      addTearDown(() => dio.close(force: true));
      dio.httpClientAdapter = _SpaceTransport((request) {
        if (request.uri.path.contains('/authorize')) {
          return ResponseBody.fromString(
            '',
            302,
            headers: {
              'location': [
                'https://libspace.usst.edu.cn/student/studentIndex?code=once',
              ],
            },
          );
        }
        if (request.uri.path.contains('/accessToken')) {
          tokenCalls++;
          expect(request.extra['disableRetry'], isTrue);
          if (failure == '500') return ResponseBody.fromString('private', 500);
          throw DioException(
            requestOptions: request,
            type: failure == 'timeout'
                ? DioExceptionType.receiveTimeout
                : DioExceptionType.connectionError,
          );
        }
        return ResponseBody.fromString('', 200);
      });
      expect(await SpaceBookingApi(CasClient(dio: dio)).login(), isFalse);
      expect(tokenCalls, 1);
    });
  }

  test('普通 GET 默认仍重试，disableRetry 不影响后续请求', () async {
    var calls = 0;
    final dio = ApiClient.scoped();
    addTearDown(() => dio.close(force: true));
    dio.httpClientAdapter = _SpaceTransport((request) {
      calls++;
      return ResponseBody.fromString('', calls == 3 ? 200 : 503);
    });
    expect(
      (await CasClient(dio: dio)
              .getApi(Uri.parse('https://libspace.usst.edu.cn/read')))
          .statusCode,
      200,
    );
    expect(calls, 3);
  });

  test('房间错误响应与解析错误不把原始内容写入日志或异常', () async {
    final logs = <String>[];
    final originalDebugPrint = debugPrint;
    debugPrint = (String? message, {int? wrapWidth}) {
      if (message != null) logs.add(message);
    };
    addTearDown(() => debugPrint = originalDebugPrint);
    for (final status in [400, 200]) {
      final dio = Dio();
      addTearDown(() => dio.close(force: true));
      dio.httpClientAdapter = _SpaceTransport(
        (_) => ResponseBody.fromString('private-token-identity', status),
      );
      final api = SpaceBookingApi(CasClient(dio: dio))
        ..accessToken = 'token'
        ..tokenObtainedAt = DateTime.now();
      await expectLater(
        api.fetchRooms(),
        throwsA(
          isA<SpaceBookingException>().having(
            (e) => e.message,
            'message',
            isNot(contains('private-token-identity')),
          ),
        ),
      );
    }
    expect(logs.join('\n'), isNot(contains('private-token-identity')));
  });

  test('切换主账号清理 Token 与身份，资料失败从新 JWT 解析', () async {
    final auth = JwglAuth.forTesting(_MemSessionStore(null));
    addTearDown(auth.dispose);
    final firstClient = _IdentityClient('account-a');
    await auth.adopt(firstClient, 'account-a', 'secret');
    final api = SpaceBookingApi(firstClient, auth);
    expect(await api.login(), isTrue);
    expect(api.userId, 'account-a');
    api.realName = '旧姓名';
    expect(await api.fetchUserProfile(), isNotNull);

    final nextClient = _IdentityClient('account-b');
    await auth.adopt(nextClient, 'account-b', 'secret');
    expect(api.isTokenValid, isFalse);
    expect(api.accessToken, isNull);
    expect(api.userId, isNull);
    expect(api.realName, isNull);
    expect(api.userProfile, isNull);
    expect(await api.ensureAuthenticated(), isTrue);
    expect(api.userId, 'account-b');
    expect(api.realName, isNull);
  });

  test('invalidateToken 清理身份，直接重登资料失败不沿用旧 userId', () async {
    final client = _IdentityClient('new-user');
    final api = SpaceBookingApi(client)
      ..userId = 'old-user'
      ..realName = '旧姓名';
    expect(await api.login(), isTrue);
    expect(api.userId, 'new-user');
    api.invalidateToken();
    expect(api.userId, isNull);
    expect(api.realName, isNull);
    expect(api.userProfile, isNull);
  });

  test('切号期间旧登录结果不覆盖新 Token 与身份', () async {
    final auth = JwglAuth.forTesting(_MemSessionStore(null));
    addTearDown(auth.dispose);
    final gate = Completer<void>();
    final oldClient = _IdentityClient('account-a', tokenGate: gate);
    await auth.adopt(oldClient, 'account-a', 'secret');
    final api = SpaceBookingApi(oldClient, auth);
    final oldLogin = api.login();
    await oldClient.tokenStarted.future;
    await auth.adopt(_IdentityClient('account-b'), 'account-b', 'secret');
    expect(await api.login(), isTrue);
    final newToken = api.accessToken;
    gate.complete();
    expect(await oldLogin, isFalse);
    expect(api.accessToken, newToken);
    expect(api.userId, 'account-b');
  });

  test('并发旧 Token 拒绝共享在途重登', () async {
    final gate = Completer<void>();
    final client = _IdentityClient('account-a', tokenGate: gate);
    final api = SpaceBookingApi(client)
      ..accessToken = 'old'
      ..tokenObtainedAt = DateTime.now();
    final first = api.fetchRooms();
    await client.tokenStarted.future;
    final second = api.fetchRooms();
    await Future<void>.delayed(Duration.zero);
    gate.complete();
    expect(await first, isEmpty);
    expect(await second, isEmpty);
    expect(client.tokenCalls, 1);
  });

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

class _SpaceTransport implements HttpClientAdapter {
  _SpaceTransport(this.respond);
  final FutureOr<ResponseBody> Function(RequestOptions request) respond;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => respond(options);

  @override
  void close({bool force = false}) {}
}

class _IdentityClient extends CasClient {
  _IdentityClient(this.account, {this.tokenGate});
  final String account;
  final Completer<void>? tokenGate;
  final tokenStarted = Completer<void>();
  int tokenCalls = 0;

  @override
  Future<Response<String>> getApi(
    Uri uri, {
    Map<String, String>? headers,
  }) async {
    var responseUri = uri;
    Object data = <String, Object>{};
    var status = 200;
    if (uri.path.contains('/authorize')) {
      responseUri = Uri.parse(
        'https://libspace.usst.edu.cn/student/studentIndex?code=once',
      );
    } else if (uri.path.contains('/accessToken')) {
      tokenCalls++;
      if (!tokenStarted.isCompleted) tokenStarted.complete();
      await tokenGate?.future;
      final payload = base64Url
          .encode(
            utf8.encode(
              jsonEncode({
                'sub': {'uid': account},
              }),
            ),
          )
          .replaceAll('=', '');
      data = {'accessToken': 'header.$payload.signature', 'expires': 7200};
    } else if (uri.path.contains('/mRooms')) {
      status = headers?['Authorization'] == 'old' ? 401 : 200;
      data = {'data': <Object>[]};
    } else if (uri.path.contains('/user/')) {
      data = {'userId': account, 'realName': '姓名'};
    }
    return Response<String>(
      requestOptions: RequestOptions(path: responseUri.toString()),
      statusCode: status,
      data: jsonEncode(data),
    );
  }

  @override
  Future<Response<String>> postApi(
    Uri uri,
    Map<String, String> data, {
    String? referer,
    Map<String, String> extraHeaders = const <String, String>{},
  }) async => Response<String>(
    requestOptions: RequestOptions(path: uri.toString()),
    statusCode: 503,
    data: 'private-profile-error',
  );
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
