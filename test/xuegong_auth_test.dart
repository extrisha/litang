import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:project_usst/data/auth/cas_client.dart';
import 'package:project_usst/data/auth/jwgl_auth.dart';
import 'package:project_usst/data/auth/session_store.dart';
import 'package:project_usst/data/auth/xuegong_auth.dart';
import 'package:project_usst/data/lms/tronclass_auth.dart';
import 'package:project_usst/services/dorm_electricity_service.dart';

class _MemStore extends SessionStore {
  _MemStore(this.stored);
  StoredSession? stored;

  @override
  Future<StoredSession?> load() async => stored;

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

class _StubCasClient extends CasClient {
  _StubCasClient(this.handler);

  final Future<Response<String>> Function(Uri uri) handler;
  int loginAtCalls = 0;

  @override
  Future<bool> checkSession() async => true;

  @override
  Future<Response<String>> getJson(Uri uri, {Map<String, String>? data}) =>
      handler(uri);

  @override
  Future<Response<String>> getHtml(Uri uri, {CancelToken? cancelToken}) =>
      handler(uri);

  @override
  Future<CasLoginResult> loginAt(Uri entry, String username, String password) {
    loginAtCalls++;
    jar.cookies.add(
      const CasCookie(
        name: 'ASP.NET_SessionId',
        value: 'vpn-sid',
        domain: XuegongAuth.webVpnHost,
        path: '/',
      ),
    );
    return Future<CasLoginResult>.value(
      CasLoginResult(body: '<html>学生主页</html>', uri: entry, statusCode: 200),
    );
  }
}

class _TestJwglAuth extends JwglAuth {
  _TestJwglAuth(
    super.store, {
    required this.refreshedClient,
    super.clientFactory,
  }) : super.forTesting();

  final CasClient refreshedClient;
  CasClient? _override;
  int ensureCalls = 0;

  @override
  CasClient? get client => _override ?? super.client;

