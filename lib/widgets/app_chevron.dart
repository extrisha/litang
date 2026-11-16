import 'package:flutter/material.dart';

import 'app_motion.dart';

/// 「展开 / 收起」用的翻转箭头。
///
/// 全站同一个动作只有这一份实现：课表周次标题、待办卡片的展开、以及所有
/// 下拉筛选 chip 的尾巴。之前是各写各的——有的是 `AnimatedRotation`、
/// 有的直接换 icon（没有过渡）、还有的两种速度混用（展开 200ms、收起 240ms），
/// 同一颗箭头在不同页面手感不一样。
///
/// 时长/曲线统一取 [AppMotion.arrowFlip]（以"收起"那档为准），系统开了
/// 「移除动画」时退化成瞬间切换。
class AppChevronFlip extends StatelessWidget {
  const AppChevronFlip({
    super.key,
    required this.open,
    this.size = 18,
    this.color,
    this.icon = Icons.keyboard_arrow_down_rounded,
    this.turns = 0.5,
  });

  /// true = 展开（箭头朝上），false = 收起（朝下）
  final bool open;

  final double size;
  final Color? color;

  /// 基础图标：默认是向下箭头。传 `Icons.expand_more` 之类的也行。
  final IconData icon;

  /// 翻转多少圈：默认半圈（下 → 上）
  final double turns;

  @override
  Widget build(BuildContext context) {
    return AnimatedRotation(
      turns: open ? turns : 0,
      duration: AppMotion.of(context, AppMotion.arrowFlip),
      curve: AppMotion.arrowFlipCurve,
      child: Icon(icon, size: size, color: color),
    );
  }
}
