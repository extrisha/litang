import 'dart:convert';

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
  const ChaoxingStoredSession({required this.cookies, required this.savedAt});

  final List<CasCookie> cookies;
  final DateTime savedAt;
}

/// 学习通凭据存储（Keystore / Keychain）。
class ChaoxingSessionStore {
  static const String _key = 'usst_chaoxing_session_v2';
  static const FlutterSecureStorage _storage = kDefaultSecureStorage;

  Future<void> save(ChaoxingClient client) async {
    try {
      final payload = jsonEncode(<String, dynamic>{
        'savedAt': DateTime.now().toIso8601String(),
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
  ChaoxingAuth._();

  static final ChaoxingAuth instance = ChaoxingAuth._();

  final ChaoxingSessionStore _store = ChaoxingSessionStore();

  ChaoxingClient? _client;
  bool _restored = false;
  DateTime? _checkedAt;
  String? _boundUser;
  Future<bool>? _ensureInFlight;

  /// 刷新流程里会多次 ensureSession；15 秒内不重复请求 i.chaoxing.com。
  static const Duration _sessionTtl = Duration(seconds: 15);

  bool get isLoggedIn => _client != null;

  ChaoxingClient? get client => _client;

  /// 网页登录回来的 cookie → 建客户端。cookie 无效返回 false。
  Future<bool> loginWithCookies(List<CasCookie> cookies) async {
    if (cookies.isEmpty) return false;
    final client = ChaoxingClient(initialCookies: cookies);
    if (!await client.checkSession()) {
      return false;
    }
    _client = client;
    _restored = true;
    _checkedAt = DateTime.now();
    await _store.save(client);
    notifyListeners();
    return true;
  }

  Future<void> restore() async {
    if (_restored) return;
    _restored = true;
    final stored = await _store.load();
    if (stored == null || stored.cookies.isEmpty) return;
    final client = ChaoxingClient(initialCookies: stored.cookies);
    if (await client.checkSession()) {
      _client = client;
      _checkedAt = DateTime.now();
      notifyListeners();
      return;
    }
    // 会话过期了：cookie 留着没用，清掉，让用户重新网页登录
    await _store.clear();
  }

  /// 用教务的 CAS 会话静默登录（不弹网页）。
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
  }) async {
    final auth = jwgl ?? JwglAuth.instance;
    if (!auth.isLoggedIn && auth.client == null) return false;
    final runSso = ssoLogin ?? ChaoxingSso.login;
    final runCookieLogin = cookieLogin ?? loginWithCookies;
    try {
      Future<bool> trySso(CasClient cas) async {
        var cookies = await runSso(cas);
        if (cookies.isNotEmpty && await runCookieLogin(cookies)) return true;
        // ids6 快路径拿到的 cookie 可能不完整，强制从 tyrzfw 入口再走一遍。
        cookies = await runSso(cas, forceEntry: true);
        if (cookies.isEmpty) return false;
        return await runCookieLogin(cookies);
      }

      final initialCas = auth.client;
      if (initialCas != null && await trySso(initialCas)) {
        _boundUser = auth.studentId;
        return true;
      }
      if (!auth.isLoggedIn) return false;
      // 先走正常 ensureSession（遵守冷却/单飞）；若命中 15s 缓存没换掉旧客户端，
      // 再做一次强制重登刷新 CASTGC。
      if (!await auth.ensureSession()) return false;
      if (identical(auth.client, initialCas)) {
        if (!await auth.reauthenticate()) return false;
      }
      final refreshedCas = auth.client;
      if (refreshedCas == null) return false;
      final ok = await trySso(refreshedCas);
      if (ok) _boundUser = auth.studentId;
      return ok;
    } catch (e) {
      debugPrint('[ChaoxingAuth] CAS 静默登录失败: $e');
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
    final currentUser = JwglAuth.instance.studentId;
    if (_boundUser != null &&
        currentUser != null &&
        _boundUser != currentUser) {
      await logout();
    }
    final client = _client;
    if (client != null) {
      final checkedAt = _checkedAt;
      if (checkedAt != null &&
          DateTime.now().difference(checkedAt) < _sessionTtl) {
        return true;
      }
      if (await client.checkSession()) {
        _checkedAt = DateTime.now();
        return true;
      }
    }
    _client = null;
    _checkedAt = null;
    _restored = false;
    await restore();
    if (_client == null) {
      // 本地 cookie 没了，用教务 CAS 静默换一次，省掉用户手动网页登录
      await loginWithCas();
    }
    final ok = _client != null;
    notifyListeners();
    return ok;
  }

  Future<void> logout() async {
    _ensureInFlight = null;
    _client = null;
    _checkedAt = null;
    _boundUser = null;
    _restored = true;
    await _store.clear();
    // 一并清掉 WebView 里的登录态，免得下次点登录直接是上一个人的账号
    await WebCookieBridge.clear();
    notifyListeners();
  }
}
