import 'dart:async';

import 'package:flutter/foundation.dart';

import 'app_exception.dart';

/// 页面级异步状态：`data / loading / error` 三件套 + 去重 + 代次守卫。
///
/// ## 为什么要它
///
/// 这套样板每个页面抄一遍（全库 24 处 `bool _loading`、32 个文件写 `_error =`、
/// 50 个 `_load/_refresh`、104 处 `if (!mounted) return`），漏一处就变成
/// 「请求失败显示成暂无数据」或「先发的请求后到，旧结果盖掉新结果」。
/// [AsyncStateView] 只负责**画**三态，状态本身没有归口。
///
/// 不引入 riverpod / bloc：这个项目的页面是 `StatefulWidget + setState`，
/// 需要的只是「一个请求的四个字段」，`ChangeNotifier` 就够了。
///
/// ## 用法
///
/// ```dart
/// final _rank = AsyncController<RankInfo>();
///
/// @override
/// void initState() {
///   super.initState();
///   _rank.seed(awaitCached());          // 缓存先显示
///   _refresh(silent: true);             // 再静默刷新
/// }
///
/// Future<void> _refresh({bool silent = false}) async {
///   await _rank.run(
///     () => RankRepository.refresh(client),
///     onFailure: silent ? null : _toast,  // 静默刷新不打扰用户
///   );
/// }
///
/// @override
/// Widget build(BuildContext context) => ListenableBuilder(
///   listenable: _rank,
///   builder: (context, _) => _rank.hasData ? _card(_rank.data!) : _empty(),
/// );
/// ```
///
/// ## 三条约定
///
/// 1. **同一时刻只跑一个**：`loading` 期间再调用 `run` 直接返回 false，
///    页面不用再写 `if (_loading) return;`；
/// 2. **只认最新**：`clear()` 与后来的 `run()` 都会让在途请求失效，
///    迟到的结果不会写回（等价于手写 `_generation`，但不用每页写一遍）；
/// 3. **失败保留旧数据**：`error` 和 `data` 可以同时存在——界面继续显示旧内容，
///    错误交给页面决定是 toast 还是整页占位；绝不能把「取不到」画成「没有」。
class AsyncController<T extends Object> extends ChangeNotifier {
  AsyncController({this.fallbackError = '加载失败，请稍后重试'});

  /// 非 [AppException] 的兜底文案（数据层约定失败必须抛 [AppException]，
  /// 这里兜住的是漏网的 `TypeError` / `FormatException` 之类）
  final String fallbackError;

  T? _data;
  String? _error;
  AppFailure? _failure;
  bool _loading = false;
  bool _empty = false;
  bool _disposed = false;
  int _seq = 0;
  int _revision = 0;
  StreamSubscription<T>? _streamSub;
  Completer<void>? _streamDone;

  void _cancelActiveStream() {
    final sub = _streamSub;
    _streamSub = null;
    final done = _streamDone;
    _streamDone = null;
    if (sub != null) {
      unawaited(sub.cancel());
    }
    if (done != null && !done.isCompleted) {
      done.complete();
    }
  }

  T? get data => _data;

  bool get hasData => _data != null;

  /// 上一次请求**成功但确实没有东西**（数据层约定：返回 null 只能表示这个语义）。
  ///
  /// 和 [error] 是两件事：`isEmpty` 用 `AsyncStateView(emptyText: …)` 画空态，
  /// [error] 画失败态。取不到却画成空态，就是这个项目最想避免的误导。
  bool get isEmpty => _empty;

  bool get loading => _loading;

  /// 可直接丢给 `AsyncStateView.error` 的人话
  String? get error => _error;

  /// 失败归类；`AppFailure.auth` 时页面可以换成「去登录」（见 `AuthAwareErrorState`）
  AppFailure? get failure => _failure;

  /// 每拿到一次新数据 +1。页面靠它判断「分批/补充回来的结果还配不配用」，
  /// 比 `identical(data, snapshot)` 更好读。
  int get revision => _revision;

  /// 直接放一份数据（缓存先显示、本地回填）。会清掉错误。
  void seed(T? data) {
    if (_disposed) return;
    _data = data;
    _error = null;
    _failure = null;
    // seed(null) 是「清空」，不是「服务端说没有」——空态只认 run 的返回
    _empty = false;
    _revision++;
    notifyListeners();
  }

  /// 异步读取本地缓存并覆盖到状态：读盘期间先置 `loading = true`，避免首帧闪空态。
  Future<void> hydrate(Future<T?> Function() loadCache) async {
    if (_disposed) return;
    _cancelActiveStream();
    final token = ++_seq;
    _loading = true;
    _error = null;
    _failure = null;
    _empty = false;
    notifyListeners();

    try {
      final cached = await loadCache();
      if (!_isCurrent(token)) return;
      if (cached != null) {
        _data = cached;
        _revision++;
      }
    } catch (_) {
      // 本地缓存读取失败不影响后续网络刷新
    } finally {
      if (_isCurrent(token)) {
        _loading = false;
        notifyListeners();
      }
    }
  }

  /// 有数据时原地更新（详情补充、分页追加）。
  ///
  /// 返回 false 表示没数据或 transform 原样返回了同一个对象（不必要地通知）。
  bool update(T Function(T current) transform) {
    final current = _data;
    if (_disposed || current == null) return false;
    final next = transform(current);
    if (identical(next, current)) return false;
    _data = next;
    _revision++;
    notifyListeners();
    return true;
  }

  /// 清空数据并让在途请求失效（登出、切换账号）。
  void clear() {
    if (_disposed) return;
    _cancelActiveStream();
    _seq++;
    _data = null;
    _error = null;
    _failure = null;
    _empty = false;
    _loading = false;
    notifyListeners();
  }

