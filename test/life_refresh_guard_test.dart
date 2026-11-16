import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 「校园服务」页的刷新契约。
///
/// 这一页有 5 个数据源（教务签到/待办/考试、学习通课程与作业、电费），
/// 曾经的问题不是"没并发"，而是**粒度太粗**：
///   * 教务那三块挤在一个方法里串行做（3 次往返排队）；
///   * 任何一张卡的重试都调 `_refreshAllServices()`，点"考试"的重试会把
///     4 个源一起刷（慢的那个还拖着按钮转）。
///
/// 这两条都是"看起来能跑、但一个数据源变慢就整体退步"的退化，靠读代码很难
/// 发现，所以用源码守门钉住。
void main() {
  final source = File('lib/pages/life_page.dart').readAsStringSync();

  test('教务三块并发刷，不再串行排队', () {
    expect(
      source,
      contains('_refreshSlice(_LifeSlice.rollcalls)'),
      reason: '签到切片不见了：要么被并回大方法，要么改了名字',
    );
    expect(source, contains('_refreshSlice(_LifeSlice.todos)'));
    expect(source, contains('_refreshSlice(_LifeSlice.exams)'));

    // 三个切片必须在同一个 Future.wait 里（并发），而不是三次 await
    final concurrent = RegExp(
      r'Future\.wait<bool>\(<Future<bool>>\[\s*_refreshSlice\(_LifeSlice\.rollcalls\),\s*_refreshSlice\(_LifeSlice\.todos\),\s*_refreshSlice\(_LifeSlice\.exams\),',
      dotAll: true,
    );
    expect(
      concurrent.hasMatch(source),
      isTrue,
      reason: '三个切片应当并发（Future.wait），串行会把首屏耗时应成三者之和',
    );
  });

  test('每块有自己的 RequestGuard', () {
    for (final guard in <String>[
      '_rollcallsGuard',
      '_todosGuard',
      '_examsGuard',
    ]) {
      expect(
        source.contains('final RequestGuard $guard'),
        isTrue,
        reason: '$guard 缺失：卡片各自重试时就没有代次保护了',
      );
    }
  });

  test('卡片的重试不再整页重刷', () {
    expect(
      source.contains('onRetry: () => _refreshAllServices()'),
      isFalse,
      reason:
          '卡片的 onRetry 应该只刷自己那一块'
          '（考试 → _refreshSlice(exams)，待办 → todos + 学习通，课程 → _loadCourses）',
    );
  });

  test('失败保留旧数据：错误写进各自字段，不覆盖整页 _error', () {
    // 签到失败保持静默；待办/考试把原因写进自己的字段
    expect(source, contains('_todosError = '));
    expect(source, contains('_examsError = '));
    final slice = source.substring(
      source.indexOf('Future<bool> _refreshSlice'),
    );
    expect(
      slice.contains('setState(() => _rollcalls = list)'),
      isTrue,
      reason: '成功时只覆盖自己那一块数据',
    );
  });
}
