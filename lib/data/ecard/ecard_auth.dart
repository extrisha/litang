import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../app_exception.dart';
import '../auth/cas_client.dart';
import '../auth/jwgl_auth.dart';
import '../http/api_client.dart';
import 'ecard_config.dart';
import 'ecard_models.dart';
import 'ecard_session_store.dart';
import 'rsa_oaep.dart';

/// 校园卡 4 跳鉴权与自动续期状态机（单飞锁 + 本地加密持久化）。
///
/// 链路：学校 CAS/OAuth2 → WeLink `middleGroundToken`（2h）+ `refresh_token`（30天滚动）
/// → 免登 1.0 一次性 `code` → 学校一卡通 `sw-Authorization`（2h JWT）。
class EcardAuth {
  EcardAuth._({
    EcardSessionStore? store,
    EcardConfigService? configService,
    JwglAuth? jwgl,
    Dio? dio,
    DateTime Function()? now,
  }) : _store = store ?? EcardSessionStore(),
       _configService = configService ?? EcardConfigService.instance,
       _jwgl = jwgl ?? JwglAuth.instance,
       _dio = dio ?? ApiClient.dio,
       _now = now ?? DateTime.now;

  @visibleForTesting
  EcardAuth.forTesting({
    required EcardSessionStore store,
    required EcardConfigService configService,
    required JwglAuth jwgl,
    required Dio dio,
    DateTime Function()? now,
  }) : _store = store, // ignore: prefer_initializing_formals
       // ignore: prefer_initializing_formals
       _configService = configService,
       // ignore: prefer_initializing_formals
       _jwgl = jwgl,
       // ignore: prefer_initializing_formals
       _dio = dio,
       _now = now ?? DateTime.now;

  static final EcardAuth instance = EcardAuth._();

  final EcardSessionStore _store;
  final EcardConfigService _configService;
  final JwglAuth _jwgl;
  final Dio _dio;
  final DateTime Function() _now;

  EcardStoredSession? _session;
  String? _cachedPublicKey;
  Future<String>? _swInFlight;
  bool _swInFlightForced = false;
  bool _swInFlightAllowCas = true;
  Future<void>? _webLoginInFlight;
  int _generation = 0;

  int get _nowSec => _now().millisecondsSinceEpoch ~/ 1000;

  @visibleForTesting
  static bool isSessionFresher(
    EcardStoredSession candidate,
    EcardStoredSession current,
  ) {
    if (candidate.updatedAt != current.updatedAt) {
      return candidate.updatedAt > current.updatedAt;
    }
    if (candidate.refreshExpiresAt != current.refreshExpiresAt) {
      return candidate.refreshExpiresAt > current.refreshExpiresAt;
    }
    if (candidate.middleGroundExpiresAt != current.middleGroundExpiresAt) {
      return candidate.middleGroundExpiresAt > current.middleGroundExpiresAt;
    }
    final candSwExp = EcardSessionStore.parseJwtExp(candidate.swToken);
    final currSwExp = EcardSessionStore.parseJwtExp(current.swToken);
    if (candSwExp != currSwExp) {
      return candSwExp > currSwExp;
    }
    if (current.refreshToken.isEmpty && candidate.refreshToken.isNotEmpty) {
      return true;
    }
    if (current.swToken.isEmpty && candidate.swToken.isNotEmpty) {
      return true;
    }
    return false;
  }