  @override
  Future<bool> ensureSession() async {
    ensureCalls++;
    _override = refreshedClient;
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final stored = StoredSession(
    username: '20260001',
    password: 'pwd',
    cookies: const <CasCookie>[],
    savedAt: DateTime.now(),
  );

  for (final viaWebVpn in [false, true]) {
    testWidgets('${viaWebVpn ? 'WebVPN' : '直连'}探测超时取消底层请求且拒绝迟到 Cookie', (
      tester,
    ) async {
      final adapter = _ProbeAdapter();
      final dio = Dio()..httpClientAdapter = adapter;
      final client = CasClient(dio: dio);
      final auth = JwglAuth.forTesting(_MemStore(stored));
      addTearDown(auth.dispose);
      addTearDown(() => dio.close(force: true));
      await auth.adopt(client, stored.username, 'pwd');
      final xuegong = XuegongAuth.forTesting(
        jwglOverride: auth,
        initialViaWebVpn: viaWebVpn,
      );
      final result = xuegong.ensureLoggedIn();
      await tester.pump(Duration.zero);
      final expectedHosts = viaWebVpn
          ? [XuegongAuth.webVpnHost, XuegongAuth.host]
          : [XuegongAuth.host, XuegongAuth.webVpnHost];
      expect(adapter.hosts, [expectedHosts.first]);
      expect(adapter.tokens.single, isNotNull);
      await tester.pump(const Duration(seconds: 6));
      await tester.pump(Duration.zero);
      expect(adapter.cancelled, [expectedHosts.first]);
      expect(adapter.tokens.first!.isCancelled, isTrue);
      expect(adapter.tokens.first!.cancelError!.error, '学工探测超时');
      expect(adapter.hosts, expectedHosts);
      await tester.pump(const Duration(seconds: 6));
      expect(await result, isFalse);
      expect(adapter.cancelled, expectedHosts);
      expect(adapter.tokens.every((token) => token!.isCancelled), isTrue);
      for (final response in adapter.responses) {
        response.complete(
          ResponseBody.fromString(
            '学生主页',
            200,
            headers: {
              'set-cookie': ['sid=late; Path=/'],
            },
          ),
        );
      }
      await tester.pump(Duration.zero);
      expect(client.jar.cookies, isEmpty);
      expect(xuegong.cookies, isEmpty);
    });
  }

  group('学工持久化并发', () {
    const channel = MethodChannel(
      'plugins.it_nomads.com/flutter_secure_storage',
    );
    const key = 'usst_xuegong_session_v2';
    final disk = <String, String>{};
    Completer<void>? readGate;
    Completer<void>? readStarted;
    Completer<void>? writeGate;
    Completer<void>? writeStarted;

    setUp(() {
      disk.clear();
      readGate = null;
      readStarted = null;
      writeGate = null;
      writeStarted = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            final args = (call.arguments as Map).cast<String, dynamic>();
            final storageKey = args['key'] as String;
            switch (call.method) {
              case 'read':
                final value = disk[storageKey];
                if (storageKey == key && readGate != null) {
                  readStarted!.complete();
                  await readGate!.future;
                }
                return value;
              case 'write':
                writeStarted?.complete();
                if (writeGate != null) await writeGate!.future;
                disk[storageKey] = args['value'] as String;
                return null;
              case 'delete':
                disk.remove(storageKey);
                return null;
              default:
                throw StateError('Unexpected storage call: ${call.method}');
            }
          });
    });
    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    for (final clearDuringRead in [false, true]) {
      test('并发读盘${clearDuringRead ? '遇到 clear 不恢复旧值' : '共享在途恢复'}', () async {
        disk[key] = jsonEncode({
          'username': stored.username,
          'cookies': [
            const CasCookie(
              name: 'sid',
              value: 'local',
              domain: XuegongAuth.host,
              path: '/',
            ).toJson(),
          ],
        });
        final auth = JwglAuth.forTesting(
          _MemStore(stored),
          clientFactory: (_) =>
              _StubCasClient((_) async => throw UnimplementedError()),
        );
        addTearDown(auth.dispose);
        await auth.restore();
        final xuegong = XuegongAuth.forTesting(
          jwglOverride: auth,
          useStorage: true,
        );
        readGate = Completer<void>();
        readStarted = Completer<void>();
        final first = xuegong.loadCookies();
        await readStarted!.future;
        var secondFinished = false;
        final second = xuegong.loadCookies().then((value) {
          secondFinished = true;
          return value;
        });
        await Future<void>.delayed(Duration.zero);
        expect(secondFinished, isFalse);
        if (clearDuringRead) await xuegong.clear();
        readGate!.complete();
        final results = await Future.wait([first, second]);
        for (final cookies in results) {
          if (clearDuringRead) {
            expect(cookies, isEmpty);
          } else {
            expect(cookies.single.value, 'local');
          }
        }
        if (clearDuringRead) expect(disk, isEmpty);
      });
    }

    test('clear 排在在途写入之后，不能被旧保存复活', () async {
      late _StubCasClient client;
      client = _StubCasClient((uri) async {
        client.jar.cookies.add(
          const CasCookie(
            name: 'sid',
            value: 'old',
            domain: XuegongAuth.host,
            path: '/',
          ),
        );
        return Response<String>(
          requestOptions: RequestOptions(path: uri.toString()),
          statusCode: 200,
          data: '学生主页',
        );
      });
      final auth = JwglAuth.forTesting(
        _MemStore(stored),
        clientFactory: (_) => client,
      );
      addTearDown(auth.dispose);
      await auth.restore();
      final xuegong = XuegongAuth.forTesting(
        jwglOverride: auth,
        useStorage: true,
      );
      writeGate = Completer<void>();
      writeStarted = Completer<void>();
      final login = xuegong.ensureLoggedIn();
      await writeStarted!.future;
      final clear = xuegong.clear();
      writeGate!.complete();
      expect(await login, isFalse);
      await clear;
      expect(disk, isEmpty);
      expect(xuegong.cookies, isEmpty);
    });
  });

