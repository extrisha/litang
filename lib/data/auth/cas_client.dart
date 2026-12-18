import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../app_exception.dart';
import '../http/api_client.dart';

/// 登录失败，message 可直接展示给用户。
///
/// 继承 [AppException]：页面只需要 `catch (AppException e) => e.message`
/// 一套逻辑，不用为每种业务失败各写一个 catch 分支。
class CasLoginException extends AppException {
  const CasLoginException(String message) : super(AppFailure.auth, message);
}

/// 把学校 `*.usst.edu.cn` 的 http 地址升级成 https。
///
/// CAS 链路里很多跳转先返回 http，再由页面 JS 跳到 https；
/// 直接按 302 请求 http 会卡在中间页，必须手动升级。
Uri upgradeCasUrl(Uri uri) {
  if (uri.scheme != 'http') {
    return uri;
  }
  final host = uri.host;
  if (host == 'usst.edu.cn' || host.endsWith('.usst.edu.cn')) {
    if (uri.hasPort && uri.port == 80) {
      return Uri(
        scheme: 'https',
        userInfo: uri.userInfo,
        host: uri.host,
        path: uri.path,
        query: uri.hasQuery ? uri.query : null,
        fragment: uri.hasFragment ? uri.fragment : null,
      );
    }
    return uri.replace(scheme: 'https');
  }
  return uri;
}

/// 统一身份认证（CAS / authserver）登录页里的隐藏字段。
class CasTokens {
  const CasTokens({
    required this.lt,
    required this.execution,
    required this.eventId,
  });

  final String lt;
  final String execution;
  final String eventId;

  static final RegExp _inputTagPattern = RegExp(
    r'''<input[^>]*>''',
    caseSensitive: false,
  );
  static final RegExp _valueAttributePattern = RegExp(
    r'''value=["']([^"']*)["']''',
    caseSensitive: false,
  );

  bool get isValid => lt.isNotEmpty && execution.isNotEmpty;

  /// 解析失败返回 null（例如页面结构变化或被风控拦截）。
  static CasTokens? parse(String html) {
    String? pick(String name) {
      final nameAttr = RegExp('''name=["']$name["']''', caseSensitive: false);
      for (final m in _inputTagPattern.allMatches(html)) {
        final tag = m.group(0)!;
        if (!nameAttr.hasMatch(tag)) continue;
        final v = _valueAttributePattern.firstMatch(tag)?.group(1);
        if (v != null) return v;
      }
      return null;
    }

    final lt = pick('lt');
    final execution = pick('execution');
    if (lt == null || execution == null) {
      return null;
    }
    return CasTokens(
      lt: lt,
      execution: execution,
      eventId: pick('_eventId') ?? 'submit',
    );
  }
}

/// 一条 cookie。domain 以 "." 开头表示可命中子域。
class CasCookie {
  const CasCookie({
    required this.name,
    required this.value,
    required this.domain,
    required this.path,
    this.expiresAt,
    this.secure = false,
  });

  final String name;
  final String value;
  final String domain;
  final String path;
  final DateTime? expiresAt;
  final bool secure;

  Map<String, String> toJson() => <String, String>{
    'name': name,
    'value': value,
    'domain': domain,
    'path': path,
    if (expiresAt != null) 'expiresAt': expiresAt!.toIso8601String(),
    // 保持既有 Map<String, String> 返回类型；读取时也兼容 JSON 布尔值。
    if (secure) 'secure': 'true',
  };

  static CasCookie fromJson(Map<String, dynamic> json) => CasCookie(
    name: json['name'] as String? ?? '',
    value: json['value'] as String? ?? '',
    domain: json['domain'] as String? ?? '',
    path: json['path'] as String? ?? '/',
    expiresAt: DateTime.tryParse(json['expiresAt'] as String? ?? ''),
    secure: json['secure'] == true || json['secure'] == 'true',
  );

  bool matchesHost(String host) {
    if (domain.startsWith('.')) {
      final bare = domain.substring(1);
      return host == bare || host.endsWith(domain);
    }
    return host == domain;
  }

  bool matchesPath(String requestPath) {
    if (requestPath == path) {
      return true;
    }
    if (!requestPath.startsWith(path)) {
      return false;
    }
    return path.endsWith('/') || requestPath[path.length] == '/';
  }
}

/// 轻量 cookie jar：按域 / 路径匹配，够用且不引入额外依赖。
class CasCookieJar {
  static final RegExp _ipPattern = RegExp(r'^\d+\.\d+\.\d+\.\d+$');

  final List<CasCookie> cookies = <CasCookie>[];

  void clear() => cookies.clear();

