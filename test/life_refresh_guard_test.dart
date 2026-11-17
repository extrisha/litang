import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 「校园服务」页的刷新契约。
///
/// 这一页有 5 个数据源（教务签到/待办/考试、学习通课程与作业、电费），
/// 曾经的问题不是"没并发"，而是**粒度太粗**：
///   * 教务那三块挤在一个方法里串行做（3 次往返排队）；
///   * 任何一张卡的重试都调 `refreshAllServices()`，点"考试"的重试会把
///     4 个源一起刷（慢的那个还拖着按钮转）。
///
/// 数据编排现已拆至 `LifeController`，这里同时守住页面与控制器两端的边界。
void main() {
  final pageSource = File('lib/pages/life_page.dart').readAsStringSync();
  final controllerSource = File('lib/pages/life/life_controller.dart')
      .readAsStringSync();

  test('教务三块并发刷，不再串行排队', () {
    expect(
      controllerSource,
      contains('refreshSlice(LifeSlice.rollcalls)'),
      reason: '签到切片不见了：要么被并回大方法，要么改了名字',
    );
    expect(controllerSource, contains('refreshSlice(LifeSlice.todos)'));
    expect(controllerSource, contains('refreshSlice(LifeSlice.exams)'));

    // 三个切片必须在同一个 Future.wait 里（并发），而不是三次 await
    final concurrent = RegExp(
      r'Future\.wait<bool>\(<Future<bool>>\[\s*refreshSlice\(LifeSlice\.rollcalls\),\s*refreshSlice\(LifeSlice\.todos\),\s*refreshSlice\(LifeSlice\.exams\),',
      dotAll: true,
    );
    expect(
      concurrent.hasMatch(controllerSource),
      isTrue,
      reason: '三个切片应当并发（Future.wait），串行会把首屏耗时拖成三者之和',
    );
  });

  test('每块有自己的 RequestGuard，且在退出和切换账号时统一失效', () {
    for (final guard in <String>[
      '_rollcallsGuard',
      '_todosGuard',
      '_examsGuard',
    ]) {
      expect(
        controllerSource.contains('final RequestGuard $guard'),
        isTrue,
        reason: '$guard 缺失：卡片各自重试时就没有代次保护了',
      );
      expect(
        RegExp('$guard\\.invalidate\\(\\)').allMatches(controllerSource).length,
        greaterThanOrEqualTo(2),
        reason: '$guard 必须在切换账号和 dispose 时都 invalidate()',
      );
    }
  });

  test('卡片的重试不再整页重刷', () {
    expect(
      pageSource.contains('onRetry: () => _controller.refreshAllServices()'),
      isFalse,
      reason:
          '卡片的 onRetry 应该只刷自己那一块'
          '（考试 → refreshSlice(exams)，待办 → retryTodos，课程 → courses.load）',
    );
  });

  test('失败保留旧数据：错误写进各自字段，不覆盖签到区错误', () {
    // 签到失败保持静默；待办/考试把原因写进自己的字段
    expect(controllerSource, contains('_todosError = '));
    expect(controllerSource, contains('_examsError = '));
    final slice = controllerSource.substring(
      controllerSource.indexOf('Future<bool> refreshSlice'),
    );
    expect(
      slice.contains('_rollcalls = list;'),
      isTrue,
      reason: '成功时只覆盖自己那一块数据',
    );
  });
}
