import 'dart:async';

import 'package:flutter/foundation.dart';

import 'cas_client.dart';
import 'session_store.dart';

/// 全局登录态。
///
/// 登录成功后：
///   1. 会话 cookie 加密存本地（下次直接用）；
///   2. 勾选「记住密码」时，学号密码也加密存本地；
///   3. cookie 过期先用 CAS 的 TGC 静默重登，TGC 也过期则用保存的密码后台重登。
class JwglAuth extends ChangeNotifier {
  JwglAuth._()
    : _store = SessionStore(),
      _clientFactory = _newClient,
      recoveryTimeout = const Duration(seconds: 20);

  @visibleForTesting
  JwglAuth.forTesting(
    SessionStore store, {
    CasClient Function(List<CasCookie>)? clientFactory,
    this.recoveryTimeout = const Duration(seconds: 20),
  }) : _store = store,
       _clientFactory = clientFactory ?? _newClient;

  static final JwglAuth instance = JwglAuth._();

  final SessionStore _store;
  final CasClient Function(List<CasCookie>) _clientFactory;
  final Duration recoveryTimeout;

  static CasClient _newClient(List<CasCookie> cookies) =>
      CasClient(initialCookies: cookies);

  CasClient? _client;
  String? _studentId;
  bool _restored = false;
  Future<void>? _restoreInFlight;
  int _generation = 0;
  Future<void>? _writes;
  StoredSession? _preloadedSession;
  int? _preloadedGeneration;
  DateTime? _preloadedUntil;
  Future<void>? _loginInFlight;
  CasClient? _authenticatingClient;
  DateTime? _sessionCheckedAt;

  /// 在途的 [ensureSession] 调用，用来把并发请求合并成一次。
  Future<bool>? _sessionInFlight;
  bool _sessionInFlightForcePassword = false;

  /// 同一个页面刷新会多次调用 ensureSession；15 秒内不重复打教务首页。
  /// 真正的半失效仍由业务请求失败后的 reauthenticate 兜底。
  static const Duration _sessionTtl = Duration(seconds: 15);

  /// 会话恢复失败后的冷却截止时间。
  ///
  /// 单飞只能合并**并发**的调用；离线启动时各页面是**依次**调 ensureSession 的，
  /// 没有冷却就会每个页面各走一遍「checkSession → silentLogin → 密码登录」，
  /// 既慢又容易把刚建立的 CAS 会话搅乱。
  DateTime? _recoveryCooldownUntil;
  static const Duration _recoveryCooldown = Duration(seconds: 4);

  String _savedUsername = '';
  String? _savedPassword;

  bool get isLoggedIn => _client != null;

  String? get studentId => _studentId;

  /// 本地保存的学号（WebVPN 等二次登录用）。
  String get savedUsername => _savedUsername;

  /// 当前有效学号标识：优先本地已保存学号，未保存时退回内存态 [studentId]。
  String get activeAccount {
    final saved = _savedUsername.trim();
    return saved.isNotEmpty ? saved : (_studentId ?? '').trim();
  }

  /// 本地保存的密码；未勾选记住登录时为 null。
  String? get savedPassword => _savedPassword;

  CasClient? get client => _client;

  int get generation => _generation;

  /// 本地是否保存了可自动登录的密码。
  bool get hasSavedPassword => _savedPassword?.isNotEmpty ?? false;

  Future<void> _enqueueWrite(Future<void> Function() write) {
    final previous = _writes;
    late final Future<void> pending;
    pending = (previous == null
            ? Future<void>.sync(write)
            : previous.then((_) => write()))
        .whenComplete(() {
          if (identical(_writes, pending)) _writes = null;
        });
    _writes = pending;
    return pending;
  }

  void _clearPreloadedSession() {
    _preloadedSession = null;
    _preloadedGeneration = null;
    _preloadedUntil = null;
  }

  /// 把登录态落盘。
  ///
  /// **失败不算登录失败**：Android Keystore / iOS Keychain 在个别设备上会抛
  /// （密钥被系统重置、锁屏策略、存储损坏…）。这种情况下本次会话已经可用，
  /// 只是下次要重新登录。原来的写法让 `_store.save` 的异常一路冒到登录页，
  /// 用户看到的是「网络异常」——明明是登录成功了的。
  Future<void> _persist() async {
    final client = _client;
    if (client == null) return;
    final generation = _generation;
    final username = _savedUsername;
    final password = _savedPassword;
    final pending = _enqueueWrite(() async {
      if (generation != _generation) return;
      try {
        await _store.save(client, username: username, password: password);
      } catch (e) {
        debugPrint('[auth] 保存登录态失败（本次会话仍可用）: ${e.runtimeType}');
      }
    });
    await pending.timeout(
      const Duration(seconds: 3),
      onTimeout: () => debugPrint('[auth] 登录态仍在后台保存'),
    );
  }