  test('明确未授权且 ensureSession 命中旧客户端时强制刷新主会话', () async {
    final first = _StubCasClient(
      (uri) async => Response<String>(
        requestOptions: RequestOptions(path: uri.toString()),
        statusCode: 200,
        data: 'WeLinkLogOn',
      ),
    );
    late _StubCasClient refreshed;
    refreshed = _StubCasClient((uri) async {
      refreshed.jar.cookies.add(
        const CasCookie(
          name: 'sid',
          value: 'fresh',
          domain: XuegongAuth.host,
          path: '/',
        ),
      );
      return Response<String>(
        requestOptions: RequestOptions(path: uri.toString()),
        statusCode: 200,
        data: '学生主页',
      );
    });
    final auth = _CachedJwglAuth(
      _MemStore(stored),
      clientFactory: (_) => first,
      refreshedClient: refreshed,
    );
    addTearDown(auth.dispose);
    await auth.restore();
    final xuegong = XuegongAuth.forTesting(jwglOverride: auth);
    expect(await xuegong.ensureLoggedIn(), isTrue);
    expect(auth.ensureCalls, 1);
    expect(auth.reauthCalls, 1);
    expect(auth.forcedPassword, isTrue);
    expect(xuegong.cookies.single.value, 'fresh');
  });

  test('校内直连可达但未登录时只刷新教务重探直连，不乱切 WebVPN', () async {
    final hits = <String>[];
    late _StubCasClient first;
    late _StubCasClient refreshed;

    first = _StubCasClient((uri) async {
      hits.add(uri.host);
      return Response<String>(
        requestOptions: RequestOptions(path: uri.toString()),
        statusCode: 200,
        data: '<html>WeLinkLogOn</html>',
      );
    });
    refreshed = _StubCasClient((uri) async {
      hits.add('refreshed:${uri.host}');
      refreshed.jar.cookies.add(
        const CasCookie(
          name: 'ASP.NET_SessionId',
          value: 'direct-sid',
          domain: XuegongAuth.host,
          path: '/',
        ),
      );
      return Response<String>(
        requestOptions: RequestOptions(path: uri.toString()),
        statusCode: 200,
        data: '<html>学生主页</html>',
      );
    });

    final auth = _TestJwglAuth(
      _MemStore(stored),
      clientFactory: (_) => first,
      refreshedClient: refreshed,
    );
    await auth.restore();

    final xuegong = XuegongAuth.forTesting(jwglOverride: auth);
    expect(await xuegong.ensureLoggedIn(), isTrue);
    expect(xuegong.homeUrlForSession, XuegongAuth.homeUrl);
    expect(auth.ensureCalls, 1);
    expect(hits, [XuegongAuth.host, 'refreshed:${XuegongAuth.host}']);
  });

  test('校内直连网络不可达时直接切 WebVPN，不重复撞直连', () async {
    final hits = <String>[];
    late _StubCasClient directFail;
    late _StubCasClient vpnClient;

    directFail = _StubCasClient((uri) async {
      hits.add(uri.host);
      if (uri.host == XuegongAuth.host) {
        throw DioException.connectionTimeout(
          timeout: const Duration(seconds: 6),
          requestOptions: RequestOptions(path: uri.toString()),
        );
      }
      return Response<String>(
        requestOptions: RequestOptions(path: uri.toString()),
        statusCode: 200,
        data: '<form>authserver/login</form>',
      );
    });
    vpnClient = _StubCasClient((_) async => throw UnimplementedError());

    final auth = _TestJwglAuth(
      _MemStore(stored),
      clientFactory: (_) => directFail,
      refreshedClient: directFail,
    );
    await auth.restore();

    final xuegong = XuegongAuth.forTesting(
      jwglOverride: auth,
      webVpnClientFactory: () => vpnClient,
    );
    expect(await xuegong.ensureLoggedIn(), isTrue);
    expect(xuegong.homeUrlForSession, XuegongAuth.webVpnHomeUrl);
    expect(auth.ensureCalls, 0);
    expect(vpnClient.loginAtCalls, 1);
    expect(hits, [XuegongAuth.host, XuegongAuth.webVpnHost]);
  });