  Future<EcardStoredSession> _loadSession({
    bool reloadFromStore = false,
    bool refreshAccountFromStore = false,
    int? gen,
  }) async {
    final expectedGen = gen ?? _generation;
    final activeAccount = refreshAccountFromStore
        ? await _jwgl.resolveLocalAccount(refresh: true)
        : await _jwgl.resolveLocalAccount();
    if (expectedGen != _generation) {
      return const EcardStoredSession(username: '', deviceId: '');
    }
    final mem = _session;
    EcardStoredSession? current;
    var diskMissingInBackground = false;
    if (reloadFromStore || mem == null) {
      final disk = await _store.load();
      if (expectedGen != _generation) {
        return const EcardStoredSession(username: '', deviceId: '');
      }
      if (disk == null) {
        if (refreshAccountFromStore) {
          _session = null;
          current = null;
          diskMissingInBackground = true;
        } else {
          current = mem;
        }
      } else if (mem == null) {
        current = disk;
      } else if (disk.username.isNotEmpty &&
          mem.username.isNotEmpty &&
          disk.username != mem.username) {
        if (activeAccount.isNotEmpty && disk.username == activeAccount) {
          current = disk;
        } else if (activeAccount.isNotEmpty && mem.username == activeAccount) {
          current = mem;
        } else {
          current = isSessionFresher(disk, mem) ? disk : mem;
        }
      } else {
        current = isSessionFresher(disk, mem) ? disk : mem;
      }
    } else {
      current = mem;
    }

    if (refreshAccountFromStore &&
        activeAccount.isEmpty &&
        current != null &&
        current.username.isNotEmpty) {
      // 后台 Isolate 检测到 SessionStore 已无账号（可能刚登出或本地读取超时）：
      // 静默跳过预热，既不回写/刷新旧账号，也不误删磁盘。
      _session = null;
      current = null;
      diskMissingInBackground = true;
    } else if (current != null && activeAccount.isNotEmpty) {
      final hasForeignOwner =
          current.username.isNotEmpty && current.username != activeAccount;
      final hasAnonymousTokens =
          current.username.isEmpty &&
          (current.refreshToken.isNotEmpty ||
              current.middleGroundToken.isNotEmpty ||
              current.swToken.isNotEmpty);
      if (hasForeignOwner || hasAnonymousTokens) {
        // 切号或新登录教务后，严禁复用旧账号或未知归属网页认证的一卡通凭据
        await _store.clear();
        if (expectedGen != _generation) {
          return const EcardStoredSession(username: '', deviceId: '');
        }
        _session = null;
        current = null;
      }
    }
    if (expectedGen != _generation) {
      return const EcardStoredSession(username: '', deviceId: '');
    }
    if (current == null) {
      final empty = EcardStoredSession(
        username: activeAccount,
        deviceId: EcardSessionStore.generateUuidV4(),
      );
      if (!diskMissingInBackground) {
        _session = empty;
      }
      return empty;
    }
    if (current.deviceId.isEmpty) {
      current = current.copyWith(deviceId: EcardSessionStore.generateUuidV4());
    }
    if (current.username.isEmpty && activeAccount.isNotEmpty) {
      current = current.copyWith(username: activeAccount);
    }
    _session = current;
    return current;
  }

  Future<void> _saveSession(EcardStoredSession session, int gen) async {
    if (gen != _generation) return;
    final nowMs = _now().millisecondsSinceEpoch;
    final floorMs = (_session?.updatedAt ?? 0) > session.updatedAt
        ? (_session?.updatedAt ?? 0)
        : session.updatedAt;
    final stamped = session.copyWith(
      updatedAt: nowMs > floorMs ? nowMs : floorMs + 1,
    );
    _session = stamped;
    await _store.save(stamped);
  }

  /// 获取有效 `sw-Authorization`，必要时自动按状态机静默续期。
  Future<String> ensureSwToken({bool forceRefresh = false}) =>
      _ensureSwToken(forceRefresh: forceRefresh);

  Future<String> _ensureSwToken({
    bool forceRefresh = false,
    bool fromBackground = false,
    bool allowCasFallback = true,
  }) async {
    while (true) {
      final pending = _swInFlight;
      if (pending != null) {
        if ((!forceRefresh || _swInFlightForced) &&
            (!allowCasFallback || _swInFlightAllowCas)) {
          return pending;
        }
        await pending.catchError((Object _) => '');
        continue;
      }
      _swInFlightForced = forceRefresh;
      _swInFlightAllowCas = allowCasFallback;
      late final Future<String> op;
      op =
          _ensureSwTokenInner(
            forceRefresh: forceRefresh,
            fromBackground: fromBackground,
            allowCasFallback: allowCasFallback,
          ).whenComplete(() {
            if (identical(_swInFlight, op)) {
              _swInFlight = null;
              _swInFlightForced = false;
              _swInFlightAllowCas = true;
            }
          });
      _swInFlight = op;
      return op;
    }
  }

