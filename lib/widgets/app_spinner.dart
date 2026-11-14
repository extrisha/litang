import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/material.dart';

import '../app_palette.dart';

/// 统一的「正在加载」菊花（iOS UIActivityIndicatorView 观感）。
///
/// 项目里原本各写各的 `CircularProgressIndicator`：16/18/20 三种尺寸、默认色是
/// 主题红、还有带背景圆盘的。iOS 的加载指示器只有一种形态——灰色辐条旋转，
/// 所以这里收成一个组件，尺寸用 [radius]，颜色默认当前主题的 `iconMuted`。
class AppSpinner extends StatelessWidget {
  const AppSpinner({super.key, this.radius = 8, this.color});

  /// 半径（iOS small 约 8，页面级大一点用 11）
  final double radius;

  final Color? color;

  @override
  Widget build(BuildContext context) {
    return CupertinoActivityIndicator(
      radius: radius,
      color: color ?? context.palette.iconMuted,
    );
  }
}
