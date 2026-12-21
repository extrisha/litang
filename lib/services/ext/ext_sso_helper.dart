import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show debugPrint;

import '../../data/auth/cas_client.dart';
import '../../data/auth/jwgl_auth.dart';
import '../../data/ext/ext_models.dart';
import '../../data/http/api_client.dart';

/// 通用受控单点登录票据交换结果。
typedef ExtSsoExchangeResult = ({
  bool matched,
  String? callbackUrl,
  bool needsWebAuth,
  String? reason,
});

/// 通用受控单点登录（CAS）辅助器：复用本机已保存的统一身份认证会话或凭据，
/// 为声明白名单域名的插件完成无感重定向换票，绝不向插件暴露密码、TGT 或底层 Cookie。
class ExtSsoHelper {
  ExtSsoHelper._();

  static Future<void>? _exchangeTail;
  static int _cacheGeneration = 0;
  static String _cachedUsername = '';
  static final List<CasCookie> _cachedAuthCookies = <CasCookie>[];

  /// 清空进程内缓存的 CAS 会话 Cookie（用于登出、切号或测试重置）。
  static void clearCachedCookies() {
    _cacheGeneration++;
    _cachedUsername = '';
    _cachedAuthCookies.clear();
  }

  static Future<T> _enqueue<T>(Future<T> Function() action) {
    final prev = _exchangeTail;
    final completer = Completer<void>();
    final tail = completer.future;
    _exchangeTail = tail;
    return (prev == null
            ? Future<T>.sync(action)
            : prev.then((_) => action(), onError: (_) => action()))
        .whenComplete(() {
          if (identical(_exchangeTail, tail)) _exchangeTail = null;
          if (!completer.isCompleted) completer.complete();
        });
  }

  static bool isUsstHost(String host) {
    final lower = host.trim().toLowerCase();
    return lower == 'usst.edu.cn' || lower.endsWith('.usst.edu.cn');
  }

  static Uri _normalizePrefixUri(Uri uri) {
    final scheme = uri.scheme.toLowerCase();
    final host = uri.host.toLowerCase();
    final dropPort =
        (scheme == 'https' && uri.port == 443) ||
        (scheme == 'http' && uri.port == 80);
    return Uri(
      scheme: scheme,
      userInfo: uri.userInfo,
      host: host,
      port: dropPort ? null : (uri.hasPort ? uri.port : null),
      path: uri.path,
      query: uri.hasQuery ? uri.query : null,
      fragment: uri.hasFragment ? uri.fragment : null,
    );
  }

  static bool matchesCallbackPrefix(Uri uri, String callbackPrefix) {
    final trimmed = callbackPrefix.trim();
    if (trimmed.isEmpty) return false;
    final prefixUri = Uri.tryParse(trimmed);
    if (prefixUri == null ||
        !prefixUri.hasScheme ||
        prefixUri.userInfo.isNotEmpty ||
        uri.userInfo.isNotEmpty) {
      return false;
    }
    final normUri = _normalizePrefixUri(uri);
    final normPrefix = _normalizePrefixUri(prefixUri);
    if (normUri.scheme != normPrefix.scheme ||
        normUri.host != normPrefix.host ||
        normUri.port != normPrefix.port ||
        ((normPrefix.scheme == 'http' || normPrefix.scheme == 'https') &&
            normPrefix.host.isEmpty)) {
      return false;
    }
    final path = normPrefix.path;
    if (path.isNotEmpty && path != '/') {
      if (path.endsWith('/')) {
        if (!normUri.path.startsWith(path)) return false;
      } else if (normUri.path != path && !normUri.path.startsWith('$path/')) {
        return false;
      }
    }
    if (normPrefix.query.isNotEmpty) {
      try {
        final query = normUri.queryParametersAll;
        for (final entry in normPrefix.queryParametersAll.entries) {
          final values = query[entry.key];
          if (values == null || !entry.value.every(values.contains)) {
            return false;
          }
        }
      } on FormatException {
        return false;
      }
    }
    return normPrefix.fragment.isEmpty ||
        normUri.fragment == normPrefix.fragment;
  }

