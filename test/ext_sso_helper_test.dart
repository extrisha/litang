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
  _Adapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => handler(options);

  @override
  void close({bool force = false}) {}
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
      return _redirect(
        'http://app.usst.edu.cn:80/sso/callback?ticket=ST-1',
      );
    });

    final res = await ExtSsoHelper.exchangeSso(
      authorizeUri: Uri.parse('https://ids6.usst.edu.cn/authserver/login'),
      callbackPrefix: 'https://app.usst.edu.cn/sso/callback',
      allowedHosts: const <String>{'app.usst.edu.cn'},
      dio: dio,
      jwgl: auth,
    );
    expect(res.matched, isTrue);
    expect(
      res.callbackUrl,
      'https://app.usst.edu.cn/sso/callback?ticket=ST-1',
    );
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
      if (req.method == 'POST' && req.uri.path.endsWith('/oauth2.0/returnCode')) {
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
      if (req.method == 'POST' && req.uri.path.endsWith('/oauth2.0/returnCode')) {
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
      if (req.method == 'POST' && req.uri.path.endsWith('/oauth2.0/returnCode')) {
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
}
