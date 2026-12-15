import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/async_controller.dart';
import 'package:project_usst/data/auth/cas_client.dart';
import 'package:project_usst/data/auth/jwgl_auth.dart';
import 'package:project_usst/data/auth/jwgl_session_runner.dart';
import 'package:project_usst/data/auth/session_store.dart';

class _MemStore extends SessionStore {
  _MemStore(this.stored);

  StoredSession? stored;

  @override
  Future<StoredSession?> load() async => stored;

  @override
  Future<String> loadUsername() async => stored?.username ?? '';

  @override
  Future<void> save(
    CasClient client, {
    required String username,
    String? password,
  }) async {}

  @override
  Future<void> clear() async {
    stored = null;
  }
}

class _OfflineClient extends CasClient {
  @override
  Future<bool> checkSession() async => false;

  @override
  Future<bool> silentLogin() async => false;
}

class _OnlineClient extends CasClient {
  @override
  Future<bool> checkSession() async => true;
}

void main() {
  test('同账号更换客户端后丢弃旧刷新结果', () async {
    final auth = JwglAuth.forTesting(_MemStore(null));
    addTearDown(auth.dispose);
    final oldClient = _OnlineClient();
    await auth.adopt(oldClient, '20260001', 'secret');
    final controller = AsyncController<String>();
    addTearDown(controller.dispose);
    final started = Completer<void>();
    final result = Completer<String>();
    final refresh = JwglSessionRunner.refresh<String>(
      controller,
      auth: auth,
      fetch: (client) {
        expect(identical(client, oldClient), isTrue);
        started.complete();
        return result.future;
      },
    );
    await started.future;
    await auth.adopt(_OnlineClient(), '20260001', 'secret');
    result.complete('旧客户端结果');
    expect(await refresh, isFalse);
    expect(controller.data, isNull);
  });

  test('AsyncController.hydrate 读盘期间保持 loading=true，避免闪空态', () async {
    final controller = AsyncController<String>();
    addTearDown(controller.dispose);
    final gate = Completer<String?>();

    final future = controller.hydrate(() => gate.future);
    expect(controller.loading, isTrue);
    expect(controller.hasData, isFalse);
    expect(controller.isEmpty, isFalse);

    gate.complete('本地成绩缓存');
    await future;

    expect(controller.loading, isFalse);
    expect(controller.data, '本地成绩缓存');
    expect(controller.isEmpty, isFalse);
  });

  test('AsyncController.hydrate 被 clear 顶掉后，迟到缓存不覆盖', () async {
    final controller = AsyncController<String>();
    addTearDown(controller.dispose);
    final gate = Completer<String?>();

    final future = controller.hydrate(() => gate.future);
    controller.clear();
    expect(controller.loading, isFalse);

    gate.complete('旧账号缓存');
    await future;
    expect(controller.data, isNull);
    expect(controller.loading, isFalse);
  });

  test('JwglSessionRunner.bootstrap 读盘期先展示 loading，断网时保留本地缓存', () async {
    final store = _MemStore(
      StoredSession(
        username: '20260001',
        password: null,
        cookies: const <CasCookie>[],
        savedAt: DateTime.now(),
      ),
    );
    final auth = JwglAuth.forTesting(
      store,
      clientFactory: (_) => _OfflineClient(),
    );
    final controller = AsyncController<String>();
    addTearDown(controller.dispose);

    final cacheGate = Completer<String?>();
    var networkCalls = 0;
    final boot = JwglSessionRunner.bootstrap<String>(
      controller,
      auth: auth,
      isMounted: () => true,
      onAuthRestored: () {},
      loadCache: () => cacheGate.future,
      fetch: (_) async {
        networkCalls++;
        return '网络最新数据';
      },
    );

    expect(controller.loading, isTrue);
    expect(controller.hasData, isFalse);

    cacheGate.complete('离线缓存数据');
    final ok = await boot;

    expect(ok, isFalse);
    expect(controller.loading, isFalse);
    expect(controller.data, '离线缓存数据');
    expect(networkCalls, 0);
  });

  test('JwglSessionRunner.bootstrap 刷新成功返回 true', () async {
    final store = _MemStore(
      StoredSession(
        username: '20260001',
        password: null,
        cookies: const <CasCookie>[],
        savedAt: DateTime.now(),
      ),
    );
    final auth = JwglAuth.forTesting(
      store,
      clientFactory: (_) => _OnlineClient(),
    );
    final controller = AsyncController<String>();
    addTearDown(controller.dispose);

    final ok = await JwglSessionRunner.bootstrap<String>(
      controller,
      auth: auth,
      isMounted: () => true,
      onAuthRestored: () {},
      loadCache: () async => null,
      fetch: (_) async => '网络最新数据',
    );

    expect(ok, isTrue);
    expect(controller.data, '网络最新数据');
  });
}