  /// 饭点前预热窗口：早餐 07:00–08:30、午餐 10:30–12:00、晚餐 16:30–18:00。
  static bool isPrewarmWindow(DateTime now) {
    final m = now.hour * 60 + now.minute;
    return (m >= 7 * 60 && m <= 8 * 60 + 30) ||
        (m >= 10 * 60 + 30 && m <= 12 * 60) ||
        (m >= 16 * 60 + 30 && m <= 18 * 60);
  }

  /// 仅在饭点前窗口内顺路预热（供桌面小组件后台回调调用）。
  Future<void> warmUpIfMealWindow([DateTime? now]) async {
    if (!isPrewarmWindow(now ?? _now())) return;
    await warmUp(fromBackground: true);
  }

  /// 后台静默预热：仅预读本地凭据并在存在有效 `refreshToken` 时提前刷新 `sw-Authorization`，
  /// 不触发 CAS 登录或 WebView，不抛异常。
  Future<void> warmUp({bool fromBackground = false}) async {
    try {
      final session = await _loadSession(
        reloadFromStore: fromBackground,
        refreshAccountFromStore: fromBackground,
      );
      if (session.swToken.isNotEmpty &&
          EcardSessionStore.parseJwtExp(session.swToken) > _nowSec + 300) {
        return;
      }
      if (session.refreshToken.isNotEmpty &&
          session.refreshExpiresAt > _nowSec) {
        await _ensureSwToken(
          fromBackground: fromBackground,
          allowCasFallback: false,
        );
      }
    } catch (e) {
      // 后台预热静默失败，不影响主流程
      debugPrint('[ecard] 后台预热跳过: ${e.runtimeType}');
    }
  }

  Future<String> _ensureSwTokenInner({
    required bool forceRefresh,
    required bool fromBackground,
    required bool allowCasFallback,
  }) async {
    final gen = _generation;
    var session = await _loadSession(
      reloadFromStore: fromBackground,
      refreshAccountFromStore: fromBackground,
      gen: gen,
    );
    if (gen != _generation) {
      throw const EcardException(AppFailure.auth, '账号登录态已变更，请重试');
    }

    if (!forceRefresh &&
        session.swToken.isNotEmpty &&
        EcardSessionStore.parseJwtExp(session.swToken) > _nowSec + 300) {
      return session.swToken;
    }

    if (!fromBackground) {
      // 内存缺失或临期时重读磁盘，吸收后台 Isolate 预热产出的新 swToken / refreshToken
      session = await _loadSession(reloadFromStore: true, gen: gen);
      if (gen != _generation) {
        throw const EcardException(AppFailure.auth, '账号登录态已变更，请重试');
      }
      if (!forceRefresh &&
          session.swToken.isNotEmpty &&
          EcardSessionStore.parseJwtExp(session.swToken) > _nowSec + 300) {
        return session.swToken;
      }
    }

    final config = await _configService.resolve();
    if (gen != _generation) {
      throw const EcardException(AppFailure.auth, '账号登录态已变更，请重试');
    }

    // 第一阶段：确保 middleGroundToken 可用
    if (session.middleGroundToken.isEmpty ||
        session.middleGroundExpiresAt <= _nowSec + 120) {
      session = await _ensureMiddleGroundToken(
        session,
        config,
        gen,
        fromBackground: fromBackground,
        allowCasFallback: allowCasFallback,
      );
      if (gen != _generation) {
        throw const EcardException(AppFailure.auth, '账号登录态已变更，请重试');
      }
    }

    // 第二阶段：取一次性 96 位免登 1.0 code（失败则作废 middleGroundToken 重试一轮）
    String authCode;
    try {
      authCode = await _fetchSsoAuthCode(config, session.middleGroundToken);
    } on EcardException catch (e) {
      if (e.failure != AppFailure.auth) rethrow;
      if (gen != _generation) {
        throw const EcardException(AppFailure.auth, '账号登录态已变更，请重试');
      }
      session = session.copyWith(
        middleGroundToken: '',
        middleGroundExpiresAt: 0,
      );
      await _saveSession(session, gen);
      session = await _ensureMiddleGroundToken(
        session,
        config,
        gen,
        fromBackground: fromBackground,
        allowCasFallback: allowCasFallback,
      );
      if (gen != _generation) {
        throw const EcardException(AppFailure.auth, '账号登录态已变更，请重试');
      }
      authCode = await _fetchSsoAuthCode(config, session.middleGroundToken);
    }
    if (gen != _generation) {
      throw const EcardException(AppFailure.auth, '账号登录态已变更，请重试');
    }

    // 第三阶段：用一次性 code 换取一卡通 2h sw-Authorization
    final swToken = await _exchangeSwToken(config, authCode);
    if (gen != _generation) {
      throw const EcardException(AppFailure.auth, '账号登录态已变更，请重试');
    }
    await _saveSession(session.copyWith(swToken: swToken), gen);
    return swToken;
  }

