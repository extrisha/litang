import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/http/cancel_token.dart';
import 'package:project_usst/data/http/dio_cancel.dart';

void main() {
  test('RequestCancelToken 幂等取消并通知监听者', () {
    final token = RequestCancelToken();
    expect(token.isCancelled, isFalse);

    final reasons = <String?>[];
    final remove = token.onCancel(reasons.add);
    token.cancel('用户取消');
    token.cancel('重复取消');
    expect(token.isCancelled, isTrue);
    expect(token.reason, '用户取消');
    expect(reasons, <String?>['用户取消']);

    // 已取消后再注册立即触发
    token.onCancel(reasons.add);
    expect(reasons, <String?>['用户取消', '用户取消']);
    remove();
    expect(token.throwIfCancelled, throwsA(isA<RequestCancelledException>()));
  });

  test('withDioCancel 把 Dio cancel 转为 RequestCancelledException', () async {
    final token = RequestCancelToken();
    final future = withDioCancel(token, (dioToken) async {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      if (dioToken!.isCancelled) {
        throw DioException.requestCancelled(
          requestOptions: RequestOptions(path: '/test'),
          reason: dioToken.cancelError?.error,
        );
      }
      return 'ok';
    });
    token.cancel('stop');
    await expectLater(future, throwsA(isA<RequestCancelledException>()));
  });
}