  /// 校验请求来源 [requestHost] 是否允许为 [cookieDomain] 设置 Cookie。
  ///
  /// 符合 RFC 6265 核心规范：
  /// 1. 来源域名必须与目标域名相同，或是目标域名的合法子域；
  /// 2. 目标域名不得为公共后缀（Public Suffix，如 .edu.cn, .com, .cn 等）；
  /// 3. 若来源为主机 IP，禁止设置前导点通配域。
  static bool isDomainAllowed(String requestHost, String cookieDomain) {
    final host = requestHost.toLowerCase().trim();
    var domain = cookieDomain.toLowerCase().trim();
    if (domain.startsWith('.')) {
      domain = domain.substring(1);
    }
    if (host.isEmpty || domain.isEmpty) {
      return false;
    }

    final isIp = _ipPattern.hasMatch(host);
    if (isIp) {
      return host == domain;
    }

    // 来源域名必须等于目标域名，或是其下级子域
    final isSuffixMatch = host == domain || host.endsWith('.$domain');
    if (!isSuffixMatch) {
      return false;
    }

    // 防范单段顶级域或公共后缀 (Public Suffix) 跨站投毒
    final parts = domain.split('.');
    if (parts.length < 2) {
      return false;
    }

    const publicSuffixes = <String>{
      'cn',
      'com',
      'net',
      'org',
      'edu',
      'gov',
      'edu.cn',
      'com.cn',
      'net.cn',
      'org.cn',
      'gov.cn',
      'ac.cn',
      'mil.cn',
      'sh.cn',
      'bj.cn',
    };
    if (publicSuffixes.contains(domain)) {
      return false;
    }

    return true;
  }

  void absorbSetCookie(Uri from, String line) {
    final parts = line.split(';');
    if (parts.isEmpty) {
      return;
    }
    final pair = parts.first;
    final eq = pair.indexOf('=');
    if (eq <= 0) {
      return;
    }
    final name = pair.substring(0, eq).trim();
    final value = pair.substring(eq + 1).trim();
    var domain = from.host.toLowerCase();
    var path = _defaultPath(from.path);
    var hasExplicitDomain = false;
    var expired = value.isEmpty;
    final now = DateTime.now().toUtc();
    int? maxAge;
    DateTime? expiresAt;
    var secure = false;
    String? explicitDomain;

    for (final raw in parts.skip(1)) {
      final attr = raw.trim();
      final lower = attr.toLowerCase();
      if (lower.startsWith('domain=')) {
        var d = attr.substring(7).trim().toLowerCase();
        if (d.isNotEmpty) {
          hasExplicitDomain = true;
          explicitDomain = d;
          if (!d.startsWith('.')) {
            d = '.$d';
          }
          domain = d;
        }
      } else if (lower.startsWith('path=')) {
        final p = attr.substring(5).trim();
        if (p.startsWith('/')) {
          path = p;
        }
      } else if (lower.startsWith('max-age=')) {
        final secs = int.tryParse(attr.substring(8).trim());
        if (secs != null) maxAge = secs;
      } else if (lower.startsWith('expires=')) {
        final rawDate = attr.substring(8).trim();
        try {
          expiresAt = HttpDate.parse(rawDate);
        } catch (_) {
          // 非标准日期格式忽略，保留 cookie
        }
      } else if (lower == 'secure') {
        secure = true;
      }
    }

    if (maxAge != null) {
      // Max-Age 优先于 Expires，与属性出现顺序无关。
      expiresAt = maxAge <= 0 ? now : now.add(Duration(seconds: maxAge));
    }
    expired = expired || (expiresAt != null && !expiresAt.isAfter(now));

    // RFC 6265 校验：如果显式指定了 Domain，必须符合作用域白名单与公共后缀保护，否则丢弃该 Cookie
    if (hasExplicitDomain && explicitDomain != null) {
      if (!isDomainAllowed(from.host, explicitDomain)) {
        return;
      }
    }

    cookies.removeWhere(
      (c) => c.name == name && c.domain == domain && c.path == path,
    );
    if (expired) return;
    cookies.add(
      CasCookie(
        name: name,
        value: value,
        domain: domain,
        path: path,
        expiresAt: expiresAt,
        secure: secure,
      ),
    );
  }

  /// 取某个 host 下所有 cookie（WebView 注入用）。
  List<CasCookie> cookiesForHost(String host) {
    final now = DateTime.now();
    return cookies
        .where(
          (c) =>
              c.matchesHost(host) &&
              (c.expiresAt == null || c.expiresAt!.isAfter(now)),
        )
        .toList();
  }

  /// 生成请求头里的 Cookie 串；同一请求路径优先匹配更长的 path。
  String? headerFor(Uri uri) {
    final now = DateTime.now();
    final path = uri.path.isEmpty ? '/' : uri.path;
    final matched =
        cookies
            .where(
              (c) =>
                  c.matchesHost(uri.host) &&
                  c.matchesPath(path) &&
                  (c.expiresAt == null || c.expiresAt!.isAfter(now)) &&
                  (!c.secure || uri.scheme.toLowerCase() == 'https'),
            )
            .toList()
          ..sort((a, b) => b.path.length.compareTo(a.path.length));
    final seen = <String>{};
    final out = <String>[];
    for (final c in matched) {
      if (!seen.add(c.name)) {
        continue;
      }
      out.add('${c.name}=${c.value}');
    }
    return out.isEmpty ? null : out.join('; ');
  }

  static String _defaultPath(String requestPath) {
    if (requestPath.isEmpty || !requestPath.startsWith('/')) {
      return '/';
    }
    final lastSlash = requestPath.lastIndexOf('/');
    return lastSlash <= 0 ? '/' : requestPath.substring(0, lastSlash);
  }
}