  Future<EcardStoredSession> _ensureMiddleGroundToken(
    EcardStoredSession session,
    EcardConfig config,
    int gen, {
    bool fromBackground = false,
    bool allowCasFallback = true,
  }) async {
    if (session.refreshToken.isNotEmpty && session.refreshExpiresAt > _nowSec) {
      final attemptedRt = session.refreshToken;
      try {
        final refreshed = await _loginPReg(
          config: config,
          session: session,
          refreshToken: attemptedRt,
        );
        await _saveSession(refreshed, gen);
        return refreshed;
      } on EcardException catch (e) {
        if (e.failure == AppFailure.network) rethrow;
        // 可能是跨 Isolate 并发轮换了 refresh_token：重读存储检查是否有更新凭证
        final latest = await _loadSession(
          reloadFromStore: true,
          refreshAccountFromStore: fromBackground,
          gen: gen,
        );
        if (gen != _generation) {
          throw const EcardException(AppFailure.auth, '账号登录态已变更，请重试');
        }
        if (latest.middleGroundToken.isNotEmpty &&
            latest.middleGroundExpiresAt > _nowSec + 120) {
          return latest;
        }
        if (latest.refreshToken.isNotEmpty &&
            latest.refreshToken != attemptedRt &&
            latest.refreshExpiresAt > _nowSec) {
          try {
            final retried = await _loginPReg(
              config: config,
              session: latest,
              refreshToken: latest.refreshToken,
            );
            if (gen != _generation) {
              throw const EcardException(AppFailure.auth, '账号登录态已变更，请重试');
            }
            await _saveSession(retried, gen);
            return retried;
          } on EcardException catch (retryErr) {
            if (retryErr.failure == AppFailure.network) rethrow;
          }
        }
        // refresh_token 已失效，继续尝试 CAS 静默换取新 OAuth2 code（若允许）
      }
    }

    if (gen != _generation) {
      throw const EcardException(AppFailure.auth, '账号登录态已变更，请重试');
    }
    if (!allowCasFallback) {
      throw const EcardException(AppFailure.auth, '校园卡预热会话已失效');
    }

    final oauthCode = await _silentCasOAuthCode(config);
    if (gen != _generation) {
      throw const EcardException(AppFailure.auth, '账号登录态已变更，请重试');
    }
    if (oauthCode == null || oauthCode.isEmpty) {
      throw const EcardException(
        AppFailure.auth,
        '请先完成统一身份认证后查看消费码',
        needsWebAuth: true,
      );
    }

    var resolvedSession = session;
    if (resolvedSession.username.isEmpty) {
      final account = await _jwgl.resolveLocalAccount();
      if (gen != _generation) {
        throw const EcardException(AppFailure.auth, '账号登录态已变更，请重试');
      }
      if (account.isNotEmpty) {
        resolvedSession = resolvedSession.copyWith(username: account);
      }
    }

    final loggedIn = await _loginPReg(
      config: config,
      session: resolvedSession,
      oauthCode: oauthCode,
    );
    await _saveSession(loggedIn, gen);
    return loggedIn;
  }

