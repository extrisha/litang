import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../cache_store.dart';

import 'cas_client.dart';
import 'jwgl_auth.dart';

enum _RouteProbe { authenticated, needsAuth, unreachable }

/// 学工一体化（new2017）静默登录。
///
/// 学工首页接的是学校 CAS：用教务已登录的会话访问
/// `https://new2017.usst.edu.cn/default.aspx` 会自动完成 SSO，
/// 拿到 new2017 的 cookie 后注入 WebView 即可免登录进入。
///
/// 校内直连 / 校外 WebVPN 切换原则：
///   1. 优先走上次成功的线路（默认校内直连）；
///   2. 当前线路**网络不可达**（超时 / 连接失败）才切换另一条线路，
///      若服务器已响应但未登录，只在当前线路刷新 CAS 会话，不乱跳 WebVPN；
///   3. 并发调用共享同一份单飞 Future，短窗口内复用已验证会话。
class XuegongAuth {
  XuegongAuth._()
    : jwglOverride = null,
      webVpnClientFactory = null,
      _skipStorage = false;

  @visibleForTesting
  XuegongAuth.forTesting({
    this.jwglOverride,
    this.webVpnClientFactory,
    bool initialViaWebVpn = false,
    bool useStorage = false,
  }) : _skipStorage = !useStorage,
       _viaWebVpn = initialViaWebVpn,
       _restored = !useStorage;

  static final XuegongAuth instance = XuegongAuth._();

  static const String _key = 'usst_xuegong_session_v2';
  static const String _legacyKey = 'usst_xuegong_cookies_v1';
  static const String host = 'new2017.usst.edu.cn';
  static const String homeUrl = 'https://new2017.usst.edu.cn/StuDefault.aspx';
  static const String webVpnHost = 'new2017.webvpn.usst.edu.cn';
  static const String webVpnHomeUrl =
      'https://new2017.webvpn.usst.edu.cn/default.aspx';
  static const FlutterSecureStorage _storage = kDefaultSecureStorage;

  /// 缓存多久可以直接复用。短窗口防止切网后长时间锁死在旧线路上。
  static const Duration _freshTtl = Duration(minutes: 3);

  /// 单次探测（校内 / WebVPN）最多等多久，避免校外直连卡 30 秒。
  static const Duration _probeTimeout = Duration(seconds: 6);

  @visibleForTesting
  final JwglAuth? jwglOverride;
  @visibleForTesting
  final CasClient Function()? webVpnClientFactory;
  final bool _skipStorage;

  List<CasCookie> _cookies = <CasCookie>[];
  bool _viaWebVpn = false;
  DateTime? _savedAt;
  String _boundUser = '';
  bool _restored = false;
  Future<bool>? _inFlight;
  Future<void>? _restoreInFlight;
  Future<void>? _storageTail;