  static bool isAllowedNavigationUri(Uri uri, Set<String> allowedHosts) {
    final scheme = uri.scheme.toLowerCase();
    if (scheme == 'about' && uri.path.toLowerCase() == 'blank') return true;
    if (scheme != 'https' && scheme != 'http') return false;
    if (uri.userInfo.isNotEmpty) return false;
    final host = uri.host.toLowerCase();
    if (scheme == 'http' && !isUsstHost(host)) return false;
    return isUsstHost(host) || ExtPackage.isHostAllowed(host, allowedHosts);
  }

  static bool _isTrustedCasLoginUri(Uri uri) {
    if (uri.scheme.toLowerCase() != 'https') return false;
    return isUsstHost(uri.host) &&
        uri.path.toLowerCase().contains('authserver');
  }

  static bool _isTrustedCasOAuthUri(Uri uri) {
    return _isTrustedCasLoginUri(uri) &&
        uri.path.toLowerCase().contains('oauth');
  }

  static String _unescapeHtmlAttr(String raw) {
    return raw
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>');
  }

  static Map<String, String> _parseHtmlAttributes(String rawAttrs) {
    final attrs = <String, String>{};
    final attrPattern = RegExp(
      r'''([a-zA-Z_:][-a-zA-Z0-9_:.]*)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'=<>`]+)))?''',
    );
    for (final m in attrPattern.allMatches(rawAttrs)) {
      final name = (m.group(1) ?? '').trim().toLowerCase();
      if (name.isEmpty) continue;
      final rawVal = m.group(2) ?? m.group(3) ?? m.group(4) ?? '';
      attrs[name] = _unescapeHtmlAttr(rawVal);
    }
    return attrs;
  }

  static ({Uri actionUri, List<MapEntry<String, String>> fields})?
  _parseOAuthConsentForm(Uri baseUri, String html) {
    if (!_isTrustedCasOAuthUri(baseUri)) return null;
    final formPattern = RegExp(
      r'<form\b([^>]*)>([\s\S]*?)</form>',
      caseSensitive: false,
    );
    final inputPattern = RegExp(r'<input\b([^>]*)>', caseSensitive: false);

    for (final formMatch in formPattern.allMatches(html)) {
      final formAttrs = _parseHtmlAttributes(formMatch.group(1) ?? '');
      final method = (formAttrs['method'] ?? '').trim().toLowerCase();
      final actionRaw = (formAttrs['action'] ?? '').trim();
      if (method != 'post' || actionRaw.isEmpty) continue;

      Uri actionUri;
      try {
        actionUri = upgradeCasUrl(baseUri.resolve(actionRaw));
      } catch (_) {
        continue;
      }
      if (!_isTrustedCasOAuthUri(actionUri)) continue;

      final body = formMatch.group(2) ?? '';
      final fields = <MapEntry<String, String>>[];
      var hasPasswordInput = false;

      for (final inputMatch in inputPattern.allMatches(body)) {
        final attrs = _parseHtmlAttributes(inputMatch.group(1) ?? '');
        final type = (attrs['type'] ?? 'text').trim().toLowerCase();
        final name = (attrs['name'] ?? '').trim();
        if (type == 'password' || name.toLowerCase() == 'password') {
          hasPasswordInput = true;
          break;
        }
        if (attrs.containsKey('disabled') || name.isEmpty) continue;
        if (type == 'submit' ||
            type == 'button' ||
            type == 'reset' ||
            type == 'image' ||
            type == 'file') {
          continue;
        }
        if (type == 'checkbox' || type == 'radio') {
          if (!attrs.containsKey('checked')) continue;
          final val = attrs.containsKey('value')
              ? (attrs['value'] ?? '')
              : 'on';
          fields.add(MapEntry<String, String>(name, val));
          continue;
        }
        fields.add(MapEntry<String, String>(name, attrs['value'] ?? ''));
      }

      if (hasPasswordInput) continue;
      return (actionUri: actionUri, fields: fields);
    }
    return null;
  }

  static String _encodeFormFields(List<MapEntry<String, String>> fields) {
    return fields
        .map(
          (e) =>
              '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}',
        )
        .join('&');
  }