  /// 由 WebView 兜底拦截到 `magcallback.html?code=...` 后调用。
  Future<void> completeWebOAuth(String oauthCode) {
    final code = oauthCode.trim();
    if (code.isEmpty) {
      return Future<void>.error(
        const EcardException(AppFailure.auth, '未获取到有效的统一身份认证授权码'),
      );
    }
    final pending = _webLoginInFlight;
    if (pending != null) return pending;
    late final Future<void> op;
    op = _completeWebOAuthInner(code).whenComplete(() {
      if (identical(_webLoginInFlight, op)) _webLoginInFlight = null;
    });
    return _webLoginInFlight = op;
  }

  Future<void> _completeWebOAuthInner(String oauthCode) async {
    final gen = _generation;
    final config = await _configService.resolve();
    final session = await _loadSession(reloadFromStore: true, gen: gen);
    if (gen != _generation) return;
    final updated = await _loginPReg(
      config: config,
      session: session,
      oauthCode: oauthCode,
    );
    if (gen != _generation) return;
    final clearedSw = updated.copyWith(swToken: '');
    await _saveSession(clearedSw, gen);
    final authCode = await _fetchSsoAuthCode(
      config,
      clearedSw.middleGroundToken,
    );
    if (gen != _generation) return;
    final swToken = await _exchangeSwToken(config, authCode);
    if (gen != _generation) return;
    await _saveSession(clearedSw.copyWith(swToken: swToken), gen);
  }

  /// 清空当前 `sw-Authorization`，下次取码会重新换票。
  Future<void> invalidateSwToken() async {
    final gen = _generation;
    final previousSw = _session?.swToken ?? '';
    final previousUpdatedAt = _session?.updatedAt ?? 0;
    final current = await _loadSession(reloadFromStore: true, gen: gen);
    if (gen != _generation || current.swToken.isEmpty) return;
    if (previousSw.isNotEmpty &&
        current.updatedAt > previousUpdatedAt &&
        current.swToken != previousSw &&
        EcardSessionStore.parseJwtExp(current.swToken) > _nowSec + 300) {
      // 磁盘已被另一 Isolate 预热为更新的有效 swToken，保留磁盘新凭据避免回写覆盖
      return;
    }
    await _saveSession(current.copyWith(swToken: ''), gen);
  }

  /// 退出登录或切号时彻底清除本地一卡通凭据。
  Future<void> clear() async {
    _generation++;
    _session = null;
    _cachedPublicKey = null;
    _swInFlight = null;
    _swInFlightForced = false;
    _swInFlightAllowCas = true;
    _webLoginInFlight = null;
    await _store.clear();
  }

  Future<String> _fetchPublicKey(EcardConfig config) async {
    final cached = _cachedPublicKey;
    if (cached != null && cached.isNotEmpty) return cached;
    final Response<dynamic> resp;
    try {
      resp = await _dio.get<dynamic>(
        '${config.welinkApiBase}/mcloud/mag/FreeProxyForText/sso/v1/client/encryp/user/public_key',
        options: Options(responseType: ResponseType.plain),
      );
    } catch (e) {
      throw EcardException(
        AppFailure.network,
        '连接 WeLink 认证服务失败，请检查网络',
        cause: e,
      );
    }
    final map = _decodeJsonMap(resp.data);
    final key = (map?['data'] as String? ?? '').trim();
    if ((resp.statusCode ?? 0) != 200 || key.isEmpty) {
      throw const EcardException(AppFailure.server, '获取认证公钥失败，请稍后重试');
    }
    _cachedPublicKey = key;
    return key;
  }

