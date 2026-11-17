import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../data/auth/cas_client.dart';
import '../../data/auth/jwgl_auth.dart';
import '../../data/request_guard.dart';
import '../../services/dorm_electricity_service.dart';

/// 校园服务页「宿舍电费」状态与会话协调器。
///
/// 优先复用教务 CAS 会话走单点登录；没有有效会话时再回落到已保存密码。
/// 失败时尽量保留缓存余量并附带校园网提示，不干扰同页其他服务。
class LifeDormController extends ChangeNotifier {
  LifeDormController({JwglAuth? auth, this._fetchOverride})
    : _auth = auth ?? JwglAuth.instance;

  static const Duration _cacheTtl = Duration(minutes: 10);

  final JwglAuth _auth;
  final Future<DormElectricity> Function(String username, JwglAuth auth)?
  _fetchOverride;
  final RequestGuard _guard = RequestGuard();

  DormElectricity? _info;
  DateTime? _fetchedAt;
  DormElectricityService? _service;

  /// [_service] 绑定的会话实例。教务静默重登会更换 `JwglAuth.client`，
  /// 必须比对引用，换过就丢弃旧 service，避免继续拿旧 jar 发请求。
  CasClient? _serviceClient;
  bool _loading = false;
  String? _error;
  bool _disposed = false;

  DormElectricity? get info => _info;
  DateTime? get fetchedAt => _fetchedAt;
  bool get loading => _loading;
  String? get error => _error;
  bool get canFetch => _auth.client != null || _auth.hasSavedPassword;

  void _notify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  /// 冷启动读取磁盘缓存，缓存缺失或超过 10 分钟且允许查询时静默刷新。
  Future<void> restoreOnBootstrap(
    String username, {
    required bool canFetch,
  }) async {
    final request = _guard.begin();
    if (username.isNotEmpty) {
      await DormElectricityCache.load(username);
    }
    if (_disposed ||
        !_guard.isCurrent(request) ||
        _auth.savedUsername != username) {
      return;
    }
    final cached = DormElectricityCache.dataFor(username);
    final age = DormElectricityCache.ageFor(username);
    final stale = cached == null || age == null || age >= _cacheTtl;
    if (cached != null) {
      _info = cached;
      _fetchedAt = DormElectricityCache.fetchedAtFor(username);
      _notify();
    }
    if (canFetch && stale) {
      unawaited(load());
    }
  }

  /// 加载宿舍电费。[force] 为 true 时跳过 10 分钟缓存直接查实时接口。
  Future<void> load({bool force = false}) async {
    if (_loading) {
      return;
    }
    final username = _auth.savedUsername;
    final cached = DormElectricityCache.dataFor(username);
    final age = DormElectricityCache.ageFor(username);

    if (!force && cached != null && age != null && age < _cacheTtl) {
      if (_disposed) {
        return;
      }
      _info = cached;
      _fetchedAt = DormElectricityCache.fetchedAtFor(username);
      _error = null;
      _notify();
      return;
    }

    // 有教务会话就能靠 CAS 单点登录拿电费，不必存密码
    final hasSession = _auth.client != null;
    if (!hasSession && !_auth.hasSavedPassword) {
      if (_disposed) {
        return;
      }
      if (cached != null) {
        _info = cached;
        _fetchedAt = DormElectricityCache.fetchedAtFor(username);
      }
      _error = cached == null ? '需要先登录才能查询电费' : null;
      _notify();
      return;
    }

    if (_disposed) {
      return;
    }
    final request = _guard.begin();
    bool isCurrent() =>
        !_disposed &&
        _guard.isCurrent(request) &&
        _auth.savedUsername == username;

    _loading = true;
    _error = null;
    _notify();
    try {
      final info =
          await (_fetchOverride?.call(username, _auth) ??
              _fetchDormElectricity(username, _auth));
      if (!isCurrent()) {
        return;
      }
      DormElectricityCache.put(username, info);
      _info = info;
      _fetchedAt = DateTime.now();
      _notify();
    } on DormElectricityException catch (e) {
      if (!isCurrent()) {
        return;
      }
      _error = '${e.message}（请使用校园网访问）';
      _notify();
    } catch (_) {
      if (!isCurrent()) {
        return;
      }
      _error = '查询失败，请使用校园网访问';
      _notify();
    } finally {
      if (!_disposed && _guard.isCurrent(request)) {
        _loading = false;
        _notify();
      }
    }
  }

  /// 登录后丢弃旧会话缓存的 service，强制拉取最新电费。
  Future<void> reloadAfterLogin() async {
    _service = null;
    _serviceClient = null;
    await load(force: true);
  }

  /// 退出或切换账号时清空上个账号的状态并使在途请求失效。
  void reset() {
    _guard.invalidate();
    _info = null;
    _fetchedAt = null;
    _error = null;
    _service = null;
    _serviceClient = null;
    _loading = false;
    _notify();
  }

  Future<DormElectricity> _fetchDormElectricity(
    String username,
    JwglAuth auth,
  ) async {
    final client = auth.client;
    if (client != null) {
      if (!identical(_serviceClient, client)) {
        _service = null;
      }
      _serviceClient = client;
      final service = _service ??= DormElectricityService.withSession(
        client.jar.headerFor,
        client.jar.absorbSetCookie,
      );
      try {
        return await service.refresh();
      } catch (_) {
        if (!auth.hasSavedPassword) {
          rethrow;
        }
        // 单独建实例走完整登录，避免污染会话模式的那份 cookie
        final fallback = DormElectricityService();
        final info = await fallback.fetch(
          username: username,
          password: auth.savedPassword!,
        );
        _service = fallback;
        return info;
      }
    }

    final service = _service ??= DormElectricityService();
    if (service.isLoggedIn) {
      try {
        return await service.refresh();
      } catch (_) {
        // 会话过期，落到下面重新登录
      }
    }
    return service.fetch(username: username, password: auth.savedPassword!);
  }

  @override
  void dispose() {
    _disposed = true;
    _guard.invalidate();
    super.dispose();
  }
}