  static Future<ExtSsoExchangeResult> exchangeSso({
    required Uri authorizeUri,
    required String callbackPrefix,
    required Set<String> allowedHosts,
    Dio? dio,
    JwglAuth? jwgl,
    Duration timeout = const Duration(seconds: 30),
  }) {
    final deadline = DateTime.now().add(timeout);
    final auth = jwgl ?? JwglAuth.instance;
    final cacheGen = _cacheGeneration;
    final initialAccount = auth.activeAccount;
    final initialAuthGen = auth.isLoggedIn ? auth.generation : null;
    final initialClient = auth.client;
    var authGen = auth.generation;
    var capturedClient = auth.client;
    var capturedAccount = initialAccount;
    var authChanged = false;
    bool isSessionValid() =>
        !authChanged &&
        cacheGen == _cacheGeneration &&
        authGen == auth.generation &&
        capturedAccount == auth.activeAccount &&
        (capturedClient == null || identical(auth.client, capturedClient));

    const sessionChangedResult = (
      matched: false,
      callbackUrl: null,
      needsWebAuth: false,
      reason: 'session_changed',
    );
    const timeoutResult = (
      matched: false,
      callbackUrl: null,
      needsWebAuth: true,
      reason: 'timeout',
    );
    return _enqueue<ExtSsoExchangeResult>(() async {
      final remaining = deadline.difference(DateTime.now());
      if (remaining <= Duration.zero) return timeoutResult;
      authChanged =
          cacheGen != _cacheGeneration ||
          (initialAccount.isNotEmpty && auth.activeAccount != initialAccount) ||
          (initialAuthGen != null && auth.generation != initialAuthGen) ||
          (initialClient != null && !identical(auth.client, initialClient));
      if (authChanged) return sessionChangedResult;
      authGen = auth.generation;
      capturedClient = auth.client;
      capturedAccount = auth.activeAccount;
      final clientDio = dio ?? ApiClient.dio;
      final cancelToken = CancelToken();
      final timer = Timer(remaining, () => cancelToken.cancel('timeout'));

      void checkSession() {
        if (!isSessionValid()) cancelToken.cancel('session_changed');
        if (cancelToken.isCancelled) throw cancelToken.cancelError!;
      }

      Future<ExtSsoExchangeResult> run() async {
        try {
          final local = await auth.loadLocalSession();
          if (cancelToken.isCancelled) return timeoutResult;
          if (!isSessionValid()) return sessionChangedResult;
          if (!auth.isLoggedIn &&
              local == null &&
              auth.activeAccount.isNotEmpty) {
            await auth.restore();
            if (cancelToken.isCancelled) return timeoutResult;
            authChanged =
                (initialAccount.isNotEmpty &&
                    auth.activeAccount != initialAccount) ||
                (initialAuthGen != null && auth.generation != initialAuthGen) ||
                (capturedClient != null &&
                    !identical(auth.client, capturedClient));
            authGen = auth.generation;
            capturedClient = auth.client;
            capturedAccount = auth.activeAccount;
            if (!isSessionValid()) return sessionChangedResult;
          }

          final existingClient = capturedClient;
          final localUser = local?.username.trim() ?? '';
          final username = auth.savedUsername.isNotEmpty
              ? auth.savedUsername
              : (localUser.isNotEmpty ? localUser : auth.activeAccount);
          final password = (auth.savedPassword?.isNotEmpty ?? false)
              ? auth.savedPassword
              : local?.password;

          final cachedCookies =
              username.trim().isNotEmpty && _cachedUsername == username.trim()
              ? _cachedAuthCookies
              : null;
          final hasPassword =
              username.isNotEmpty && password != null && password.isNotEmpty;

          final previewJar = CasCookieJar();
          _seedWorkingJar(
            previewJar,
            localCookies: local?.cookies,
            cachedCookies: cachedCookies,
            liveCookies: existingClient?.jar.cookies,
          );
          final hadSeededCookies = previewJar.cookies.isNotEmpty;

          void syncCookies(CasCookieJar workingJar) {
            if (!isSessionValid() ||
                cancelToken.isCancelled ||
                !DateTime.now().isBefore(deadline)) {
              return;
            }
            _syncAuthserverCookies(
              auth,
              capturedClient,
              username,
              workingJar,
              cacheGen: cacheGen,
              authGen: authGen,
              capturedAccount: capturedAccount,
            );
          }

          if (existingClient == null && !hadSeededCookies && !hasPassword) {
            debugPrint('[ext_sso] fallback_web_auth: no_credentials');
            return (
              matched: false,
              callbackUrl: null,
              needsWebAuth: true,
              reason: 'no_credentials',
            );
          }

          final first = await _exchangeOnce(
            clientDio: clientDio,
            syncCookies: syncCookies,
            checkSession: checkSession,
            cancelToken: cancelToken,
            existingClient: existingClient,
            username: username,
            password: password,
            localCookies: local?.cookies,
            cachedCookies: cachedCookies,
            authorizeUri: authorizeUri,
            callbackPrefix: callbackPrefix,
            allowedHosts: allowedHosts,
            useSeededCookies: true,
          );
          if (!isSessionValid()) return sessionChangedResult;
          if (first.matched ||
              !hasPassword ||
              first.reason == 'captcha_required' ||
              first.reason == 'network_error' ||
              first.reason == 'timeout' ||
              !hadSeededCookies) {
            return first;
          }

          // 旧 Cookie 可能导致中间态异常，清理后用保存凭据重新走一遍干净会话
          final second = await _exchangeOnce(
            clientDio: clientDio,
            syncCookies: syncCookies,
            checkSession: checkSession,
            cancelToken: cancelToken,
            existingClient: existingClient,
            username: username,
            password: password,
            localCookies: local?.cookies,
            cachedCookies: cachedCookies,
            authorizeUri: authorizeUri,
            callbackPrefix: callbackPrefix,
            allowedHosts: allowedHosts,
            useSeededCookies: false,
          );
          return isSessionValid() ? second : sessionChangedResult;
        } catch (e) {
          if (!isSessionValid()) return sessionChangedResult;
          // 静默回退到交互式网页授权
          debugPrint('[ext_sso] 静默换票回退网页授权: ${e.runtimeType}');
          return (
            matched: false,
            callbackUrl: null,
            needsWebAuth: true,
            reason: cancelToken.isCancelled ? 'timeout' : 'network_error',
          );
        }
      }

      try {
        // 本地会话读取也计入总预算；迟到任务在 await 后检查取消，禁止继续请求。
        final result = await Future.any<ExtSsoExchangeResult>([
          run(),
          cancelToken.whenCancel.then((_) => timeoutResult),
        ]);
        if (!isSessionValid()) return sessionChangedResult;
        if (!DateTime.now().isBefore(deadline)) {
          cancelToken.cancel('timeout');
          return timeoutResult;
        }
        return result;
      } finally {
        timer.cancel();
      }
    }).timeout(timeout, onTimeout: () => timeoutResult);
  }