  Future<void> login(
    String username,
    String password, {
    bool remember = true,
    CasClient? client,
    CasCaptchaRequired? challenge,
    String captchaCode = '',
  }) {
    if (kIsWeb) {
      throw CasLoginException('网页版无法跨域登录，请安装 App 后使用');
    }
    _invalidateAuthentication();
    final active = client ?? _clientFactory(const []);
    final generation = _generation;
    _authenticatingClient = active;
    late final Future<void> operation;
    operation =
        _loginInner(
          active,
          username,
          password,
          remember,
          challenge,
          captchaCode,
          generation,
        ).whenComplete(() {
          if (identical(_loginInFlight, operation)) _loginInFlight = null;
          if (identical(_authenticatingClient, active)) {
            _authenticatingClient = null;
          }
        });
    return _loginInFlight = operation;
  }

  /// 仅取消指定登录页仍在途的认证，不影响已提交的会话或其他客户端。
  void cancelLoginFor(CasClient client) {
    if (!identical(_authenticatingClient, client)) return;
    _generation++;
    _clearPreloadedSession();
    client.cancelAuthentication();
    _authenticatingClient = null;
  }

  Future<void> _loginInner(
    CasClient client,
    String username,
    String password,
    bool remember,
    CasCaptchaRequired? challenge,
    String captchaCode,
    int generation,
  ) async {
    if (challenge == null) {
      await client.login(username, password);
    } else {
      await client.loginWithCaptcha(
        username: username,
        password: password,
        challenge: challenge,
        code: captchaCode,
      );
    }
    if (generation != _generation) throw CasLoginException('本次登录已被新的操作取消');
    _applyLogin(client, username.trim(), remember ? password : null);
    _authenticatingClient = null;
    await _persist();
    if (generation != _generation) throw CasLoginException('本次登录已被新的操作取消');
    notifyListeners();
  }

  /// 用一个已经登录成功的 [client] 建立登录态。
  ///
  /// 登录页带验证码重试时用：多次提交必须复用同一个 CasClient，
  /// 否则每次换会话，验证码永远对不上。
  Future<void> adopt(
    CasClient client,
    String username,
    String password, {
    bool remember = true,
  }) async {
    final name = username.trim();
    _invalidateAuthentication();
    final generation = _generation;
    _applyLogin(client, name, remember ? password : null);
    await _persist();
    if (generation != _generation) throw CasLoginException('本次登录已被新的操作取消');
    notifyListeners();
  }

  void _applyLogin(CasClient client, String username, String? password) {
    _clearPreloadedSession();
    client.studentId = username;
    _recoveryCooldownUntil = null;
    _client = client;
    _studentId = username;
    _savedUsername = username;
    _savedPassword = password;
    _restored = true;
    _sessionCheckedAt = DateTime.now();
  }

  /// 在首帧之前预读本地已保存的学号，避免启动瞬间各页把未恢复误判成未登录。
  Future<void> preloadSavedAccount() async {
    if (activeAccount.isNotEmpty) return;
    final generation = _generation;
    StoredSession? stored;
    try {
      stored = await (() async {
        final pending = _writes;
        if (pending != null) await pending;
        if (generation != _generation) return null;
        return _store.load();
      })().timeout(
        const Duration(milliseconds: 500),
        onTimeout: () => null,
      );
    } catch (_) {
      return;
    }
    if (generation != _generation) return;
    if (stored != null && !_restored) {
      _preloadedSession = stored;
      _preloadedGeneration = generation;
      _preloadedUntil = DateTime.now().add(const Duration(seconds: 5));
    }
    final trimmed = stored?.username.trim() ?? '';
    if (trimmed.isEmpty || activeAccount.isNotEmpty) return;
    _savedUsername = trimmed;
    _studentId ??= trimmed;
  }

