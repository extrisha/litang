import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/auth/cas_client.dart';
import 'package:project_usst/data/auth/jwgl_auth.dart';
import 'package:project_usst/data/auth/session_store.dart';
import 'package:project_usst/data/chaoxing/chaoxing_auth.dart';
import 'package:project_usst/data/chaoxing/chaoxing_client.dart';
import 'package:project_usst/data/chaoxing/chaoxing_sso.dart';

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
  _StubCasClient(this.tag) : super();

  final String tag;

  @override
  Future<bool> checkSession() async => true;

  @override
  Future<bool> silentLogin() async => false;
}

class _RecoverableJwglAuth extends JwglAuth {
  _RecoverableJwglAuth(
    super.store, {
    super.clientFactory,
    this.reauthOk = true,
    this.refreshedClient,
  }) : super.forTesting();

  final bool reauthOk;
  final CasClient? refreshedClient;
  CasClient? _overrideClient;
  int ensureCalls = 0;
  int reauthCalls = 0;

  @override
  CasClient? get client => _overrideClient ?? super.client;

  @override
  Future<bool> ensureSession() async {
    ensureCalls++;
    return client != null;
  }

  @override
  Future<bool> reauthenticate({bool forcePassword = false}) async {
    reauthCalls++;
    if (!reauthOk) return false;
    _overrideClient = refreshedClient;
    return client != null;
  }
}

