import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/auth/jwgl_auth.dart';
import 'package:project_usst/data/auth/cas_client.dart';
import 'package:project_usst/data/auth/session_store.dart';

class _Store extends SessionStore {
  final result = Completer<StoredSession?>();
  int reads = 0;
  @override
  Future<StoredSession?> load() {
    reads++;
    return result.future;
  }

  @override
  Future<void> clear() async {}
  @override
  Future<void> save(
    CasClient client, {
    required String username,
    String? password,
  }) async {}
}

class _PersistedStore extends SessionStore {
  _PersistedStore(this.stored);
  StoredSession? stored;
  int clears = 0;
  int reads = 0;

  @override
  Future<StoredSession?> load() async {
    reads++;
    return stored;
  }

  @override
  Future<void> clear() async {
    clears++;
    stored = null;
  }

  @override
  Future<void> save(
    CasClient client, {
    required String username,
    String? password,
  }) async {
    stored = StoredSession(
      cookies: List.of(client.jar.cookies),
      username: username,
      password: password,
      savedAt: DateTime.now(),
    );
  }
}

class _OfflineAdapter implements HttpClientAdapter {
  int requests = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests++;
    throw DioException(
      requestOptions: options,
      type: DioExceptionType.connectionError,
      error: StateError('campus network unavailable'),
    );
  }

  @override
  void close({bool force = false}) {}
}

class _Client extends CasClient {
  _Client({this.valid = false, this.loginError});
  final bool valid;
  final Object? loginError;

  @override
  Future<bool> checkSession() async => valid;

  @override
  Future<bool> silentLogin() async => false;

  @override
  Future<void> login(String username, String password) async {
    if (loginError != null) throw loginError!;
  }
}

class _BudgetClient extends _Client {
  final checking = Completer<bool>();
  final silentlyLoggingIn = Completer<bool>();
  int silentCalls = 0;
  int loginCalls = 0;
  int cancellations = 0;

  @override
  Future<bool> checkSession() => checking.future;

  @override
  Future<bool> silentLogin() {
    silentCalls++;
    return silentlyLoggingIn.future;
  }

  @override
  Future<void> login(String username, String password) async {
    loginCalls++;
  }

  @override
  void cancelAuthentication() {
    cancellations++;
    super.cancelAuthentication();
  }
}

StoredSession _session({String? password}) => StoredSession(
  cookies: const [
    CasCookie(
      name: 'JSESSIONID',
      value: 'saved-session',
      domain: 'jwgl.usst.edu.cn',
      path: '/',
    ),
  ],
  username: 'A',
  password: password,
  savedAt: DateTime(2026, 11, 7),
);