  /// 返回当前可感知的本地学号；内存还没有时读持久化记录（不会触发网络）。
  ///
  /// [refresh] 为 true 时跳过内存缓存、直接重读持久化记录，供小组件后台 Isolate
  /// 感知主进程发生的切号或退出。
  Future<String> resolveLocalAccount({bool refresh = false}) async {
    if (!refresh) {
      final active = activeAccount;
      if (active.isNotEmpty) return active;
    }
    final generation = _generation;
    String username;
    try {
      username = await _store.loadUsername().timeout(
        const Duration(milliseconds: 500),
        onTimeout: () => '',
      );
    } catch (_) {
      return '';
    }
    if (generation != _generation) return '';
    return username.trim();
  }

  /// 纯本地读取已保存的会话与凭据（不触发网络请求），用于脱离教务直连 `ids6` 静默认证。
  Future<StoredSession?> loadLocalSession() async {
    final generation = _generation;
    try {
      final pending = _writes;
      if (pending != null) await pending;
      final stored = await _store.load();
      if (generation != _generation || stored == null) return null;
      final savedUser = stored.username.trim();
      if (savedUser.isNotEmpty) {
        if (_savedUsername.isEmpty) _savedUsername = savedUser;
        _studentId ??= savedUser;
        if ((_savedPassword == null || _savedPassword!.isEmpty) &&
            _savedUsername == savedUser &&
            (stored.password?.isNotEmpty ?? false)) {
          _savedPassword = stored.password;
        }
      }
      return stored;
    } catch (_) {
      return null;
    }
  }

  /// 启动时恢复登录：cookie → CAS 静默 → 保存的密码，逐级降级。
  Future<void> restore() {
    final login = _loginInFlight;
    if (login != null) return login;
    final pending = _restoreInFlight;
    if (pending != null) return pending;
    if (_restored) return Future<void>.value();
    final generation = _generation;
    late final Future<void> operation;
    operation = _restoreInner()
        .timeout(
          recoveryTimeout,
          onTimeout: () => _restoreTimedOut(generation),
        )
        .whenComplete(() {
          if (identical(_restoreInFlight, operation)) _restoreInFlight = null;
        });
    return _restoreInFlight = operation;
  }

  void _restoreTimedOut(int generation) {
    if (generation != _generation) return;
    _invalidateAuthentication();
    _client = null;
    _restored = false;
    notifyListeners();
  }

  Future<void> _restoreInner() async {
    final generation = _generation;
    final deadline = DateTime.now().add(recoveryTimeout);
    Future<T> withinBudget<T>(Future<T> Function() operation) {
      final budget = deadline.difference(DateTime.now());
      if (budget <= Duration.zero) throw TimeoutException('会话恢复超时');
      return operation().timeout(budget);
    }

    _restored = true;
    try {
      StoredSession? stored;
      try {
        final pending = _writes;
        if (pending != null) await withinBudget(() => pending);
        if (generation != _generation) return;
        final cached = _preloadedSession;
        final reuse = cached != null &&
            _preloadedGeneration == generation &&
            (_preloadedUntil?.isAfter(DateTime.now()) ?? false);
        _clearPreloadedSession();
        stored = reuse ? cached : await withinBudget(_store.load);
      } catch (_) {
        if (generation == _generation) _restored = false;
        rethrow;
      }
      if (generation != _generation) return;
      if (stored != null) {
        _savedUsername = stored.username;
        _savedPassword = stored.password;
        _studentId = stored.username.isNotEmpty ? stored.username : null;
        final client = _clientFactory(stored.cookies);
        _authenticatingClient = client;
        client.studentId = _studentId;
        final valid = await withinBudget(client.checkSession);
        if (generation != _generation) return;
        if (valid) {
          _client = client;
          _sessionCheckedAt = DateTime.now();
          notifyListeners();
          return;
        }
        final silent = await withinBudget(client.silentLogin);
        if (generation != _generation) return;
        if (silent) {
          _client = client;
          _sessionCheckedAt = DateTime.now();
          await withinBudget(_persist);
          if (generation != _generation) return;
          notifyListeners();
          return;
        }
      }

      if (await withinBudget(_tryAutoLogin)) {
        notifyListeners();
        return;
      }
      if (generation != _generation) return;
      if (stored == null) {
        await withinBudget(_clearAll);
        return;
      }
      // Unreachable campus services do not revoke the local account or schedule.
      _client = null;
      _sessionCheckedAt = null;
      _restored = false;
      notifyListeners();
    } on TimeoutException {
      _restoreTimedOut(generation);
    }
  }

