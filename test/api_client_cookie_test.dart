import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/http/api_client.dart';

/// `ApiClient.scoped`：按 host 自动注入 Cookie，显式设置时不覆盖。
///
/// 背景：全库 6 处自建 `Dio(...)`、几十处手写 `'Cookie': jar.headerFor(uri)`，
/// 重试/日志还各写一遍。这里钉住"注入只发生在没有 Cookie 的时候"。
void main() {
  late _FakeAdapter adapter;

  setUp(() => adapter = _FakeAdapter());

  test('没有 Cookie 时按 uri 注入', () async {
    final dio = ApiClient.scoped(
      cookieFor: (uri) =>
          uri.host == 'jwgl.usst.edu.cn' ? 'JSESSIONID=abc; route=1' : null,
    )..httpClientAdapter = adapter;

    await dio.getUri<void>(Uri.parse('https://jwgl.usst.edu.cn/api/x'));

    expect(
      adapter.requests.single.headers['Cookie'],
      'JSESSIONID=abc; route=1',
    );
  });

  test('调用方自己设了 Cookie：原样保留（逐跳/手工拼头的场景）', () async {
    final dio = ApiClient.scoped(cookieFor: (_) => 'fromJar=1')
      ..httpClientAdapter = adapter;

    await dio.getUri<void>(
      Uri.parse('https://jwgl.usst.edu.cn/api/x'),
      options: Options(headers: <String, String>{'Cookie': 'manual=2'}),
    );

    expect(adapter.requests.single.headers['Cookie'], 'manual=2');
  });

  test('取不到（null 或空串）就不加这个头', () async {
    final dio = ApiClient.scoped(cookieFor: (_) => '')
      ..httpClientAdapter = adapter;

    await dio.getUri<void>(Uri.parse('https://jwgl.usst.edu.cn/api/x'));

    expect(adapter.requests.single.headers.containsKey('Cookie'), isFalse);
  });

  test('不传 cookieFor 就是普通 Dio（不注入）', () async {
    final dio = ApiClient.scoped()..httpClientAdapter = adapter;

    await dio.getUri<void>(Uri.parse('https://jwgl.usst.edu.cn/api/x'));

    expect(adapter.requests.single.headers.containsKey('Cookie'), isFalse);
  });

  test('注入的 Cookie 能在重试时保留（GET 幂等重试）', () async {
    adapter
      ..failNext = 1
      ..status = null;
    final dio = ApiClient.scoped(cookieFor: (_) => 'a=1')
      ..httpClientAdapter = adapter;

    final response = await dio.getUri<void>(
      Uri.parse('https://jwgl.usst.edu.cn/api/x'),
    );

    expect(response.statusCode, 200);
    expect(adapter.requests.length, 2, reason: '第一次 500 后重试一次');
    for (final request in adapter.requests) {
      expect(request.headers['Cookie'], 'a=1');
    }
  });
}

class _FakeAdapter implements HttpClientAdapter {
  final List<RequestOptions> requests = <RequestOptions>[];

  /// 接下来几次请求返回 500（触发重试），之后正常。
  int failNext = 0;

  int? status;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final code = status ?? (failNext > 0 ? 500 : 200);
    if (failNext > 0) failNext--;
    return ResponseBody.fromString(
      '{}',
      code,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