void main() {
  test('冷启动预读的会话只消费一次，恢复失败重试必须重新读盘', () async {
    final store = _PersistedStore(_session());
    var valid = false;
    final auth = JwglAuth.forTesting(
      store,
      clientFactory: (_) => _Client(valid: valid),
    );
    addTearDown(auth.dispose);
    await auth.preloadSavedAccount();
    expect(auth.savedUsername, 'A');
    expect(store.reads, 1);
    await auth.restore();
    expect(store.reads, 1);
    expect(auth.isLoggedIn, isFalse);
    valid = true;
    await auth.restore();
    expect(store.reads, 2);
    expect(auth.isLoggedIn, isTrue);
  });

  test('预读后登出不能恢复缓存的旧账号', () async {
    final store = _PersistedStore(_session());
    var clients = 0;
    final auth = JwglAuth.forTesting(
      store,
      clientFactory: (_) {
        clients++;
        return _Client(valid: true);
      },
    );
    addTearDown(auth.dispose);
    await auth.preloadSavedAccount();
    await auth.logout();
    await auth.restore();
    expect(auth.activeAccount, isEmpty);
    expect(auth.isLoggedIn, isFalse);
    expect(clients, 0);
    expect(await auth.loadLocalSession(), isNull);
    expect(store.reads, 2);
  });

  for (final adopt in [false, true]) {
    test('预读后${adopt ? 'adopt' : 'login'}换号不能复用旧账号缓存', () async {
      final store = _PersistedStore(_session());
      final client = _Client(valid: true);
      final auth = JwglAuth.forTesting(store, clientFactory: (_) => client);
      addTearDown(auth.dispose);
      await auth.preloadSavedAccount();
      final generation = auth.generation;
      if (adopt) {
        await auth.adopt(client, 'B', 'new-password');
      } else {
        await auth.login('B', 'new-password');
      }
      await auth.restore();
      expect(auth.generation, greaterThan(generation));
      expect(auth.activeAccount, 'B');
      expect(auth.client, same(client));
      final local = await auth.loadLocalSession();
      expect(local!.username, 'B');
      expect(local.password, 'new-password');
      expect(store.reads, 2);
    });
  }

  for (final switchAccount in [false, true]) {
    test('预读未完成时${switchAccount ? '换号' : '登出'}，迟到结果不能回填缓存或身份', () async {
      final store = _Store();
      final auth = JwglAuth.forTesting(store);
      addTearDown(auth.dispose);
      final preload = auth.preloadSavedAccount();
      await Future<void>.delayed(Duration.zero);
      if (switchAccount) {
        await auth.adopt(_Client(valid: true), 'B', 'new-password');
      } else {
        await auth.logout();
      }
      store.result.complete(_session());
      await preload;
      await auth.restore();
      expect(auth.activeAccount, switchAccount ? 'B' : '');
      expect(auth.isLoggedIn, switchAccount);
      expect(store.reads, 1);
    });
  }

  testWidgets('预读仍限时 500ms，迟到会话不会作为缓存复用', (tester) async {
    final store = _Store();
    final auth = JwglAuth.forTesting(
      store,
      clientFactory: (_) => _Client(valid: true),
    );
    addTearDown(auth.dispose);
    var finished = false;
    final preload = auth.preloadSavedAccount().then((_) => finished = true);
    await tester.pump(const Duration(milliseconds: 499));
    expect(finished, isFalse);
    await tester.pump(const Duration(milliseconds: 1));
    await preload;
    expect(auth.activeAccount, isEmpty);
    store.result.complete(_session());
    await tester.pump();
    expect(auth.activeAccount, isEmpty);
    await auth.restore();
    expect(store.reads, 2);
    expect(auth.activeAccount, 'A');
  });

  test('恢复各阶段共享剩余预算，超时取消认证且不再密码登录', () async {
    final store = _PersistedStore(_session(password: 'remembered'));
    final client = _BudgetClient();
    final auth = JwglAuth.forTesting(
      store,
      clientFactory: (_) => client,
      recoveryTimeout: const Duration(milliseconds: 150),
    );
    addTearDown(auth.dispose);
    final restoring = auth.restore();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    client.checking.complete(false);
    await restoring;
    expect(client.silentCalls, 1);
    expect(client.cancellations, 1);
    expect(client.loginCalls, 0);
    expect(auth.isLoggedIn, isFalse);
    expect(auth.savedUsername, 'A');
    client.silentlyLoggingIn.complete(false);
    await Future<void>.delayed(Duration.zero);
    expect(client.loginCalls, 0);
  });

  test('离校冷启动网络失败保留本地身份和会话，联网后可重试恢复', () async {
    final stored = _session();
    final store = _PersistedStore(stored);
    final adapter = _OfflineAdapter();
    var offline = true;
    final auth = JwglAuth.forTesting(
      store,
      clientFactory: (cookies) {
        if (!offline) return _Client(valid: true);
        return CasClient(
          dio: Dio()..httpClientAdapter = adapter,
          initialCookies: cookies,
        );
      },
    );

    await auth.restore();
    expect(adapter.requests, 2);
    expect(auth.isLoggedIn, isFalse);
    expect(auth.client, isNull);
    expect(auth.studentId, 'A');
    expect(auth.savedUsername, 'A');
    expect(store.stored, same(stored));
    expect(store.clears, 0);

    offline = false;
    await auth.restore();
    expect(store.reads, 2);
    expect(auth.isLoggedIn, isTrue);
    expect(auth.client?.studentId, 'A');
    await auth.logout();
    expect(auth.studentId, isNull);
    expect(auth.savedUsername, isEmpty);
    expect(store.stored, isNull);
    expect(store.clears, 1);
    auth.dispose();
  });

  test('离线自动登录失败仍保留记住的密码且不冒充在线登录', () async {
    final stored = _session(password: 'remembered');
    final store = _PersistedStore(stored);
    final auth = JwglAuth.forTesting(
      store,
      clientFactory: (_) =>
          _Client(loginError: const CasLoginException('网络不稳定，登录失败，请稍后重试')),
    );
    await auth.restore();
    expect(auth.isLoggedIn, isFalse);
    expect(auth.savedPassword, 'remembered');
    expect(auth.savedUsername, 'A');
    expect(store.stored, same(stored));
    expect(store.clears, 0);
    auth.dispose();
  });

  test('泛化登录提示不是明确密码拒绝，不能因此清掉本地身份', () async {
    final stored = _session(password: 'remembered');
    final store = _PersistedStore(stored);
    final auth = JwglAuth.forTesting(
      store,
      clientFactory: (_) =>
          _Client(loginError: const CasLoginException('登录失败，请检查学号和密码')),
    );
    await auth.restore();
    expect(auth.isLoggedIn, isFalse);
    expect(auth.savedUsername, 'A');
    expect(auth.savedPassword, 'remembered');
    expect(store.clears, 0);
    auth.dispose();
  });

  test('明确凭据错误仍清掉身份，不自动恢复错误会话', () async {
    final store = _PersistedStore(_session(password: 'rejected'));
    final auth = JwglAuth.forTesting(
      store,
      clientFactory: (_) =>
          _Client(loginError: const CasLoginException('用户名或密码错误')),
    );
    await auth.restore();
    expect(auth.isLoggedIn, isFalse);
    expect(auth.studentId, isNull);
    expect(auth.savedUsername, isEmpty);
    expect(store.stored, isNull);
    expect(store.clears, 1);
    auth.dispose();
  });

  test('旧恢复返回不能清掉期间新登录的账号', () async {
    final store = _Store();
    final auth = JwglAuth.forTesting(store);
    final restoring = auth.restore();
    await Future<void>.delayed(Duration.zero);
    final client = CasClient();
    await auth.adopt(client, 'B', '', remember: false);
    store.result.complete(null);
    await restoring;
    expect(auth.studentId, 'B');
    expect(client.studentId, 'B');
    expect(auth.client, same(client));
    auth.dispose();
  });
  test('退出后迟到的本地会话不能重新恢复账号', () async {
    final store = _Store();
    final auth = JwglAuth.forTesting(store);
    final restoring = auth.restore();
    await Future<void>.delayed(Duration.zero);
    await auth.logout();
    store.result.complete(
      StoredSession(cookies: [], username: 'A', savedAt: DateTime.now()),
    );
    await restoring;
    expect(auth.studentId, isNull);
    expect(auth.isLoggedIn, isFalse);
    auth.dispose();
  });
  test('并发恢复均等待同一份本地会话读取', () async {
    final store = _Store();
    final auth = JwglAuth.forTesting(store);
    final first = auth.restore();
    final second = auth.restore();
    var finished = false;
    second.then((_) => finished = true);
    await Future<void>.delayed(Duration.zero);
    expect(identical(first, second), isTrue);
    expect(store.reads, 1);
    expect(finished, isFalse);
    store.result.complete(null);
    await Future.wait([first, second]);
    expect(finished, isTrue);
    expect(auth.isLoggedIn, isFalse);
    await auth.restore();
    expect(store.reads, 1);
    auth.dispose();
  });
}