/// CAS 在多次密码错误后要求输入验证码。
///
/// 抛出这个异常时，[image] 是已经用当前会话 cookie 拉下来的验证码图片，
/// UI 直接 `Image.memory` 展示即可；用户填完调 [CasClient.loginWithCaptcha] 继续。
class CasCaptchaRequired implements Exception {
  CasCaptchaRequired({
    required this.form,
    required this.field,
    required this.postUri,
    required this.image,
    this.message,
  });

  /// 验证码页面上原样收集的隐藏字段（lt / execution / _eventId …）。
  /// 直接整包回传，比只挑几个字段更抗改版。
  final Map<String, String> form;

  /// 验证码输入框的 name，通常是 captcha
  final String field;
  final Uri postUri;

  /// 验证码图片字节
  final Uint8List image;

  /// 服务端给的提示（比如「验证码错误」）
  final String? message;

  String get displayMessage =>
      (message == null || message!.isEmpty) ? '密码错误次数过多，请输入验证码' : message!;
}

/// 一次 CAS 登录的最终结果（webvpn 等入口用）。
class CasLoginResult {
  const CasLoginResult({
    required this.body,
    required this.uri,
    required this.statusCode,
  });

  final String body;
  final Uri uri;
  final int statusCode;
}

/// 复刻 usst-jwgl-client 的 CAS SSO 流程：
/// 入口 /sso/jziotlogin → ehall 适配器 → ids6 authserver → 回跳 jwglxt。
class CasClient {
  CasClient({
    Dio? dio,
    List<CasCookie> initialCookies = const <CasCookie>[],
    this.authenticationTimeout = const Duration(seconds: 35),
    this.sessionCheckTimeout = const Duration(seconds: 8),
  }) : _dio = dio ?? _sharedDio {
    jar.cookies.addAll(initialCookies);
  }

  /// 所有 CasClient 共用一个 Dio。
  ///
  /// Dio 底层的 HttpClient 会复用 TCP/TLS 连接；如果每个 CasClient 都 new 一个，
  /// 登录链路里每个请求都要重新握手，登录/刷新会明显变慢。
  static final Dio _sharedDio = _buildDio();

  static const String entryUrl = 'https://jwgl.usst.edu.cn/sso/jziotlogin';
  static const String indexUrl =
      'https://jwgl.usst.edu.cn/jwglxt/xtgl/index_initMenu.html';

  /// 教务主页用户信息片段接口：不受「教师评价」等登录后首页拦截（`dltz=yes`）影响，
  /// 当 `index_initMenu.html` 被重定向到评教/提示页时，用于二次确认教务会话有效。
  static const String sessionProbeUrl =
      'https://jwgl.usst.edu.cn/jwglxt/xtgl/index_cxYhxxIndex.html'
      '?xt=jw&localeKey=zh_CN&gnmkdm=index';

  static final RegExp _passwordInputPattern = RegExp(
    r'''<input\b[^>]*(?:type\s*=\s*["']password["']|name\s*=\s*["'](?:username|password)["'])''',
    caseSensitive: false,
  );
  static final RegExp _blockedPagePattern = RegExp(
    r'<title[^>]*>[^<]*统一身份认证|校外\s*IP|IP\s*并非校内|仅允许校内|Bad Gateway|Service Unavailable|Gateway Time.?out|Access Denied',
    caseSensitive: false,
  );
  static final RegExp _postLoginBodyPattern = RegExp(
    r'xspj_cxXspjIndex|xspjgl/|[?&]dltz=yes\b',
    caseSensitive: false,
  );
  static final RegExp _hiddenTypePattern = RegExp(
    r'''type=["']hidden["']''',
    caseSensitive: false,
  );
  static final RegExp _nameAttributePattern = RegExp(
    r'''name=["']([^"']+)["']''',
  );
  static final RegExp _valueAttributePattern = RegExp(
    r'''value=["']([^"']*)["']''',
  );
  static final RegExp _imageTagPattern = RegExp(
    r'<img[^>]*>',
    caseSensitive: false,
  );
  static final RegExp _captchaImagePattern = RegExp(
    r'captcha|verify|validatecode|kaptcha|imgcode',
    caseSensitive: false,
  );
  static final RegExp _imageSourcePattern = RegExp(
    r'''src=["']([^"']+)["']''',
    caseSensitive: false,
  );
  static final RegExp _captchaNamePattern = RegExp(
    r'''name=["'](captcha|captchaResponse|code|validateCode|authcode)["']''',
    caseSensitive: false,
  );
  static final RegExp _captchaIdPattern = RegExp(
    r'''id=["'](captchaResponse|captcha|code)["']''',
    caseSensitive: false,
  );
  static final RegExp _errorMessagePattern = RegExp('id="msg"[^>]*>([^<]*)<');

  static const String userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';

  final Dio _dio;
  final CasCookieJar jar = CasCookieJar();
  final Duration authenticationTimeout;
  final Duration sessionCheckTimeout;
  CancelToken? _authenticationCancelToken;

  String? studentId;

  /// 取消认证链路，不影响共享连接或正在进行的业务请求。
  void cancelAuthentication() {
    final token = _authenticationCancelToken;
    if (token != null && !token.isCancelled) {
      token.cancel('本次登录已被新的操作取消');
    }
  }

