import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../cache_store.dart';
import '../http/api_client.dart';

/// 校园卡 / WeLink 接入参数，支持远程静态配置与内置默认值回退。
class EcardConfig {
  const EcardConfig({
    required this.tenantId,
    required this.welinkApiBase,
    required this.ecardApiBase,
    required this.oauthClientId,
    required this.oauthAuthorizeBase,
    required this.oauthRedirectUri,
    required this.oauthCallbackMatch,
  });

  final String tenantId;
  final String welinkApiBase;
  final String ecardApiBase;
  final String oauthClientId;
  final String oauthAuthorizeBase;
  final String oauthRedirectUri;
  final String oauthCallbackMatch;

  static const EcardConfig defaults = EcardConfig(
    tenantId: '9E3B46CB89164F9A94C0DDD2D2E35446',
    welinkApiBase: 'https://api.welink.huaweicloud.com',
    ecardApiBase: 'https://ecard.usst.edu.cn/yw',
    oauthClientId: 'xKAs6M4X',
    oauthAuthorizeBase:
        'https://ids6.usst.edu.cn/authserver/oauth2.0/authorize',
    oauthRedirectUri:
        'https://api.welink.huaweicloud.com/sso/oauth2/magcallback.html',
    oauthCallbackMatch: 'sso/oauth2/magcallback',
  );

  static final RegExp _tenantPattern = RegExp(r'^[0-9A-Fa-f]{32}$');

  /// 生成学校统一身份认证 OAuth2 授权入口 URL。
  Uri buildAuthorizeUri(String state) {
    final base = Uri.parse(oauthAuthorizeBase);
    return base.replace(
      queryParameters: <String, String>{
        'response_type': 'code',
        'client_id': oauthClientId,
        'redirect_uri': oauthRedirectUri,
        'state': state,
      },
    );
  }

  static bool _isUsstHost(String host) =>
      host == 'usst.edu.cn' || host.endsWith('.usst.edu.cn');

  static bool _isWelinkHost(String host) =>
      host == 'huaweicloud.com' ||
      host.endsWith('.huaweicloud.com') ||
      _isUsstHost(host);

  String get _callbackHost {
    final redirectHost =
        Uri.tryParse(oauthRedirectUri)?.host.toLowerCase() ?? '';
    if (redirectHost.isNotEmpty) return redirectHost;
    return Uri.tryParse(welinkApiBase)?.host.toLowerCase() ?? '';
  }

  /// 校验 WebView 导航目标是否属于学校统一认证或 WeLink 回调白名单。
  bool isAllowedOAuthUri(Uri uri) {
    if (uri.scheme == 'about' && uri.path == 'blank') return true;
    if (uri.scheme != 'http' && uri.scheme != 'https') return false;
    final host = uri.host.toLowerCase();
    final welinkHost = Uri.tryParse(welinkApiBase)?.host.toLowerCase() ?? '';
    final cbHost = _callbackHost;
    return _isUsstHost(host) ||
        (welinkHost.isNotEmpty && host == welinkHost) ||
        (cbHost.isNotEmpty && host == cbHost);
  }

  /// 判断 [uri] 是否命中 WeLink OAuth2 回调路径且主机匹配（强制 HTTPS）。
  bool isOAuthCallbackUri(Uri uri) {
    if (uri.scheme != 'https') return false;
    final cbHost = _callbackHost;
    if (cbHost.isEmpty || uri.host.toLowerCase() != cbHost) {
      return false;
    }
    return uri.path.contains(oauthCallbackMatch);
  }

