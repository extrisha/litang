import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../cache_store.dart';

import '../auth/cas_client.dart';
import '../auth/jwgl_auth.dart';

/// 一网畅学（Tronclass）静默登录：复用教务 CAS 会话走 Keycloak 的 CAS broker。
class TronclassAuth {
  TronclassAuth._() : _jwgl = JwglAuth.instance;
  TronclassAuth.forTesting(this._jwgl);
  final JwglAuth _jwgl;
  int _generation = 0;
  Future<bool>? _inFlight;
  CasClient? _inFlightClient;
  Future<void>? _writes;
  String? _cookieAccount;

  static final TronclassAuth instance = TronclassAuth._();

  static const String _key = 'usst_tronclass_cookies_v1';
  static const String host = '1906.usst.edu.cn';
  static const String homeUrl = 'https://1906.usst.edu.cn/user/index';

  /// 活动详情网页地址（作业 / 测验与考试共用）。
  static String activityWebUrl({
    required Object courseId,
    required Object activityId,
    bool isExam = false,
  }) {
    final route = isExam ? 'exam/$activityId' : '$activityId';
    return 'https://$host/course/$courseId/learning-activity/full-screen#/$route';
  }

  static const FlutterSecureStorage _storage = kDefaultSecureStorage;

  List<CasCookie> _cookies = <CasCookie>[];
  DateTime? _validatedAt;
  String? _validatedUser;
  CasClient? _validatedClient;

  /// 同一个刷新流程里会被调用多次；15 秒内不重复探 1906。
  static const Duration _sessionTtl = Duration(seconds: 15);

  List<CasCookie> get cookies => _cookieAccount == _jwgl.activeAccount
      ? List<CasCookie>.unmodifiable(_cookies)
      : const <CasCookie>[];

  CasClient? get client => _jwgl.client;

  /// 静默登录；成功返回 true。
  Future<bool> ensureLoggedIn() {
    final current = client;
    if (current == null) return Future.value(false);
    final pending = _inFlight;
    if (pending != null && identical(_inFlightClient, current)) return pending;
    final gen = _generation;
    late final Future<bool> operation;
    operation = _ensureLoggedIn(gen).whenComplete(() {
      if (identical(_inFlight, operation)) {
        _inFlight = null;
        _inFlightClient = null;
      }
    });
    _inFlight = operation;
    _inFlightClient = current;
    return operation;
  }

  Future<bool> _ensureLoggedIn(int gen) async {
    final jwgl = _jwgl;
    final user = jwgl.studentId;
    final account = jwgl.activeAccount;
    bool current() =>
        gen == _generation &&
        user != null &&
        jwgl.studentId == user &&
        jwgl.activeAccount == account;
    if (!current() || !jwgl.isLoggedIn) {
      return false;
    }
    final checkedAt = _validatedAt;
    if (checkedAt != null &&
        _validatedUser == jwgl.studentId &&
        identical(_validatedClient, jwgl.client) &&
        DateTime.now().difference(checkedAt) < _sessionTtl) {
      return true;
    }
    if (!await jwgl.ensureSession()) {
      if (!current() || !await jwgl.reauthenticate()) {
        return false;
      }
    }
    if (!current()) return false;
    // 第一次失败时后台强制重登教务，再试一次，尽量不让用户手动点
    for (var attempt = 0; attempt < 2; attempt++) {
      if (!current()) return false;
      final casClient = jwgl.client;
      if (casClient == null) {
        return false;
      }
      try {
        // 已经持有 1906 的 cookie 时先探一下轻量接口。
        // /login 是 800KB+ 的 SPA 页面，每次刷新都拉一遍非常拖慢，能省就省。
        if (casClient.jar.cookiesForHost(host).isNotEmpty) {
          if (await _probe(casClient)) {
            if (!current()) return false;
            return await _cacheCookies(casClient, user, gen);
          }
          if (!current()) return false;
        }
        // 没有 cookie 或已经失效，才走 /login 让 Keycloak/CAS 完成认证
        await casClient.getJson(Uri.parse('https://$host/login'));
        if (!current()) return false;
        if (await _probe(casClient)) {
          if (!current()) return false;
          return await _cacheCookies(casClient, user, gen);
        }
      } catch (_) {
        // 继续重试
      }
      if (attempt == 0) {
        if (!current()) return false;
        final ok = await jwgl.reauthenticate();
        if (!ok || !current()) return false;
      }
    }
    if (current()) {
      _validatedAt = null;
      _validatedUser = null;
    }
    return false;
  }

