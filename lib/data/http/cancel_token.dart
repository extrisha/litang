/// 任务已取消异常（与具体 HTTP 客户端解耦）。
class RequestCancelledException implements Exception {
  const RequestCancelledException([this.reason]);

  final String? reason;

  @override
  String toString() =>
      reason == null || reason!.isEmpty ? 'RequestCancelled' : reason!;
}

/// 框架无关的取消令牌，供 `pages/` 层发起可取消请求而不直接依赖 `dio`。
class RequestCancelToken {
  bool _cancelled = false;
  String? _reason;
  final List<void Function(String? reason)> _listeners =
      <void Function(String? reason)>[];

  bool get isCancelled => _cancelled;

  String? get reason => _reason;

  /// 标记为已取消并通知已注册的监听者（幂等）。
  void cancel([String? reason]) {
    if (_cancelled) return;
    _cancelled = true;
    _reason = reason;
    final snapshot = List<void Function(String? reason)>.of(_listeners);
    _listeners.clear();
    for (final listener in snapshot) {
      listener(reason);
    }
  }

  /// 注册取消回调，返回用于注销的清理函数。
  void Function() onCancel(void Function(String? reason) listener) {
    if (_cancelled) {
      listener(_reason);
      return () {};
    }
    _listeners.add(listener);
    return () => _listeners.remove(listener);
  }

  /// 若已取消则抛出 [RequestCancelledException]。
  void throwIfCancelled() {
    if (_cancelled) {
      throw RequestCancelledException(_reason);
    }
  }
}
