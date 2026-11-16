import 'package:flutter/material.dart';

/// 带计数的 Tab 标签：「章节 55」「作业 3」。
///
/// 为什么需要它：3~5 个 Tab 平分屏宽时，每个只有 ~80–130dp，`Tab` 默认对文字
/// 做**淡出裁切**（`Tab.text` 内部是 `softWrap: false` + fade），字数一多、
/// 或者系统字号调到 1.3x 以上，最后一个字就被切掉一半（「章节 55」变成
/// 「章节 5…」+半截 5）。这里改用 [FittedBox]：空间不够时**整体缩小**，
/// 而不是丢字。
///
/// 配合 `tabBarTheme.labelPadding`（横向 6）使用，等价宽度能多出一两个字。
class AppTabLabel extends StatelessWidget {
  const AppTabLabel(this.label, {super.key, this.count});

  final String label;

  /// 角标数字；null 时不显示（加载中的 Tab 用）
  final int? count;

  @override
  Widget build(BuildContext context) {
    return Tab(
      height: 44,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          count == null ? label : '$label $count',
          maxLines: 1,
          softWrap: false,
        ),
      ),
    );
  }
}
