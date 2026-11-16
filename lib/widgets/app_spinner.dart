import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/material.dart';

import '../app_palette.dart';

/// 统一的「正在加载」菊花（iOS UIActivityIndicatorView 观感）。
///
/// 项目里原本各写各的 `CircularProgressIndicator`：16/18/20 三种尺寸、默认色是
/// 主题红、还有带背景圆盘的。iOS 的加载指示器只有一种形态——灰色辐条旋转，
/// 所以这里收成一个组件，尺寸用 [radius]，颜色默认当前主题的 `iconMuted`。
///
/// 尺寸只有四档（原来散着 5/6/7/8/9 五种，同一件事在两个页面差 1~2px）：
///
/// | 构造 | 半径 | 用在哪 |
/// |---|---|---|
/// | `AppSpinner()` | 8 | 页面级/卡片级「正在取数」（`AsyncStateView` 同档） |
/// | `AppSpinner.inline()` | 7 | 和一行文字并排、行尾、`AppTile` 行的尾部 |
/// | `AppSpinner.tiny()` | 6 | 密集行尾的刷新提示 |
/// | `AppSpinner.hud()` | 9 | 阻塞遮罩里配一行说明 |
/// | `AppSpinner.onBrand()` | 8 | 品牌红实心按钮内部（白菊花） |
class AppSpinner extends StatelessWidget {
  /// 页面级（默认档）
  const AppSpinner({super.key, this.radius = radiusPage, this.color});

  /// 和文字并排的行内档
  const AppSpinner.inline({super.key, this.color}) : radius = radiusInline;

  /// 密集行尾的最小档
  const AppSpinner.tiny({super.key, this.color}) : radius = radiusTiny;

  /// 阻塞遮罩（HUD）里配说明文字的那档
  const AppSpinner.hud({super.key, this.color}) : radius = radiusHud;

  /// 品牌底 / 实心按钮上的白菊花。
  ///
  /// 之前是 5 处各写 `color: Colors.white`（半径还分 7 和 8 两种）。
  const AppSpinner.onBrand({super.key})
    : radius = radiusPage,
      color = Colors.white;

  /// 页面级：iOS small 约 8
  static const double radiusPage = 8;

  /// 行内
  static const double radiusInline = 7;

  /// 极小
  static const double radiusTiny = 6;

  /// HUD
  static const double radiusHud = 9;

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