  static Future<ExtSsoExchangeResult> _exchangeOnce({
    required Dio clientDio,
    required void Function(CasCookieJar) syncCookies,
    required void Function() checkSession,
    required CancelToken cancelToken,
    required CasClient? existingClient,
    required String username,
    required String? password,
    required List<CasCookie>? localCookies,
    required List<CasCookie>? cachedCookies,
    required Uri authorizeUri,
    required String callbackPrefix,
    required Set<String> allowedHosts,
    required bool useSeededCookies,
  }) async {
    try {
      checkSession();
      final workingJar = CasCookieJar();
      if (useSeededCookies) {
        _seedWorkingJar(
          workingJar,
          localCookies: localCookies,
          cachedCookies: cachedCookies,
          liveCookies: existingClient?.jar.cookies,
        );
      }

      final hasPassword =
          username.isNotEmpty && password != null && password.isNotEmpty;

      final firstHop = await _followRedirects(
        clientDio,
        workingJar,
        startUri: authorizeUri,
        callbackPrefix: callbackPrefix,
        allowedHosts: allowedHosts,
        cancelToken: cancelToken,
        checkSession: checkSession,
      );
      checkSession();
      if (firstHop.callbackUrl != null) {
        checkSession();
        syncCookies(workingJar);
        return (
          matched: true,
          callbackUrl: firstHop.callbackUrl,
          needsWebAuth: false,
          reason: null,
        );
      }

      if (!hasPassword || !firstHop.canSubmitCasForm) {
        final reason = !hasPassword ? 'no_password' : 'cannot_submit_cas_form';
        debugPrint('[ext_sso] fallback_web_auth: $reason');
        return (
          matched: false,
          callbackUrl: null,
          needsWebAuth: true,
          reason: reason,
        );
      }

      final loginUri = firstHop.landingUri!;
      final loginHtml = firstHop.body ?? '';
      final tokens = CasTokens.parse(loginHtml);
      if (tokens == null) {
        debugPrint('[ext_sso] fallback_web_auth: cas_tokens_missing');
        return (
          matched: false,
          callbackUrl: null,
          needsWebAuth: true,
          reason: 'cas_tokens_missing',
        );
      }

      final needsCaptcha = await _needCasCaptcha(
        clientDio,
        workingJar,
        loginUri,
        username,
        cancelToken,
      );
      checkSession();
      if (needsCaptcha) {
        debugPrint('[ext_sso] fallback_web_auth: captcha_required');
        return (
          matched: false,
          callbackUrl: null,
          needsWebAuth: true,
          reason: 'captcha_required',
        );
      }

      // 旧 CASTGC 已失效才落到登录表单页，提交前清掉旧票据但保留本次新会话 JSESSIONID
      workingJar.cookies.removeWhere((c) {
        final upper = c.name.toUpperCase();
        return (upper == 'CASTGC' ||
                upper == 'CASPRIVACY' ||
                upper == 'IPLANETDIRECTORYPRO') &&
            c.matchesHost(loginUri.host);
      });

      final postUri = _resolveCasFormAction(loginUri, loginHtml);
      final form = <String, String>{
        ...CasClient.parseHiddenFields(loginHtml),
        'username': username.trim(),
        'password': password,
        'lt': tokens.lt,
        'dllt': 'userNamePasswordLogin',
        'execution': tokens.execution,
        '_eventId': tokens.eventId,
        'rmShown': '1',
      };

      final postCookie = workingJar.headerFor(postUri);
      final postResp = await clientDio.postUri<String>(
        postUri,
        cancelToken: cancelToken,
        data: form,
        options: Options(
          followRedirects: false,
          responseType: ResponseType.plain,
          contentType: Headers.formUrlEncodedContentType,
          extra: const <String, dynamic>{'skipRetry': true},
          headers: <String, String>{
            'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
            'Accept-Language': 'zh-CN,zh;q=0.9',
            'Referer': loginUri.toString(),
            'User-Agent': CasClient.userAgent,
            'Cookie': ?postCookie,
          },
        ),
      );
      checkSession();
      _absorbJarCookies(workingJar, postUri, postResp);

      final postCode = postResp.statusCode ?? 0;
      final postLoc = postResp.headers.value('location');
      if (postCode < 300 ||
          postCode >= 400 ||
          postLoc == null ||
          postLoc.isEmpty) {
        debugPrint(
          '[ext_sso] fallback_web_auth: cas_post_non_redirect($postCode)',
        );
        return (
          matched: false,
          callbackUrl: null,
          needsWebAuth: true,
          reason: 'cas_post_non_redirect',
        );
      }

      final next = postUri.resolve(postLoc);
      final matchedNext = _matchCallbackUri(next, callbackPrefix);
      if (matchedNext != null) {
        checkSession();
        syncCookies(workingJar);
        return (
          matched: true,
          callbackUrl: matchedNext,
          needsWebAuth: false,
          reason: null,
        );
      }
      if (!isAllowedNavigationUri(next, allowedHosts)) {
        debugPrint('[ext_sso] fallback_web_auth: redirect_disallowed');
        return (
          matched: false,
          callbackUrl: null,
          needsWebAuth: true,
          reason: 'redirect_disallowed',
        );
      }

      final secondHop = await _followRedirects(
        clientDio,
        workingJar,
        startUri: upgradeCasUrl(next),
        callbackPrefix: callbackPrefix,
        allowedHosts: allowedHosts,
        cancelToken: cancelToken,
        checkSession: checkSession,
      );
      checkSession();
      if (secondHop.callbackUrl != null) {
        checkSession();
        syncCookies(workingJar);
        return (
          matched: true,
          callbackUrl: secondHop.callbackUrl,
          needsWebAuth: false,
          reason: null,
        );
      }
      debugPrint('[ext_sso] fallback_web_auth: callback_unmatched');
      return (
        matched: false,
        callbackUrl: null,
        needsWebAuth: true,
        reason: 'callback_unmatched',
      );
    } catch (e) {
      debugPrint('[ext_sso] 静默换票回退网页授权: ${e.runtimeType}');
      return (
        matched: false,
        callbackUrl: null,
        needsWebAuth: true,
        reason: cancelToken.isCancelled ? 'timeout' : 'network_error',
      );
    }
  }

