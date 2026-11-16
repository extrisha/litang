import 'package:flutter/material.dart';

import '../app_palette.dart';
import '../app_tokens.dart';

/// 全 App 唯一的横向进度条。
///
/// 收敛前的样子：13 处各写一遍 `LinearProgressIndicator`，高度 2/4/5/6/8 五种，
/// 有的自己包 `ClipRRect`、有的用 `valueColor: AlwaysStoppedAnimation(...)`、
/// 有的连轨道底色都没设（于是轨道色跟着 M3 派生）。同样一句"正在加载"，
/// 在不同页面是四种粗细和三种圆角。
///
/// 这里只做三件事：高度、圆角、颜色对（进度色 + 轨道色）。
///   * 顶部"正在加载"细条：[minHeight] 用默认 2；
///   * 数据进度条（培养方案、排名、下载）：传 `value` 与更大的 [minHeight]。
///
/// `value` 为 null 表示不确定进度——框架会自己播位移动画，并遵守系统的
/// 「移除动画」开关，不用我们再门控。
class AppProgressBar extends StatelessWidget {
  const AppProgressBar({
    super.key,
    this.value,
    this.color,
    this.minHeight = 2,
    this.background,
    this.radius,
  });

  /// 0..1；null = 不确定进度
  final double? value;

  /// 进度色，默认主色（`usstRed`）
  final Color? color;

  /// 高度。顶部加载条 2、数据进度条 4~8
  final double minHeight;

  /// 轨道色，默认 `surfaceMuted`
  final Color? background;

  /// 圆角，默认按细条给最小档；粗一点的进度条传 `AppRadius.micro`
  final double? radius;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius ?? AppRadius.hairline),
      child: LinearProgressIndicator(
        value: value,
        minHeight: minHeight,
        color: color ?? p.usstRed,
        backgroundColor: background ?? p.surfaceMuted,
      ),
    );
  }
}
