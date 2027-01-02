import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../app_palette.dart';
import '../app_tokens.dart';
import 'app_motion.dart';
import 'app_pressable.dart';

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
    this.icon = PhosphorIconsRegular.caretDown,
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

/// 卡片右上角的「展开 / 收起」按钮。
///
/// 和 [AppChevronFlip] 的分工：那颗只管翻转，不管热区；这个把「谁能点」收窄到
/// 箭头自己（44dp 方块，其余地方不再响应），并且**不叠按下柔光**——点击反馈
/// 就是翻转本身，再压一层光影会让人以为整块卡被按亮了。
///
/// 两处坑：
///   * 热区必须 ≥44dp（`docs/03-ui-visual-and-feedback.md` §11.5），所以是 44 的方块
///     包着 20 的图标，而不是图标本身；
///   * `Tooltip` 默认 `longPress`，长按识别器会赢下手势竞技场 —— 点一下立刻翻转、
///     按住一会儿要等抬手才翻转，看起来就是"长按让翻转变慢了"。这里传 `manual`。
class AppChevronButton extends StatelessWidget {
  const AppChevronButton({
    super.key,
    required this.open,
    required this.onTap,
    this.tooltip,
    this.size = 20,
    this.color,
  });

  /// true = 展开（箭头朝上）
  final bool open;

  final VoidCallback onTap;

  /// 读屏文案 / 桌面悬停提示（纯图标按钮必须给）
  final String? tooltip;

  final double size;
  final Color? color;

  /// 热区边长
  static const double hitSize = 44;

  @override
  Widget build(BuildContext context) {
    return AppPressable(
      onTap: onTap,
      tooltip: tooltip,
      tooltipTriggerMode: TooltipTriggerMode.manual,
      highlight: false,
      borderRadius: BorderRadius.circular(AppRadius.sm),
      child: SizedBox(
        width: hitSize,
        height: hitSize,
        child: Center(
          child: AppChevronFlip(
            open: open,
            size: size,
            color: color ?? context.palette.textSecondary,
          ),
        ),
      ),
    );
  }
}