  /// 强制后台重登：先试 CAS 静默，再用本地保存的密码重新登录。
  /// 用于「会话半失效」——checkSession 通过但业务接口已经不可用的情况。
  ///
  /// [forcePassword] 为 true 时跳过 `silentLogin()`（它只检 jwglxt 会话），
  /// 直接用保存的账号密码重登 CAS 换取当前网络下的新 `CASTGC`。
  Future<bool> reauthenticate({bool forcePassword = false}) async {
    if (_loginInFlight != null) {
      return ensureSession();
    }
    if (_restoreInFlight != null) {
      if (!forcePassword) {
        return ensureSession();
      }
      final generation = _generation;
      try {
        await _restoreInFlight;
      } catch (_) {}
      if (generation != _generation) return false;
    }
    if (_client == null && !_restored && !forcePassword) {
      _recoveryCooldownUntil = null;
      return ensureSession();
    }
    return _startSessionRecovery(
      () => _reauthenticateInner(forcePassword: forcePassword),
      forcePassword: forcePassword,
    );
  }

  Future<bool> _startSessionRecovery(
    Future<bool> Function() recover, {
    bool applyCooldownOnFailure = false,
    bool forcePassword = false,
  }) async {
    while (true) {
      final pending = _sessionInFlight;
      if (pending != null) {
        if (!forcePassword || _sessionInFlightForcePassword) {
          return pending;
        }
        final generation = _generation;
        try {
          await pending;
        } catch (_) {}
        if (generation != _generation) return false;
        continue;
      }
      final generation = _generation;
      _sessionInFlightForcePassword = forcePassword;
      late final Future<bool> operation;
      operation = recover()
          .then((ok) {
            if (!ok && applyCooldownOnFailure && generation == _generation) {
              _recoveryCooldownUntil = DateTime.now().add(_recoveryCooldown);
            }
            return ok;
          })
          .timeout(
            recoveryTimeout,
            onTimeout: () {
              if (generation == _generation) {
                _invalidateAuthentication();
                _client = null;
                _restored = false;
                if (applyCooldownOnFailure) {
                  _recoveryCooldownUntil = DateTime.now().add(
                    _recoveryCooldown,
                  );
                }
                notifyListeners();
              }
              return false;
            },
          )
          .whenComplete(() {
            if (identical(_sessionInFlight, operation)) {
              _sessionInFlight = null;
              _sessionInFlightForcePassword = false;
            }
          });
      _sessionInFlight = operation;
      return operation;
    }
  }