  /// 若 [uri] 命中 OAuth2 回调特征且（若传入）`state` 匹配，提取非空 `code` 参数；否则返回 null。
  String? extractOAuthCode(Uri uri, {String? expectedState}) {
    if (!isOAuthCallbackUri(uri)) return null;
    if (expectedState != null && expectedState.isNotEmpty) {
      final actualState = uri.queryParameters['state']?.trim() ?? '';
      if (actualState != expectedState) return null;
    }
    final code = uri.queryParameters['code']?.trim();
    return (code != null && code.isNotEmpty) ? code : null;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'tenant_id': tenantId,
    'welink_api_base': welinkApiBase,
    'ecard_api_base': ecardApiBase,
    'oauth_client_id': oauthClientId,
    'oauth_authorize_base': oauthAuthorizeBase,
    'oauth_redirect_uri': oauthRedirectUri,
    'oauth_callback_match': oauthCallbackMatch,
  };

  /// 解析并校验配置 JSON；缺失可选字段用 [defaults] 补齐，非法返回 null。
  static EcardConfig? fromJson(Map<String, dynamic> map) {
    final tenantId = (map['tenant_id'] as String? ?? '').trim();
    if (!_tenantPattern.hasMatch(tenantId)) {
      return null;
    }

    String pickHttps(
      String key,
      String fallback, {
      required bool Function(String host) allowHost,
    }) {
      final raw = (map[key] as String? ?? '').trim();
      final value = raw.isEmpty ? fallback : raw;
      final uri = Uri.tryParse(value);
      if (uri == null ||
          uri.scheme != 'https' ||
          uri.host.isEmpty ||
          !allowHost(uri.host.toLowerCase())) {
        return '';
      }
      return value.endsWith('/') ? value.substring(0, value.length - 1) : value;
    }

    final welinkApiBase = pickHttps(
      'welink_api_base',
      defaults.welinkApiBase,
      allowHost: _isWelinkHost,
    );
    final ecardApiBase = pickHttps(
      'ecard_api_base',
      defaults.ecardApiBase,
      allowHost: _isUsstHost,
    );
    final oauthAuthorizeBase = pickHttps(
      'oauth_authorize_base',
      defaults.oauthAuthorizeBase,
      allowHost: _isUsstHost,
    );
    final oauthRedirectUri = pickHttps(
      'oauth_redirect_uri',
      defaults.oauthRedirectUri,
      allowHost: _isWelinkHost,
    );
    if (welinkApiBase.isEmpty ||
        ecardApiBase.isEmpty ||
        oauthAuthorizeBase.isEmpty ||
        oauthRedirectUri.isEmpty) {
      return null;
    }

    final clientId = (map['oauth_client_id'] as String? ?? '').trim();
    final callbackMatch = (map['oauth_callback_match'] as String? ?? '').trim();
    final effectiveCallbackMatch = callbackMatch.isEmpty
        ? defaults.oauthCallbackMatch
        : callbackMatch;
    if (effectiveCallbackMatch == '/' ||
        !Uri.parse(oauthRedirectUri).path.contains(effectiveCallbackMatch)) {
      return null;
    }
    return EcardConfig(
      tenantId: tenantId,
      welinkApiBase: welinkApiBase,
      ecardApiBase: ecardApiBase,
      oauthClientId: clientId.isEmpty ? defaults.oauthClientId : clientId,
      oauthAuthorizeBase: oauthAuthorizeBase,
      oauthRedirectUri: oauthRedirectUri,
      oauthCallbackMatch: effectiveCallbackMatch,
    );
  }
}

/// 静态配置拉取与本地缓存：优先命中 `CacheStore`，过期后后台静默更新，
/// 远程不可达时回退 [EcardConfig.defaults]。
class EcardConfigService {
  EcardConfigService._({Dio? dio, Duration? ttl})
    : _dio = dio ?? ApiClient.dio,
      _ttl = ttl ?? const Duration(hours: 24);

  @visibleForTesting
  EcardConfigService.forTesting({
    Dio? dio,
    Duration ttl = const Duration(hours: 24),
    List<String>? remoteUrls,
  }) : _dio = dio ?? ApiClient.dio,
       // ignore: prefer_initializing_formals
       _ttl = ttl,
       _remoteUrlsOverride = remoteUrls;