  static String? _matchCallbackUri(Uri uri, String callbackPrefix) {
    if (matchesCallbackPrefix(uri, callbackPrefix)) {
      return uri.toString();
    }
    if (isUsstHost(uri.host)) {
      final upgraded = upgradeCasUrl(uri);
      if (matchesCallbackPrefix(upgraded, callbackPrefix)) {
        return upgraded.toString();
      }
    }
    return null;
  }

  static Future<
    ({
      String? callbackUrl,
      Uri? landingUri,
      String? body,
      bool canSubmitCasForm,
    })
  >
  _followRedirects(
    Dio dio,
    CasCookieJar jar, {
    required Uri startUri,
    required String callbackPrefix,
    required Set<String> allowedHosts,
    required CancelToken cancelToken,
    required void Function() checkSession,
  }) async {
    var current = startUri;
    var submittedOAuthConsent = false;
    for (var hop = 0; hop < 12; hop++) {
      checkSession();
      final cookie = jar.headerFor(current);
      final resp = await dio.getUri<String>(
        current,
        cancelToken: cancelToken,
        options: Options(
          followRedirects: false,
          responseType: ResponseType.plain,
          extra: const <String, dynamic>{'skipRetry': true},
          headers: <String, String>{
            'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
            'Accept-Language': 'zh-CN,zh;q=0.9',
            'User-Agent': CasClient.userAgent,
            'Cookie': ?cookie,
          },
        ),
      );
      checkSession();
      _absorbJarCookies(jar, current, resp);
      final code = resp.statusCode ?? 0;
      final location = resp.headers.value('location');
      if (code >= 300 &&
          code < 400 &&
          location != null &&
          location.isNotEmpty) {
        final next = current.resolve(location);
        final matchedNext = _matchCallbackUri(next, callbackPrefix);
        if (matchedNext != null) {
          return (
            callbackUrl: matchedNext,
            landingUri: next,
            body: null,
            canSubmitCasForm: false,
          );
        }
        if (!isAllowedNavigationUri(next, allowedHosts)) {
          return (
            callbackUrl: null,
            landingUri: next,
            body: null,
            canSubmitCasForm: false,
          );
        }
        current = upgradeCasUrl(next);
        continue;
      }
      if (code == 200 && _isTrustedCasLoginUri(current)) {
        final body = resp.data ?? '';
        if (CasTokens.parse(body) == null) {
          final htmlRedirect = _extractHtmlRedirect(current, body);
          if (htmlRedirect != null) {
            final matchedHtml = _matchCallbackUri(htmlRedirect, callbackPrefix);
            if (matchedHtml != null) {
              return (
                callbackUrl: matchedHtml,
                landingUri: htmlRedirect,
                body: null,
                canSubmitCasForm: false,
              );
            }
            if (!isAllowedNavigationUri(htmlRedirect, allowedHosts)) {
              return (
                callbackUrl: null,
                landingUri: htmlRedirect,
                body: null,
                canSubmitCasForm: false,
              );
            }
            current = upgradeCasUrl(htmlRedirect);
            continue;
          }

          if (!submittedOAuthConsent && _isTrustedCasOAuthUri(current)) {
            final consentForm = _parseOAuthConsentForm(current, body);
            if (consentForm != null) {
              submittedOAuthConsent = true;
              final origin =
                  '${current.scheme}://${current.host}${current.hasPort ? ':${current.port}' : ''}';
              final postCookie = jar.headerFor(consentForm.actionUri);
              final postResp = await dio.postUri<String>(
                consentForm.actionUri,
                cancelToken: cancelToken,
                data: _encodeFormFields(consentForm.fields),
                options: Options(
                  followRedirects: false,
                  responseType: ResponseType.plain,
                  contentType: Headers.formUrlEncodedContentType,
                  extra: const <String, dynamic>{'skipRetry': true},
                  headers: <String, String>{
                    'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
                    'Accept-Language': 'zh-CN,zh;q=0.9',
                    'Origin': origin,
                    'Referer': current.toString(),
                    'User-Agent': CasClient.userAgent,
                    'Cookie': ?postCookie,
                  },
                ),
              );
              checkSession();
              _absorbJarCookies(jar, consentForm.actionUri, postResp);
              final postCode = postResp.statusCode ?? 0;
              final postLoc = postResp.headers.value('location');
              if (postCode >= 300 &&
                  postCode < 400 &&
                  postLoc != null &&
                  postLoc.isNotEmpty) {
                final next = consentForm.actionUri.resolve(postLoc);
                final matchedNext = _matchCallbackUri(next, callbackPrefix);
                if (matchedNext != null) {
                  return (
                    callbackUrl: matchedNext,
                    landingUri: next,
                    body: null,
                    canSubmitCasForm: false,
                  );
                }
                if (!isAllowedNavigationUri(next, allowedHosts)) {
                  return (
                    callbackUrl: null,
                    landingUri: next,
                    body: null,
                    canSubmitCasForm: false,
                  );
                }
                current = upgradeCasUrl(next);
                continue;
              }
              if (postCode == 200) {
                final postBody = postResp.data ?? '';
                final postHtmlRedirect = _extractHtmlRedirect(
                  consentForm.actionUri,
                  postBody,
                );
                if (postHtmlRedirect != null) {
                  final matchedHtml = _matchCallbackUri(
                    postHtmlRedirect,
                    callbackPrefix,
                  );
                  if (matchedHtml != null) {
                    return (
                      callbackUrl: matchedHtml,
                      landingUri: postHtmlRedirect,
                      body: null,
                      canSubmitCasForm: false,
                    );
                  }
                  if (!isAllowedNavigationUri(postHtmlRedirect, allowedHosts)) {
                    return (
                      callbackUrl: null,
                      landingUri: postHtmlRedirect,
                      body: null,
                      canSubmitCasForm: false,
                    );
                  }
                  current = upgradeCasUrl(postHtmlRedirect);
                  continue;
                }
                return (
                  callbackUrl: null,
                  landingUri: consentForm.actionUri,
                  body: postBody,
                  canSubmitCasForm: false,
                );
              }
              return (
                callbackUrl: null,
                landingUri: consentForm.actionUri,
                body: postResp.data,
                canSubmitCasForm: false,
              );
            }
          }
        }
        return (
          callbackUrl: null,
          landingUri: current,
          body: body,
          canSubmitCasForm: true,
        );
      }
      break;
    }
    return (
      callbackUrl: null,
      landingUri: current,
      body: null,
      canSubmitCasForm: false,
    );
  }

