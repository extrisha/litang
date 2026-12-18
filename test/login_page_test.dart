import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/auth/cas_client.dart';
import 'package:project_usst/data/auth/jwgl_auth.dart';
import 'package:project_usst/data/auth/session_store.dart';
import 'package:project_usst/pages/login_page.dart';
import 'package:project_usst/widgets/app_spinner.dart';

class _Store extends SessionStore {
  StoredSession? value;
  @override
  Future<StoredSession?> load() async => value;
  @override
  Future<void> save(
    CasClient client, {
    required String username,
    String? password,
  }) async {
    value = StoredSession(
      cookies: List.of(client.jar.cookies),
      username: username,
      password: password,
      savedAt: DateTime.now(),
    );
  }

  @override
  Future<void> clear() async {
    value = null;
  }
}

class _BlockingStore extends _Store {
  final saving = Completer<void>();
  final release = Completer<void>();

  @override
  Future<void> save(
    CasClient client, {
    required String username,
    String? password,
  }) async {
    saving.complete();
    await release.future;
    await super.save(client, username: username, password: password);
  }
}

class _LoginTransport implements HttpClientAdapter {
  final firstResponse = Completer<ResponseBody>();
  int entryRequests = 0;
  int passwordPosts = 0;
  bool firstCancelled = false;
  bool closed = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? body,
    Future<void>? cancelled,
  ) async {
    if (request.uri.toString() == CasClient.entryUrl) {
      entryRequests++;
      if (entryRequests == 1) {
        cancelled!.then((_) => firstCancelled = true);
        return firstResponse.future;
      }
      return ResponseBody.fromString(
        '',
        302,
        headers: {
          'location': ['https://ids6.usst.edu.cn/authserver/login'],
        },
      );
    }
    if (request.uri.path.endsWith('needCaptcha.html')) {
      return ResponseBody.fromString('false', 200);
    }
    if (request.uri.host == 'ids6.usst.edu.cn') {
      if (request.method == 'GET') {
        return ResponseBody.fromString(
          '<input type="hidden" name="lt" value="LT-test"/>'
          '<input type="hidden" name="execution" value="e1s1"/>',
          200,
        );
      }
      passwordPosts++;
      final form = Uri.splitQueryString(await utf8.decoder.bind(body!).join());
      expect(form['username'], 'B');
      expect(form['password'], 'password');
      return ResponseBody.fromString(
        '',
        302,
        headers: {
          'location': [CasClient.indexUrl],
        },
      );
    }
    return ResponseBody.fromString('<html>教务菜单</html>', 200);
  }

  @override
  void close({bool force = false}) => closed = true;
}

Future<void> _pumpUntil(WidgetTester tester, bool Function() done) async {
  for (var frame = 0; frame < 100; frame++) {
    await tester.pump(const Duration(milliseconds: 1));
    if (done()) return;
  }
  fail('Login transport did not reach the expected state within 100 frames');
}

