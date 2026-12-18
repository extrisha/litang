import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/auth/cas_client.dart';
import 'package:project_usst/data/auth/jwgl_auth.dart';
import 'package:project_usst/data/auth/session_store.dart';
import 'package:project_usst/services/ext/ext_sso_helper.dart';

class _StubSessionStore extends SessionStore {
  _StubSessionStore({this.stored});

  final StoredSession? stored;

  @override
  Future<StoredSession?> load() async => stored;

  @override
  Future<void> save(
    CasClient client, {
    required String username,
    String? password,
  }) async {}

  @override
  Future<String> loadUsername() async => stored?.username ?? '';

  @override
  Future<void> clear() async {}
}

class _StubJwglAuth extends JwglAuth {
  _StubJwglAuth(super.store, {this.stubUser = '', this.stubPass})
    : super.forTesting();

  final String stubUser;
  final String? stubPass;

  @override
  bool get isLoggedIn => false;

  @override
  String get savedUsername => stubUser;

  @override
  String? get savedPassword => stubPass;

  @override
  String get activeAccount => stubUser;
}

class _Adapter implements HttpClientAdapter {
  _Adapter(this.handler, {this.onCancel});

  final Future<ResponseBody> Function(RequestOptions options) handler;
  final void Function()? onCancel;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    if (onCancel != null) cancelFuture?.then((_) => onCancel!());
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

class _StubCasClient implements CasClient {
  @override
  final CasCookieJar jar = CasCookieJar();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SessionJwglAuth extends _StubJwglAuth {
  _SessionJwglAuth({this.sessionClient})
    : super(_StubSessionStore(), stubUser: '20250001', stubPass: 'secret');

  CasClient? sessionClient;
  int sessionGeneration = 0;
  String sessionAccount = '20250001';

  @override
  CasClient? get client => sessionClient;

  @override
  int get generation => sessionGeneration;

  @override
  String get activeAccount => sessionAccount;

  @override
  Future<StoredSession?> loadLocalSession() async => null;

  @override
  Future<void> restore() async {}
}

ResponseBody _redirect(String location, {String? cookie}) =>
    ResponseBody.fromString(
      '',
      302,
      headers: <String, List<String>>{
        'location': <String>[location],
        if (cookie != null) 'set-cookie': <String>[cookie],
      },
    );

ResponseBody _html(String body) => ResponseBody.fromString(
  body,
  200,
  headers: const <String, List<String>>{
    'content-type': <String>['text/html; charset=utf-8'],
  },
);

Dio _testDio(Future<ResponseBody> Function(RequestOptions options) handler) =>
    Dio(BaseOptions(validateStatus: (s) => s != null && s < 500))
      ..httpClientAdapter = _Adapter(handler);

void main() {
  setUp(ExtSsoHelper.clearCachedCookies);
  tearDown(ExtSsoHelper.clearCachedCookies);

  test('isUsstHost 与 isAllowedNavigationUri 严格校验证书与域名边界', () {
    expect(ExtSsoHelper.isUsstHost('usst.edu.cn'), isTrue);
    expect(ExtSsoHelper.isUsstHost('ids6.usst.edu.cn'), isTrue);
    expect(ExtSsoHelper.isUsstHost('evil-usst.edu.cn'), isFalse);

    final allowed = <String>{'api.example.com'};
    expect(
      ExtSsoHelper.isAllowedNavigationUri(
        Uri.parse('https://ids6.usst.edu.cn/authserver/login'),
        allowed,
      ),
      isTrue,
    );
    expect(
      ExtSsoHelper.isAllowedNavigationUri(
        Uri.parse('http://jwgl.usst.edu.cn/jwglxt'),
        allowed,
      ),
      isTrue,
    );
    expect(
      ExtSsoHelper.isAllowedNavigationUri(
        Uri.parse('https://api.example.com/cb'),
        allowed,
      ),
      isTrue,
    );
    expect(
      ExtSsoHelper.isAllowedNavigationUri(
        Uri.parse('http://api.example.com/cb'),
        allowed,
      ),
      isFalse,
    );
    expect(
      ExtSsoHelper.isAllowedNavigationUri(
        Uri.parse('https://user:pass@api.example.com/cb'),
        allowed,
      ),
      isFalse,
    );
    expect(
      ExtSsoHelper.isAllowedNavigationUri(
        Uri.parse('https://evil.com/cb'),
        allowed,
      ),
      isFalse,
    );
  });

  test('exchangeSso 无任何凭据或 Cookie 时回退 needsWebAuth', () async {
    final auth = _StubJwglAuth(_StubSessionStore());
    final dio = _testDio((_) async => _html(''));

    final res = await ExtSsoHelper.exchangeSso(
      authorizeUri: Uri.parse('https://ids6.usst.edu.cn/authserver/login'),
      callbackPrefix: 'https://api.example.com/cb',
      allowedHosts: const <String>{'api.example.com'},
      dio: dio,
      jwgl: auth,
    );
    expect(res.matched, isFalse);
    expect(res.callbackUrl, isNull);
    expect(res.needsWebAuth, isTrue);
    expect(res.reason, 'no_credentials');
  });

  test('exchangeSso 既有 Cookie 直接换票命中 callbackPrefix', () async {
    final auth = _StubJwglAuth(
      _StubSessionStore(
        stored: StoredSession(
          username: '20250001',
          savedAt: DateTime(2026),
          cookies: <CasCookie>[
            CasCookie(
              name: 'CASTGC',
              value: 'tgt',
              domain: 'ids6.usst.edu.cn',
              path: '/',
            ),
          ],
        ),
      ),
      stubUser: '20250001',
    );
    final dio = _testDio((req) async {
      expect(req.headers['Cookie'], contains('CASTGC=tgt'));
      return _redirect('https://api.example.com/cb?ticket=ST-1');
    });

    final res = await ExtSsoHelper.exchangeSso(
      authorizeUri: Uri.parse(
        'https://ids6.usst.edu.cn/authserver/login?service=https://api.example.com/cb',
      ),
      callbackPrefix: 'https://api.example.com/cb',
      allowedHosts: const <String>{'api.example.com'},
      dio: dio,
      jwgl: auth,
    );
    expect(res.matched, isTrue);
    expect(res.callbackUrl, 'https://api.example.com/cb?ticket=ST-1');
    expect(res.needsWebAuth, isFalse);
  });

  test('exchangeSso 走 CAS 表单提交成功换票', () async {
    final auth = _StubJwglAuth(
      _StubSessionStore(),
      stubUser: '20250001',
      stubPass: 'secret',
    );
    const formHtml =
        '<form><input name="lt" value="LT-1"/>'
        '<input name="execution" value="e1s1"/>'
        '<input name="_eventId" value="submit"/></form>';

    final dio = _testDio((req) async {
      if (req.uri.path.endsWith('/needCaptcha.html')) {
        return ResponseBody.fromString('false', 200);
      }
      if (req.method == 'GET') {
        return _html(formHtml);
      }
      if (req.method == 'POST') {
        return _redirect('https://api.example.com/cb?ticket=ST-2');
      }
      return ResponseBody.fromBytes(utf8.encode('err'), 500);
    });

    final res = await ExtSsoHelper.exchangeSso(
      authorizeUri: Uri.parse('https://ids6.usst.edu.cn/authserver/login'),
      callbackPrefix: 'https://api.example.com/cb',
      allowedHosts: const <String>{'api.example.com'},
      dio: dio,
      jwgl: auth,
    );
    expect(res.matched, isTrue);
    expect(res.callbackUrl, 'https://api.example.com/cb?ticket=ST-2');
    expect(res.needsWebAuth, isFalse);
  });

  test('exchangeSso 遇到验证码或网络异常时安全回退 needsWebAuth', () async {
    final auth = _StubJwglAuth(
      _StubSessionStore(),
      stubUser: '20250001',
      stubPass: 'secret',
    );
    const formHtml =
        '<form><input name="lt" value="LT-1"/>'
        '<input name="execution" value="e1s1"/>'
        '<input name="_eventId" value="submit"/></form>';

    final captchaDio = _testDio((req) async {
      if (req.uri.path.endsWith('/needCaptcha.html')) {
        return ResponseBody.fromString('true', 200);
      }
      return _html(formHtml);
    });

    final captchaRes = await ExtSsoHelper.exchangeSso(
      authorizeUri: Uri.parse('https://ids6.usst.edu.cn/authserver/login'),
      callbackPrefix: 'https://api.example.com/cb',
      allowedHosts: const <String>{'api.example.com'},
      dio: captchaDio,
      jwgl: auth,
    );
    expect(captchaRes.matched, isFalse);
    expect(captchaRes.needsWebAuth, isTrue);
    expect(captchaRes.reason, 'captcha_required');

    final errDio = _testDio((_) async {
      throw DioException.connectionError(
        requestOptions: RequestOptions(path: '/'),
        reason: 'offline',
      );
    });
    final errRes = await ExtSsoHelper.exchangeSso(
      authorizeUri: Uri.parse('https://ids6.usst.edu.cn/authserver/login'),
      callbackPrefix: 'https://api.example.com/cb',
      allowedHosts: const <String>{'api.example.com'},
      dio: errDio,
      jwgl: auth,
    );
    expect(errRes.matched, isFalse);
    expect(errRes.needsWebAuth, isTrue);
  });

  test('matchesCallbackPrefix 正确归一化默认端口并放行 about:blank', () {
    expect(
      ExtSsoHelper.matchesCallbackPrefix(
        Uri.parse('https://api.example.com:443/cb?code=1'),
        'https://api.example.com/cb',
      ),
      isTrue,
    );
    expect(
      ExtSsoHelper.matchesCallbackPrefix(
        Uri.parse('https://evil.com:443/cb?code=1'),
        'https://api.example.com/cb',
      ),
      isFalse,
    );
    expect(
      ExtSsoHelper.isAllowedNavigationUri(
        Uri.parse('about:blank'),
        const <String>{'api.example.com'},
      ),
      isTrue,
    );
  });

  test('exchangeSso 优先将表单 POST 到刷新后的 <form action> 地址', () async {
    final auth = _StubJwglAuth(
      _StubSessionStore(),
      stubUser: '20250001',
      stubPass: 'secret',
    );
    const formHtml =
        '<form action="/authserver/login;jsessionid=NEW123?service=https://api.example.com/cb" method="post">'
        '<input name="lt" value="LT-1"/>'
        '<input name="execution" value="e1s1"/>'
        '<input name="_eventId" value="submit"/></form>';

    Uri? postedUri;
    final dio = _testDio((req) async {
      if (req.uri.path.endsWith('/needCaptcha.html')) {
        return ResponseBody.fromString('false', 200);
      }
      if (req.method == 'GET') {
        return _html(formHtml);
      }
      if (req.method == 'POST') {
        postedUri = req.uri;
        return _redirect('https://api.example.com:443/cb?ticket=ST-ACTION');
      }
      return ResponseBody.fromBytes(utf8.encode('err'), 500);
    });

    final res = await ExtSsoHelper.exchangeSso(
      authorizeUri: Uri.parse('https://ids6.usst.edu.cn/authserver/login'),
      callbackPrefix: 'https://api.example.com/cb',
      allowedHosts: const <String>{'api.example.com'},
      dio: dio,
      jwgl: auth,
    );
    expect(res.matched, isTrue);
    expect(postedUri?.path, contains(';jsessionid=NEW123'));
    expect(res.needsWebAuth, isFalse);
    expect(res.reason, isNull);
  });

  test('exchangeSso 不把旧 JSESSIONID 带入首跳且合并磁盘 CASTGC', () async {
    final auth = _StubJwglAuth(
      _StubSessionStore(
        stored: StoredSession(
          username: '20250001',
          savedAt: DateTime(2026),
          cookies: <CasCookie>[
            const CasCookie(
              name: 'JSESSIONID',
              value: 'OLD_STALE_SID',
              domain: 'ids6.usst.edu.cn',
              path: '/',
            ),
            const CasCookie(
              name: 'CASTGC',
              value: 'TGT-VALID',
              domain: 'ids6.usst.edu.cn',
              path: '/',
            ),
          ],
        ),
      ),
      stubUser: '20250001',
    );
    final dio = _testDio((req) async {
      final cookie = req.headers['Cookie']?.toString() ?? '';
      expect(cookie, contains('CASTGC=TGT-VALID'));
      expect(cookie, isNot(contains('OLD_STALE_SID')));
      return _redirect('https://api.example.com/cb?ticket=ST-CLEAN');
    });

    final res = await ExtSsoHelper.exchangeSso(
      authorizeUri: Uri.parse(
        'https://ids6.usst.edu.cn/authserver/oauth2.0/authorize',
      ),
      callbackPrefix: 'https://api.example.com/cb',
      allowedHosts: const <String>{'api.example.com'},
      dio: dio,
      jwgl: auth,
    );
    expect(res.matched, isTrue);
    expect(res.callbackUrl, 'https://api.example.com/cb?ticket=ST-CLEAN');
    expect(res.reason, isNull);
  });

  test('exchangeSso 并发调用串行执行且第二个复用进程内缓存的 CASTGC', () async {
    final auth = _StubJwglAuth(
      _StubSessionStore(),
      stubUser: '20250001',
      stubPass: 'secret',
    );
    const formHtml =
        '<form id="casLoginForm" action="/authserver/login?service=https://api.example.com/cb" method="post">'
        '<input name="lt" value="LT-1"/>'
        '<input name="execution" value="e1s1"/>'
        '<input name="_eventId" value="submit"/></form>';

    var activeCalls = 0;
    var maxConcurrent = 0;
    var postCount = 0;

    final dio = _testDio((req) async {
      activeCalls++;
      if (activeCalls > maxConcurrent) maxConcurrent = activeCalls;
      try {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        if (req.uri.path.endsWith('/needCaptcha.html')) {
          return ResponseBody.fromString('false', 200);
        }
        final cookie = req.headers['Cookie']?.toString() ?? '';
        if (req.method == 'GET' && cookie.contains('CASTGC=TGT-CACHED')) {
          return _redirect('https://api.example.com/cb?ticket=ST-FROM-CACHE');
        }
        if (req.method == 'GET') {
          return _html(formHtml);
        }
        if (req.method == 'POST') {
          postCount++;
          return _redirect(
            'https://api.example.com/cb?ticket=ST-FIRST',
            cookie: 'CASTGC=TGT-CACHED; Path=/authserver/; HttpOnly',
          );
        }
        return ResponseBody.fromBytes(utf8.encode('err'), 500);
      } finally {
        activeCalls--;
      }
    });

    final results = await Future.wait(<Future<ExtSsoExchangeResult>>[
      ExtSsoHelper.exchangeSso(
        authorizeUri: Uri.parse('https://ids6.usst.edu.cn/authserver/login'),
        callbackPrefix: 'https://api.example.com/cb',
        allowedHosts: const <String>{'api.example.com'},
        dio: dio,
        jwgl: auth,
      ),
      ExtSsoHelper.exchangeSso(
        authorizeUri: Uri.parse('https://ids6.usst.edu.cn/authserver/login'),
        callbackPrefix: 'https://api.example.com/cb',
        allowedHosts: const <String>{'api.example.com'},
        dio: dio,
        jwgl: auth,
      ),
    ]);

    expect(maxConcurrent, 1);
    expect(postCount, 1);
    expect(results[0].matched, isTrue);
    expect(
      results[0].callbackUrl,
      'https://api.example.com/cb?ticket=ST-FIRST',
    );
    expect(results[1].matched, isTrue);
    expect(
      results[1].callbackUrl,
      'https://api.example.com/cb?ticket=ST-FROM-CACHE',
    );
  });

  test('exchangeSso 旧 Cookie 异常失败时清 Cookie 重试一次成功', () async {
    final auth = _StubJwglAuth(
      _StubSessionStore(
        stored: StoredSession(
          username: '20250001',
          password: 'secret',
          savedAt: DateTime(2026),
          cookies: const <CasCookie>[
            CasCookie(
              name: 'CASTGC',
              value: 'STALE_BROKEN',
              domain: 'ids6.usst.edu.cn',
              path: '/authserver/',
            ),
          ],
        ),
      ),
      stubUser: '20250001',
      stubPass: 'secret',
    );
    const formHtml =
        '<form id="casLoginForm" action="/authserver/login" method="post">'
        '<input name="lt" value="LT-1"/>'
        '<input name="execution" value="e1s1"/>'
        '<input name="_eventId" value="submit"/></form>';

    var attempt = 0;
    final dio = _testDio((req) async {
      if (req.uri.path.endsWith('/needCaptcha.html')) {
        return ResponseBody.fromString('false', 200);
      }
      if (req.method == 'GET') {
        attempt++;
        if (attempt == 1) {
          // 第一次带了旧 Cookie，返回非预期 200 非表单页面触发重试
          return _html('<html><body>stale session</body></html>');
        }
        expect(req.headers['Cookie'], isNull);
        return _html(formHtml);
      }
      if (req.method == 'POST') {
        return _redirect('https://api.example.com/cb?ticket=ST-RETRY-OK');
      }
      return ResponseBody.fromBytes(utf8.encode('err'), 500);
    });

    final res = await ExtSsoHelper.exchangeSso(
      authorizeUri: Uri.parse('https://ids6.usst.edu.cn/authserver/login'),
      callbackPrefix: 'https://api.example.com/cb',
      allowedHosts: const <String>{'api.example.com'},
      dio: dio,
      jwgl: auth,
    );
    expect(res.matched, isTrue);
    expect(res.callbackUrl, 'https://api.example.com/cb?ticket=ST-RETRY-OK');
  });

  test('exchangeSso 命中 http://*.usst.edu.cn 回调时自动升级为 https:// 返回', () async {
    final auth = _StubJwglAuth(
      _StubSessionStore(
        stored: StoredSession(
          username: '20250001',
          savedAt: DateTime(2026),
          cookies: const <CasCookie>[
            CasCookie(
              name: 'CASTGC',
              value: 'TGT-VALID',
              domain: 'ids6.usst.edu.cn',
              path: '/',
            ),
          ],
        ),
      ),
      stubUser: '20250001',
    );
    final dio = _testDio((_) async {
      return _redirect('http://app.usst.edu.cn:80/sso/callback?ticket=ST-1');
    });

    final res = await ExtSsoHelper.exchangeSso(
      authorizeUri: Uri.parse('https://ids6.usst.edu.cn/authserver/login'),
      callbackPrefix: 'https://app.usst.edu.cn/sso/callback',
      allowedHosts: const <String>{'app.usst.edu.cn'},
      dio: dio,
      jwgl: auth,
    );
    expect(res.matched, isTrue);
    expect(res.callbackUrl, 'https://app.usst.edu.cn/sso/callback?ticket=ST-1');
  });

  test('exchangeSso 优先匹配 id="casLoginForm" 表单并支持 HTML 跳转回调', () async {
    final auth = _StubJwglAuth(
      _StubSessionStore(),
      stubUser: '20250001',
      stubPass: 'secret',
    );
    const formHtml =
        '<form action="/search" method="get"></form>'
        '<form class="login" action="/authserver/login?service=oauth" id="casLoginForm" method="post">'
        '<input name="lt" value="LT-1"/>'
        '<input name="execution" value="e1s1"/>'
        '<input name="_eventId" value="submit"/></form>';

    Uri? postedUri;
    final dio = _testDio((req) async {
      if (req.uri.path.endsWith('/needCaptcha.html')) {
        return ResponseBody.fromString('false', 200);
      }
      if (req.method == 'GET' && req.uri.path.contains('callbackAuthorize')) {
        return _html(
          '<html><head><meta http-equiv="refresh" content="0;url=https://api.example.com/cb?code=META123"></head></html>',
        );
      }
      if (req.method == 'GET') {
        return _html(formHtml);
      }
      if (req.method == 'POST') {
        postedUri = req.uri;
        return _redirect(
          'http://ids6.usst.edu.cn:80/authserver/oauth2.0/callbackAuthorize?ticket=ST-META',
        );
      }
      return ResponseBody.fromBytes(utf8.encode('err'), 500);
    });

    final res = await ExtSsoHelper.exchangeSso(
      authorizeUri: Uri.parse('https://ids6.usst.edu.cn/authserver/login'),
      callbackPrefix: 'https://api.example.com/cb',
      allowedHosts: const <String>{'api.example.com'},
      dio: dio,
      jwgl: auth,
    );
    expect(res.matched, isTrue);
    expect(postedUri?.queryParameters['service'], 'oauth');
    expect(res.callbackUrl, 'https://api.example.com/cb?code=META123');
  });

  test('exchangeSso 表单 action 未带 jsessionid 时保留登录页路径中的 jsessionid', () async {
    final auth = _StubJwglAuth(
      _StubSessionStore(),
      stubUser: '20250001',
      stubPass: 'secret',
    );
    const formHtml =
        '<form id="casLoginForm" action="/authserver/login?service=oauth" method="post">'
        '<input name="lt" value="LT-1"/>'
        '<input name="execution" value="e1s1"/>'
        '<input name="_eventId" value="submit"/></form>';

    Uri? postedUri;
    final dio = _testDio((req) async {
      if (req.uri.path.endsWith('/needCaptcha.html')) {
        return ResponseBody.fromString('false', 200);
      }
      if (req.method == 'GET' && req.uri.path.contains('oauth2.0/authorize')) {
        return _redirect(
          'https://ids6.usst.edu.cn/authserver/login;jsessionid=KEEP1?service=oauth',
        );
      }
      if (req.method == 'GET') {
        return _html(formHtml);
      }
      if (req.method == 'POST') {
        postedUri = req.uri;
        return _redirect('https://api.example.com/cb?code=REDIR123');
      }
      return ResponseBody.fromBytes(utf8.encode('err'), 500);
    });

    final res = await ExtSsoHelper.exchangeSso(
      authorizeUri: Uri.parse(
        'https://ids6.usst.edu.cn/authserver/oauth2.0/authorize',
      ),
      callbackPrefix: 'https://api.example.com/cb',
      allowedHosts: const <String>{'api.example.com'},
      dio: dio,
      jwgl: auth,
    );
    expect(res.matched, isTrue);
    expect(postedUri?.path, '/authserver/login;jsessionid=KEEP1');
    expect(postedUri?.queryParameters['service'], 'oauth');
    expect(res.callbackUrl, 'https://api.example.com/cb?code=REDIR123');
  });

  test('exchangeSso 支持复用已有 CASTGC 自动提交 OAuth2 授权确认表单', () async {
    final auth = _StubJwglAuth(
      _StubSessionStore(
        stored: StoredSession(
          cookies: const <CasCookie>[
            CasCookie(
              name: 'CASTGC',
              value: 'TGT-VALID',
              domain: 'ids6.usst.edu.cn',
              path: '/authserver/',
            ),
          ],
          username: '20250001',
          savedAt: DateTime(2026, 12, 6),
        ),
      ),
      stubUser: '20250001',
    );

    const consentHtml = '''
<html><body>
  <form method="post" action="http://ids6.usst.edu.cn/authserver/oauth2.0/returnCode">
    <input type="checkbox" name="scope" value="disabled_scope" checked disabled="disabled"/>
    <input type="checkbox" name="scope" value="user_info" checked="checked"/>
    <input type="checkbox" name="scope" value="extra_unused"/>
    <input type="hidden" name="scope" value="base_profile"/>
  </form>
</body></html>''';

    Uri? consentPostUri;
    String? consentPostCookie;
    String? consentPostReferer;
    String? consentPostBody;

    final dio = _testDio((req) async {
      if (req.method == 'GET' && req.uri.path.endsWith('/oauth2.0/authorize')) {
        return _redirect(
          'https://ids6.usst.edu.cn/authserver/login;jsessionid=JS1?service=http%3A%2F%2Fids6.usst.edu.cn%2Fauthserver%2Foauth2.0%2FcallbackAuthorize',
          cookie: 'JSESSIONID=JS1; Path=/; HttpOnly',
        );
      }
      if (req.method == 'GET' && req.uri.path.startsWith('/authserver/login')) {
        return _redirect(
          'http://ids6.usst.edu.cn:80/authserver/oauth2.0/callbackAuthorize?ticket=ST-1',
        );
      }
      if (req.method == 'GET' &&
          req.uri.path.endsWith('/oauth2.0/callbackAuthorize')) {
        return _html(consentHtml);
      }
      if (req.method == 'POST' &&
          req.uri.path.endsWith('/oauth2.0/returnCode')) {
        consentPostUri = req.uri;
        consentPostCookie = req.headers['cookie']?.toString();
        consentPostReferer = req.headers['referer']?.toString();
        consentPostBody = req.data?.toString();
        return _redirect('https://api.example.com/cb?code=OC-123&state=xyz');
      }
      return ResponseBody.fromBytes(utf8.encode('err'), 500);
    });

    final res = await ExtSsoHelper.exchangeSso(
      authorizeUri: Uri.parse(
        'https://ids6.usst.edu.cn/authserver/oauth2.0/authorize',
      ),
      callbackPrefix: 'https://api.example.com/cb',
      allowedHosts: const <String>{'api.example.com'},
      dio: dio,
      jwgl: auth,
    );

    expect(res.matched, isTrue);
    expect(res.callbackUrl, 'https://api.example.com/cb?code=OC-123&state=xyz');
    expect(
      consentPostUri?.toString(),
      'https://ids6.usst.edu.cn/authserver/oauth2.0/returnCode',
    );
    expect(consentPostCookie, contains('JSESSIONID=JS1'));
    expect(consentPostCookie, contains('CASTGC=TGT-VALID'));
    expect(
      consentPostReferer,
      'https://ids6.usst.edu.cn/authserver/oauth2.0/callbackAuthorize?ticket=ST-1',
    );
    expect(consentPostBody, 'scope=user_info&scope=base_profile');
  });

  test('exchangeSso 密码登录后在 secondHop 中也能自动提交 OAuth2 授权确认表单', () async {
    final auth = _StubJwglAuth(
      _StubSessionStore(),
      stubUser: '20250001',
      stubPass: 'secret',
    );

    const loginHtml =
        '<form id="casLoginForm" action="/authserver/login?service=oauth" method="post">'
        '<input name="lt" value="LT-1"/>'
        '<input name="execution" value="e1s1"/>'
        '<input name="_eventId" value="submit"/></form>';
    const consentHtml =
        '<form method="post" action="http://ids6.usst.edu.cn/authserver/oauth2.0/returnCode">'
        '<input type="checkbox" name="scope" value="basic" checked/>'
        '<input type="hidden" name="scope" value="openid"/></form>';

    var consentPosted = false;
    final dio = _testDio((req) async {
      if (req.uri.path.endsWith('/needCaptcha.html')) {
        return ResponseBody.fromString('false', 200);
      }
      if (req.method == 'GET' && req.uri.path.endsWith('/oauth2.0/authorize')) {
        return _redirect(
          'https://ids6.usst.edu.cn/authserver/login?service=oauth',
          cookie: 'JSESSIONID=JS2; Path=/; HttpOnly',
        );
      }
      if (req.method == 'GET' && req.uri.path.endsWith('/authserver/login')) {
        return _html(loginHtml);
      }
      if (req.method == 'POST' && req.uri.path.endsWith('/authserver/login')) {
        return _redirect(
          'http://ids6.usst.edu.cn:80/authserver/oauth2.0/callbackAuthorize?ticket=ST-2',
        );
      }
      if (req.method == 'GET' &&
          req.uri.path.endsWith('/oauth2.0/callbackAuthorize')) {
        return _html(consentHtml);
      }
      if (req.method == 'POST' &&
          req.uri.path.endsWith('/oauth2.0/returnCode')) {
        consentPosted = true;
        return _redirect('https://api.example.com/cb?code=SECOND123');
      }
      return ResponseBody.fromBytes(utf8.encode('err'), 500);
    });

    final res = await ExtSsoHelper.exchangeSso(
      authorizeUri: Uri.parse(
        'https://ids6.usst.edu.cn/authserver/oauth2.0/authorize',
      ),
      callbackPrefix: 'https://api.example.com/cb',
      allowedHosts: const <String>{'api.example.com'},
      dio: dio,
      jwgl: auth,
    );

    expect(res.matched, isTrue);
    expect(consentPosted, isTrue);
    expect(res.callbackUrl, 'https://api.example.com/cb?code=SECOND123');
  });

  test('exchangeSso 拒绝外域/非 OAuth 动作、含密码框表单及重复确认循环', () async {
    final auth = _StubJwglAuth(
      _StubSessionStore(
        stored: StoredSession(
          cookies: const <CasCookie>[
            CasCookie(
              name: 'CASTGC',
              value: 'TGT-VALID',
              domain: 'ids6.usst.edu.cn',
              path: '/authserver/',
            ),
          ],
          username: '20250001',
          savedAt: DateTime(2026, 12, 6),
        ),
      ),
      stubUser: '20250001',
    );

    // 1. 外域 action 或 /authserver/logout 不得自动提交
    var dangerousPostCount = 0;
    final dioDangerous = _testDio((req) async {
      if (req.method == 'GET') {
        return _html(
          '<form method="post" action="https://evil.example.com/steal">'
          '<input type="hidden" name="scope" value="all"/></form>'
          '<form method="post" action="/authserver/logout">'
          '<input type="hidden" name="scope" value="all"/></form>',
        );
      }
      dangerousPostCount++;
      return _redirect('https://api.example.com/cb?code=SHOULD_NOT_HAPPEN');
    });

    final resDangerous = await ExtSsoHelper.exchangeSso(
      authorizeUri: Uri.parse(
        'https://ids6.usst.edu.cn/authserver/oauth2.0/callbackAuthorize',
      ),
      callbackPrefix: 'https://api.example.com/cb',
      allowedHosts: const <String>{'api.example.com'},
      dio: dioDangerous,
      jwgl: auth,
    );
    expect(resDangerous.matched, isFalse);
    expect(resDangerous.needsWebAuth, isTrue);
    expect(dangerousPostCount, 0);

    // 2. 含密码框的表单不得作为 OAuth 确认表单自动提交
    var passwordPostCount = 0;
    final dioPassword = _testDio((req) async {
      if (req.method == 'GET') {
        return _html(
          '<form method="post" action="/authserver/oauth2.0/returnCode">'
          '<input type="password" name="pwd" value=""/></form>',
        );
      }
      passwordPostCount++;
      return _redirect('https://api.example.com/cb?code=SHOULD_NOT_HAPPEN');
    });

    final resPassword = await ExtSsoHelper.exchangeSso(
      authorizeUri: Uri.parse(
        'https://ids6.usst.edu.cn/authserver/oauth2.0/callbackAuthorize',
      ),
      callbackPrefix: 'https://api.example.com/cb',
      allowedHosts: const <String>{'api.example.com'},
      dio: dioPassword,
      jwgl: auth,
    );
    expect(resPassword.matched, isFalse);
    expect(resPassword.needsWebAuth, isTrue);
    expect(passwordPostCount, 0);

    // 3. returnCode 若再次跳转回确认页，最多只提交一次，防止死循环
    var loopPostCount = 0;
    final dioLoop = _testDio((req) async {
      if (req.method == 'GET') {
        return _html(
          '<form method="post" action="/authserver/oauth2.0/returnCode">'
          '<input type="hidden" name="scope" value="basic"/></form>',
        );
      }
      if (req.method == 'POST' &&
          req.uri.path.endsWith('/oauth2.0/returnCode')) {
        loopPostCount++;
        return _redirect(
          'https://ids6.usst.edu.cn/authserver/oauth2.0/callbackAuthorize',
        );
      }
      return ResponseBody.fromBytes(utf8.encode('err'), 500);
    });

    final resLoop = await ExtSsoHelper.exchangeSso(
      authorizeUri: Uri.parse(
        'https://ids6.usst.edu.cn/authserver/oauth2.0/callbackAuthorize',
      ),
      callbackPrefix: 'https://api.example.com/cb',
      allowedHosts: const <String>{'api.example.com'},
      dio: dioLoop,
      jwgl: auth,
    );
    expect(resLoop.matched, isFalse);
    expect(resLoop.needsWebAuth, isTrue);
    expect(loopPostCount, 1);
  });

  test('exchangeSso 不缓存或跨次携带 Keycloak 临时流程 Cookie', () async {
    final auth = _StubJwglAuth(
      _StubSessionStore(
        stored: StoredSession(
          username: '20230001',
          password: 'secret',
          savedAt: DateTime(2026),
          cookies: const <CasCookie>[
            CasCookie(
              name: 'CASTGC',
              value: 'TGT-LONG',
              domain: 'ids6.usst.edu.cn',
              path: '/authserver/',
            ),
            CasCookie(
              name: 'AUTH_SESSION_ID',
              value: 'STALE-KC',
              domain: '1906.usst.edu.cn',
              path: '/auth/realms/usst/',
            ),
          ],
        ),
      ),
      stubUser: '20230001',
      stubPass: 'secret',
    );

    final seenCookies = <String>[];
    var round = 0;
    final dio = _testDio((req) async {
      seenCookies.add(req.headers['Cookie']?.toString() ?? '');
      if (req.uri.host == '1906.usst.edu.cn') {
        round++;
        return ResponseBody.fromString(
          '',
          302,
          headers: <String, List<String>>{
            'location': <String>[
              round == 1
                  ? 'https://api.example.com/cb?code=C1'
                  : 'https://api.example.com/cb?code=C2',
            ],
            'set-cookie': <String>[
              'AUTH_SESSION_ID=NEW-KC-1; Path=/auth/realms/usst/; HttpOnly',
              'AUTH_SESSION_ID_LEGACY=NEW-KC-2; Path=/auth/realms/usst/; HttpOnly',
              'KC_RESTART=RESTART-1; Path=/auth/realms/usst/; HttpOnly',
              'KEYCLOAK_IDENTITY=LONG-KC; Path=/auth/realms/usst/; HttpOnly',
            ],
          },
        );
      }
      return ResponseBody.fromBytes(utf8.encode('err'), 500);
    });

    final first = await ExtSsoHelper.exchangeSso(
      authorizeUri: Uri.parse(
        'https://1906.usst.edu.cn:8600/auth/realms/usst/protocol/openid-connect/auth',
      ),
      callbackPrefix: 'https://api.example.com/cb',
      allowedHosts: const <String>{'1906.usst.edu.cn', 'api.example.com'},
      dio: dio,
      jwgl: auth,
    );
    expect(first.matched, isTrue);
    expect(seenCookies[0], isNot(contains('AUTH_SESSION_ID')));

    final second = await ExtSsoHelper.exchangeSso(
      authorizeUri: Uri.parse(
        'https://1906.usst.edu.cn:8600/auth/realms/usst/protocol/openid-connect/auth',
      ),
      callbackPrefix: 'https://api.example.com/cb',
      allowedHosts: const <String>{'1906.usst.edu.cn', 'api.example.com'},
      dio: dio,
      jwgl: auth,
    );
    expect(second.matched, isTrue);
    expect(seenCookies[1], contains('KEYCLOAK_IDENTITY=LONG-KC'));
    expect(seenCookies[1], isNot(contains('AUTH_SESSION_ID=')));
    expect(seenCookies[1], isNot(contains('AUTH_SESSION_ID_LEGACY=')));
    expect(seenCookies[1], isNot(contains('KC_RESTART=')));
  });

  test('matchesCallbackPrefix 拒绝相邻域名、路径、端口及 userInfo 欺骗', () {
    const prefix = 'https://host.usst.edu.cn/callback';
    for (final raw in <String>[
      'https://host.usst.edu.cn.evil.com/callback',
      'https://host.usst.edu.cn/callback-evil',
      'https://host.usst.edu.cn:8443/callback',
      'https://user:pass@host.usst.edu.cn/callback',
      'https://host.usst.edu.cn@evil.com/callback',
      'http://host.usst.edu.cn/callback',
    ]) {
      expect(
        ExtSsoHelper.matchesCallbackPrefix(Uri.parse(raw), prefix),
        isFalse,
        reason: raw,
      );
    }
    for (final invalid in <String>[
      '',
      '/callback',
      'https://[invalid',
      'https:///callback',
      'https://user:pass@host.usst.edu.cn/callback',
    ]) {
      expect(
        ExtSsoHelper.matchesCallbackPrefix(Uri.parse(prefix), invalid),
        isFalse,
        reason: invalid,
      );
    }
    for (final raw in <String>[
      '$prefix?code=1',
      '$prefix/child?code=1',
      'https://host.usst.edu.cn:443/callback',
    ]) {
      expect(
        ExtSsoHelper.matchesCallbackPrefix(Uri.parse(raw), prefix),
        isTrue,
        reason: raw,
      );
    }
    expect(
      ExtSsoHelper.matchesCallbackPrefix(
        Uri.parse('http://host.usst.edu.cn:80/callback'),
        'http://host.usst.edu.cn/callback',
      ),
      isTrue,
    );
    expect(
      ExtSsoHelper.matchesCallbackPrefix(
        Uri.parse(prefix),
        'https://host.usst.edu.cn:443/callback',
      ),
      isTrue,
    );
  });

  test('matchesCallbackPrefix 校验目录边界与 query 参数并保留 about:blank', () {
    for (final prefix in <String>[
      'https://api.example.com',
      'https://api.example.com/',
      'https://api.example.com/callback/',
    ]) {
      expect(
        ExtSsoHelper.matchesCallbackPrefix(
          Uri.parse('https://api.example.com/callback/child?code=1'),
          prefix,
        ),
        isTrue,
      );
    }
    expect(
      ExtSsoHelper.matchesCallbackPrefix(
        Uri.parse('https://api.example.com/callback-evil/child'),
        'https://api.example.com/callback/',
      ),
      isFalse,
    );
    const prefix = 'https://api.example.com/callback?state=expected&scope=a';
    expect(
      ExtSsoHelper.matchesCallbackPrefix(
        Uri.parse(
          'https://api.example.com/callback?code=1&scope=a&state=expected',
        ),
        prefix,
      ),
      isTrue,
    );
    for (final query in <String>[
      'state=expected-evil&scope=a',
      'state=expected',
      'scope=a&other=expected',
    ]) {
      expect(
        ExtSsoHelper.matchesCallbackPrefix(
          Uri.parse('https://api.example.com/callback?$query'),
          prefix,
        ),
        isFalse,
      );
    }
    expect(
      ExtSsoHelper.matchesCallbackPrefix(
        Uri.parse('about:blank'),
        'about:blank',
      ),
      isTrue,
    );
    expect(
      ExtSsoHelper.matchesCallbackPrefix(
        Uri.parse('about:blank-evil'),
        'about:blank',
      ),
      isFalse,
    );
  });

  Future<ExtSsoExchangeResult> exchangeWith(
    Dio dio,
    JwglAuth auth, {
    Duration timeout = const Duration(seconds: 5),
  }) => ExtSsoHelper.exchangeSso(
    authorizeUri: Uri.parse('https://ids6.usst.edu.cn/authserver/login'),
    callbackPrefix: 'https://api.example.com/cb',
    allowedHosts: const <String>{'api.example.com'},
    dio: dio,
    jwgl: auth,
    timeout: timeout,
  );

  for (final change in <String>['clear_cache', 'generation', 'account']) {
    test('exchangeSso 在途 $change 后拒绝旧回调且不回填 Cookie', () async {
      final client = _StubCasClient();
      final auth = _SessionJwglAuth(sessionClient: client);
      final started = Completer<void>();
      final response = Completer<ResponseBody>();
      final pending = exchangeWith(
        _testDio((_) {
          started.complete();
          return response.future;
        }),
        auth,
      );
      await started.future;
      switch (change) {
        case 'clear_cache':
          ExtSsoHelper.clearCachedCookies();
        case 'generation':
          auth.sessionGeneration++;
        case 'account':
          auth.sessionAccount = '20250002';
      }
      response.complete(
        _redirect(
          'https://api.example.com/cb?code=STALE',
          cookie: 'CASTGC=TGT-STALE; Path=/authserver/; HttpOnly',
        ),
      );
      final result = await pending;
      expect(result.matched, isFalse);
      expect(result.callbackUrl, isNull);
      expect(result.needsWebAuth, isFalse);
      expect(result.reason, 'session_changed');
      expect(client.jar.cookies, isEmpty);

      // 用同一原账号的新交换探测进程内缓存，避免仅靠不同账号隔离掩盖污染。
      String? probeCookie;
      final probe = await exchangeWith(
        _testDio((req) async {
          probeCookie = req.headers['Cookie']?.toString();
          return _redirect('https://api.example.com/cb?code=PROBE');
        }),
        _SessionJwglAuth(),
      );
      expect(probe.matched, isTrue);
      expect(probeCookie ?? '', isNot(contains('TGT-STALE')));
    });
  }

  test('exchangeSso 同账号替换客户端后不回写旧客户端或新客户端 jar', () async {
    final oldClient = _StubCasClient();
    final newClient = _StubCasClient();
    final auth = _SessionJwglAuth(sessionClient: oldClient);
    final started = Completer<void>();
    final response = Completer<ResponseBody>();
    final pending = exchangeWith(
      _testDio((_) {
        started.complete();
        return response.future;
      }),
      auth,
    );
    await started.future;
    auth.sessionClient = newClient;
    response.complete(
      _redirect(
        'https://api.example.com/cb?code=OLD-CLIENT',
        cookie: 'CASTGC=TGT-OLD-CLIENT; Path=/authserver/; HttpOnly',
      ),
    );
    final result = await pending;
    expect(result.matched, isFalse);
    expect(result.callbackUrl, isNull);
    expect(result.needsWebAuth, isFalse);
    expect(result.reason, 'session_changed');
    expect(oldClient.jar.cookies, isEmpty);
    expect(newClient.jar.cookies, isEmpty);
  });

  test('exchangeSso 当前会话成功时仍同步主客户端及近期 Cookie 缓存', () async {
    final client = _StubCasClient();
    final auth = _SessionJwglAuth(sessionClient: client);
    final first = await exchangeWith(
      _testDio(
        (_) async => _redirect(
          'https://api.example.com/cb?code=CURRENT',
          cookie: 'CASTGC=TGT-CURRENT; Path=/authserver/; HttpOnly',
        ),
      ),
      auth,
    );
    expect(first.matched, isTrue);
    expect(client.jar.cookies.single.value, 'TGT-CURRENT');
    final second = await exchangeWith(
      _testDio((req) async {
        expect(req.headers['Cookie'], contains('CASTGC=TGT-CURRENT'));
        return _redirect('https://api.example.com/cb?code=CACHED');
      }),
      _SessionJwglAuth(),
    );
    expect(second.matched, isTrue);
  });

  test('exchangeSso 慢请求超时取消并释放队列，排队过期任务不请求网络', () async {
    final auth = _SessionJwglAuth();
    final started = Completer<void>();
    final cancelled = Completer<void>();
    final stalled = Completer<ResponseBody>();
    final slowDio = Dio()
      ..httpClientAdapter = _Adapter((_) {
        started.complete();
        return stalled.future;
      }, onCancel: cancelled.complete);
    final slow = exchangeWith(
      slowDio,
      auth,
      timeout: const Duration(milliseconds: 200),
    );
    await started.future;
    var expiredRequests = 0;
    final expired = exchangeWith(
      _testDio((_) async {
        expiredRequests++;
        return _redirect('https://api.example.com/cb?code=EXPIRED');
      }),
      auth,
      timeout: const Duration(milliseconds: 1),
    );
    var nextRequests = 0;
    final next = exchangeWith(
      _testDio((_) async {
        expect(cancelled.isCompleted, isTrue);
        nextRequests++;
        return _redirect('https://api.example.com/cb?code=NEXT');
      }),
      auth,
    );
    final results = await Future.wait([slow, expired, next])
        .timeout(const Duration(seconds: 2));
    await cancelled.future.timeout(const Duration(seconds: 1));
    for (final result in results.take(2)) {
      expect(result.matched, isFalse);
      expect(result.callbackUrl, isNull);
      expect(result.needsWebAuth, isTrue);
      expect(result.reason, 'timeout');
    }
    expect(expiredRequests, 0);
    expect(nextRequests, 1);
    expect(results.last.matched, isTrue);

    // 超时后迟到的响应不得回填 Cookie，也不能阻塞后续交换。
    stalled.complete(
      _redirect(
        'https://api.example.com/cb?code=LATE',
        cookie: 'CASTGC=TGT-LATE; Path=/authserver/; HttpOnly',
      ),
    );
    await Future<void>.delayed(Duration.zero);
    expect(
      (await exchangeWith(
        _testDio((req) async {
          expect(
            req.headers['Cookie']?.toString() ?? '',
            isNot(contains('TGT-LATE')),
          );
          return _redirect('https://api.example.com/cb?code=AFTER');
        }),
        auth,
      )).matched,
      isTrue,
    );
  });

  test('exchangeSso 排队预算独立到期，慢任务完成前返回且出队不请求', () async {
    final auth = _SessionJwglAuth();
    final started = Completer<void>();
    final response = Completer<ResponseBody>();
    var slowFinished = false;
    final slow = exchangeWith(
      _testDio((_) {
        started.complete();
        return response.future;
      }),
      auth,
      timeout: const Duration(seconds: 10),
    ).whenComplete(() => slowFinished = true);
    await started.future;
    var queuedRequests = 0;
    final watch = Stopwatch()..start();
    try {
      final expired = await exchangeWith(
        _testDio((_) async {
          queuedRequests++;
          return _redirect('https://api.example.com/cb?code=EXPIRED');
        }),
        auth,
        timeout: const Duration(milliseconds: 100),
      ).timeout(const Duration(seconds: 2));
      expect(expired.matched, isFalse);
      expect(expired.callbackUrl, isNull);
      expect(expired.reason, 'timeout');
      expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
      expect(slowFinished, isFalse);
      expect(queuedRequests, 0);
    } finally {
      response.complete(_redirect('https://api.example.com/cb?code=SLOW'));
      await slow;
    }
    final next = await exchangeWith(
      _testDio((_) async => _redirect('https://api.example.com/cb?code=NEXT')),
      auth,
    );
    expect(next.matched, isTrue);
    expect(queuedRequests, 0);
  });

  for (final stage in <String>[
    'redirect',
    'captcha',
    'cas_post',
    'second_hop',
    'oauth_consent',
  ]) {
    for (final change in <String>['account', 'clear_cache']) {
      test('exchangeSso $stage 返回时 $change 中止后续网络与旧回调', () async {
        const loginHtml =
            '<form id="casLoginForm" action="/authserver/login" method="post">'
            '<input name="lt" value="LT-1"/>'
            '<input name="execution" value="e1s1"/>'
            '<input name="_eventId" value="submit"/></form>';
        const consentHtml =
            '<form method="post" action="/authserver/oauth2.0/returnCode">'
            '<input type="hidden" name="scope" value="basic"/></form>';
        final client = _StubCasClient();
        final auth = _SessionJwglAuth(sessionClient: client);
        final started = Completer<void>();
        final response = Completer<ResponseBody>();
        var invalidated = false;
        var requestsAfterChange = 0;
        final pending = exchangeWith(
          _testDio((req) async {
            if (invalidated) requestsAfterChange++;
            final path = req.uri.path;
            final shouldWait = switch (stage) {
              'redirect' => true,
              'captcha' => path.endsWith('/needCaptcha.html'),
              'cas_post' => req.method == 'POST' && path.endsWith('/login'),
              'second_hop' => path.endsWith('/callbackAuthorize'),
              'oauth_consent' =>
                req.method == 'POST' && path.endsWith('/returnCode'),
              _ => false,
            };
            if (shouldWait) {
              started.complete();
              return response.future;
            }
            if (path.endsWith('/needCaptcha.html')) {
              return ResponseBody.fromString('false', 200);
            }
            if (path.endsWith('/callbackAuthorize')) return _html(consentHtml);
            if (req.method == 'POST' || stage == 'oauth_consent') {
              return _redirect(
                'https://ids6.usst.edu.cn/authserver/oauth2.0/callbackAuthorize',
              );
            }
            return _html(loginHtml);
          }),
          auth,
        );
        await started.future;
        if (change == 'account') {
          auth.sessionAccount = '20250002';
        } else {
          ExtSsoHelper.clearCachedCookies();
        }
        invalidated = true;
        response.complete(
          stage == 'captcha'
              ? ResponseBody.fromString('false', 200)
              : _redirect(
                  stage == 'redirect'
                      ? 'https://ids6.usst.edu.cn/authserver/oauth2.0/callbackAuthorize'
                      : 'https://api.example.com/cb?code=STALE',
                  cookie: 'CASTGC=TGT-STALE; Path=/authserver/; HttpOnly',
                ),
        );
        final result = await pending;
        expect(result.matched, isFalse);
        expect(result.callbackUrl, isNull);
        expect(result.needsWebAuth, isFalse);
        expect(result.reason, 'session_changed');
        expect(requestsAfterChange, 0);
        expect(client.jar.cookies, isEmpty);
      });
    }
  }

  for (final stage in <String>[
    'captcha',
    'cas_post',
    'second_hop',
    'oauth_consent',
  ]) {
    test('exchangeSso 总预算取消 $stage 阶段的底层请求', () async {
      const loginHtml =
          '<form id="casLoginForm" action="/authserver/login" method="post">'
          '<input name="lt" value="LT-1"/>'
          '<input name="execution" value="e1s1"/>'
          '<input name="_eventId" value="submit"/></form>';
      const consentHtml =
          '<form method="post" action="/authserver/oauth2.0/returnCode">'
          '<input type="hidden" name="scope" value="basic"/></form>';
      final stalled = Completer<ResponseBody>();
      CancelToken? stalledToken;
      final dio = _testDio((req) async {
        final path = req.uri.path;
        final isStalled = switch (stage) {
          'captcha' => path.endsWith('/needCaptcha.html'),
          'cas_post' => req.method == 'POST' && path.endsWith('/login'),
          'second_hop' => path.endsWith('/callbackAuthorize'),
          'oauth_consent' =>
            req.method == 'POST' && path.endsWith('/returnCode'),
          _ => false,
        };
        if (isStalled) {
          stalledToken = req.cancelToken;
          return stalled.future;
        }
        if (path.endsWith('/needCaptcha.html')) {
          return ResponseBody.fromString('false', 200);
        }
        if (path.endsWith('/callbackAuthorize')) return _html(consentHtml);
        if (req.method == 'POST' || stage == 'oauth_consent') {
          return _redirect(
            'https://ids6.usst.edu.cn/authserver/oauth2.0/callbackAuthorize',
          );
        }
        return _html(loginHtml);
      });
      final result = await exchangeWith(
        dio,
        _SessionJwglAuth(),
        timeout: const Duration(milliseconds: 200),
      ).timeout(const Duration(seconds: 2));
      expect(result.needsWebAuth, isTrue);
      expect(result.reason, 'timeout');
      expect(stalledToken, isNotNull);
      expect(stalledToken!.isCancelled, isTrue);
      stalled.complete(_redirect('https://api.example.com/cb?code=LATE'));
      await Future<void>.delayed(Duration.zero);
    });
  }
}