  static Uri? _extractHtmlRedirect(Uri baseUri, String html) {
    final metaMatch = RegExp(
      r'''<meta\b[^>]*http-equiv\s*=\s*["']refresh["'][^>]*content\s*=\s*["'][^"']*url\s*=\s*([^"';\s>]+)''',
      caseSensitive: false,
    ).firstMatch(html);
    final metaRaw = metaMatch?.group(1)?.replaceAll('&amp;', '&').trim() ?? '';
    if (metaRaw.isNotEmpty) {
      try {
        return baseUri.resolve(metaRaw);
      } catch (_) {}
    }

    final jsMatch = RegExp(
      r'''(?:window\.)?location(?:\.href)?\s*=\s*["']([^"']+)["']|location\.replace\(\s*["']([^"']+)["']\s*\)''',
      caseSensitive: false,
    ).firstMatch(html);
    final jsRaw = (jsMatch?.group(1) ?? jsMatch?.group(2) ?? '')
        .replaceAll('&amp;', '&')
        .trim();
    if (jsRaw.isNotEmpty) {
      try {
        return baseUri.resolve(jsRaw);
      } catch (_) {}
    }
    return null;
  }

  static Uri _resolveCasFormAction(Uri loginUri, String html) {
    final actionAttr = RegExp(
      r'''\baction\s*=\s*["']([^"']+)["']''',
      caseSensitive: false,
    );
    final casFormMatch = RegExp(
      r'''<form\b[^>]*\bid\s*=\s*["']casLoginForm["'][^>]*>''',
      caseSensitive: false,
    ).firstMatch(html);
    String? raw = casFormMatch != null
        ? actionAttr.firstMatch(casFormMatch.group(0)!)?.group(1)
        : null;
    raw ??= RegExp(
      r'''<form\b[^>]*\baction\s*=\s*["']([^"']+)["']''',
      caseSensitive: false,
    ).firstMatch(html)?.group(1);

    final normalized = raw?.replaceAll('&amp;', '&').trim() ?? '';
    if (normalized.isEmpty) return loginUri;
    try {
      final candidate = upgradeCasUrl(loginUri.resolve(normalized));
      if (!_isTrustedCasLoginUri(candidate)) return loginUri;
      final candidateLowerPath = candidate.path.toLowerCase();
      final loginLowerPath = loginUri.path.toLowerCase();
      if (!candidateLowerPath.contains(';jsessionid=') &&
          loginLowerPath.startsWith('$candidateLowerPath;jsessionid=')) {
        return candidate.replace(path: loginUri.path);
      }
      return candidate;
    } catch (_) {
      return loginUri;
    }
  }