  test('并发调用 ensureLoggedIn 共享单飞且 clear 会重置线路与缓存', () async {
    final gate = Completer<void>();
    var probes = 0;
    late _StubCasClient client;
    client = _StubCasClient((uri) async {
      probes++;
      await gate.future;
      client.jar.cookies.add(
        const CasCookie(
          name: 'ASP.NET_SessionId',
          value: 's1',
          domain: XuegongAuth.webVpnHost,
          path: '/',
        ),
      );
      return Response<String>(
        requestOptions: RequestOptions(path: uri.toString()),
        statusCode: 200,
        data: '<html>学生主页</html>',
      );
    });

    final auth = _TestJwglAuth(
      _MemStore(stored),
      clientFactory: (_) => client,
      refreshedClient: client,
    );
    await auth.restore();

    final xuegong = XuegongAuth.forTesting(
      jwglOverride: auth,
      initialViaWebVpn: true,
    );
    final f1 = xuegong.ensureLoggedIn();
    final f2 = xuegong.ensureLoggedIn();
    gate.complete();
    expect(await Future.wait([f1, f2]), [true, true]);
    expect(probes, 1);
    expect(xuegong.hasFreshSession, isTrue);

    await xuegong.clear();
    expect(xuegong.hasFreshSession, isFalse);
    expect(xuegong.cookies, isEmpty);
    expect(xuegong.homeUrlForSession, XuegongAuth.homeUrl);
  });

  test('TronclassAuth.clear 会清空内存态 cookie', () async {
    final tron = TronclassAuth.forTesting(JwglAuth.forTesting(_MemStore(null)));
    await tron.clear();
    expect(tron.cookies, isEmpty);
  });

  test(
    'XuegongAuth.clear 期间在途 ensureLoggedIn 不回写旧 cookie，切号后拒绝复用旧会话',
    () async {
      final gate = Completer<void>();
      late _StubCasClient client;
      client = _StubCasClient((uri) async {
        await gate.future;
        client.jar.cookies.add(
          const CasCookie(
            name: 'ASP.NET_SessionId',
            value: 'direct-sid',
            domain: XuegongAuth.host,
            path: '/',
          ),
        );
        return Response<String>(
          requestOptions: RequestOptions(path: uri.toString()),
          statusCode: 200,
          data: '<html>学生主页</html>',
        );
      });

      final store = _MemStore(stored);
      final auth = _TestJwglAuth(
        store,
        clientFactory: (_) => client,
        refreshedClient: client,
      );
      await auth.restore();

      final xuegong = XuegongAuth.forTesting(jwglOverride: auth);
      final pending = xuegong.ensureLoggedIn();
      await Future<void>.delayed(Duration.zero);
      await xuegong.clear();
      gate.complete();

      expect(await pending, isFalse);
      expect(xuegong.cookies, isEmpty);
      expect(xuegong.hasFreshSession, isFalse);

      // 切号后重新登录并缓存，再切到另一账号时 loadCookies 与 ensureLoggedIn 均不得复用旧账号
      final ok = await xuegong.ensureLoggedIn();
      expect(ok, isTrue);
      expect(xuegong.cookies, isNotEmpty);

      await auth.adopt(
        _StubCasClient((uri) async {
          return Response<String>(
            requestOptions: RequestOptions(path: uri.toString()),
            statusCode: 200,
            data: '<html>WeLinkLogOn</html>',
          );
        }),
        '20269999',
        'pwd2',
      );
      expect(await xuegong.loadCookies(), isEmpty);
    },
  );