  static void _checkCancelled(CancelToken? token) {
    if (token?.isCancelled ?? false) throw token!.cancelError!;
  }

  Future<T> _authenticate<T>(
    Future<T> Function(CancelToken) action, {
    Duration? timeout,
  }) async {
    cancelAuthentication();
    final cancelToken = CancelToken();
    _authenticationCancelToken = cancelToken;
    final timer = Timer(timeout ?? authenticationTimeout, () {
      cancelToken.cancel('学校登录响应超时，请检查网络后重试');
    });
    try {
      final result = await Future.any<T>([
        Future<T>.sync(() => action(cancelToken)),
        cancelToken.whenCancel.then<T>((error) => throw error),
      ]);
      _checkCancelled(cancelToken);
      return result;
    } on DioException {
      if (cancelToken.isCancelled) {
        throw CasLoginException(cancelToken.cancelError!.error.toString());
      }
      rethrow;
    } finally {
      timer.cancel();
      if (identical(_authenticationCancelToken, cancelToken)) {
        _authenticationCancelToken = null;
      }
      // 失败或截止后，迟到的响应不得再更新本 client 的 cookie。
      if (!cancelToken.isCancelled) cancelToken.cancel('认证操作已结束');
    }
  }

  static Dio _buildDio() {
    // 逐跳收 Set-Cookie、不自动跟随重定向；超时 30s/60s、纯文本响应。
    // Cookie 由下面的 `headers['Cookie'] = …` 按跳设置（每跳的 host/路径不同），
    // 所以这里不传 cookieFor——统一走 ApiClient 的重试/日志即可。
    return ApiClient.scoped(
      followRedirects: false,
      connectTimeout: const Duration(seconds: 30),
      receiveTimeout: const Duration(seconds: 60),
      responseType: ResponseType.plain,
    );
  }

  /// 登录。成功后 [jar] 里持有 jwglxt 会话 cookie。
  /// 网络抖动时自动重试一次（不会重复输密码）。
  Future<void> login(String username, String password) =>
      _authenticate((token) async {
        for (var attempt = 0; attempt < 2; attempt++) {
          _checkCancelled(token);
          try {
            await _loginOnce(username, password, token);
            return;
          } on CasLoginException {
            rethrow;
          } on DioException {
            _checkCancelled(token);
            if (attempt == 0) {
              await Future<void>.delayed(const Duration(seconds: 2));
            }
          }
        }
        throw CasLoginException('网络不稳定，登录失败，请稍后重试');
      });

  Future<void> _loginOnce(
    String username,
    String password,
    CancelToken cancelToken,
  ) async {
    jar.clear();
    studentId = null;

    final entry = await _send(Uri.parse(entryUrl), cancelToken: cancelToken);
    final entryUri = entry.realUri;
    final entryHtml = entry.data ?? '';
    if (!entryUri.path.contains('authserver')) {
      throw CasLoginException('没有跳转到统一身份认证，请检查网络后重试');
    }
    _validateCredentialTarget(entryUri);
    final tokens = CasTokens.parse(entryHtml);
    if (tokens == null) {
      throw CasLoginException('统一身份认证页面解析失败，请稍后重试');
    }

    // 账号已经被要求输入验证码了就直接抛给 UI，别白白再错一次密码
    final preChallenge = await _captchaChallenge(
      username,
      entryUri,
      entryHtml,
      cancelToken,
    );
    if (preChallenge != null) {
      throw preChallenge;
    }

    final result = await _send(
      entryUri,
      method: 'POST',
      form: <String, String>{
        'username': username.trim(),
        'password': password,
        'lt': tokens.lt,
        'dllt': 'userNamePasswordLogin',
        'execution': tokens.execution,
        '_eventId': tokens.eventId,
        'rmShown': '1',
      },
      referer: entryUri.toString(),
      cancelToken: cancelToken,
    );

    if (!await _checkSession(cancelToken)) {
      // 密码错误次数多了 CAS 会要求验证码：这时候不能只报错，
      // 得把验证码图片拉下来交给 UI
      final challenge = await _captchaChallenge(
        username,
        entryUri,
        result.data ?? '',
        cancelToken,
      );
      if (challenge != null) {
        throw challenge;
      }
      final message =
          _extractError(result.data ?? '') ??
          _extractError(entryHtml) ??
          '登录失败，请检查学号和密码';
      throw CasLoginException(message);
    }
    _checkCancelled(cancelToken);
    studentId = username.trim();
  }

  /// 带验证码再登一次（[challenge] 来自上一次抛出的 [CasCaptchaRequired]）。
  ///
  /// 验证码错了的话会抛新的 [CasCaptchaRequired]（图片已经换过），
  /// 让 UI 直接刷新图片继续填。
  Future<void> loginWithCaptcha({
    required String username,
    required String password,
    required CasCaptchaRequired challenge,
    required String code,
  }) => _authenticate((cancelToken) async {
    final result = await _send(
      challenge.postUri,
      method: 'POST',
      form: <String, String>{
        ...challenge.form,
        'username': username.trim(),
        'password': password,
        'dllt': 'userNamePasswordLogin',
        challenge.field: code.trim(),
      },
      referer: challenge.postUri.toString(),
      cancelToken: cancelToken,
    );

    if (!await _checkSession(cancelToken)) {
      final next = await _captchaChallenge(
        username,
        challenge.postUri,
        result.data ?? '',
        cancelToken,
      );
      if (next != null) throw next;
      throw CasLoginException(
        _extractError(result.data ?? '') ?? '验证码错误或已过期，请重试',
      );
    }
    _checkCancelled(cancelToken);
    studentId = username.trim();
  });