  static Future<bool> _needCasCaptcha(
    Dio dio,
    CasCookieJar jar,
    Uri loginUri,
    String username,
    CancelToken cancelToken,
  ) async {
    try {
      final uri = Uri(
        scheme: 'https',
        host: loginUri.host,
        path: '/authserver/needCaptcha.html',
        queryParameters: <String, String>{'username': username.trim()},
      );
      final cookie = jar.headerFor(uri);
      final resp = await dio.getUri<String>(
        uri,
        cancelToken: cancelToken,
        options: Options(
          followRedirects: false,
          responseType: ResponseType.plain,
          extra: const <String, dynamic>{'skipRetry': true},
          headers: <String, String>{
            'Accept': 'text/plain, */*; q=0.01',
            'User-Agent': CasClient.userAgent,
            'Cookie': ?cookie,
          },
        ),
      );
      _absorbJarCookies(jar, uri, resp);
      if ((resp.statusCode ?? 0) != 200) return false;
      return (resp.data ?? '').toLowerCase().contains('true');
    } catch (e) {
      if (cancelToken.isCancelled) rethrow;
      debugPrint('[ext_sso] 检查验证码状态失败: ${e.runtimeType}');
      return false;
    }
  }

  static void _absorbJarCookies(
    CasCookieJar jar,
    Uri from,
    Response<dynamic> resp,
  ) {
    final setCookies = resp.headers['set-cookie'];
    if (setCookies == null) return;
    for (final line in setCookies) {
      jar.absorbSetCookie(from, line);
    }
  }