  test('TronclassAuth.clear 期间在途 ensureLoggedIn 不回写旧 cookie', () async {
    final gate = Completer<void>();
    late _StubCasClient client;
    client = _StubCasClient((uri) async {
      if (uri.path.contains('/api/radar/rollcalls')) {
        await gate.future;
        return Response<String>(
          requestOptions: RequestOptions(path: uri.toString()),
          statusCode: 200,
          data: '{"rollcalls":[]}',
        );
      }
      return Response<String>(
        requestOptions: RequestOptions(path: uri.toString()),
        statusCode: 200,
        data: '<html>ok</html>',
      );
    });
    client.jar.cookies.add(
      const CasCookie(
        name: 'session',
        value: 'tron-1',
        domain: TronclassAuth.host,
        path: '/',
      ),
    );

    final auth = _TestJwglAuth(
      _MemStore(stored),
      clientFactory: (_) => client,
      refreshedClient: client,
    );
    await auth.restore();

    final tron = TronclassAuth.forTesting(auth);
    final pending = tron.ensureLoggedIn();
    await Future<void>.delayed(Duration.zero);
    await tron.clear();
    gate.complete();

    expect(await pending, isFalse);
    expect(tron.cookies, isEmpty);
  });

  test(
    'DormElectricityService.withSession 在缺少或过期 ssgl cookie 时先走 CAS SSO 再查电费',
    () async {
      final jar = CasCookieJar();
      final requests = <String>[];
      final dio = Dio(BaseOptions(validateStatus: (_) => true))
        ..httpClientAdapter = _DormFakeAdapter((req) async {
          requests.add('${req.uri.host}${req.uri.path}');
          if (req.uri.path == '/default.aspx') {
            return ResponseBody.fromString(
              '<html>ok</html>',
              200,
              headers: {
                'set-cookie': ['ASP.NET_SessionId=sid-1; Path=/'],
              },
            );
          }
          final cookie = jar.headerFor(req.uri) ?? '';
          if (!cookie.contains('ASP.NET_SessionId=sid-1')) {
            return ResponseBody.fromString(
              jsonEncode({'Status': 999, 'Success': true, 'Data': null}),
              200,
            );
          }
          return ResponseBody.fromString(
            jsonEncode({
              'Status': 200,
              'Success': true,
              'Data': {
                'SSDZ': '二公寓',
                'SurplusZM': '10 度',
                'SurplusZMMoney': '6 元',
                'SurplusKT': '20 度',
                'SurplusKTMoney': '12 元',
                'HasKT': true,
              },
            }),
            200,
          );
        });

      final service = DormElectricityService.withSession(
        jar.headerFor,
        jar.absorbSetCookie,
        dio: dio,
      );
      final info = await service.refresh();
      expect(info.dormAddress, '二公寓');
      expect(requests, [
        'ssgl.usst.edu.cn/default.aspx',
        'ssgl.usst.edu.cn/api/Voucher/GetDormElectricityFees',
      ]);
    },
  );
}

class _ProbeAdapter implements HttpClientAdapter {
  final hosts = <String>[];
  final cancelled = <String>[];
  final tokens = <CancelToken?>[];
  final responses = <Completer<ResponseBody>>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    hosts.add(options.uri.host);
    tokens.add(options.cancelToken);
    cancelFuture?.then((_) => cancelled.add(options.uri.host));
    final response = Completer<ResponseBody>();
    responses.add(response);
    return response.future;
  }

  @override
  void close({bool force = false}) {}
}

class _DormFakeAdapter implements HttpClientAdapter {
  _DormFakeAdapter(this.handler);
  final Future<ResponseBody> Function(RequestOptions req) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => handler(options);

  @override
  void close({bool force = false}) {}
}

class _CachedJwglAuth extends _TestJwglAuth {
  _CachedJwglAuth(
    super.store, {
    required super.refreshedClient,
    super.clientFactory,
  });
  int reauthCalls = 0;
  bool forcedPassword = false;

  @override
  Future<bool> ensureSession() async {
    ensureCalls++;
    return true;
  }

  @override
  Future<bool> reauthenticate({bool forcePassword = false}) async {
    reauthCalls++;
    forcedPassword = forcePassword;
    _override = refreshedClient;
    return true;
  }
}