  /// 跑一次请求。
  ///
  /// [onFailure] 只在**本次**请求失败且仍是最新一次时调用（页面拿它 toast）；
  /// 静默刷新传 null 即可。
  ///
  /// [stillValid] 是页面补的「外部条件还没变」：比如切换账号后，旧账号的在途
  /// 请求不能再写回（`() => auth.studentId == username`）。返回 false 时本次
  /// 结果整个丢弃，和"被后发请求顶掉"同一种处理。
  ///
  /// 返回 true 表示拿到了新数据；返回 false 表示失败、被去重、或结果已过期。
  ///
  /// [task] 返回 `null` 表示**请求成功但没有这一项**（`AsyncController.isEmpty`），
  /// 不是失败——页面据此画空态而不是错误态。
  ///
  /// [preempt] 为 true 时**跳过去重**、直接顶掉在途请求：切筛选、切日期这类
  /// "用户改了参数"的调用要用它，否则第二次点击会被 `loading` 吃掉，
  /// 界面停在上一组参数的结果上。普通下拉刷新保持 false（连点只发一次）。
  Future<bool> run(
    Future<T?> Function() task, {
    void Function(String message)? onFailure,
    bool Function()? stillValid,
    bool preempt = false,
  }) async {
    if (_disposed) return false;
    if (_loading && !preempt) return false;

    _cancelActiveStream();
    final token = ++_seq;
    bool accept() => _isCurrent(token) && (stillValid?.call() ?? true);

    _loading = true;
    _error = null;
    _failure = null;
    _empty = false;
    notifyListeners();

    try {
      final next = await task();
      if (!accept()) return false;
      _data = next;
      _empty = next == null;
      _revision++;
      return true;
    } on AppException catch (error) {
      if (!accept()) return false;
      _error = error.message;
      _failure = error.failure;
      onFailure?.call(error.message);
      return false;
    } catch (error, stack) {
      if (!accept()) return false;
      _error = fallbackError;
      _failure = AppFailure.unknown;
      // 数据层约定要抛 AppException；漏到这里的都是没归类的 bug，留个线索
      debugPrint('[async] 未归类的失败: $error\n$stack');
      onFailure?.call(fallbackError);
      return false;
    } finally {
      // 收尾只看代次：`stillValid` 为 false 时结果要丢，但 loading 必须归位，
      // 否则这个 controller 会永久卡在"正在加载"、再也发不出请求
      if (_isCurrent(token)) {
        _loading = false;
        notifyListeners();
      }
    }
  }

  bool _isCurrent(int token) => !_disposed && token == _seq;

  /// 流式数据源：每来一份就替换 `data`，直到流结束（首页通知、搜索索引都是这种）。
  ///
  /// 和 [run] 的区别只有一条：`run` 等一个 `Future` 就完事，而流可能在几分钟里
  /// 推好几份（`NoticeUpdates.fetchUpdates`）。所以：
  ///
  /// - **第一份数据到达即算加载完成**（`loading` 转 false），后面每份只更新数据；
  /// - 默认 `preempt: true`：再次调用等于"重新订阅"，旧流的结果不再写回
  ///   （下拉刷新就是这个语义）；
  /// - [onData] 在数据写回后调用，页面拿它做派生计算（重排、建索引）——
  ///   放在 controller 里做不了，因为那是页面自己的领域逻辑。
  Future<void> runStream(
    Stream<T> Function() open, {
    void Function(T value)? onData,
    void Function(String message)? onFailure,
    bool Function()? stillValid,
    bool preempt = true,
  }) async {
    if (_disposed) return;
    if (_loading && !preempt) return;

    _cancelActiveStream();
    final token = ++_seq;
    bool accept() => _isCurrent(token) && (stillValid?.call() ?? true);

    _loading = true;
    _error = null;
    _failure = null;
    _empty = false;
    notifyListeners();

    final done = Completer<void>();
    _streamDone = done;
    StreamSubscription<T>? sub;

    void finish() {
      if (identical(_streamSub, sub)) {
        _streamSub = null;
      }
      if (identical(_streamDone, done)) {
        _streamDone = null;
      }
      if (_isCurrent(token)) {
        _loading = false;
        notifyListeners();
      }
      if (!done.isCompleted) {
        done.complete();
      }
    }

    void handleError(Object error, StackTrace stack) {
      if (accept()) {
        if (error is AppException) {
          _error = error.message;
          _failure = error.failure;
          onFailure?.call(error.message);
        } else {
          _error = fallbackError;
          _failure = AppFailure.unknown;
          debugPrint('[async] 流式加载失败: $error\n$stack');
          onFailure?.call(fallbackError);
        }
      }
      finish();
    }

    try {
      sub = open().listen(
        (next) {
          if (!accept()) {
            unawaited(sub?.cancel());
            finish();
            return;
          }
          _data = next;
          _empty = false;
          _loading = false;
          _revision++;
          notifyListeners();
          try {
            onData?.call(next);
          } catch (error, stack) {
            unawaited(sub?.cancel());
            handleError(error, stack);
          }
        },
        onError: handleError,
        onDone: finish,
        cancelOnError: true,
      );
      _streamSub = sub;
    } catch (error, stack) {
      handleError(error, stack);
    }

    return done.future;
  }

  @override
  void dispose() {
    // 在途请求回来时 `_isCurrent` 会挡住写回，也不会碰已销毁的 notifier
    _disposed = true;
    _cancelActiveStream();
    super.dispose();
  }
}
