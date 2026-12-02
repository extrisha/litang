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
}
