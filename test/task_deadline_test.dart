import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/task_deadline.dart';

/// `TaskDeadline.remainingLabel`：待办卡和一网畅学作业卡共用的那句相对时间。
///
/// 之前它是待办卡里的私有实现（`_humanRemaining`），第二处要用就得抄一份——
/// 这里把每一个分支钉住，"抄出来的第二份"才有唯一真值可对。
void main() {
  final now = DateTime(2026, 11, 16, 12, 0);

  String label(Duration offset) =>
      TaskDeadline.remainingLabel(now.add(offset), now: now);

  test('没有截止时间：空串（调用方据此不显示这一段）', () {
    expect(TaskDeadline.remainingLabel(null, now: now), '');
  });

  test('已过期 / 一小时内 / 当天 / 多天', () {
    expect(label(const Duration(minutes: -1)), '已逾期');
    expect(label(Duration.zero), '即将截止');
    expect(label(const Duration(seconds: 30)), '即将截止');
    expect(label(const Duration(minutes: 5)), '还有 5 分钟');
    expect(label(const Duration(hours: 3)), '还有 3 小时');
    expect(label(const Duration(days: 2)), '还有 2 天');
  });

  test('刚过整天的边界：23:59 还是小时档，24 小时才跨到天', () {
    expect(label(const Duration(hours: 23, minutes: 59)), '还有 23 小时');
    expect(label(const Duration(hours: 24)), '还有 1 天');
  });
}