  /// 学校这个 CAS 有个现成的策略接口：needCaptcha.html?username=xxx。
  /// 返回正文里带 true 就说明该账号当前需要验证码 —— 不用靠「猜」，
  /// 也不用先错一次密码。
  Future<bool> needCaptcha(String username, {CancelToken? cancelToken}) async {
    try {
      final uri = Uri.parse(
        'https://ids6.usst.edu.cn/authserver/needCaptcha.html?username='
        '${Uri.encodeQueryComponent(username.trim())}',
      );
      final resp = await _send(uri, cancelToken: cancelToken);
      if ((resp.statusCode ?? 0) != 200) return false;
      return (resp.data ?? '').toLowerCase().contains('true');
    } catch (_) {
      _checkCancelled(cancelToken);
      return false;
    }
  }

  /// 需要验证码时：拉图片 + 收集表单，抛给 UI。
  Future<CasCaptchaRequired?> _captchaChallenge(
    String username,
    Uri postUri,
    String html,
    CancelToken cancelToken,
  ) async {
    if (!await needCaptcha(username, cancelToken: cancelToken)) return null;
    if (CasTokens.parse(html) == null) return null;

    final parsed = parseCaptcha(html);
    final field = parsed?.field ?? 'captchaResponse';
    // 图片地址优先用页面里写的；没有 src 就用约定的接口
    final raw = parsed?.src;
    final imageUri = postUri.resolve(
      raw != null && raw.isNotEmpty
          ? raw
          : 'captcha.html?ts=${DateTime.now().millisecondsSinceEpoch}',
    );
    try {
      final bytes = await downloadBytes(imageUri, cancelToken: cancelToken);
      if (bytes.isEmpty) return null;
      return CasCaptchaRequired(
        form: parseHiddenFields(html),
        field: field,
        postUri: postUri,
        image: Uint8List.fromList(bytes),
        message: _extractError(html),
      );
    } catch (_) {
      _checkCancelled(cancelToken);
      return null;
    }
  }

  /// 收集页面里所有 hidden input，表单提交/验证码重试时整包回传。
  static Map<String, String> parseHiddenFields(String html) {
    final out = <String, String>{};
    for (final m in CasTokens._inputTagPattern.allMatches(html)) {
      final tag = m.group(0)!;
      if (!_hiddenTypePattern.hasMatch(tag)) continue;
      final name = _nameAttributePattern.firstMatch(tag)?.group(1);
      if (name == null || name.isEmpty) continue;
      out[name] = _valueAttributePattern.firstMatch(tag)?.group(1) ?? '';
    }
    return out;
  }

  /// 从 CAS 页面里找验证码输入框名和图片地址。
  ///
  /// 学校的页面上 <img id="captchaImg"> 是没有 src 的（由 JS 拼
  /// captcha.html?ts=...），所以 src 允许为空，由调用方兜底。
  @visibleForTesting
  static ({String field, String? src})? parseCaptcha(String html) {
    if (html.isEmpty) return null;
    final imgTag = _imageTagPattern
        .allMatches(html)
        .map((m) => m.group(0)!)
        .where(_captchaImagePattern.hasMatch)
        .toList();
    if (imgTag.isEmpty) return null;

    final src = _imageSourcePattern.firstMatch(imgTag.first)?.group(1);

    final field =
        _captchaNamePattern.firstMatch(html)?.group(1) ??
        _captchaIdPattern.firstMatch(html)?.group(1);

    return (
      field: field ?? 'captchaResponse',
      src: (src == null || src.isEmpty) ? null : src,
    );
  }

  /// 从任意 CAS 入口登录（例如 webvpn 的 authserver），返回最终页面。
  Future<CasLoginResult> loginAt(Uri entry, String username, String password) =>
      _authenticate((cancelToken) async {
        final page = await _send(entry, cancelToken: cancelToken);
        final html = page.data ?? '';
        final tokens = CasTokens.parse(html);
        if (tokens == null) {
          throw CasLoginException('统一身份认证页面解析失败');
        }
        _validateCredentialTarget(page.realUri, entry: entry);
        final result = await _send(
          page.realUri,
          method: 'POST',
          form: <String, String>{
            'username': username.trim(),
            'password': password,
            'lt': tokens.lt,
            'dllt': 'userNamePasswordLogin',
            'execution': tokens.execution,
            '_eventId': tokens.eventId,
            'rmShown': '1',
          },
          referer: page.realUri.toString(),
          cancelToken: cancelToken,
        );
        return CasLoginResult(
          body: result.data ?? '',
          uri: result.realUri,
          statusCode: result.statusCode ?? 0,
        );
      });

  /// 当前会话是否还能访问 jwglxt。
  Future<bool> checkSession() async {
    try {
      return await _authenticate(_checkSession, timeout: sessionCheckTimeout);
    } catch (_) {
      return false;
    }
  }

