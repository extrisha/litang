import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/auth/cas_client.dart';
import 'package:project_usst/data/auth/jwgl_auth.dart';
import 'package:project_usst/data/auth/session_store.dart';
import 'package:project_usst/data/lms/tronclass_auth.dart';

class _MemoryStore extends SessionStore {
  @override
  Future<void> save(
    CasClient client, {
    required String username,
    String? password,
  }) async {}
}

const _cookie = CasCookie(
  name: 'session',
  value: 'private',
  domain: TronclassAuth.host,
  path: '/',
);

class _Client extends CasClient {
  _Client({this.body = '{}', this.statusCode = 200})
    : super(initialCookies: const [_cookie]);

  final String body;
  final int statusCode;

  @override
  Future<Response<String>> getApi(
    Uri uri, {
    Map<String, String>? headers,
  }) async => Response<String>(
    requestOptions: RequestOptions(path: uri.toString()),
    statusCode: statusCode,
    data: body,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  const key = 'usst_tronclass_cookies_v1';
  late JwglAuth auth;
  late TronclassAuth tronclass;
  late Map<String, String> storage;
  late List<String> operations;
  Future<void> Function()? beforeWrite;

  setUp(() {
    auth = JwglAuth.forTesting(_MemoryStore());
    tronclass = TronclassAuth.forTesting(auth);
    storage = {};
    operations = [];
    beforeWrite = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          final arguments = call.arguments as Map;
          final storageKey = arguments['key'] as String;
          operations.add(call.method);
          switch (call.method) {
            case 'read':
              return storage[storageKey];
            case 'write':
              await beforeWrite?.call();
              storage[storageKey] = arguments['value'] as String;
              return null;
            case 'delete':
              storage.remove(storageKey);
              return null;
            default:
              throw StateError('Unexpected storage method: ${call.method}');
          }
        });
  });

  tearDown(() {
    auth.dispose();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  group('会话探针校验 JSON 对象', () {
    for (final body in [
      '{not json}',
      '{"rollcalls": []',
      '{}<html>login</html>',
      '<html>login</html>',
      '',
      '[]',
      'null',
      'true',
      '123',
      '"{}"',
      '{"error":"unauthorized"}',
      '{"errors":[{"message":"login required"}]}',
      '{"success":false}',
      '{"authenticated":false}',
      '{"status":401}',
      '{"status_code":401}',
      '{"code":"403"}',
      '{"status":"error"}',
      '{"status":"unauthenticated"}',
      '{"message":"Unauthorized"}',
      '{"message":"login required"}',
    ]) {
      test('拒绝 $body', () async {
        final client = _Client(body: body);
        expect(await tronclass.probeForTesting(client), isFalse);
        expect(operations, isEmpty);
      });
    }

    for (final body in [
      '{}',
      ' \n {"rollcalls":[],"total":0}',
      '{"rollcalls":[{"id":1}]}',
      '{"error":null,"errors":[],"success":true}',
      '{"error":0,"code":200}',
    ]) {
      test('放行 $body', () async {
        final client = _Client(body: body);
        expect(await tronclass.probeForTesting(client), isTrue);
      });
    }

    test('非 200 响应即使为正常 JSON 对象也拒绝', () async {
      final client = _Client(statusCode: 401);
      expect(await tronclass.probeForTesting(client), isFalse);
    });
  });

  test('保存 Cookie 包含当前账号归属', () async {
    await auth.adopt(_Client(), 'account-a', 'secret');
    expect(await tronclass.ensureLoggedIn(), isTrue);
    final saved = jsonDecode(storage[key]!) as Map;
    expect(saved['account'], 'account-a');
    expect(saved['cookies'], [_cookie.toJson()]);
  });

  test('兼容旧版纯 Cookie 数组', () async {
    await auth.adopt(_Client(), 'account-a', 'secret');
    storage[key] = jsonEncode([_cookie.toJson()]);
    expect((await tronclass.loadCookies()).single.value, 'private');
  });

  test('忽略其他账号持久化 Cookie，切号后不返回内存 Cookie', () async {
    await auth.adopt(_Client(), 'account-a', 'secret');
    storage[key] = jsonEncode({
      'account': 'account-b',
      'cookies': [_cookie.toJson()],
    });
    expect(await tronclass.loadCookies(), isEmpty);
    expect(await tronclass.ensureLoggedIn(), isTrue);
    expect(tronclass.cookies, hasLength(1));
    await auth.adopt(_Client(), 'account-b', 'secret');
    expect(tronclass.cookies, isEmpty);
    expect(await tronclass.loadCookies(), isEmpty);
  });

  test('clear 等待在途写入后删除，排队旧 save 不回写', () async {
    await auth.adopt(_Client(), 'account-a', 'secret');
    final started = Completer<void>();
    final release = Completer<void>();
    beforeWrite = () {
      started.complete();
      return release.future;
    };
    final first = tronclass.ensureLoggedIn();
    await started.future;
    await auth.adopt(_Client(), 'account-a', 'secret');
    final queued = tronclass.ensureLoggedIn();
    // 让第二轮探针完成，保存排在第一次写入后面。
    await Future<void>.delayed(Duration.zero);
    final clearing = tronclass.clear();
    expect(operations, ['write']);
    expect(tronclass.cookies, isEmpty);
    release.complete();
    expect(await first, isFalse);
    expect(await queued, isFalse);
    await clearing;
    expect(operations, ['write', 'delete']);
    expect(storage, isEmpty);
    expect(await tronclass.loadCookies(), isEmpty);
  });

  test('排队保存提交前再次核对账号归属', () async {
    await auth.adopt(_Client(), 'account-a', 'secret');
    final started = Completer<void>();
    final release = Completer<void>();
    beforeWrite = () {
      started.complete();
      return release.future;
    };
    final first = tronclass.ensureLoggedIn();
    await started.future;
    await auth.adopt(_Client(), 'account-a', 'secret');
    final queued = tronclass.ensureLoggedIn();
    await Future<void>.delayed(Duration.zero);
    await auth.adopt(_Client(), 'account-b', 'secret');
    release.complete();
    expect(await first, isFalse);
    expect(await queued, isFalse);
    expect(operations, ['write']);
    expect(await tronclass.loadCookies(), isEmpty);
  });
}
