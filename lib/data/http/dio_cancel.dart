import 'package:dio/dio.dart';

import 'cancel_token.dart';

/// 把框架无关的 [RequestCancelToken] 桥接为 `dio` 的 [CancelToken]。
///
/// 取消时统一把 `DioException(cancel)` 转成 [RequestCancelledException]，
/// 调用方不需要直接依赖 `dio`。
Future<T> withDioCancel<T>(
  RequestCancelToken? token,
  Future<T> Function(CancelToken? dioToken) action,
) async {
  token?.throwIfCancelled();
  final dioToken = token == null ? null : CancelToken();
  final dispose = token?.onCancel((reason) {
    if (dioToken != null && !dioToken.isCancelled) {
      dioToken.cancel(reason);
    }
  });
  try {
    return await action(dioToken);
  } on DioException catch (e) {
    if (CancelToken.isCancel(e) || (token?.isCancelled ?? false)) {
      throw RequestCancelledException(token?.reason);
    }
    rethrow;
  } finally {
    dispose?.call();
  }
}
