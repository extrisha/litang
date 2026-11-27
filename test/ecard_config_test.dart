import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/cache_store.dart';
import 'package:project_usst/data/ecard/ecard_config.dart';

class _ConfigAdapter implements HttpClientAdapter {
  _ConfigAdapter(this.handler);
  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) => handler(options);

  @override
  void close({bool force = false}) {}
}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('ecard_cfg_test_');
    CacheStore.directoryOverride = () async => tempDir;
    CacheStore.clearMemory();
  });

  tearDown(() async {
    CacheStore.directoryOverride = null;
    CacheStore.clearMemory();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('默认配置包含有效 32 位 tenant_id 且全走 HTTPS', () {
    expect(EcardConfig.defaults.tenantId, '9E3B46CB89164F9A94C0DDD2D2E35446');
    expect(EcardConfig.defaults.ecardApiBase, startsWith('https://'));
    expect(EcardConfig.defaults.welinkApiBase, startsWith('https://'));
    final authUri = EcardConfig.defaults.buildAuthorizeUri('state-123');
    expect(authUri.queryParameters['client_id'], 'xKAs6M4X');
    expect(authUri.queryParameters['state'], 'state-123');

    expect(
      EcardConfig.defaults.isAllowedOAuthUri(
        Uri.parse('https://ids6.usst.edu.cn/authserver/login'),
      ),
      isTrue,
    );
    expect(
      EcardConfig.defaults.isAllowedOAuthUri(
        Uri.parse('https://evil.example.com/phish'),
      ),
      isFalse,
    );
    expect(
      EcardConfig.defaults.extractOAuthCode(
        Uri.parse(
          'https://api.welink.huaweicloud.com/sso/oauth2/magcallback.html?code=abc123&state=s1',
        ),
        expectedState: 's1',
      ),
      'abc123',
    );
    expect(
      EcardConfig.defaults.extractOAuthCode(
        Uri.parse(
          'https://api.welink.huaweicloud.com/sso/oauth2/magcallback.html?code=abc123&state=wrong',
        ),
        expectedState: 's1',
      ),
      isNull,
    );
    expect(
      EcardConfig.defaults.extractOAuthCode(
        Uri.parse(
          'https://evil.example.com/sso/oauth2/magcallback.html?code=abc123&state=s1',
        ),
        expectedState: 's1',
      ),
      isNull,
    );
    expect(
      EcardConfig.defaults.extractOAuthCode(
        Uri.parse('https://ids6.usst.edu.cn/authserver/login?code=ignored'),
      ),
      isNull,
    );
  });

  test('fromJson 拒绝非法 tenant_id、明文 http 与非白名单域名', () {
    expect(
      EcardConfig.fromJson(<String, dynamic>{'tenant_id': 'short'}),
      isNull,
    );
    expect(
      EcardConfig.fromJson(<String, dynamic>{
        'tenant_id': '9E3B46CB89164F9A94C0DDD2D2E35446',
        'ecard_api_base': 'http://ecard.usst.edu.cn/yw',
      }),
      isNull,
    );
    expect(
      EcardConfig.fromJson(<String, dynamic>{
        'tenant_id': '9E3B46CB89164F9A94C0DDD2D2E35446',
        'ecard_api_base': 'https://evil.example.com/yw',
      }),
      isNull,
    );
    expect(
      EcardConfig.fromJson(<String, dynamic>{
        'tenant_id': '9E3B46CB89164F9A94C0DDD2D2E35446',
        'welink_api_base': 'https://evil.example.com',
      }),
      isNull,
    );
    expect(
      EcardConfig.fromJson(<String, dynamic>{
        'tenant_id': '9E3B46CB89164F9A94C0DDD2D2E35446',
        'oauth_callback_match': '/',
      }),
      isNull,
    );
    expect(
      EcardConfig.fromJson(<String, dynamic>{
        'tenant_id': '9E3B46CB89164F9A94C0DDD2D2E35446',
        'oauth_callback_match': 'not/in/redirect/path',
      }),
      isNull,
    );
  });

  test('isOAuthCallbackUri 强制 HTTPS 且按 oauth_redirect_uri 主机校验', () {
    expect(
      EcardConfig.defaults.isOAuthCallbackUri(
        Uri.parse(
          'http://api.welink.huaweicloud.com/sso/oauth2/magcallback.html?code=1',
        ),
      ),
      isFalse,
    );
    const splitHostConfig = EcardConfig(
      tenantId: '9E3B46CB89164F9A94C0DDD2D2E35446',
      welinkApiBase: 'https://api.welink.huaweicloud.com',
      ecardApiBase: 'https://ecard.usst.edu.cn/yw',
      oauthClientId: 'xKAs6M4X',
      oauthAuthorizeBase:
          'https://ids6.usst.edu.cn/authserver/oauth2.0/authorize',
      oauthRedirectUri:
          'https://auth.welink.huaweicloud.com/sso/oauth2/magcallback.html',
      oauthCallbackMatch: 'sso/oauth2/magcallback',
    );
    expect(
      splitHostConfig.isOAuthCallbackUri(
        Uri.parse(
          'https://auth.welink.huaweicloud.com/sso/oauth2/magcallback.html?code=1',
        ),
      ),
      isTrue,
    );
    expect(
      splitHostConfig.isOAuthCallbackUri(
        Uri.parse(
          'https://api.welink.huaweicloud.com/sso/oauth2/magcallback.html?code=1',
        ),
      ),
      isFalse,
    );
  });

  test('无缓存时立即返回 defaults 并在后台写入 CacheStore；断网时走冷却不重复阻塞', () async {
    var remoteCalls = 0;
    final dio = Dio();
    dio.httpClientAdapter = _ConfigAdapter((options) async {
      remoteCalls++;
      return ResponseBody.fromString(
        jsonEncode(<String, dynamic>{
          'tenant_id': 'AABBCCDD11223344556677889900AABB',
          'ecard_api_base': 'https://ecard.usst.edu.cn/yw/',
        }),
        200,
      );
    });
    final service = EcardConfigService.forTesting(
      dio: dio,
      remoteUrls: <String>['https://update.sawayaka516.top/ecard.json'],
    );

    // 首次无缓存：立即返回 defaults，不阻塞出码
    final immediate = await service.resolve();
    expect(immediate.tenantId, EcardConfig.defaults.tenantId);

    // 等待后台静默拉取落盘后，再次 resolve 命中更新后的配置
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(remoteCalls, 1);
    final updated = await service.resolve();
    expect(updated.tenantId, 'AABBCCDD11223344556677889900AABB');
    expect(updated.ecardApiBase, 'https://ecard.usst.edu.cn/yw');

    // 新实例内存为空但本地有缓存，即使远程报错也应命中缓存
    var failCalls = 0;
    final failDio = Dio();
    failDio.httpClientAdapter = _ConfigAdapter((_) async {
      failCalls++;
      throw DioException(requestOptions: RequestOptions());
    });
    final offlineWithCache = EcardConfigService.forTesting(
      dio: failDio,
      remoteUrls: <String>['https://update.sawayaka516.top/ecard.json'],
    );
    final fromCache = await offlineWithCache.resolve();
    expect(fromCache.tenantId, 'AABBCCDD11223344556677889900AABB');
    expect(failCalls, 0);

    // 清空缓存后远程失败，回退 defaults 且进入 10 分钟冷却，不重复探测
    await CacheStore.clearCache();
    CacheStore.clearMemory();
    offlineWithCache.resetMemoryForTesting();
    final fallback1 = await offlineWithCache.resolve();
    expect(fallback1.tenantId, EcardConfig.defaults.tenantId);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(failCalls, 1);

    final fallback2 = await offlineWithCache.resolve();
    expect(fallback2.tenantId, EcardConfig.defaults.tenantId);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(failCalls, 1);

    // forceRefresh 可忽略冷却同步拉取
    final forced = await service.resolve(forceRefresh: true);
    expect(forced.tenantId, 'AABBCCDD11223344556677889900AABB');

    // resetMemory() 清空内存缓存，下次从空缓存状态重新返回 defaults
    await CacheStore.clearCache();
    CacheStore.clearMemory();
    service.resetMemory();
    final afterReset = await service.resolve();
    expect(afterReset.tenantId, EcardConfig.defaults.tenantId);
  });
}