  Future<void> _persist(Future<void> Function() operation) {
    Future<void> run() async {
      try {
        await operation();
      } catch (e) {
        debugPrint('[XuegongAuth] 凭证存储失败: ${e.runtimeType}');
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

  Future<void> _deleteStored(int gen) => _persist(() async {
    if (gen != _generation) return;
    await _storage.delete(key: _key);
    await _storage.delete(key: _legacyKey);
  });
  int _generation = 0;

  JwglAuth get _auth => jwglOverride ?? JwglAuth.instance;

  List<CasCookie> get cookies => List<CasCookie>.unmodifiable(_cookies);

  /// 当前会话应该打开的地址（校外自动用 WebVPN）。
  String get homeUrlForSession => _viaWebVpn ? webVpnHomeUrl : homeUrl;

  /// 最近一次成功登录是否还在可直接复用的窗口内。
  bool get hasFreshSession => _isFresh;

  bool get _isFresh {
    final at = _savedAt;
    return _cookies.isNotEmpty &&
        at != null &&
        DateTime.now().difference(at) < _freshTtl;
  }

  /// 用当前教务会话尝试静默登录学工；成功返回 true 并缓存 cookie（单飞）。
  ///
  /// [force] 为 true 时跳过短时缓存，强制重新探测一次。
  Future<bool> ensureLoggedIn({bool force = false}) {
    final pending = _inFlight;
    if (pending != null) return pending;
    late final Future<bool> op;
    op = _ensureLoggedIn(force: force).whenComplete(() {
      if (identical(_inFlight, op)) _inFlight = null;
    });
    return _inFlight = op;
  }

  Future<void> _clearStaleIfUserMismatch() async {
    final active = _auth.activeAccount;
    if (active.isEmpty || _cookies.isEmpty) return;
    if (_boundUser == active) return;
    _cookies = <CasCookie>[];
    _viaWebVpn = false;
    _savedAt = null;
    _boundUser = '';
    if (_skipStorage) return;
    await _deleteStored(_generation);
  }

  Future<bool> _ensureLoggedIn({required bool force}) async {
    final gen = _generation;
    await _restore();
    if (gen != _generation) return false;
    await _clearStaleIfUserMismatch();
    if (gen != _generation) return false;
    if (!force && _isFresh) {
      return true;
    }

    final jwgl = _auth;
    if (!jwgl.isLoggedIn || jwgl.client == null) {
      return false;
    }
    final expectedUser = jwgl.activeAccount;

    if (_viaWebVpn) {
      final vpn = await _authenticateWebVpn(gen, expectedUser);
      if (vpn == _RouteProbe.authenticated) return true;
      if (vpn == _RouteProbe.needsAuth || gen != _generation) return false;
      return (await _authenticateDirect(gen, expectedUser)) ==
          _RouteProbe.authenticated;
    }

    final direct = await _authenticateDirect(gen, expectedUser);
    if (direct == _RouteProbe.authenticated) return true;
    if (direct == _RouteProbe.needsAuth || gen != _generation) return false;
    return (await _authenticateWebVpn(gen, expectedUser)) ==
        _RouteProbe.authenticated;
  }

  Future<_RouteProbe> _authenticateDirect(int gen, String expectedUser) async {
    if (gen != _generation) return _RouteProbe.needsAuth;
    final jwgl = _auth;
    final client = jwgl.client;
    if (client == null) return _RouteProbe.needsAuth;

    final first = await _probeDirect(client, gen, expectedUser);
    if (first != _RouteProbe.needsAuth || gen != _generation) return first;

    // 校内地址可达但未放行：只刷新一次教务 CAS 后重探直连，不切 WebVPN。
    if (!await _refreshJwglSession() || gen != _generation) {
      return _RouteProbe.needsAuth;
    }
    final refreshed = jwgl.client;
    if (refreshed == null || jwgl.activeAccount != expectedUser) {
      return _RouteProbe.needsAuth;
    }
    return _probeDirect(refreshed, gen, expectedUser);
  }

  Future<_RouteProbe> _authenticateWebVpn(int gen, String expectedUser) async {
    if (gen != _generation) return _RouteProbe.needsAuth;
    final jwgl = _auth;
    final client = jwgl.client;
    if (client == null) return _RouteProbe.needsAuth;

    final first = await _probeWebVpn(client, gen, expectedUser);
    if (first != _RouteProbe.needsAuth || gen != _generation) return first;

    // WebVPN 可达但 CAS 未放行：有保存密码直接走 WebVPN 登录，否则刷新一次教务再试。
    if (jwgl.hasSavedPassword) {
      return (await _loginViaWebVpn(gen, expectedUser))
          ? _RouteProbe.authenticated
          : _RouteProbe.needsAuth;
    }
    if (!await _refreshJwglSession() || gen != _generation) {
      return _RouteProbe.needsAuth;
    }
    final refreshed = jwgl.client;
    if (refreshed == null || jwgl.activeAccount != expectedUser) {
      return _RouteProbe.needsAuth;
    }
    return _probeWebVpn(refreshed, gen, expectedUser);
  }

  Future<bool> _refreshJwglSession() async {
    try {
      final auth = _auth;
      final initialClient = auth.client;
      final account = auth.activeAccount;
      if (!await auth.ensureSession().timeout(const Duration(seconds: 12))) {
        return false;
      }
      if (auth.activeAccount != account) return false;
      if (identical(auth.client, initialClient)) {
        return await auth
            .reauthenticate(forcePassword: true)
            .timeout(const Duration(seconds: 12));
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<_RouteProbe> _probeDirect(
    CasClient client,
    int gen,
    String expectedUser,
  ) async {
    final cancelToken = CancelToken();
    final timer = Timer(_probeTimeout, () {
      cancelToken.cancel('学工探测超时');
    });
    try {
      final resp = await Future.any<Response<String>>([
        client.getHtml(
          Uri.parse('https://$host/default.aspx'),
          cancelToken: cancelToken,
        ),
        cancelToken.whenCancel.then<Response<String>>((error) => throw error),
      ]);
      if (gen != _generation || _auth.activeAccount != expectedUser) {
        return _RouteProbe.needsAuth;
      }
      final body = resp.data ?? '';
      final finalUrl = resp.realUri.toString();
      if (finalUrl.contains('WeLinkLogOn') || !body.contains('学生主页')) {
        return _RouteProbe.needsAuth;
      }
      final cookies = client.jar.cookiesForHost(host);
      if (cookies.isEmpty) {
        return _RouteProbe.needsAuth;
      }
      _cookies = cookies;
      _viaWebVpn = false;
      _boundUser = expectedUser;
      await _save(gen);
      return gen == _generation && _auth.activeAccount == expectedUser
          ? _RouteProbe.authenticated
          : _RouteProbe.needsAuth;
    } on DioException catch (e) {
      return e.response != null
          ? _RouteProbe.needsAuth
          : _RouteProbe.unreachable;
    } on TimeoutException {
      return _RouteProbe.unreachable;
    } catch (_) {
      return _RouteProbe.unreachable;
    } finally {
      timer.cancel();
    }
  }

  /// 校外：先复用当前 CAS 会话走 WebVPN SSO，通常比重新输密码快很多。
  Future<_RouteProbe> _probeWebVpn(
    CasClient client,
    int gen,
    String expectedUser,
  ) async {
    final cancelToken = CancelToken();
    final timer = Timer(_probeTimeout, () {
      cancelToken.cancel('学工探测超时');
    });
    try {
      final resp = await Future.any<Response<String>>([
        client.getHtml(Uri.parse(webVpnHomeUrl), cancelToken: cancelToken),
        cancelToken.whenCancel.then<Response<String>>((error) => throw error),
      ]);
      if (gen != _generation || _auth.activeAccount != expectedUser) {
        return _RouteProbe.needsAuth;
      }
      if (!(resp.data ?? '').contains('学生主页')) {
        return _RouteProbe.needsAuth;
      }
      final cookies = client.jar.cookiesForHost(webVpnHost);
      if (cookies.isEmpty) {
        return _RouteProbe.needsAuth;
      }
      _cookies = cookies;
      _viaWebVpn = true;
      _boundUser = expectedUser;
      await _save(gen);
      return gen == _generation && _auth.activeAccount == expectedUser
          ? _RouteProbe.authenticated
          : _RouteProbe.needsAuth;
    } on DioException catch (e) {
      return e.response != null
          ? _RouteProbe.needsAuth
          : _RouteProbe.unreachable;
    } on TimeoutException {
      return _RouteProbe.unreachable;
    } catch (_) {
      return _RouteProbe.unreachable;
    } finally {
      timer.cancel();
    }
  }

  /// 校外兜底：WebVPN 会先跳 ids6-443 登录，登录后直接回到目标页。
  Future<bool> _loginViaWebVpn(int gen, String expectedUser) async {
    final jwgl = _auth;
    final username = jwgl.savedUsername;
    final password = jwgl.savedPassword;
    if (username.isEmpty || password == null || password.isEmpty) {
      return false;
    }
    try {
      final client = webVpnClientFactory?.call() ?? CasClient();
      final result = await client
          .loginAt(Uri.parse(webVpnHomeUrl), username, password)
          .timeout(const Duration(seconds: 18));
      if (gen != _generation || jwgl.activeAccount != expectedUser) {
        return false;
      }
      if (!result.body.contains('学生主页')) {
        return false;
      }
      final cookies = client.jar.cookiesForHost(webVpnHost);
      if (cookies.isEmpty) {
        return false;
      }
      _cookies = cookies;
      _viaWebVpn = true;
      _boundUser = expectedUser;
      await _save(gen);
      return gen == _generation && jwgl.activeAccount == expectedUser;
    } catch (_) {
      return false;
    }
  }

  /// 读取/恢复上次缓存的 cookie（WebView 注入用）。
  Future<List<CasCookie>> loadCookies() async {
    await _restore();
    await _clearStaleIfUserMismatch();
    return cookies;
  }

  Future<void> _restore() {
    final pending = _restoreInFlight;
    if (pending != null) return pending;
    if (_restored) return Future<void>.value();
    final gen = _generation;
    late final Future<void> op;
    op = _restoreInner(gen).whenComplete(() {
      if (gen == _generation) _restored = true;
      if (identical(_restoreInFlight, op)) _restoreInFlight = null;
    });
    return _restoreInFlight = op;
  }

  Future<void> _restoreInner(int gen) async {
    if (_skipStorage) return;
    final pending = _storageTail;
    if (pending != null) await pending;
    if (gen != _generation) return;
    try {
      final raw = await _storage.read(key: _key);
      if (gen != _generation) return;
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          final list = decoded['cookies'];
          if (list is List) {
            _cookies = list
                .whereType<Map>()
                .map((e) => CasCookie.fromJson(e.cast<String, dynamic>()))
                .toList();
            _viaWebVpn = decoded['viaWebVpn'] == true;
            _savedAt = DateTime.tryParse('${decoded['savedAt'] ?? ''}');
            _boundUser = (decoded['username'] as String? ?? '').trim();
            if (_cookies.isNotEmpty) {
              return;
            }
          }
        } else if (decoded is List) {
          // 兼容旧格式：纯 cookie 数组，没有时间/线路信息。
          _cookies = decoded
              .whereType<Map>()
              .map((e) => CasCookie.fromJson(e.cast<String, dynamic>()))
              .toList();
          if (_cookies.isNotEmpty) {
            return;
          }
        }
      }

      // v1 → v2 迁移：读旧 key，但因为没有 savedAt，第一次仍会验一次。
      final legacy = await _storage.read(key: _legacyKey);
      if (gen != _generation) return;
      if (legacy != null && legacy.isNotEmpty) {
        final decoded = jsonDecode(legacy);
        if (decoded is List) {
          _cookies = decoded
              .whereType<Map>()
              .map((e) => CasCookie.fromJson(e.cast<String, dynamic>()))
              .toList();
        }
      }
    } catch (e) {
      // 存储坏了就当作没有缓存，走正常登录。
      debugPrint('[XuegongAuth] 凭证恢复失败: ${e.runtimeType}');
    }
  }

  Future<void> clear() async {
    _generation++;
    _inFlight = null;
    _restoreInFlight = null;
    _cookies = <CasCookie>[];
    _viaWebVpn = false;
    _savedAt = null;
    _boundUser = '';
    _restored = true;
    if (_skipStorage) return;
    await _deleteStored(_generation);
  }

  Future<void> _save(int gen) async {
    final account = _boundUser;
    if (gen != _generation || _auth.activeAccount != account) return;
    _savedAt = DateTime.now();
    if (_skipStorage) return;
    final payload = jsonEncode(<String, dynamic>{
      'savedAt': _savedAt!.toIso8601String(),
      'viaWebVpn': _viaWebVpn,
      'username': account,
      'cookies': _cookies.map((c) => c.toJson()).toList(),
    });
    await _persist(() async {
      if (gen != _generation || _auth.activeAccount != account) return;
      await _storage.write(key: _key, value: payload);
      if (gen != _generation || _auth.activeAccount != account) {
        await _storage.delete(key: _key);
        await _storage.delete(key: _legacyKey);
      }
    });
  }
}
