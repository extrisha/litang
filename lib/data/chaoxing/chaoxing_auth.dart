import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../cache_store.dart';

import '../auth/cas_client.dart';
import '../auth/jwgl_auth.dart';
import 'chaoxing_client.dart';
import 'chaoxing_sso.dart';
import 'web_cookie_bridge.dart';

/// 学习通本地会话（只存 cookie，不存密码）。
class ChaoxingStoredSession {
  const ChaoxingStoredSession({
    required this.cookies,
    required this.savedAt,
    this.boundUser = '',
  });

  final List<CasCookie> cookies;
  final DateTime savedAt;
  final String boundUser;
}

/// 学习通凭据存储（Keystore / Keychain）。
class ChaoxingSessionStore {
  static const String _key = 'usst_chaoxing_session_v2';
  static const FlutterSecureStorage _storage = kDefaultSecureStorage;

  Future<void> save(ChaoxingClient client, {String boundUser = ''}) async {
    try {
      final payload = jsonEncode(<String, dynamic>{
        'savedAt': DateTime.now().toIso8601String(),
        if (boundUser.isNotEmpty) 'username': boundUser,
        'cookies': client.jar.cookies.map((c) => c.toJson()).toList(),
      });
      await _storage.write(key: _key, value: payload);
    } catch (_) {
      // 存储失败不影响本次登录
    }
  }