  static bool _isValidSessionBody(String body) {
    return body.trim().isNotEmpty &&
        !body.contains('用户登录') &&
        !body.contains('login_slogin') &&
        CasTokens.parse(body) == null &&
        !_passwordInputPattern.hasMatch(body) &&
        !_blockedPagePattern.hasMatch(body);
  }

  static bool _isValidSessionResponse(
    Response<String> resp, {
    required Uri expectedUri,
  }) {
    final code = resp.statusCode ?? 0;
    final uri = resp.realUri;
    return code == 200 &&
        uri.host.toLowerCase() == expectedUri.host.toLowerCase() &&
        uri.path == expectedUri.path &&
        _isValidSessionBody(resp.data ?? '');
  }

  static bool _isLoginOrErrorPath(String path) {
    final lower = path.toLowerCase();
    return lower.contains('login') ||
        lower.contains('logout') ||
        lower.contains('authserver') ||
        lower.contains('/error') ||
        lower.contains('nopermission') ||
        lower.contains('unauthorized') ||
        lower == '/sso' ||
        lower.startsWith('/sso/');
  }

  static bool _isPostLoginInterceptUri(Uri uri, {required Uri indexUri}) {
    final path = uri.path;
    final lowerPath = path.toLowerCase();
    if (uri.host.toLowerCase() != indexUri.host.toLowerCase()) {
      return false;
    }
    if (!lowerPath.startsWith('/jwglxt/') || _isLoginOrErrorPath(lowerPath)) {
      return false;
    }
    final dltz = uri.queryParameters['dltz']?.toLowerCase();
    return dltz == 'yes' || lowerPath.startsWith('/jwglxt/xspjgl/');
  }

  static bool _isPostLoginInterceptPage(
    Response<String> resp, {
    required Uri indexUri,
  }) {
    return (resp.statusCode ?? 0) == 200 &&
        _isPostLoginInterceptUri(resp.realUri, indexUri: indexUri) &&
        _isValidSessionBody(resp.data ?? '');
  }

  static bool _shouldProbeFallbackSession(
    Response<String> resp, {
    required Uri indexUri,
  }) {
    if ((resp.statusCode ?? 0) != 200) return false;
    final uri = resp.realUri;
    final lowerPath = uri.path.toLowerCase();
    if (uri.host.toLowerCase() != indexUri.host.toLowerCase()) return false;
    if (!lowerPath.startsWith('/jwglxt/') || _isLoginOrErrorPath(lowerPath)) {
      return false;
    }
    final body = resp.data ?? '';
    if (CasTokens.parse(body) != null ||
        _passwordInputPattern.hasMatch(body) ||
        _blockedPagePattern.hasMatch(body)) {
      return false;
    }
    if (uri.path != indexUri.path) {
      return true;
    }
    return _postLoginBodyPattern.hasMatch(body);
  }

  static bool _isExplicitAuthRejection(
    Response<String> resp, {
    required Uri expectedUri,
  }) {
    final code = resp.statusCode ?? 0;
    if (code == 401 || code == 403 || code == 901) {
      return true;
    }
    final uri = resp.realUri;
    if (uri.host.toLowerCase() != expectedUri.host.toLowerCase() ||
        _isLoginOrErrorPath(uri.path)) {
      return true;
    }
    final body = resp.data ?? '';
    return body.contains('用户登录') ||
        body.contains('login_slogin') ||
        CasTokens.parse(body) != null ||
        _passwordInputPattern.hasMatch(body) ||
        _blockedPagePattern.hasMatch(body);
  }

  Future<bool> _checkSession(CancelToken cancelToken) async {
    try {
      final indexUri = Uri.parse(indexUrl);
      final resp = await _send(indexUri, cancelToken: cancelToken);
      if (_isValidSessionResponse(resp, expectedUri: indexUri)) {
        return true;
      }
      if (!_shouldProbeFallbackSession(resp, indexUri: indexUri)) {
        return false;
      }
      final probeUri = Uri.parse(sessionProbeUrl);
      final probe = await _send(
        probeUri,
        referer: indexUrl,
        accept:
            'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
        extraHeaders: const <String, String>{
          'X-Requested-With': 'XMLHttpRequest',
        },
        cancelToken: cancelToken,
      );
      if (_isValidSessionResponse(probe, expectedUri: probeUri)) {
        return true;
      }
      if (_isExplicitAuthRejection(probe, expectedUri: probeUri)) {
        return false;
      }
      return _isPostLoginInterceptPage(resp, indexUri: indexUri);
    } catch (_) {
      _checkCancelled(cancelToken);
      return false;
    }
  }

  /// 用已保存的 cookie 静默进入 jwglxt：CASTGC 没过期时不需要再输密码。
  Future<bool> silentLogin() async {
    try {
      return await _authenticate((cancelToken) async {
        await _send(Uri.parse(entryUrl), cancelToken: cancelToken);
        return _checkSession(cancelToken);
      }, timeout: const Duration(seconds: 18));
    } catch (_) {
      return false;
    }
  }