  Future<EcardStoredSession> _loginPReg({
    required EcardConfig config,
    required EcardStoredSession session,
    String? oauthCode,
    String? refreshToken,
  }) async {
    final isRefresh = refreshToken != null && refreshToken.isNotEmpty;
    final path = isRefresh ? 'refresh' : 'callback';

    for (var attempt = 0; attempt < 2; attempt++) {
      final pubKey = await _fetchPublicKey(config);
      final String encryptedTenant;
      try {
        encryptedTenant = RsaOaep.encryptBase64(config.tenantId, pubKey);
      } catch (e) {
        _cachedPublicKey = null;
        throw EcardException(AppFailure.parse, '认证公钥解析失败，请重试', cause: e);
      }

      final body = <String, dynamic>{
        'tenantid': encryptedTenant,
        'publicKeyFlag': '0',
        'thirdAuthType': '3',
        if (isRefresh) 'refresh_token': refreshToken,
        if (!isRefresh) 'code': oauthCode ?? '',
        if (!isRefresh) 'authType': 'phone',
      };

      final Response<dynamic> resp;
      try {
        resp = await _dio.post<dynamic>(
          '${config.welinkApiBase}/mcloud/mag/pc/v9/$path/LoginPReg',
          data: body,
          options: Options(
            responseType: ResponseType.plain,
            headers: <String, String>{
              'Content-Type': 'application/json',
              'User-Agent': 'WeLink-meeting',
              'lang': 'zh',
              'uuid': session.deviceId,
            },
          ),
        );
      } catch (e) {
        throw EcardException(AppFailure.network, '登录校园卡认证中台超时，请检查网络', cause: e);
      }

      final map = _decodeJsonMap(resp.data);
      if (map == null) {
        throw const EcardException(AppFailure.parse, '认证中台返回格式异常，请稍后重试');
      }
      final dataMap = map['data'] is Map
          ? Map<String, dynamic>.from(map['data'] as Map)
          : const <String, dynamic>{};
      final token =
          (map['crypt_token'] as String?) ??
          (map['middleGroundToken'] as String?) ??
          (dataMap['crypt_token'] as String?) ??
          '';
      if (token.isEmpty) {
        final errCode = '${map['errorCode'] ?? map['code'] ?? ''}';
        if (errCode == '1102') {
          _cachedPublicKey = null;
          if (attempt == 0) continue;
        }
        final msg =
            (map['message'] as String?) ??
            (map['errorMessage'] as String?) ??
            '认证会话已失效';
        throw EcardException(AppFailure.auth, '校园卡认证失败：$msg');
      }

      final now = _nowSec;
      final expiresIn = (map['expires_in'] as num?)?.toInt() ?? 7200;
      final nextRt =
          (map['refresh_token'] as String?) ??
          (map['refreshToken'] as String?) ??
          '';
      final rtExpiresIn =
          (map['refresh_expires_in'] as num?)?.toInt() ??
          (map['refreshTokenExpiresIn'] as num?)?.toInt() ??
          2592008;

      return session.copyWith(
        middleGroundToken: token,
        middleGroundExpiresAt: now + expiresIn,
        refreshToken: nextRt.isNotEmpty ? nextRt : session.refreshToken,
        refreshExpiresAt: nextRt.isNotEmpty
            ? now + rtExpiresIn
            : session.refreshExpiresAt,
      );
    }
    throw const EcardException(AppFailure.auth, '校园卡认证失败，请重新认证');
  }

  Future<String> _fetchSsoAuthCode(
    EcardConfig config,
    String middleGroundToken,
  ) async {
    final Response<dynamic> resp;
    try {
      resp = await _dio.post<dynamic>(
        '${config.welinkApiBase}/mcloud/mag/ProxyForText/ssoauth/v1/code',
        options: Options(
          responseType: ResponseType.plain,
          headers: <String, String>{
            'Content-Type': 'application/json',
            'Cookie': 'token=$middleGroundToken',
            'x-wlk-Authorization': middleGroundToken,
          },
        ),
      );
    } catch (e) {
      throw EcardException(AppFailure.network, '获取一卡通授权票据超时，请检查网络', cause: e);
    }

    if ((resp.statusCode ?? 0) == 401 || (resp.statusCode ?? 0) == 403) {
      throw const EcardException(AppFailure.auth, 'WeLink 会话已过期');
    }
    final map = _decodeJsonMap(resp.data);
    final code = map?['code'];
    if (code is! String || code.isEmpty) {
      throw const EcardException(AppFailure.auth, '取免登票据失败，需要重新认证');
    }
    return code;
  }