void main() {
  testWidgets('提交后持久化期间销毁登录页不取消会话且正常通知', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final store = _BlockingStore();
    final auth = JwglAuth.forTesting(store);
    final transport = _LoginTransport()..entryRequests = 1;
    final client = CasClient(
      dio: Dio(BaseOptions(validateStatus: (_) => true))
        ..httpClientAdapter = transport,
    );
    var notifications = 0;
    auth.addListener(() => notifications++);
    addTearDown(() async {
      if (!store.release.isCompleted) store.release.complete();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      client.cancelAuthentication();
      auth.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        home: LoginPage(auth: auth, client: client),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, '学号'), 'B');
    await tester.enterText(find.widgetWithText(TextField, '密码'), 'password');
    await tester.ensureVisible(find.byType(Checkbox));
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tester.ensureVisible(find.byType(FilledButton));
    await tester.tap(find.byType(FilledButton));
    await _pumpUntil(tester, () => store.saving.isCompleted);
    final committedGeneration = auth.generation;
    expect(auth.activeAccount, 'B');
    expect(auth.client, same(client));
    expect(notifications, 0);
    expect(store.value, isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    expect(auth.generation, committedGeneration);
    expect(auth.client, same(client));
    store.release.complete();
    await _pumpUntil(tester, () => notifications == 1);
    await tester.pumpAndSettle();
    expect(auth.generation, committedGeneration);
    expect(auth.activeAccount, 'B');
    expect(store.value!.username, 'B');
    expect(notifications, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('登录页在途提交期间销毁页面会取消认证且不提交登录态', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final store = _Store();
    final auth = JwglAuth.forTesting(store);
    final transport = _LoginTransport();
    final client = CasClient(
      dio: Dio(BaseOptions(validateStatus: (_) => true))
        ..httpClientAdapter = transport,
    );
    var notifications = 0;
    auth.addListener(() => notifications++);
    addTearDown(() async {
      client.cancelAuthentication();
      if (!transport.firstResponse.isCompleted) {
        transport.firstResponse.complete(ResponseBody.fromString('', 200));
      }
      await tester.pumpWidget(const SizedBox.shrink());
      auth.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        home: LoginPage(auth: auth, client: client),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, '学号'), 'B');
    await tester.enterText(find.widgetWithText(TextField, '密码'), 'password');
    await tester.ensureVisible(find.byType(Checkbox));
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tester.ensureVisible(find.byType(FilledButton));
    await tester.tap(find.byType(FilledButton));
    await _pumpUntil(tester, () => transport.entryRequests == 1);
    final generation = auth.generation;
    expect(find.byType(AppSpinner), findsOneWidget);
    auth.cancelLoginFor(CasClient());
    expect(auth.generation, generation);
    expect(transport.firstCancelled, isFalse);

    await tester.pumpWidget(const SizedBox.shrink());
    await _pumpUntil(tester, () => transport.firstCancelled);
    expect(auth.generation, generation + 1);
    expect(auth.isLoggedIn, isFalse);
    expect(store.value, isNull);

    // 已取消请求迟到返回时也不能继续提交密码、写入 cookie 或登录态。
    transport.firstResponse.complete(
      ResponseBody.fromString(
        '',
        302,
        headers: {
          'location': ['https://ids6.usst.edu.cn/authserver/login'],
          'set-cookie': ['LATE=invalid; Path=/'],
        },
      ),
    );
    await tester.pumpAndSettle();
    expect(transport.passwordPosts, 0);
    expect(client.jar.cookies, isEmpty);
    expect(auth.client, isNull);
    expect(auth.activeAccount, isEmpty);
    expect(store.value, isNull);
    expect(notifications, 0);
    expect(transport.closed, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('真实登录页忙时禁重复提交，超时恢复按钮并可成功重试', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final store = _Store();
    final auth = JwglAuth.forTesting(store);
    final transport = _LoginTransport();
    final client = CasClient(
      dio: Dio(BaseOptions(validateStatus: (_) => true))
        ..httpClientAdapter = transport,
      authenticationTimeout: const Duration(seconds: 1),
    );
    bool? result;
    addTearDown(() async {
      client.cancelAuthentication();
      if (!transport.firstResponse.isCompleted) {
        transport.firstResponse.complete(ResponseBody.fromString('', 200));
      }
      await tester.pumpWidget(const SizedBox.shrink());
      auth.dispose();
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await Navigator.of(context).push<bool>(
                  MaterialPageRoute(
                    builder: (_) => LoginPage(auth: auth, client: client),
                  ),
                );
              },
              child: const Text('打开登录'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开登录'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, '学号'), 'B');
    await tester.enterText(find.widgetWithText(TextField, '密码'), 'password');
    // 未勾选同意声明前，登录按钮禁用，键盘提交也会拦截提示
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    await tester.ensureVisible(find.byType(Checkbox));
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tester.ensureVisible(find.byType(FilledButton));
    await tester.tap(find.byType(FilledButton));
    await _pumpUntil(tester, () => transport.entryRequests == 1);
    expect(find.byType(AppSpinner), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    tester.widget<TextField>(find.widgetWithText(TextField, '密码')).onSubmitted!(
      'password',
    );
    await tester.pump();
    expect(transport.entryRequests, 1);

    await tester.pump(const Duration(milliseconds: 1010));
    expect(find.textContaining('响应超时'), findsOneWidget);
    expect(find.byType(AppSpinner), findsNothing);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNotNull,
    );
    expect(transport.firstCancelled, isTrue);
    expect(auth.isLoggedIn, isFalse);
    expect(store.value, isNull);

    transport.firstResponse.complete(
      ResponseBody.fromString(
        '',
        302,
        headers: {
          'location': ['https://ids6.usst.edu.cn/authserver/login'],
          'set-cookie': ['LATE=invalid; Path=/'],
        },
      ),
    );
    await tester.pump();
    expect(client.jar.cookies, isEmpty);
    expect(result, isNull);
    await tester.ensureVisible(find.byType(FilledButton));
    await tester.tap(find.byType(FilledButton));
    await _pumpUntil(tester, () => result == true);
    await tester.pumpAndSettle();
    expect(find.byType(LoginPage), findsNothing);
    expect(result, isTrue);
    expect(auth.studentId, 'B');
    final committedGeneration = auth.generation;
    auth.cancelLoginFor(client);
    expect(auth.generation, committedGeneration);
    expect(auth.client, same(client));
    expect(store.value!.username, 'B');
    expect(store.value!.password, 'password');
    expect(transport.entryRequests, 2);
    expect(transport.passwordPosts, 1);
    expect(transport.closed, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('密码框支持显隐切换且校验错误通过提示块展示', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(home: LoginPage(auth: JwglAuth.forTesting(_Store()))),
    );
    await tester.pumpAndSettle();

    TextField pwField() =>
        tester.widget<TextField>(find.widgetWithText(TextField, '密码'));
    expect(pwField().obscureText, isTrue);

    await tester.tap(find.byTooltip('显示密码'));
    await tester.pump();
    expect(pwField().obscureText, isFalse);

    await tester.tap(find.byTooltip('隐藏密码'));
    await tester.pump();
    expect(pwField().obscureText, isTrue);

    // 未勾选声明时键盘直接提交会提示先勾选同意
    tester.widget<TextField>(find.widgetWithText(TextField, '密码')).onSubmitted!(
      '',
    );
    await tester.pump();
    expect(find.text('请先阅读并勾选同意隐私声明与免责声明'), findsOneWidget);

    await tester.ensureVisible(find.byType(Checkbox));
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    expect(find.text('请先阅读并勾选同意隐私声明与免责声明'), findsNothing);

    await tester.ensureVisible(find.byType(FilledButton));
    await tester.tap(find.byType(FilledButton));
    await tester.pump();
    expect(find.text('请填写学号和密码'), findsOneWidget);
  });

  testWidgets('登录页可点击《隐私声明》弹出 showAppSheet 完整条文', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(home: LoginPage(auth: JwglAuth.forTesting(_Store()))),
    );
    await tester.pumpAndSettle();

    final linkFinder = find.text('《隐私声明》');
    expect(linkFinder, findsOneWidget);
    await tester.ensureVisible(linkFinder);
    await tester.tap(linkFinder);
    await tester.pumpAndSettle();
    expect(find.text('隐私声明'), findsOneWidget);
    expect(find.text('一、项目定位与无业务服务器原则'), findsOneWidget);
  });
}