  /// 下载二进制文件（PDF 等），同样处理 cookie 与 http->https 跳转。
  Future<void> downloadFile(
    Uri uri,
    String path, {
    CancelToken? cancelToken,
    ProgressCallback? onReceiveProgress,
  }) async {
    var current = uri;
    final file = File(path);
    try {
      for (var hop = 0; hop < 25; hop++) {
        if (cancelToken?.isCancelled ?? false) throw cancelToken!.cancelError!;
        final cookie = jar.headerFor(current);
        final response = await _dio.requestUri<ResponseBody>(
          current,
          cancelToken: cancelToken,
          options: Options(
            method: 'GET',
            followRedirects: false,
            responseType: ResponseType.stream,
            headers: {
              'Accept': '*/*',
              'User-Agent': userAgent,
              'Cookie': ?cookie,
            },
          ),
        );
        _absorb(response);
        final body = response.data;
        if (body == null) throw StateError('附件响应为空');
        final code = response.statusCode ?? 0;
        final location = response.headers.value('location');
        if (code >= 300 &&
            code < 400 &&
            location != null &&
            location.isNotEmpty) {
          await body.stream.listen((_) {}).cancel();
          current = upgradeCasUrl(current.resolve(location));
          continue;
        }
        if (code < 200 ||
            code >= 300 ||
            (response.headers.value('content-type') ?? '').contains(
              'text/html',
            )) {
          await body.stream.listen((_) {}).cancel();
          throw StateError('附件下载失败或登录已失效');
        }
        final total =
            int.tryParse(response.headers.value('content-length') ?? '') ?? -1;
        var received = 0;
        final sink = file.openWrite();
        try {
          await sink.addStream(
            body.stream.map((chunk) {
              if (cancelToken?.isCancelled ?? false) {
                throw cancelToken!.cancelError!;
              }
              received += chunk.length;
              onReceiveProgress?.call(received, total);
              return chunk;
            }),
          );
          await sink.flush();
        } finally {
          await sink.close();
        }
        if (received == 0 || (total >= 0 && received != total)) {
          throw StateError('附件未完整下载');
        }
        return;
      }
      throw StateError('附件跳转次数过多');
    } catch (_) {
      if (await file.exists()) await file.delete();
      rethrow;
    }
  }

  /// Small binary responses such as login captcha. Attachments use downloadFile.
  Future<List<int>> downloadBytes(Uri uri, {CancelToken? cancelToken}) async {
    var current = uri;
    for (var hop = 0; hop < 25; hop++) {
      _checkCancelled(cancelToken);
      final headers = <String, String>{
        'Accept': '*/*',
        'User-Agent': userAgent,
      };
      final cookie = jar.headerFor(current);
      if (cookie != null) {
        headers['Cookie'] = cookie;
      }
      final resp = await _dio.requestUri<List<int>>(
        current,
        cancelToken: cancelToken,
        options: Options(
          method: 'GET',
          headers: headers,
          responseType: ResponseType.bytes,
          followRedirects: false,
        ),
      );
      _checkCancelled(cancelToken);
      _absorb(resp);
      final code = resp.statusCode ?? 0;
      final location = resp.headers.value('location');
      if (code >= 300 &&
          code < 400 &&
          location != null &&
          location.isNotEmpty) {
        current = upgradeCasUrl(current.resolve(location));
        continue;
      }
      return resp.data ?? const <int>[];
    }
    return const <int>[];
  }

  /// 带登录态提交表单（POST，带 XHR 头），用于教务内部的 AJAX 接口。
  Future<Response<String>> postApi(
    Uri uri,
    Map<String, String> data, {
    String? referer,
    Map<String, String> extraHeaders = const <String, String>{},
  }) {
    return _send(
      uri,
      method: 'POST',
      form: data,
      referer: referer,
      accept: 'application/json, text/plain, */*',
      extraHeaders: <String, String>{
        'X-Requested-With': 'XMLHttpRequest',
        ...extraHeaders,
      },
    );
  }

  /// 带登录态提交 JSON（PUT/POST），用于一网畅学等第三方系统。
  Future<Response<String>> sendJson(
    Uri uri, {
    String method = 'POST',
    Map<String, dynamic> data = const <String, dynamic>{},
  }) {
    return _send(
      uri,
      method: method,
      jsonBody: data,
      accept: 'application/json, text/plain, */*',
      extraHeaders: const <String, String>{
        'X-Requested-With': 'XMLHttpRequest',
      },
    );
  }

  /// 带登录态与额外请求头提交 JSON（PUT/POST）。
  Future<Response<String>> sendJsonWithHeaders(
    Uri uri, {
    String method = 'POST',
    Map<String, dynamic> data = const <String, dynamic>{},
    Map<String, String> extraHeaders = const <String, String>{},
  }) {
    return _send(
      uri,
      method: method,
      jsonBody: data,
      accept: 'application/json, text/plain, */*',
      extraHeaders: <String, String>{
        'X-Requested-With': 'XMLHttpRequest',
        ...extraHeaders,
      },
    );
  }

  /// 带登录态 GET 一个 HTML 页面（会带上 cookie 与处理跳转）。
  Future<Response<String>> getHtml(Uri uri, {CancelToken? cancelToken}) {
    return _send(
      uri,
      cancelToken: cancelToken,
      accept: 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
    );
  }