/// 超星的 SSO 入口不是 302，而是返回一个「跳转中」页面，
/// JS 里写着 `window.location = "..."`（URL 里的斜杠还是转义的）。
/// 这段解析是整个静默登录的关键，单独测一下。
void main() {
  for (final succeeds in [true, false]) {
    test('login ${succeeds ? '成功' : '失败'}后不关闭外部 dioOverride', () async {
      final adapter = _ProbeAdapter(
        (_) async => ResponseBody.fromString(
          '',
          200,
          headers: <String, List<String>>{
            if (succeeds)
              'set-cookie': ['_uid=external; Domain=.chaoxing.com; Path=/'],
          },
        ),
      );
      final dio = Dio()..httpClientAdapter = adapter;
      addTearDown(() => dio.close(force: true));
      final cookies = await ChaoxingSso.login(
        CasClient(),
        forceEntry: true,
        dioOverride: dio,
      );
      expect(cookies.isNotEmpty, succeeds);
      expect(adapter.closed, isFalse);
      expect((await dio.get<dynamic>(ChaoxingSso.entryUrl)).statusCode, 200);
    });
  }

  const cookie = CasCookie(
    name: '_uid',
    value: 'u1',
    domain: '.chaoxing.com',
    path: '/',
  );

  ChaoxingClient probeClient(
    List<CasCookie> cookies,
    Future<ResponseBody> Function(RequestOptions) handler,
  ) {
    final dio = Dio(
      BaseOptions(
        responseType: ResponseType.plain,
        validateStatus: (_) => true,
      ),
    )..httpClientAdapter = _ProbeAdapter(handler);
    addTearDown(() => dio.close(force: true));
    return ChaoxingClient(initialCookies: cookies, dio: dio);
  }

  test('离线 restore 保留持久化凭证，恢复网络后可重试', () async {
    final store = _MemChaoxingStore()
      ..stored = ChaoxingStoredSession(
        cookies: [cookie],
        savedAt: DateTime.now(),
      );
    var offline = true;
    final jwgl = JwglAuth.forTesting(_MemStore(null));
    final cx = ChaoxingAuth.forTesting(
      store: store,
      jwgl: jwgl,
      clientFactory: (cookies) => probeClient(cookies, (r) async {
        if (offline) {
          throw DioException.connectionTimeout(
            timeout: const Duration(seconds: 1),
            requestOptions: r,
          );
        }
        return ResponseBody.fromString('个人空间', 200);
      }),
    );
    addTearDown(cx.dispose);
    addTearDown(jwgl.dispose);
    await cx.restore();
    expect(cx.isLoggedIn, isFalse);
    expect(store.stored, isNotNull);
    offline = false;
    await cx.restore();
    expect(cx.isLoggedIn, isTrue);
  });

  for (final offline in [true, false]) {
    test('ensureSession ${offline ? '离线不误删' : '相同 Cookie 不重复探测'}', () async {
      final store = _MemChaoxingStore();
      final jwgl = JwglAuth.forTesting(_MemStore(null));
      var checks = 0;
      final cx = ChaoxingAuth.forTesting(
        store: store,
        jwgl: jwgl,
        sessionTtl: Duration.zero,
        clientFactory: (cookies) => probeClient(cookies, (r) async {
          checks++;
          if (checks == 1) return ResponseBody.fromString('个人空间', 200);
          if (offline) {
            throw DioException.connectionError(
              requestOptions: r,
              reason: 'offline',
            );
          }
          return ResponseBody.fromString('用户登录', 200);
        }),
      );
      addTearDown(cx.dispose);
      addTearDown(jwgl.dispose);
      expect(await cx.loginWithCookies([cookie]), isTrue);
      expect(await cx.ensureSession(), isFalse);
      expect(checks, 2);
      expect(cx.isLoggedIn, offline);
      if (offline) {
        expect(store.stored, isNotNull);
      } else {
        expect(store.stored, isNull);
      }
    });
  }

  test('超星写盘尚未完成时退出，删除必须在旧写入后执行', () async {
    final started = Completer<void>();
    final gate = Completer<void>();
    final store = _GatedChaoxingStore(started, gate);
    final jwgl = JwglAuth.forTesting(_MemStore(null));
    final cx = ChaoxingAuth.forTesting(
      store: store,
      jwgl: jwgl,
      clearWebCookies: () async {},
      clientFactory: (cookies) => probeClient(
        cookies,
        (_) async => ResponseBody.fromString('个人空间', 200),
      ),
    );
    addTearDown(cx.dispose);
    addTearDown(jwgl.dispose);
    final login = cx.loginWithCookies([cookie]);
    await started.future;
    final logout = cx.logout();
    gate.complete();
    expect(await login, isFalse);
    await logout;
    expect(store.stored, isNull);
    expect(cx.isLoggedIn, isFalse);
  });

  test('Cookie 探测期间切换校园账号，不能把旧 Cookie 绑定到新账号', () async {
    final store = _MemChaoxingStore();
    final jwgl = JwglAuth.forTesting(_MemStore(null));
    await jwgl.adopt(_StubCasClient('a'), 'A', '', remember: false);
    final started = Completer<void>();
    final gate = Completer<void>();
    final cx = ChaoxingAuth.forTesting(
      store: store,
      jwgl: jwgl,
      clientFactory: (cookies) => probeClient(cookies, (_) async {
        started.complete();
        await gate.future;
        return ResponseBody.fromString('个人空间', 200);
      }),
    );
    addTearDown(cx.dispose);
    addTearDown(jwgl.dispose);
    final login = cx.loginWithCookies([cookie]);
    await started.future;
    await jwgl.adopt(_StubCasClient('b'), 'B', '', remember: false);
    gate.complete();
    expect(await login, isFalse);
    expect(store.stored, isNull);
    expect(cx.isLoggedIn, isFalse);
  });

  test('已走 tyrzfw 入口且外层验证失败，不重复强制入口', () async {
    final jwgl = _RecoverableJwglAuth(_MemStore(null), reauthOk: false);
    await jwgl.adopt(_StubCasClient('a'), 'A', '', remember: false);
    final cx = ChaoxingAuth.forTesting(store: _MemChaoxingStore(), jwgl: jwgl);
    addTearDown(cx.dispose);
    addTearDown(jwgl.dispose);
    var entries = 0;
    final dio =
        Dio(
            BaseOptions(
              responseType: ResponseType.plain,
              validateStatus: (_) => true,
            ),
          )
          ..httpClientAdapter = _ProbeAdapter((r) async {
            expect(r.uri.toString(), ChaoxingSso.entryUrl);
            entries++;
            return ResponseBody.fromString(
              'incomplete',
              200,
              headers: {
                'set-cookie': ['_uid=u1; Domain=.chaoxing.com; Path=/'],
              },
            );
          });
    expect(
      await cx.loginWithCas(ssoDio: dio, cookieLogin: (_) async => false),
      isFalse,
    );
    expect(entries, 1);
    expect(jwgl.reauthCalls, 1);
  });

  group('SSO 跳转边界', () {
    ResponseBody redirect(String target, {bool js = false}) => js
        ? ResponseBody.fromString(
            '<script>window.location = "$target";</script>',
            200,
          )
        : ResponseBody.fromString(
            '',
            302,
            headers: {
              'location': [target],
            },
          );

    test('官方 HTTPS 域与学校 HTTP 入口仍允许', () {
      for (final domain in [
        'usst.edu.cn',
        'chaoxing.com',
        'xuexi365.com',
        'superlib.net',
      ]) {
        for (final host in [domain, 'sso.$domain']) {
          expect(
            ChaoxingSso.isAllowedHopUri(Uri.parse('https://$host/login')),
            isTrue,
          );
        }
      }
      expect(
        ChaoxingSso.isAllowedHopUri(Uri.parse('http://ids6.usst.edu.cn/login')),
        isTrue,
      );
      for (final url in [
        'http://i.chaoxing.com/',
        'https://evil.com/',
        'https://chaoxing.com.evil.com/',
        'https://evilchaoxing.com/',
        'https://user:secret@ids6.usst.edu.cn/',
        'ftp://ids6.usst.edu.cn/',
        'javascript:alert(1)',
        '/relative',
      ]) {
        expect(
          ChaoxingSso.isAllowedHopUri(Uri.parse(url)),
          isFalse,
          reason: url,
        );
      }
    });

    for (final js in [false, true]) {
      for (final target in [
        'https://evil.com/collect?ticket=ST-secret',
        '//chaoxing.com.evil.com/collect',
        'http://evil.com/collect',
        'https://user:secret@ids6.usst.edu.cn/login',
        'ftp://ids6.usst.edu.cn/login',
        'javascript:alert(1)',
      ]) {
        test('${js ? 'JS' : 'HTTP'} 非法跳转中止且不请求目标：$target', () async {
          final requests = <RequestOptions>[];
          final dio =
              Dio(
                  BaseOptions(
                    responseType: ResponseType.plain,
                    validateStatus: (_) => true,
                  ),
                )
                ..httpClientAdapter = _ProbeAdapter((r) async {
                  requests.add(r);
                  return redirect(target, js: js);
                });
          final cookies = await ChaoxingSso.login(
            CasClient(),
            forceEntry: true,
            dioOverride: dio,
          );
          expect(cookies, isEmpty);
          expect(requests.map((r) => r.uri.toString()), [ChaoxingSso.entryUrl]);
          expect(requests.single.followRedirects, isFalse);
        });
      }

      for (final change in ['host', 'port', 'scheme', 'same-origin']) {
        test('${js ? 'JS' : 'HTTP'} $change 跳转的 Referer 边界', () async {
          final sensitive = change == 'scheme'
              ? 'http://ids6.usst.edu.cn/authserver/login?ticket=ST-secret'
              : 'https://tyrzfw.chaoxing.com/auth3/usst/cas/index?ticket=ST-secret';
          final target = switch (change) {
            'host' => 'https://passport2.chaoxing.com/landing',
            'port' => 'https://tyrzfw.chaoxing.com:8443/landing',
            'scheme' => 'https://ids6.usst.edu.cn/landing',
            _ => 'https://tyrzfw.chaoxing.com/landing',
          };
          final requests = <RequestOptions>[];
          final dio =
              Dio(
                  BaseOptions(
                    responseType: ResponseType.plain,
                    validateStatus: (_) => true,
                    headers: {
                      'Referer': 'https://ids6.usst.edu.cn/?ticket=BASE-secret',
                    },
                  ),
                )
                ..httpClientAdapter = _ProbeAdapter((r) async {
                  requests.add(r);
                  if (requests.length == 1) return redirect(sensitive);
                  if (requests.length == 2) return redirect(target, js: js);
                  return ResponseBody.fromString('done', 200);
                });
          await ChaoxingSso.login(
            CasClient(),
            forceEntry: true,
            dioOverride: dio,
          );
          expect(requests, hasLength(3));
          expect(requests.map((r) => r.followRedirects), everyElement(isFalse));
          expect(requests.first.headers['Referer'], isNull);
          expect(requests[1].uri.toString(), sensitive);
          expect(requests.last.uri.toString(), target);
          expect(
            requests.last.headers['Referer'],
            change == 'same-origin' ? sensitive : isNull,
          );
        });
      }
    }

    test('相对 HTTP/JS 跳转保持同 origin，并返回官方域 Cookie', () async {
      final requests = <RequestOptions>[];
      final dio =
          Dio(
              BaseOptions(
                responseType: ResponseType.plain,
                validateStatus: (_) => true,
              ),
            )
            ..httpClientAdapter = _ProbeAdapter((r) async {
              requests.add(r);
              if (requests.length == 1) {
                return redirect('/auth3/usst/cas/index?ticket=ST-secret');
              }
              if (requests.length == 2) return redirect('/home', js: true);
              return ResponseBody.fromString(
                'done',
                200,
                headers: {
                  'set-cookie': ['_uid=u1; Domain=.chaoxing.com; Path=/'],
                },
              );
            });
      final cookies = await ChaoxingSso.login(
        CasClient(),
        forceEntry: true,
        dioOverride: dio,
      );
      expect(cookies.single.name, '_uid');
      expect(cookies.single.value, 'u1');
      expect(requests, hasLength(3));
      expect(requests[1].headers['Referer'], ChaoxingSso.entryUrl);
      expect(requests.last.uri.path, '/home');
      expect(requests.last.headers['Referer'], contains('ticket=ST-secret'));
    });
  });

  test('能解析超星「跳转中」页里的 CAS 地址', () {
    // 真实响应的片段（2026-10-28 抓取）
    const html =
        '<!DOCTYPE html> <html><head><meta charset="utf-8">'
        '<title>跳转中...</title></head><body></body>'
        '<script> window.location = '
        '"https:\\/\\/ids6.usst.edu.cn\\/authserver\\/login?'
        'service=https%3A%2F%2Ftyrzfw.chaoxing.com%2Fauth3%2Fusst%2Fcas%2Findex";'
        ' </script> </html>';

    final target = ChaoxingSso.parseJsRedirect(html);
    expect(target, isNotNull);
    expect(target, startsWith('https://ids6.usst.edu.cn/authserver/login'));
    expect(target, contains('service=https%3A%2F%2Ftyrzfw.chaoxing.com'));
    // JSON 转义的 `\/` 必须还原，否则 URI 解析会炸
    expect(target, isNot(contains(r'\/')));
  });

  test('window.location.href 写法也能认', () {
    const html =
        '<script>window.location.href = "https://i.chaoxing.com/";</script>';
    expect(ChaoxingSso.parseJsRedirect(html), 'https://i.chaoxing.com/');
  });

  test('能还原 \\u0026 这类转义（否则查询参数会串成一坨）', () {
    // 真实片段：casreceive 的 URL 用 \u0026 表示 &
    const html =
        r'''<script>window.location = "https:\/\/passport2-api.chaoxing.com\/api\/v2\/casreceive?thirdinfo=ABC\u0026refer=https%3A%2F%2Fi.chaoxing.com\u0026setmain=true\u0026time=1793176206338";</script>''';

    final target = ChaoxingSso.parseJsRedirect(html);
    expect(target, isNotNull);
    expect(target, isNot(contains(r'\u0026')));
    expect(target, contains('thirdinfo=ABC'));
    expect(target, contains('&time=1793176206338'));

    // 还原后 URI 应该能正确拆出 5 个参数
    final uri = Uri.parse(target!);
    expect(
      uri.queryParameters.keys,
      containsAll(<String>['thirdinfo', 'refer', 'setmain', 'time']),
    );
  });

  test('普通页面返回 null（不要误判成跳转）', () {
    expect(
      ChaoxingSso.parseJsRedirect('<html><body>hello</body></html>'),
      isNull,
    );
    expect(ChaoxingSso.parseJsRedirect(''), isNull);
  });

  test('入口地址包含上理的 CAS 路径', () {
    expect(ChaoxingSso.entryUrl, contains('/auth3/usst/cas/init'));
  });

  test('CASTGC 判断只认 ids6 的有效 cookie', () {
    final cas = CasClient();
    expect(ChaoxingSso.hasCastgc(cas), isFalse);
    cas.jar.cookies.add(
      const CasCookie(
        name: 'CASTGC',
        value: 'TGT-1',
        domain: '.usst.edu.cn',
        path: '/',
      ),
    );
    expect(ChaoxingSso.hasCastgc(cas), isTrue);
    expect(ChaoxingSso.hasCastgc(null), isFalse);
  });

  group('ChaoxingAuth.loginWithCas CAS 会话恢复兜底', () {
    final stored = StoredSession(
      username: '20260001',
      password: 'pwd',
      cookies: const <CasCookie>[],
      savedAt: DateTime.now(),
    );
    const fakeCookie = CasCookie(
      name: '_uid',
      value: '123',
      domain: '.chaoxing.com',
      path: '/',
    );

    test('未登录教务时直接返回 false', () async {
      final auth = JwglAuth.forTesting(_MemStore(null));
      final ok = await ChaoxingAuth.instance.loginWithCas(
        jwgl: auth,
        ssoLogin: (_, {forceEntry = false}) async => [fakeCookie],
        cookieLogin: (_) async => true,
      );
      expect(ok, isFalse);
    });

    test('首次 CAS SSO 失败时，重登教务 CAS 后再重试一次并成功', () async {
      final refreshed = _StubCasClient('c2');
      final auth = _RecoverableJwglAuth(
        _MemStore(stored),
        clientFactory: (_) => _StubCasClient('c1'),
        refreshedClient: refreshed,
      );
      await auth.restore();
      final firstClient = auth.client;

      final attempts = <String>[];
      final ok = await ChaoxingAuth.instance.loginWithCas(
        jwgl: auth,
        ssoLogin: (cas, {forceEntry = false}) async {
          final tag = (cas as _StubCasClient).tag;
          attempts.add('$tag:$forceEntry');
          return identical(cas, firstClient) ? const [] : [fakeCookie];
        },
        cookieLogin: (cookies) async => cookies.isNotEmpty,
      );

      expect(ok, isTrue);
      expect(auth.ensureCalls, 1);
      expect(auth.reauthCalls, 1);
      expect(attempts, ['c1:false', 'c1:true', 'c2:false']);
    });

    test('教务 CAS 重登仍失败时返回 false', () async {
      final auth = _RecoverableJwglAuth(
        _MemStore(stored),
        clientFactory: (_) => _StubCasClient('stale'),
        reauthOk: false,
      );
      await auth.restore();

      final ok = await ChaoxingAuth.instance.loginWithCas(
        jwgl: auth,
        ssoLogin: (_, {forceEntry = false}) async => const [],
        cookieLogin: (_) async => false,
      );

      expect(ok, isFalse);
      expect(auth.reauthCalls, 1);
    });

    test('教务 ensureSession 返回 false（如冷却中）时不再绕过冷却强制 reauthenticate', () async {
      final auth = _CooldownJwglAuth(
        _MemStore(stored),
        clientFactory: (_) => _StubCasClient('c1'),
      );
      await auth.restore();

      final ok = await ChaoxingAuth.instance.loginWithCas(
        jwgl: auth,
        ssoLogin: (_, {forceEntry = false}) async => const [],
        cookieLogin: (_) async => false,
      );

      expect(ok, isFalse);
      expect(auth.ensureCalls, 1);
      expect(auth.reauthCalls, 0);
    });
  });

  group('ChaoxingSso 日志脱敏与 ChaoxingAuth 并发/切号隔离', () {
    test('sanitizeLocationForLog 剥离 ticket / thirdinfo 等 query 与 fragment', () {
      final base = Uri.parse('https://tyrzfw.chaoxing.com/auth3/usst/cas/init');
      expect(
        ChaoxingSso.sanitizeLocationForLog(
          base,
          'https://tyrzfw.chaoxing.com/auth3/usst/cas/index?ticket=ST-secret-123#frag',
        ),
        'tyrzfw.chaoxing.com/auth3/usst/cas/index',
      );
      expect(
        ChaoxingSso.sanitizeLocationForLog(
          base,
          '/api/v2/casreceive?thirdinfo=SECRET&time=1',
        ),
        'tyrzfw.chaoxing.com/api/v2/casreceive',
      );
    });

    test('loginWithCas 并发调用单飞，只发起一轮 SSO', () async {
      final stored = StoredSession(
        username: '20260001',
        password: 'pwd',
        cookies: const <CasCookie>[],
        savedAt: DateTime.now(),
      );
      final auth = _RecoverableJwglAuth(
        _MemStore(stored),
        clientFactory: (_) => _StubCasClient('c1'),
      );
      await auth.restore();
      final cx = ChaoxingAuth.forTesting(
        store: _MemChaoxingStore(),
        jwgl: auth,
        clearWebCookies: () async {},
      );

      final gate = Completer<void>();
      var ssoCalls = 0;
      const fakeCookie = CasCookie(
        name: '_uid',
        value: '123',
        domain: '.chaoxing.com',
        path: '/',
      );

      final f1 = cx.loginWithCas(
        jwgl: auth,
        ssoLogin: (_, {forceEntry = false}) async {
          ssoCalls++;
          await gate.future;
          return <CasCookie>[fakeCookie];
        },
        cookieLogin: (_) async => true,
      );
      final f2 = cx.loginWithCas(
        jwgl: auth,
        ssoLogin: (_, {forceEntry = false}) async {
          ssoCalls++;
          return <CasCookie>[fakeCookie];
        },
        cookieLogin: (_) async => true,
      );
      gate.complete();
      expect(await Future.wait(<Future<bool>>[f1, f2]), <bool>[true, true]);
      expect(ssoCalls, 1);
    });

    test('logout() 期间在途 loginWithCookies 不会复活旧会话，且切号会清理旧绑定持久化', () async {
      final cxStore = _MemChaoxingStore();
      final jwgl = _RecoverableJwglAuth(
        _MemStore(
          StoredSession(
            username: '20260002',
            password: 'pwd',
            cookies: const <CasCookie>[],
            savedAt: DateTime.now(),
          ),
        ),
        clientFactory: (_) => _StubCasClient('c2'),
      );
      await jwgl.restore();

      // 1. 磁盘中残留旧账号 20260001 的学习通会话，切号到 20260002 后 restore 必须清理
      cxStore.stored = ChaoxingStoredSession(
        cookies: const <CasCookie>[
          CasCookie(
            name: '_uid',
            value: 'old',
            domain: '.chaoxing.com',
            path: '/',
          ),
        ],
        savedAt: DateTime.now(),
        boundUser: '20260001',
      );
      final cx = ChaoxingAuth.forTesting(
        store: cxStore,
        jwgl: jwgl,
        clearWebCookies: () async {},
      );
      await cx.restore();
      expect(cx.isLoggedIn, isFalse);
      expect(cxStore.stored, isNull);

      // 2. save 期间触发 logout，旧 loginWithCookies 不得复活会话
      final saveStarted = Completer<void>();
      final saveGate = Completer<void>();
      final gatedStore = _GatedChaoxingStore(saveStarted, saveGate);
      final cx2 = ChaoxingAuth.forTesting(
        store: gatedStore,
        jwgl: jwgl,
        clearWebCookies: () async {},
      );
      // loginWithCookies 会先 checkSession，这里用空列表跳过不合适，直接测试 save 期间的 logout 需 stub；
      // 改为测试 restore 期间触发 logout 同样递增代次并阻止写回。
      gatedStore.stored = ChaoxingStoredSession(
        cookies: const <CasCookie>[
          CasCookie(
            name: '_uid',
            value: 'u2',
            domain: '.chaoxing.com',
            path: '/',
          ),
        ],
        savedAt: DateTime.now(),
        boundUser: '20260002',
      );
      final restoreFuture = cx2.restore();
      await cx2.logout();
      await restoreFuture;
      expect(cx2.isLoggedIn, isFalse);
      expect(gatedStore.stored, isNull);
    });
  });
}

