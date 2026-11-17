import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/app_exception.dart';
import 'package:project_usst/data/async_controller.dart';
import 'package:project_usst/data/auth/cas_client.dart';
import 'package:project_usst/data/auth/jwgl_auth.dart';
import 'package:project_usst/data/auth/jwgl_session_runner.dart';
import 'package:project_usst/data/auth/session_store.dart';

class _MemStore extends SessionStore {
  _MemStore(this.stored);
  final StoredSession? stored;

  @override
  Future<StoredSession?> load() async => stored;

  @override
  Future<void> save(
    CasClient client, {
    required String username,
    String? password,
  }) async {}

  @override
  Future<void> clear() async {}
}

class _FakeCasClient extends CasClient {
  _FakeCasClient({this.sessionOk = true}) : super();
  final bool sessionOk;

  @override
  Future<bool> checkSession() async => sessionOk;

  @override
  Future<bool> silentLogin() async => false;
}

class _ExpiredSessionAuth extends JwglAuth {
  _ExpiredSessionAuth(super.store, {super.clientFactory}) : super.forTesting();

  @override
  Future<bool> ensureSession() async => false;
}

void main() {
  test('bootstrap：先回填缓存，恢复会话后静默刷新', () async {
    final auth = JwglAuth.forTesting(
      _MemStore(
        StoredSession(
          cookies: const <CasCookie>[],
          username: '20260001',
          password: null,
          savedAt: DateTime.now(),
        ),
      ),
      clientFactory: (_) => _FakeCasClient(sessionOk: true),
    );
    final controller = AsyncController<String>();
    var restoredCalled = 0;

    await JwglSessionRunner.bootstrap<String>(
      controller,
      auth: auth,
      loadCache: () async => 'cached',
      fetch: (_) async => 'fresh',
      isMounted: () => true,
      onAuthRestored: () => restoredCalled++,
    );

    expect(restoredCalled, 1);
    expect(controller.data, 'fresh');
    expect(controller.error, isNull);
    controller.dispose();
  });

  test('refresh：未登录时静默不提示、主动刷新触发未登录回调', () async {
    final auth = JwglAuth.forTesting(_MemStore(null));
    final controller = AsyncController<String>();
    String? warned;

    final silentOk = await JwglSessionRunner.refresh<String>(
      controller,
      auth: auth,
      silent: true,
      fetch: (_) async => 'x',
      onUnauthenticated: (m) => warned = m,
    );
    expect(silentOk, isFalse);
    expect(warned, isNull);

    final activeOk = await JwglSessionRunner.refresh<String>(
      controller,
      auth: auth,
      silent: false,
      fetch: (_) async => 'x',
      unauthenticatedMessage: '请先登录教务系统',
      onUnauthenticated: (m) => warned = m,
    );
    expect(activeOk, isFalse);
    expect(warned, '请先登录教务系统');
    controller.dispose();
  });

  test('refresh：会话失效时抛出 auth 异常并触发错误文案', () async {
    final auth = _ExpiredSessionAuth(
      _MemStore(
        StoredSession(
          cookies: const <CasCookie>[],
          username: '20260001',
          password: null,
          savedAt: DateTime.now(),
        ),
      ),
      clientFactory: (_) => _FakeCasClient(sessionOk: true),
    );
    await auth.restore();
    final controller = AsyncController<String>();
    String? toasted;

    final ok = await JwglSessionRunner.refresh<String>(
      controller,
      auth: auth,
      fetch: (_) async => 'never',
      expiredMessage: '教务系统登录已失效，请重新登录',
      onFailure: (m) => toasted = m,
    );

    expect(ok, isFalse);
    expect(controller.failure, AppFailure.auth);
    expect(controller.error, '教务系统登录已失效，请重新登录');
    expect(toasted, '教务系统登录已失效，请重新登录');
    controller.dispose();
  });
}