  Future<bool> _reauthenticateInner({bool forcePassword = false}) async {
    final generation = _generation;
    final current = _client;
    if (!forcePassword && current != null) {
      _authenticatingClient = current;
      try {
        if (await current.silentLogin()) {
          if (generation != _generation) return false;
          _sessionCheckedAt = DateTime.now();
          await _persist();
          if (generation != _generation) return false;
          notifyListeners();
          return true;
        }
      } catch (_) {
        // 继续尝试密码登录
      }
    }
    if (_savedUsername.isEmpty || _savedPassword == null) {
      await loadLocalSession();
      if (generation != _generation) return false;
    }
    final username = _savedUsername;
    if (generation != _generation) return false;
    final password = _savedPassword;
    if (username.isEmpty || password == null || password.isEmpty) {
      return false;
    }
    try {
      final client = _clientFactory(const []);
      _authenticatingClient = client;
      await client.login(username, password);
      if (generation != _generation) return false;
      _applyLogin(client, username, password);
      await _persist();
      if (generation != _generation) return false;
      notifyListeners();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// 数据页调用：过期时自动恢复，尽量不让用户手动登录。
  ///
  /// 同一时刻只允许一次校验/重登。多个页面同时调本方法时，如果各自都去
  /// checkSession / silentLogin / 密码登录，就会同时向 CAS 发起多次登录，
  /// 互相把对方的会话顶掉——「到处乱点之后 CAS 就废了」有这一份功劳。
  Future<bool> ensureSession() {
    final login = _loginInFlight;
    if (login != null) {
      final generation = _generation;
      return login.then(
        (_) => generation == _generation && isLoggedIn,
        onError: (Object _) => false,
      );
    }
    final cooldownUntil = _recoveryCooldownUntil;
    if (cooldownUntil != null && DateTime.now().isBefore(cooldownUntil)) {
      debugPrint('[auth] 会话恢复冷却中，跳过本次重试');
      return Future<bool>.value(false);
    }
    // 失败后进入冷却：离线状态下别让每个页面都各触发一轮 CAS 登录。
    // 用户主动操作（reauthenticate / login）不受这里影响。
    return _startSessionRecovery(
      _ensureSessionInner,
      applyCooldownOnFailure: true,
    );
  }

  Future<bool> _ensureSessionInner() async {
    final generation = _generation;
    final login = _loginInFlight;
    if (login != null) {
      try {
        await login;
      } catch (_) {
        return false;
      }
      return generation == _generation && isLoggedIn;
    }
    if (_restoreInFlight != null || (_client == null && !_restored)) {
      await restore();
      return generation == _generation && isLoggedIn;
    }
    final client = _client;
    if (client == null) {
      return _tryAutoLogin();
    }
    final checkedAt = _sessionCheckedAt;
    if (checkedAt != null &&
        DateTime.now().difference(checkedAt) < _sessionTtl) {
      return true;
    }
    _authenticatingClient = client;
    if (await client.checkSession()) {
      if (generation != _generation) return false;
      _sessionCheckedAt = DateTime.now();
      return true;
    }
    if (generation != _generation) return false;
    _sessionCheckedAt = null;
    if (await client.silentLogin()) {
      if (generation != _generation) return false;
      _sessionCheckedAt = DateTime.now();
      await _persist();
      return generation == _generation;
    }
    if (generation != _generation) return false;
    return _tryAutoLogin();
  }

  /// 用本地保存的学号密码后台登录。
  ///
  /// 失败**不一定**是凭据错了：网络抖动、CAS 风控要求验证码、页面结构变化、
  /// 以及「网页端另开一个会话把 App 顶掉」都会让这里失败。
  ///
  /// 原来的写法是任何异常都走 `_savedPassword = null; _clearAll();`，
  /// 于是一次临时失败就把学号、密码、会话全部抹掉，之后所有页面都只能报
  /// 「请先登录」——用户表现为「突然 CAS 登录失败，怎么进都不行」。
  /// 现在只有服务端**明确拒绝凭据**时才清。
  Future<bool> _tryAutoLogin() async {
    final generation = _generation;
    final username = _savedUsername;
    final password = _savedPassword;
    if (username.isEmpty || password == null || password.isEmpty) {
      return false;
    }
    try {
      final client = _clientFactory(const []);
      _authenticatingClient = client;
      await client.login(username, password);
      if (generation != _generation) return false;
      _applyLogin(client, username, password);
      await _persist();
      if (generation != _generation) return false;
      notifyListeners();
      return true;
    } on CasCaptchaRequired {
      // 需要验证码 ≠ 凭据失效：保留密码，让用户手动登录一次即可
      return false;
    } on CasLoginException catch (e) {
      if (generation == _generation && _isCredentialRejection(e.message)) {
        _savedPassword = null;
        await _clearAll();
      }
      return false;
    } catch (_) {
      // 网络 / 解析 / 未知错误：保留凭据，下次再试
      return false;
    }
  }

  /// 服务端是否在明确表示「学号或密码不对 / 账号不可用」。
  static bool _isCredentialRejection(String message) {
    return RegExp(
      r'(?:密码|口令)(?:错误|不正确|有误|不匹配)|'
      r'(?:账号|账户|用户名|学号)(?:不存在|被锁定|已锁定|被禁用|已禁用|已停用)',
    ).hasMatch(message);
  }

  Future<void> logout() async {
    await _clearAll();
    notifyListeners();
  }

  Future<void> _clearAll() async {
    _invalidateAuthentication();
    _restored = true;
    _client = null;
    _studentId = null;
    _savedUsername = '';
    _savedPassword = null;
    _sessionCheckedAt = null;
    _recoveryCooldownUntil = null;
    await _enqueueWrite(() async {
      try {
        await _store.clear();
      } catch (e) {
        // 清不掉也不能让「退出登录」失败：内存里的登录态已经清了，
        // 下次启动最多是恢复出一个无效会话，会在 checkSession 处被拒。
        debugPrint('[auth] 清除本地登录态失败: ${e.runtimeType}');
      }
    });
  }

  void _invalidateAuthentication() {
    _generation++;
    _clearPreloadedSession();
    _authenticatingClient?.cancelAuthentication();
    _authenticatingClient = null;
    _restoreInFlight = null;
    _sessionInFlight = null;
    _sessionInFlightForcePassword = false;
    _loginInFlight = null;
    _sessionCheckedAt = null;
  }
}
