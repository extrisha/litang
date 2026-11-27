import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/app_exception.dart';
import 'package:project_usst/data/async_controller.dart';

/// 页面异步状态机：去重、只认最新、失败保留旧数据。
///
/// 这几条以前是每个页面各写一遍的（全库 24 处 `_loading`、104 处
/// `if (!mounted) return`），所以这里逐条钉住。
void main() {
  test('成功：loading 期间 true，回来后 data 就位、loading 归位', () async {
    final c = AsyncController<int>();
    final notifications = <bool>[];
    c.addListener(() => notifications.add(c.loading));

    final done = Completer<int>();
    final future = c.run(() => done.future);

    expect(c.loading, isTrue);
    expect(c.hasData, isFalse);

    done.complete(7);
    expect(await future, isTrue);
    expect(c.loading, isFalse);
    expect(c.data, 7);
    expect(c.error, isNull);
    expect(c.revision, 1);
    expect(notifications, <bool>[true, false], reason: '开始一次、结束一次，别多通知');
    c.dispose();
  });

  test('失败：保留旧数据，error 与 data 同时存在，onFailure 只给本次', () async {
    final c = AsyncController<int>();
    c.seed(1);

    final messages = <String>[];
    final ok = await c.run(
      () async => throw const AppException(AppFailure.network, '连不上教务'),
      onFailure: messages.add,
    );

    expect(ok, isFalse);
    expect(c.data, 1, reason: '旧数据必须留着——界面不能从"有内容"跳成"空白"');
    expect(c.error, '连不上教务');
    expect(c.failure, AppFailure.network);
    expect(messages, <String>['连不上教务']);
    c.dispose();
  });

  test('未归类的异常：用 fallbackError 兜底，不让页面看到英文堆栈', () async {
    final c = AsyncController<int>(fallbackError: '成绩更新失败，请稍后重试');
    final messages = <String>[];

    final ok = await c.run(
      () async => throw StateError('boom'),
      onFailure: messages.add,
    );

    expect(ok, isFalse);
    expect(c.error, '成绩更新失败，请稍后重试');
    expect(c.failure, AppFailure.unknown);
    expect(messages, <String>['成绩更新失败，请稍后重试']);
    c.dispose();
  });

  test('去重：loading 期间的第二次调用直接返回 false，不发第二个请求', () async {
    final c = AsyncController<int>();
    final first = Completer<int>();
    var calls = 0;

    final a = c.run(() {
      calls++;
      return first.future;
    });
    final b = c.run(() async {
      calls++;
      return 2;
    });

    expect(await b, isFalse);
    expect(calls, 1, reason: '下拉刷新连点两次不该发两次请求');

    first.complete(1);
    expect(await a, isTrue);
    expect(c.data, 1);
    c.dispose();
  });

  test('只认最新：clear() 之后，在途请求的结果不写回', () async {
    final c = AsyncController<int>();
    final slow = Completer<int>();

    final running = c.run(() => slow.future);
    c.clear(); // 登出 / 切账号

    slow.complete(99);
    expect(await running, isFalse);
    expect(c.data, isNull, reason: '上一个账号的结果不能落进新账号的页面');
    expect(c.loading, isFalse);
    c.dispose();
  });

  test('stillValid：外部条件变了（切账号）就不写回', () async {
    final c = AsyncController<int>();
    final slow = Completer<int>();
    var account = 'a';

    final running = c.run(() => slow.future, stillValid: () => account == 'a');
    account = 'b';
    slow.complete(1);

    expect(await running, isFalse);
    expect(c.data, isNull, reason: 'a 账号的请求不能写进 b 账号的页面');
    expect(c.loading, isFalse);
    c.dispose();
  });

  test('销毁后：迟到的结果不写回、不抛、不通知', () async {
    final c = AsyncController<int>();
    final slow = Completer<int>();
    var notified = 0;
    c.addListener(() => notified++);

    final running = c.run(() => slow.future);
    c.dispose();
    slow.complete(5);

    expect(await running, isFalse);
    expect(c.data, isNull);
    expect(notified, 1, reason: '只有开始时那一次通知');
  });

  test('update：只在有数据时生效；原样返回不通知', () async {
    final c = AsyncController<List<int>>();
    expect(
      c.update((current) => <int>[...current, 1]),
      isFalse,
      reason: '还没数据',
    );

    c.seed(<int>[1]);
    var notified = 0;
    c.addListener(() => notified++);

    expect(c.update((current) => <int>[...current, 2]), isTrue);
    expect(c.data, <int>[1, 2]);

    expect(c.update((current) => current), isFalse, reason: '同一个对象就不必重建');
    expect(notified, 1);
    c.dispose();
  });

  test('seed：清掉上一次的错误（缓存回来了就别再显示失败）', () async {
    final c = AsyncController<int>();
    await c.run(
      () async => throw const AppException(AppFailure.server, '服务端 500'),
    );
    expect(c.error, isNotNull);

    c.seed(3);
    expect(c.data, 3);
    expect(c.error, isNull);
    expect(c.failure, isNull);
    c.dispose();
  });

  test('isEmpty：请求成功但返回 null 是「确实没有」，不是失败', () async {
    final c = AsyncController<int>();
    final ok = await c.run(() async => null);

    expect(ok, isTrue);
    expect(c.hasData, isFalse);
    expect(c.isEmpty, isTrue, reason: '页面该画空态，不该画错误态');
    expect(c.error, isNull);
    c.dispose();
  });

  test('seed(null) 是「清空」，不是「服务端说没有」', () async {
    final c = AsyncController<int>();
    await c.run(() async => null);
    expect(c.isEmpty, isTrue);
    c.seed(null);
    expect(c.isEmpty, isFalse, reason: '种子为空只表示还没拿到数据');
    c.dispose();
  });

  test('preempt：第二次请求可以顶掉第一次（切筛选/切日期用）', () async {
    final c = AsyncController<int>();
    final slow = Completer<int>();
    final fast = Completer<int>();

    final a = c.run(() => slow.future, preempt: true);
    final b = c.run(() => fast.future, preempt: true);
    fast.complete(2);
    expect(await b, isTrue);
    expect(c.data, 2);

    slow.complete(1);
    expect(await a, isFalse);
    expect(c.data, 2, reason: '慢的那个后到，不能盖掉新的');
    expect(c.loading, isFalse);
    c.dispose();
  });

  test('preempt: false 时第二次仍被去重（下拉连点只发一次）', () async {
    final c = AsyncController<int>();
    final slow = Completer<int>();
    final a = c.run(() => slow.future);
    final b = c.run(() async => 2);
    expect(await b, isFalse);
    slow.complete(1);
    expect(await a, isTrue);
    expect(c.data, 1);
    c.dispose();
  });

  test('runStream：每份数据都替换，首份到达就结束 loading', () async {
    final c = AsyncController<int>();
    final feed = StreamController<int>();
    final seen = <int>[];

    final running = c.runStream(() => feed.stream, onData: seen.add);

    feed.add(1);
    await Future<void>.delayed(Duration.zero);
    expect(c.data, 1);
    expect(c.loading, isFalse, reason: '第一份到达就算加载完成');

    feed.add(2);
    await Future<void>.delayed(Duration.zero);
    expect(c.data, 2);
    expect(seen, <int>[1, 2], reason: '派生计算（重排/建索引）跟着每份数据走');

    await feed.close();
    await running;
    c.dispose();
  });

  test('runStream：中途失败落 error，但旧数据保留', () async {
    final c = AsyncController<int>();
    final feed = StreamController<int>();
    final running = c.runStream(() => feed.stream);

    feed.add(7);
    await Future<void>.delayed(Duration.zero);
    expect(c.data, 7);

    feed.addError(const AppException(AppFailure.network, '推送断了'));
    await feed.close();
    await running;

    expect(c.data, 7, reason: '流断了不该把已经显示的内容清空');
    expect(c.error, '推送断了');
    c.dispose();
  });

  test('runStream：重新订阅后旧流的结果不再写回', () async {
    final c = AsyncController<int>();
    final oldFeed = StreamController<int>();
    final newFeed = StreamController<int>();

    final oldRun = c.runStream(() => oldFeed.stream);
    final newRun = c.runStream(() => newFeed.stream);

    oldFeed.add(1);
    await Future<void>.delayed(Duration.zero);
    expect(c.data, isNull, reason: '旧订阅已经作废');

    newFeed.add(2);
    await Future<void>.delayed(Duration.zero);
    expect(c.data, 2);

    await oldFeed.close();
    await newFeed.close();
    await oldRun;
    await newRun;
    c.dispose();
  });

  test('clear：重置 empty 标记', () async {
    final c = AsyncController<List<int>>();
    await c.run(() async => null);
    expect(c.isEmpty, isTrue);

    c.clear();
    expect(c.isEmpty, isFalse);
    expect(c.data, isNull);
    c.dispose();
  });

  test('runStream：dispose/clear/抢占/run 都会立即取消旧流订阅', () async {
    // 1. dispose 立即触发 onCancel 并结束 runStream Future
    var cancelledOnDispose = false;
    final c1 = AsyncController<int>();
    final feed1 = StreamController<int>(
      onCancel: () => cancelledOnDispose = true,
    );
    final run1 = c1.runStream(() => feed1.stream);
    c1.dispose();
    await run1;
    expect(cancelledOnDispose, isTrue);

    // 2. clear 立即触发 onCancel
    var cancelledOnClear = false;
    final c2 = AsyncController<int>();
    final feed2 = StreamController<int>(
      onCancel: () => cancelledOnClear = true,
    );
    final run2 = c2.runStream(() => feed2.stream);
    c2.clear();
    await run2;
    expect(cancelledOnClear, isTrue);
    c2.dispose();

    // 3. 新 runStream 抢占旧 runStream
    var cancelledOnPreempt = false;
    final c3 = AsyncController<int>();
    final oldFeed = StreamController<int>(
      onCancel: () => cancelledOnPreempt = true,
    );
    final newFeed = StreamController<int>();
    final oldRun = c3.runStream(() => oldFeed.stream);
    final newRun = c3.runStream(() => newFeed.stream);
    await oldRun;
    expect(cancelledOnPreempt, isTrue);
    await newFeed.close();
    await newRun;
    c3.dispose();

    // 4. run(preempt: true) 抢占旧 runStream
    var cancelledOnRun = false;
    final c4 = AsyncController<int>();
    final feed4 = StreamController<int>(onCancel: () => cancelledOnRun = true);
    final streamRun = c4.runStream(() => feed4.stream);
    final ok = await c4.run(() async => 42, preempt: true);
    await streamRun;
    expect(cancelledOnRun, isTrue);
    expect(ok, isTrue);
    expect(c4.data, 42);
    c4.dispose();
  });

  group('棘轮：已迁移的页面不再手写三件套', () {
    // 批量迁移时往这里加文件名；漏迁移不会红，迁过的回退会红。
    const migrated = <String>[
      'lib/pages/rank_page.dart',
      'lib/pages/grades_page.dart',
      'lib/pages/tron_exam_detail_page.dart',
      'lib/pages/chaoxing_homework_page.dart',
      'lib/pages/forum/forum_detail_page.dart',
      'lib/pages/course_detail_page.dart',
      'lib/pages/classroom/empty_classroom_tab.dart',
      'lib/data/jwc/school_schedule_store.dart',
      'lib/pages/forum_page.dart',
      'lib/pages/homework_page.dart',
      'lib/pages/academic_page.dart',
      'lib/pages/home_page.dart',
      'lib/pages/ecard/ecard_page.dart',
      'lib/pages/ecard/ecard_transactions_page.dart',
    ];

    test('试点页面用 AsyncController 管 loading / error', () {
      // 用正则而不是 contains：`bool _loadingMore = false`（分页态）不算三件套，
      // 但它确实包含 "bool _loading" 这个子串
      final loadingField = RegExp(r'bool _loading\s*=');
      final errorField = RegExp(r'String\? _error\s*[;=]');

      for (final path in migrated) {
        final source = File(path).readAsStringSync();
        expect(
          source,
          contains('AsyncController<'),
          reason: '$path 应该用 AsyncController',
        );
        expect(
          loadingField.hasMatch(source),
          isFalse,
          reason: '$path 又手写 `bool _loading =` 了——用 AsyncController，别再抄一遍',
        );
        expect(
          errorField.hasMatch(source),
          isFalse,
          reason: '$path 又手写 `String? _error` 了——错误归 AsyncController.error',
        );
      }
    });
  });
}