  Future<String> _exchangeSwToken(EcardConfig config, String authCode) async {
    final Response<dynamic> resp;
    try {
      resp = await _dio.post<dynamic>(
        '${config.ecardApiBase}/auth/token',
        data: <String, String>{'code': authCode},
        options: Options(
          responseType: ResponseType.plain,
          headers: const <String, String>{'Content-Type': 'application/json'},
        ),
      );
    } catch (e) {
      throw EcardException(AppFailure.network, '连接学校一卡通服务失败，请检查网络', cause: e);
    }

    final map = _decodeJsonMap(resp.data);
    if (map == null || (map['code'] as num?)?.toInt() != 0) {
      final msg = (map?['message'] as String?) ?? '请稍后重试';
      throw EcardException(AppFailure.server, '换取一卡通会话失败：$msg');
    }
    final data = map['data'];
    final swToken = data is Map ? (data['token'] as String? ?? '').trim() : '';
    if (swToken.isEmpty) {
      throw const EcardException(AppFailure.parse, '一卡通返回凭证为空，请重试');
    }
    return swToken;
  }

  /// 直连公网 `ids6.usst.edu.cn` 完成 OAuth2 静默授权（不依赖教务 `jwgl.usst.edu.cn`）；
  /// 若 `CASTGC` 已失效且本地保存了密码，则就地在 `ids6` 登录页提交凭据换取 `code`。
  Future<String?> _silentCasOAuthCode(EcardConfig config) async {
    try {
      final local = await _jwgl.loadLocalSession();
      if (!_jwgl.isLoggedIn &&
          local == null &&
          _jwgl.activeAccount.isNotEmpty) {
        await _jwgl.restore();
      }

      final existingClient = _jwgl.client;
      final localUser = local?.username.trim() ?? '';
      final username = _jwgl.savedUsername.isNotEmpty
          ? _jwgl.savedUsername
          : (localUser.isNotEmpty ? localUser : _jwgl.activeAccount);
      final password = (_jwgl.savedPassword?.isNotEmpty ?? false)
          ? _jwgl.savedPassword
          : local?.password;

      final workingJar = CasCookieJar();
      final seedCookies = existingClient?.jar.cookies ?? local?.cookies;
      if (seedCookies != null && seedCookies.isNotEmpty) {
        workingJar.cookies.addAll(seedCookies);
      }

      final hasPassword =
          username.isNotEmpty && password != null && password.isNotEmpty;
      if (existingClient == null &&
          workingJar.cookies.isEmpty &&
          !hasPassword) {
        return null;
      }

      final state = EcardSessionStore.generateUuidV4();
      final firstHop = await _followOAuthRedirects(
        workingJar,
        config,
        startUri: config.buildAuthorizeUri(state),
        expectedState: state,
      );
      if (firstHop.authCode != null) {
        _syncAuthserverCookies(existingClient, username, workingJar);
        return firstHop.authCode;
      }

      if (!hasPassword || !firstHop.canSubmitCasForm) {
        return null;
      }

      final loginUri = firstHop.landingUri!;
      final loginHtml = firstHop.body ?? '';
      final tokens = CasTokens.parse(loginHtml);
      if (tokens == null) return null;

      if (await _needCasCaptcha(workingJar, loginUri, username)) {
        return null;
      }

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

      final postCookie = workingJar.headerFor(loginUri);
      final postResp = await _dio.postUri<String>(
        loginUri,
        data: form,
        options: Options(
          followRedirects: false,
          responseType: ResponseType.plain,
          contentType: Headers.formUrlEncodedContentType,
          extra: const <String, dynamic>{'skipRetry': true},
          headers: <String, String>{
            'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
            'Referer': loginUri.toString(),
            'User-Agent': CasClient.userAgent,
            'Cookie': ?postCookie,
          },
        ),
      );
      _absorbJarCookies(workingJar, loginUri, postResp);

      final postCode = postResp.statusCode ?? 0;
      final postLoc = postResp.headers.value('location');
      if (postCode < 300 ||
          postCode >= 400 ||
          postLoc == null ||
          postLoc.isEmpty) {
        return null;
      }

      final next = loginUri.resolve(postLoc);
      final directCode = config.extractOAuthCode(next, expectedState: state);
      if (directCode != null) {
        _syncAuthserverCookies(existingClient, username, workingJar);
        return directCode;
      }
      if (config.isOAuthCallbackUri(next) || !config.isAllowedOAuthUri(next)) {
        return null;
      }

      final secondHop = await _followOAuthRedirects(
        workingJar,
        config,
        startUri: upgradeCasUrl(next),
        expectedState: state,
      );
      if (secondHop.authCode != null) {
        _syncAuthserverCookies(existingClient, username, workingJar);
        return secondHop.authCode;
      }
    } catch (e) {
      debugPrint('[ecard] CAS 静默授权失败，将回退网页认证: ${e.runtimeType}');
    }
    return null;
  }