  /// 带登录态 GET 一个 JSON API（会带上 cookie，不设 jwgl 的 Referer）。
  Future<Response<String>> getApi(Uri uri, {Map<String, String>? headers}) {
    return _send(
      uri,
      accept: 'application/json, text/plain, */*',
      extraHeaders: <String, String>{
        'X-Requested-With': 'XMLHttpRequest',
        ...?headers,
      },
    );
  }

  static final Object _disableRetryKey = Object();

  /// 一次性授权码等请求禁止传输层重试；保留 getApi 的覆写入口。
  Future<Response<String>> getApiWithoutRetry(Uri uri) => runZoned(
    () => getApi(uri),
    zoneValues: <Object, Object>{_disableRetryKey: true},
  );

  static bool _sameOrigin(Uri a, Uri b) =>
      a.scheme == b.scheme && a.host == b.host && a.port == b.port;

  static void _validateCredentialTarget(Uri target, {Uri? entry}) {
    final http = target.scheme == 'https' || target.scheme == 'http';
    final expected = entry != null && _sameOrigin(target, entry);
    final schoolCas =
        target.scheme == 'https' &&
        target.port == 443 &&
        const {
          'ids6.usst.edu.cn',
          'cas.usst.edu.cn',
          'webvpn.usst.edu.cn',
          'ids6-443.webvpn.usst.edu.cn',
          'ids6.webvpn.usst.edu.cn',
          'cas-443.webvpn.usst.edu.cn',
          'cas.webvpn.usst.edu.cn',
        }.contains(target.host) &&
        RegExp(r'/(?:authserver|cas)(?:/|$)').hasMatch(target.path);
    if (!http || target.userInfo.isNotEmpty || (!expected && !schoolCas)) {
      throw CasLoginException('统一身份认证提交地址异常，请检查网络后重试');
    }
  }

  /// 带登录态发请求（后续课表 / 成绩接口用）。
  Future<Response<String>> getJson(Uri uri, {Map<String, String>? data}) {
    return _send(
      uri,
      method: data == null ? 'GET' : 'POST',
      form: data,
      referer: indexUrl,
      accept: 'application/json, text/javascript, */*; q=0.01',
      extraHeaders: const <String, String>{
        'X-Requested-With': 'XMLHttpRequest',
      },
    );
  }

  Future<Response<String>> _send(
    Uri url, {
    String method = 'GET',
    Map<String, String>? form,
    Object? jsonBody,
    String? referer,
    String accept =
        'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
    Map<String, String> extraHeaders = const <String, String>{},
    CancelToken? cancelToken,
  }) async {
    var current = url;
    var currentMethod = method;
    Map<String, String>? body = form;
    Object? currentJson = jsonBody;
    String? currentReferer = referer;
    final currentExtraHeaders = Map<String, String>.of(extraHeaders);
    Response<String>? last;

    for (var hop = 0; hop < 25; hop++) {
      _checkCancelled(cancelToken);
      final headers = <String, String>{
        'Accept': accept,
        'User-Agent': userAgent,
        'Accept-Language': 'zh-CN,zh;q=0.9',
        ...currentExtraHeaders,
      };
      final cookie = jar.headerFor(current);
      if (cookie != null) {
        headers['Cookie'] = cookie;
      }
      if (currentReferer != null) {
        headers['Referer'] = currentReferer;
      }

      final resp = await _dio.requestUri<String>(
        current,
        cancelToken: cancelToken,
        data: body ?? (currentJson == null ? null : jsonEncode(currentJson)),
        options: Options(
          method: currentMethod,
          followRedirects: false,
          responseType: ResponseType.plain,
          headers: headers,
          extra: <String, dynamic>{
            'disableRetry': Zone.current[_disableRetryKey] == true,
          },
          contentType: body != null
              ? Headers.formUrlEncodedContentType
              : (currentJson == null ? null : Headers.jsonContentType),
        ),
      );
      _checkCancelled(cancelToken);
      _absorb(resp);
      last = resp;

      final code = resp.statusCode ?? 0;
      final location = resp.headers.value('location');
      if (code >= 300 &&
          code < 400 &&
          location != null &&
          location.isNotEmpty) {
        final next = upgradeCasUrl(current.resolve(location));
        final crossOrigin = !_sameOrigin(current, next);
        if (crossOrigin) {
          currentExtraHeaders.removeWhere(
            (name, _) => const {
              'authorization',
              'proxy-authorization',
              'referer',
            }.contains(name.toLowerCase()),
          );
        }
        current = next;
        currentMethod = 'GET';
        body = null;
        currentJson = null;
        currentReferer = crossOrigin ? null : current.toString();
        continue;
      }
      return resp;
    }
    return last!;
  }

  void _absorb(Response<dynamic> resp) {
    final raw = resp.headers.map['set-cookie'];
    if (raw == null || raw.isEmpty) {
      return;
    }
    final uri = resp.realUri;
    for (final line in raw) {
      jar.absorbSetCookie(uri, line);
    }
  }

  static String? _extractError(String html) {
    final match = _errorMessagePattern.firstMatch(html);
    final text = match?.group(1)?.trim();
    return (text == null || text.isEmpty) ? null : text;
  }
}