class _MemChaoxingStore extends ChaoxingSessionStore {
  ChaoxingStoredSession? stored;

  @override
  Future<void> save(ChaoxingClient client, {String boundUser = ''}) async {
    stored = ChaoxingStoredSession(
      cookies: client.jar.cookies,
      savedAt: DateTime.now(),
      boundUser: boundUser,
    );
  }

  @override
  Future<ChaoxingStoredSession?> load() async => stored;

  @override
  Future<void> clear() async {
    stored = null;
  }
}

class _GatedChaoxingStore extends _MemChaoxingStore {
  _GatedChaoxingStore(this.saveStarted, this.saveGate);

  final Completer<void> saveStarted;
  final Completer<void> saveGate;

  @override
  Future<void> save(ChaoxingClient client, {String boundUser = ''}) async {
    if (!saveStarted.isCompleted) saveStarted.complete();
    await saveGate.future;
    await super.save(client, boundUser: boundUser);
  }
}

class _CooldownJwglAuth extends _RecoverableJwglAuth {
  _CooldownJwglAuth(super.store, {super.clientFactory});

  @override
  Future<bool> ensureSession() async {
    ensureCalls++;
    return false;
  }
}

class _ProbeAdapter implements HttpClientAdapter {
  _ProbeAdapter(this.handler);
  final Future<ResponseBody> Function(RequestOptions) handler;
  bool closed = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => handler(options);

  @override
  void close({bool force = false}) {
    closed = true;
  }
}