  static bool _isEphemeralSessionCookie(String name) {
    switch (name.trim().toLowerCase()) {
      case 'jsessionid':
      case 'casprivacy':
      case 'route':
      case 'serverid':
      case 'auth_session_id':
      case 'auth_session_id_legacy':
      case 'kc_restart':
        return true;
      default:
        return false;
    }
  }

  static void _seedWorkingJar(
    CasCookieJar workingJar, {
    List<CasCookie>? localCookies,
    List<CasCookie>? cachedCookies,
    List<CasCookie>? liveCookies,
  }) {
    void mergeAll(List<CasCookie>? list) {
      if (list == null || list.isEmpty) return;
      for (final c in list) {
        if (_isEphemeralSessionCookie(c.name)) continue;
        workingJar.cookies.removeWhere(
          (old) =>
              old.name == c.name &&
              old.domain == c.domain &&
              old.path == c.path,
        );
        workingJar.cookies.add(c);
      }
    }

    mergeAll(localCookies);
    mergeAll(cachedCookies);
    mergeAll(liveCookies);
  }

  static void _syncAuthserverCookies(
    JwglAuth auth,
    CasClient? client,
    String username,
    CasCookieJar workingJar, {
    required int cacheGen,
    required int authGen,
    required String capturedAccount,
  }) {
    if (cacheGen != _cacheGeneration ||
        authGen != auth.generation ||
        capturedAccount != auth.activeAccount) {
      return;
    }
    final trimmed = username.trim();
    if (trimmed.isNotEmpty) {
      if (_cachedUsername != trimmed) {
        _cachedUsername = trimmed;
        _cachedAuthCookies.clear();
      }
      for (final c in workingJar.cookies) {
        if (!isUsstHost(c.domain) || _isEphemeralSessionCookie(c.name)) {
          continue;
        }
        _cachedAuthCookies.removeWhere(
          (old) =>
              old.name == c.name &&
              old.domain == c.domain &&
              old.path == c.path,
        );
        _cachedAuthCookies.add(c);
      }
    }

    if (client == null ||
        !identical(auth.client, client) ||
        trimmed.isEmpty ||
        auth.activeAccount != trimmed) {
      return;
    }
    for (final c in workingJar.cookies) {
      if (!isUsstHost(c.domain) || _isEphemeralSessionCookie(c.name)) {
        continue;
      }
      client.jar.cookies.removeWhere(
        (old) =>
            old.name == c.name && old.domain == c.domain && old.path == c.path,
      );
      client.jar.cookies.add(c);
    }
  }
}