  static final EcardConfigService instance = EcardConfigService._();

  static const String cacheKey = 'ecard_config_v1';
  static const Duration _failureCooldown = Duration(minutes: 10);

  static const List<String> _defaultRemoteUrls = <String>[
    'https://update.sawayaka516.top/ecard.json',
    'https://raw.githubusercontent.com/extrisha/Sawayaka516/main/ecard.json',
  ];

  final Dio _dio;
  final Duration _ttl;
  List<String>? _remoteUrlsOverride;

  EcardConfig? _memory;
  DateTime? _memorySavedAt;
  DateTime? _lastFailedAt;
  Future<EcardConfig?>? _refreshInFlight;

  List<String> get _remoteUrls => _remoteUrlsOverride ?? _defaultRemoteUrls;

  /// 返回当前可用的 [EcardConfig]；无缓存时立即返回默认值并后台静默拉取。
  Future<EcardConfig> resolve({bool forceRefresh = false}) async {
    if (forceRefresh) {
      final fresh = await _refreshRemote(ignoreCooldown: true);
      if (fresh != null) return fresh;
    }

    final mem = _memory;
    final memAt = _memorySavedAt;
    if (mem != null && memAt != null) {
      if (DateTime.now().difference(memAt) >= _ttl) {
        unawaited(_refreshRemote());
      }
      return mem;
    }

    final entry = await CacheStore.read(cacheKey);
    if (entry != null && entry.data is Map) {
      final parsed = EcardConfig.fromJson(
        Map<String, dynamic>.from(entry.data! as Map),
      );
      if (parsed != null) {
        _memory = parsed;
        _memorySavedAt = entry.savedAt;
        if (entry.isStale(_ttl)) {
          unawaited(_refreshRemote());
        }
        return parsed;
      }
    }

    unawaited(_refreshRemote());
    return EcardConfig.defaults;
  }

  Future<EcardConfig?> _refreshRemote({bool ignoreCooldown = false}) {
    final pending = _refreshInFlight;
    if (pending != null) return pending;
    final failedAt = _lastFailedAt;
    if (!ignoreCooldown &&
        failedAt != null &&
        DateTime.now().difference(failedAt) < _failureCooldown) {
      return Future<EcardConfig?>.value(null);
    }
    late final Future<EcardConfig?> op;
    op = _fetchAndCache().whenComplete(() {
      if (identical(_refreshInFlight, op)) _refreshInFlight = null;
    });
    return _refreshInFlight = op;
  }

  Future<EcardConfig?> _fetchAndCache() async {
    for (final url in _remoteUrls) {
      try {
        final resp = await _dio.get<String>(
          url,
          options: Options(
            headers: const <String, String>{'User-Agent': 'Litang-Ecard'},
            responseType: ResponseType.plain,
            receiveTimeout: const Duration(seconds: 6),
          ),
        );
        if ((resp.statusCode ?? 0) != 200 || resp.data == null) continue;
        final decoded = jsonDecode(resp.data!);
        if (decoded is! Map) continue;
        final config = EcardConfig.fromJson(Map<String, dynamic>.from(decoded));
        if (config == null) continue;
        _memory = config;
        _memorySavedAt = DateTime.now();
        _lastFailedAt = null;
        await CacheStore.write(cacheKey, config.toJson());
        return config;
      } catch (e) {
        // 换下一个静态源
        debugPrint('[ecard] 拉取静态配置失败，尝试回退源: ${e.runtimeType}');
      }
    }
    _lastFailedAt = DateTime.now();
    return null;
  }

  /// 清空进程内配置缓存（供设置页「清理缓存」联动）。
  void resetMemory() {
    _memory = null;
    _memorySavedAt = null;
    _lastFailedAt = null;
  }

  @visibleForTesting
  void resetMemoryForTesting() => resetMemory();
}
