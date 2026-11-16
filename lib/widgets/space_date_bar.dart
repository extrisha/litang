import 'package:flutter/material.dart';

import '../app_tokens.dart';
import '../data/date_format.dart';
import 'app_choice_chip.dart';

/// 空间预约的日期条：**列表页和房间详情页共用同一份**。
///
/// 只给三天（今天 / 明天 / 后天）——服务端能约的就这几天，之前那个日历按钮
/// 打开的是 14 天的选择器，选了也只会被告知"这一天不可约"，所以去掉了。
///
/// 三个 chip 一次点中（不是"点开再选"两步）；日期数字只挂在**选中**那颗上，
/// 一行放得下，也不会三颗都是"今天 11-16 / 明天 11-17 / 后天 11-18"这么挤。
class SpaceDateBar extends StatelessWidget {
  const SpaceDateBar({
    super.key,
    required this.date,
    required this.onChanged,
    this.expanded = false,
  });

  final DateTime date;

  /// 只在日期真的变了时回调（同一天点两次不会触发）
  final ValueChanged<DateTime> onChanged;

  /// 是否**等分占满父级**。
  ///
  /// 默认 `false`：三颗按内容宽度排进横向滚动视图（房间详情页那种窄位置用它）。
  /// 列表页的控制条要占满整行，传 `true`：三颗各占 1/3，不再左侧一坨 + 右侧空白。
  final bool expanded;

  static const List<String> _quickLabels = <String>['今天', '明天', '后天'];

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final quick = <DateTime>[
      today,
      today.add(const Duration(days: 1)),
      today.add(const Duration(days: 2)),
    ];

    Widget chipFor(int i) => AppChoiceChip(
      label: _quickLabels[i],
      // 日期数字只给选中的那颗：省宽度，而且一眼就知道看的是哪天
      secondary: _isSameDay(quick[i], date) ? DateFmt.md(quick[i]) : null,
      selected: _isSameDay(quick[i], date),
      dense: true,
      // 等分时每颗只有 ~1/3 屏宽，「今天 11-16」放不下就整体缩小，不丢字
      centered: expanded,
      fitLabel: expanded,
      onTap: () => _select(quick[i]),
    );

    if (expanded) {
      return Row(
        children: <Widget>[
          for (var i = 0; i < quick.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(width: AppSpace.sm),
            Expanded(child: chipFor(i)),
          ],
        ],
      );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: <Widget>[
          for (var i = 0; i < quick.length; i++) ...<Widget>[
            chipFor(i),
            if (i < quick.length - 1) const SizedBox(width: AppSpace.sm),
          ],
        ],
      ),
    );
  }

  void _select(DateTime picked) {
    if (_isSameDay(picked, date)) return;
    onChanged(picked);
  }

  bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;
}