  /// 用最轻的接口判断 1906 会话是否仍然有效。
  Future<bool> _probe(CasClient client) async {
    try {
      final resp = await client.getApi(
        Uri.parse('https://$host/api/radar/rollcalls?api_version=1.1.0'),
      );
      if ((resp.statusCode ?? 0) != 200) return false;
      // 会话失效时可能返回 HTML 或 JSON 错误页，不能只判断 JSON 前缀。
      final decoded = jsonDecode(resp.data ?? '');
      if (decoded is! Map<String, dynamic>) return false;
      for (final key in const ['error', 'errors']) {
        final error = decoded[key];
        if (error != null &&
            error != false &&
            error != 0 &&
            error != '' &&
            !(error is List && error.isEmpty) &&
            !(error is Map && error.isEmpty)) {
          return false;
        }
      }
      if (decoded['success'] == false || decoded['authenticated'] == false) {
        return false;
      }
      for (final key in const ['status', 'status_code', 'code']) {
        final value = decoded[key]?.toString().toLowerCase();
        final status = int.tryParse(value ?? '');
        if ((status != null && status >= 400 && status < 600) ||
            const [
              'error',
              'fail',
              'failed',
              'failure',
              'unauthorized',
              'unauthenticated',
              'forbidden',
            ].contains(value)) {
          return false;
        }
      }
      final message = decoded['message'];
      if (message is String &&
          const [
            'unauthorized',
            'unauthenticated',
            'forbidden',
            'authentication required',
            'login required',
            'not authenticated',
            'not logged in',
          ].contains(message.trim().toLowerCase())) {
        return false;
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  @visibleForTesting
  Future<bool> probeForTesting(CasClient client) => _probe(client);

  Future<bool> _cacheCookies(CasClient client, String? user, int gen) async {
    if (gen != _generation ||
        user != _jwgl.studentId ||
        !identical(client, _jwgl.client)) {
      return false;
    }
    _cookies = client.jar.cookiesForHost(host);
    _cookieAccount = _jwgl.activeAccount;
    _validatedAt = DateTime.now();
    _validatedUser = user;
    _validatedClient = client;
    await _save(gen);
    return gen == _generation &&
        user == _jwgl.studentId &&
        identical(client, _jwgl.client) &&
        cookies.isNotEmpty;
  }

  Future<List<CasCookie>> loadCookies() async {
    final account = _jwgl.activeAccount;
    if (_cookies.isNotEmpty && _cookieAccount == account) {
      return cookies;
    }
    _cookies = <CasCookie>[];
    _cookieAccount = null;
    final gen = _generation;
    try {
      final pending = _writes;
      if (pending != null) await pending;
      final raw = await _storage.read(key: _key);
      if (gen != _generation || account != _jwgl.activeAccount) {
        return const <CasCookie>[];
      }
      if (raw == null || raw.isEmpty) {
        return _cookies;
      }
      final decoded = jsonDecode(raw);
      if (decoded is Map &&
          decoded.containsKey('account') &&
          decoded['account'] != account) {
        return const <CasCookie>[];
      }
      final stored = decoded is Map ? decoded['cookies'] : decoded;
      _cookies = (stored as List<dynamic>)
          .map((e) => CasCookie.fromJson(e as Map<String, dynamic>))
          .toList();
      _cookieAccount = account;
    } catch (e) {
      debugPrint('[tronclass] 读取 Cookie 失败: ${e.runtimeType}');
    }
    return cookies;
  }

  /// 合并 CAS 与一网畅学本身的 Cookie，供内嵌 WebView 注入使用。
  Future<List<CasCookie>> getMergedCookies() async {
    final tronclass = await loadCookies();
    final cas = _jwgl.client?.jar.cookies ?? const <CasCookie>[];
    final cookies = <CasCookie>[];
    final seen = <String>{};
    for (final cookie in <CasCookie>[...cas, ...tronclass]) {
      if (seen.add('${cookie.name}|${cookie.domain}|${cookie.path}')) {
        cookies.add(cookie);
      }
    }
    return cookies;
  }

  Future<void> _enqueueWrite(Future<void> Function() run) {
    final previous = _writes;
    late final Future<void> pending;
    pending = (previous == null ? run() : previous.then((_) => run()))
        .whenComplete(() {
          if (identical(_writes, pending)) _writes = null;
        });
    _writes = pending;
    return pending;
  }

  Future<void> _save(int gen) async {
    final account = _cookieAccount;
    final client = _validatedClient;
    final authGeneration = _jwgl.generation;
    final value = jsonEncode(<String, dynamic>{
      'account': account,
      'cookies': _cookies.map((c) => c.toJson()).toList(),
    });
    await _enqueueWrite(() async {
      // 排队期间可能已经退出或切号，提交前再核对归属与代次。
      if (gen != _generation ||
          authGeneration != _jwgl.generation ||
          account != _jwgl.activeAccount ||
          !identical(client, _jwgl.client)) {
        return;
      }
      try {
        await _storage.write(key: _key, value: value);
      } catch (e) {
        debugPrint('[tronclass] 保存 Cookie 失败: ${e.runtimeType}');
      }
    });
  }

  /// 退出或切换账号时清空内存与持久化的 1906 会话。
  Future<void> clear() async {
    _generation++;
    _inFlight = null;
    _inFlightClient = null;
    _cookies = <CasCookie>[];
    _cookieAccount = null;
    _validatedAt = null;
    _validatedUser = null;
    _validatedClient = null;
    await _enqueueWrite(() async {
      try {
        await _storage.delete(key: _key);
      } catch (e) {
        debugPrint('[tronclass] 清除 Cookie 失败: ${e.runtimeType}');
      }
    });
  }
}