  static bool _isTrustedCasLoginUri(Uri uri) {
    if (uri.scheme != 'https') return false;
    final host = uri.host.toLowerCase();
    final isUsst = host == 'usst.edu.cn' || host.endsWith('.usst.edu.cn');
    return isUsst && uri.path.toLowerCase().contains('authserver');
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

  void _syncAuthserverCookies(
    CasClient? client,
    String username,
    CasCookieJar workingJar,
  ) {
    if (client == null ||
        username.trim().isEmpty ||
        _jwgl.activeAccount != username.trim()) {
      return;
    }
    for (final c in workingJar.cookies) {
      if (!c.matchesHost('ids6.usst.edu.cn')) continue;
      client.jar.cookies.removeWhere(
        (old) =>
            old.name == c.name && old.domain == c.domain && old.path == c.path,
      );
      client.jar.cookies.add(c);
    }
  }

  Future<bool> _needCasCaptcha(
    CasCookieJar jar,
    Uri loginUri,
    String username,
  ) async {
    try {
      final uri = Uri(
        scheme: 'https',
        host: loginUri.host,
        path: '/authserver/needCaptcha.html',
        queryParameters: <String, String>{'username': username.trim()},
      );
      final cookie = jar.headerFor(uri);
      final resp = await _dio.getUri<String>(
        uri,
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
    } catch (_) {
      return false;
    }
  }

  Future<
    ({String? authCode, Uri? landingUri, String? body, bool canSubmitCasForm})
  >
  _followOAuthRedirects(
    CasCookieJar jar,
    EcardConfig config, {
    required Uri startUri,
    required String expectedState,
  }) async {
    var current = startUri;
    for (var hop = 0; hop < 12; hop++) {
      final cookie = jar.headerFor(current);
      final resp = await _dio.getUri<String>(
        current,
        options: Options(
          followRedirects: false,
          responseType: ResponseType.plain,
          extra: const <String, dynamic>{'skipRetry': true},
          headers: <String, String>{
            'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
            'User-Agent': CasClient.userAgent,
            'Cookie': ?cookie,
          },
        ),
      );
      _absorbJarCookies(jar, current, resp);
      final code = resp.statusCode ?? 0;
      final location = resp.headers.value('location');
      if (code >= 300 &&
          code < 400 &&
          location != null &&
          location.isNotEmpty) {
        final next = current.resolve(location);
        final authCode = config.extractOAuthCode(
          next,
          expectedState: expectedState,
        );
        if (authCode != null) {
          return (
            authCode: authCode,
            landingUri: next,
            body: null,
            canSubmitCasForm: false,
          );
        }
        if (config.isOAuthCallbackUri(next) ||
            !config.isAllowedOAuthUri(next)) {
          return (
            authCode: null,
            landingUri: next,
            body: null,
            canSubmitCasForm: false,
          );
        }
        current = upgradeCasUrl(next);
        continue;
      }
      if (code == 200 && _isTrustedCasLoginUri(current)) {
        return (
          authCode: null,
          landingUri: current,
          body: resp.data,
          canSubmitCasForm: true,
        );
      }
      break;
    }
    return (
      authCode: null,
      landingUri: current,
      body: null,
      canSubmitCasForm: false,
    );
  }

  static Map<String, dynamic>? _decodeJsonMap(Object? raw) =>
      decodeEcardJsonMap(raw);
}