  Future<ChaoxingStoredSession?> load() async {
    try {
      final raw = await _storage.read(key: _key);
      if (raw == null || raw.isEmpty) return null;
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return ChaoxingStoredSession(
        cookies: (map['cookies'] as List<dynamic>? ?? <dynamic>[])
            .map((e) => CasCookie.fromJson(e as Map<String, dynamic>))
            .toList(),
        savedAt:
            DateTime.tryParse(map['savedAt'] as String? ?? '') ??
            DateTime.now(),
        boundUser: (map['username'] as String? ?? '').trim(),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> clear() async {
    try {
      await _storage.delete(key: _key);
    } catch (_) {
      // ignore
    }
  }
}

/// 学习通全局登录态。
///
/// 登录走内嵌网页（见 `ChaoxingLoginPage`）：优先复用教务 CAS 做 SSO，
/// 失败再走超星官方机构登录页；登完只把 cookie 读回来。
/// 这样既不用复现对方的密码加密，也不用在本地保存学习通密码。
class ChaoxingAuth extends ChangeNotifier {
  ChaoxingAuth._()
    : _store = ChaoxingSessionStore(),
      _jwgl = JwglAuth.instance,
      _clearWebCookies = WebCookieBridge.clear,
      _clientFactory = ((cookies) => ChaoxingClient(initialCookies: cookies)),
      _ttl = _sessionTtl;

  @visibleForTesting
  ChaoxingAuth.forTesting({
    ChaoxingSessionStore? store,
    JwglAuth? jwgl,
    Future<void> Function()? clearWebCookies,
    ChaoxingClient Function(List<CasCookie>)? clientFactory,
    Duration sessionTtl = _sessionTtl,
  }) : _store = store ?? ChaoxingSessionStore(),
       _jwgl = jwgl ?? JwglAuth.instance,
       _clearWebCookies = clearWebCookies ?? WebCookieBridge.clear,
       _clientFactory =
           clientFactory ??
           ((cookies) => ChaoxingClient(initialCookies: cookies)),
       _ttl = sessionTtl;

  static final ChaoxingAuth instance = ChaoxingAuth._();

  final ChaoxingSessionStore _store;
  final JwglAuth _jwgl;
  final Future<void> Function() _clearWebCookies;
  final ChaoxingClient Function(List<CasCookie>) _clientFactory;
  final Duration _ttl;

  ChaoxingClient? _client;
  bool _restored = false;
  DateTime? _checkedAt;
  String? _boundUser;
  int _generation = 0;
  Future<bool>? _ensureInFlight;
  Future<bool>? _casLoginInFlight;
  Future<void>? _restoreInFlight;
  Future<void>? _storageTail;
  bool _sessionUnavailable = false;

  bool _isCurrent(int gen, String account) =>
      gen == _generation && account == _jwgl.activeAccount;

  Future<void> _persist(Future<void> Function() operation) {
    Future<void> run() async {
      try {
        await operation();
      } catch (e) {
        debugPrint('[ChaoxingAuth] 凭证存储失败: ${e.runtimeType}');
      }
    }

    final previous = _storageTail;
    late final Future<void> pending;
    pending = (previous == null ? run() : previous.then((_) => run()))
        .whenComplete(() {
          if (identical(_storageTail, pending)) _storageTail = null;
        });
    _storageTail = pending;
    return pending;
  }

  Future<void> _clearStored(int gen, String account) => _persist(() async {
    if (_isCurrent(gen, account)) await _store.clear();
  });

  static String _cookieSnapshot(List<CasCookie> cookies) {
    final values = cookies.map((c) => jsonEncode(c.toJson())).toList()..sort();
    return jsonEncode(values);
  }

  /// 刷新流程里会多次 ensureSession；15 秒内不重复请求 i.chaoxing.com。
  static const Duration _sessionTtl = Duration(seconds: 15);

  bool get isLoggedIn => _client != null;

  ChaoxingClient? get client => _client;

  /// 网页登录回来的 cookie → 建客户端。cookie 无效返回 false。
  Future<bool> loginWithCookies(
    List<CasCookie> cookies, {
    String? boundUser,
  }) async {
    if (cookies.isEmpty) return false;
    final gen = _generation;
    final activeUser = _jwgl.activeAccount;
    final resolvedOwner =
        boundUser ?? (activeUser.isNotEmpty ? activeUser : null);
    if (activeUser.isNotEmpty && resolvedOwner != activeUser) return false;
    final client = _clientFactory(cookies);
    if (!await client.checkSession()) return false;
    if (!_isCurrent(gen, activeUser)) return false;
    _client = client;
    _restored = true;
    _checkedAt = DateTime.now();
    _boundUser = resolvedOwner;
    final snapshot = ChaoxingClient(
      initialCookies: List.of(client.jar.cookies),
    );
    await _persist(() async {
      if (!_isCurrent(gen, activeUser)) return;
      await _store.save(snapshot, boundUser: resolvedOwner ?? '');
      if (!_isCurrent(gen, activeUser)) await _store.clear();
    });
    if (!_isCurrent(gen, activeUser)) return false;
    notifyListeners();
    return true;
  }

  Future<void> restore() => _restore();

  Future<void> _restore({String? rejectedCookies}) {
    final pending = _restoreInFlight;
    if (pending != null) return pending;
    if (_restored) return Future<void>.value();
    late final Future<void> op;
    op = _restoreInner(rejectedCookies: rejectedCookies).whenComplete(() {
      if (identical(_restoreInFlight, op)) _restoreInFlight = null;
    });
    return _restoreInFlight = op;
  }

  Future<void> _restoreInner({String? rejectedCookies}) async {
    final gen = _generation;
    final activeUser = _jwgl.activeAccount;
    _sessionUnavailable = false;
    final pending = _storageTail;
    if (pending != null) await pending;
    if (!_isCurrent(gen, activeUser)) return;
    final stored = await _store.load();
    if (!_isCurrent(gen, activeUser)) return;
    _restored = true;
    if (stored == null || stored.cookies.isEmpty) return;
    if (stored.boundUser.isNotEmpty &&
        activeUser.isNotEmpty &&
        stored.boundUser != activeUser) {
      await _clearStored(gen, activeUser);
      return;
    }
    // 当前客户端刚明确拒绝过相同 cookie，本轮不重复请求。
    if (rejectedCookies == _cookieSnapshot(stored.cookies)) {
      await _clearStored(gen, activeUser);
      return;
    }
    final client = _clientFactory(stored.cookies);
    final ok = await client.checkSession();
    if (!_isCurrent(gen, activeUser)) return;
    if (ok) {
      _client = client;
      _boundUser = stored.boundUser.isNotEmpty
          ? stored.boundUser
          : (activeUser.isNotEmpty ? activeUser : null);
      _checkedAt = DateTime.now();
      notifyListeners();
      return;
    }
    if (client.sessionCheckInconclusive) {
      _restored = false;
      _sessionUnavailable = true;
      return;
    }
    await _clearStored(gen, activeUser);
  }

  /// 用教务的 CAS 会话静默登录（不弹网页，并发单飞）。
  ///
  /// 教务已登录时，整条 SSO 跳转链可以在后台跑完，用户无感知；
  /// 首次 CAS 会话失败时，会像一网畅学那样尝试恢复/重登教务 CAS 后再试一次。
  /// 失败返回 false，调用方仍可退回 [ChaoxingLoginPage] 的网页登录。
  Future<bool> loginWithCas({
    JwglAuth? jwgl,
    @visibleForTesting
    Future<List<CasCookie>> Function(CasClient cas, {bool forceEntry})?
    ssoLogin,
    @visibleForTesting
    Future<bool> Function(List<CasCookie> cookies)? cookieLogin,
    @visibleForTesting Dio? ssoDio,
  }) {
    final pending = _casLoginInFlight;
    if (pending != null) return pending;
    late final Future<bool> op;
    op =
        _loginWithCasInner(
          jwgl: jwgl,
          ssoLogin: ssoLogin,
          cookieLogin: cookieLogin,
          ssoDio: ssoDio,
        ).whenComplete(() {
          if (identical(_casLoginInFlight, op)) _casLoginInFlight = null;
        });
    return _casLoginInFlight = op;
  }

  Future<bool> _loginWithCasInner({
    JwglAuth? jwgl,
    Future<List<CasCookie>> Function(CasClient cas, {bool forceEntry})?
    ssoLogin,
    Future<bool> Function(List<CasCookie> cookies)? cookieLogin,
    Dio? ssoDio,
  }) async {
    final gen = _generation;
    final auth = jwgl ?? _jwgl;
    if (!auth.isLoggedIn && auth.client == null) return false;
    final expectedUser = auth.activeAccount;
    final bindingAccount = _jwgl.activeAccount;
    var entryAttempted = false;
    Future<List<CasCookie>> runSso(CasClient cas, {bool forceEntry = false}) {
      if (ssoLogin != null) return ssoLogin(cas, forceEntry: forceEntry);
      return ChaoxingSso.login(
        cas,
        forceEntry: forceEntry,
        onEntryAttempt: () => entryAttempted = true,
        dioOverride: ssoDio,
      );
    }

    Future<bool> runCookieLogin(List<CasCookie> cookies) => cookieLogin != null
        ? cookieLogin(cookies)
        : loginWithCookies(cookies, boundUser: expectedUser);
    bool isCurrent() =>
        _isCurrent(gen, bindingAccount) && auth.activeAccount == expectedUser;

    try {
      Future<bool> trySso(CasClient cas) async {
        entryAttempted = false;
        var cookies = await runSso(cas);
        if (!isCurrent()) return false;
        if (cookies.isNotEmpty && await runCookieLogin(cookies)) return true;
        if (!isCurrent()) return false;
        if (entryAttempted) return false;
        // ids6 快路径拿到的 cookie 可能不完整，强制从 tyrzfw 入口再走一遍。
        cookies = await runSso(cas, forceEntry: true);
        if (!isCurrent()) return false;
        if (cookies.isEmpty) return false;
        return await runCookieLogin(cookies);
      }

      final initialCas = auth.client;
      if (initialCas != null && await trySso(initialCas)) {
        if (!isCurrent()) return false;
        _boundUser = expectedUser;
        return true;
      }
      if (!isCurrent() || !auth.isLoggedIn) {
        return false;
      }
      // 先走正常 ensureSession（遵守冷却/单飞）；若命中 15s 缓存没换掉旧客户端，
      // 再做一次强制重登刷新 CASTGC。
      if (!await auth.ensureSession()) return false;
      if (!isCurrent()) return false;
      if (identical(auth.client, initialCas)) {
        if (!await auth.reauthenticate()) return false;
        if (!isCurrent()) return false;
      }
      final refreshedCas = auth.client;
      if (refreshedCas == null) return false;
      final ok = await trySso(refreshedCas);
      if (ok && isCurrent()) {
        _boundUser = expectedUser;
        return true;
      }
      return false;
    } catch (e) {
      debugPrint('[ChaoxingAuth] CAS 静默登录失败: ${e.runtimeType}');
      return false;
    }
  }

  /// 数据页调用：cookie 失效时先试一次本地恢复（单飞防并发重登风暴）。
  ///
  /// 失败时要把 `_client` 清掉 —— 否则 UI 里 `isLoggedIn` 一直是 true，
  /// 页面上就只显示「重试」，永远等不到登录按钮。
  Future<bool> ensureSession() {
    final pending = _ensureInFlight;
    if (pending != null) return pending;
    late final Future<bool> op;
    op = _ensureSessionInner().whenComplete(() {
      if (identical(_ensureInFlight, op)) _ensureInFlight = null;
    });
    return _ensureInFlight = op;
  }

  Future<bool> _ensureSessionInner() async {
    final gen = _generation;
    final currentUser = _jwgl.activeAccount;
    if (_boundUser != null &&
        currentUser.isNotEmpty &&
        _boundUser != currentUser) {
      await _clearCredentials();
      if (!_isCurrent(gen, currentUser)) return false;
    }
    String? rejectedCookies;
    final client = _client;
    if (client != null) {
      final checkedAt = _checkedAt;
      if (checkedAt != null && DateTime.now().difference(checkedAt) < _ttl) {
        return true;
      }
      final snapshot = _cookieSnapshot(client.jar.cookies);
      if (await client.checkSession()) {
        if (!_isCurrent(gen, currentUser)) return false;
        _checkedAt = DateTime.now();
        return true;
      }
      if (!_isCurrent(gen, currentUser)) return false;
      if (client.sessionCheckInconclusive) return false;
      rejectedCookies = snapshot;
    }
    _client = null;
    _checkedAt = null;
    _restored = false;
    await _restore(rejectedCookies: rejectedCookies);
    if (!_isCurrent(gen, currentUser)) return false;
    if (_sessionUnavailable) return false;
    if (_client == null) {
      // 本地 cookie 没了，用教务 CAS 静默换一次，省掉用户手动网页登录
      await loginWithCas();
      if (!_isCurrent(gen, currentUser)) return false;
    }
    final ok = _client != null;
    notifyListeners();
    return ok;
  }

  Future<void> _clearCredentials() async {
    _client = null;
    _checkedAt = null;
    _boundUser = null;
    // 显式退出的删除必须排在已开始的旧写入之后，即使等待期间校园账号变化。
    await _persist(() => _store.clear());
    // 一并清掉 WebView 里的登录态，免得下次点登录直接是上一个人的账号
    await _clearWebCookies();
  }

  Future<void> logout() async {
    _generation++;
    _ensureInFlight = null;
    _casLoginInFlight = null;
    _restoreInFlight = null;
    _restored = true;
    await _clearCredentials();
    notifyListeners();
  }
}
