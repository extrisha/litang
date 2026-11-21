import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/auth/cas_client.dart';
import 'package:project_usst/data/auth/jwgl_auth.dart';
import 'package:project_usst/data/auth/session_store.dart';
import 'package:project_usst/data/chaoxing/chaoxing_auth.dart';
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
}

class _CooldownJwglAuth extends _RecoverableJwglAuth {
  _CooldownJwglAuth(super.store, {super.clientFactory});

  @override
  Future<bool> ensureSession() async {
    ensureCalls++;
    return false;
  }
}
