import 'package:flutter/material.dart';

import '../app_palette.dart';
import '../app_tokens.dart';
import 'app_pressable.dart';

/// 页面里的「面」与「标」：白底卡片、区块标题、分组头、小标签、行间细线。
///
/// 这几样是全 App 最容易各写一套的东西。迁移前的实测：89 个白底容器散在
/// 45 个文件里，圆角用了 8 档（card 26 / lg 25 / xl 21 / md 10 …），内边距
/// 16 / 14 / 12 三种；5 份私有 `_card`、4 份 `_tag`、4 份 `_sectionTitle`
/// 各写了一遍——同一个"卡片"在列表页、详情页、设置页长得都不一样。
///
/// 约定照 iOS grouped list：
///   * 卡片白底 + [AppRadius.card]（14），靠页面灰底衬托，**不加投影**；
///     只有和更白的底叠在一起时才加 1px [AppColors.divider] 描边。
///   * 页面级卡片内边距 16（[AppSpace.lg]）；嵌在卡片里的小块用 12（[AppSpace.md]）。

/// 白底卡片。
///
/// 需要点击反馈时传 [onTap] / [onLongPress]：内部走 [AppPressable]，按下去
/// 整块变暗（不是缩小，也不是水波纹——全局关了 `NoSplash`）。
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpace.lg),
    this.bordered = false,
    this.margin,
    this.radius = AppRadius.card,
    this.color,
    this.width = double.infinity,
    this.clipBehavior = Clip.none,
    this.onTap,
    this.onLongPress,
  });

  final Widget child;

  /// 默认 16（[AppSpace.lg]）。嵌在卡片内部的小块用 12（[AppSpace.md]）。
  final EdgeInsetsGeometry padding;

  /// 需要和同色底分开时加 1px [AppColors.divider] 描边
  final bool bordered;

  final EdgeInsetsGeometry? margin;

  final double radius;

  final Color? color;

  /// 默认撑满父级宽度。放在 `Center`/`Row` 里要求按内容宽度收拢时传 `null`。
  final double? width;

  /// 卡片内部有水波纹/需要裁掉溢出内容时传 `Clip.antiAlias`（否则圆角处会露出来）
  final Clip clipBehavior;

  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final content = Container(
      width: width,
      margin: margin,
      padding: padding,
      clipBehavior: clipBehavior,
      decoration: BoxDecoration(
        color: color ?? palette.card,
        borderRadius: BorderRadius.circular(radius),
        border: bordered ? Border.all(color: palette.divider) : null,
      ),
      child: child,
    );
    if (onTap == null && onLongPress == null) return content;
    return AppPressable(
      borderRadius: BorderRadius.circular(radius),
      onTap: onTap,
      onLongPress: onLongPress,
      child: content,
    );
  }
}

/// 区块标题：卡片上方那行「课程信息」「进行中的签到」。
///
/// 之前 4 份私有实现：profile 用 15/w700/主文字色，settings 与 about 用
/// 12/w600/次要色，search 用 14/w700 且没有内边距——同样是"分组标题"三种外观。
/// 现在按语义分两个，别混用：
///   * [AppSectionTitle]：**区块**标题（15 / w700 / 主文字），跟在内容之间
///   * [AppGroupHeader]：**分组头**（12 / w600 / 次要色，上方留 20 白），
///     iOS grouped list 那种小灰字
class AppSectionTitle extends StatelessWidget {
  const AppSectionTitle(
    this.text, {
    super.key,
    this.padding = const EdgeInsets.fromLTRB(
      AppSpace.xs,
      0,
      AppSpace.xs,
      AppSpace.sm,
    ),
    this.trailing,
  });

  final String text;
  final EdgeInsetsGeometry padding;

  /// 右侧动作（「查看全部」之类）
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final title = Text(
      text,
      style: TextStyle(
        fontSize: AppType.callout,
        fontWeight: FontWeight.w700,
        color: palette.textPrimary,
        height: AppType.lineSnug,
      ),
    );
    return Padding(
      padding: padding,
      child: trailing == null
          ? title
          : Row(
              children: <Widget>[
                Expanded(child: title),
                ?trailing,
              ],
            ),
    );
  }
}

/// 分组头：iOS grouped list 上方那行小灰字。
class AppGroupHeader extends StatelessWidget {
  const AppGroupHeader(
    this.text, {
    super.key,
    this.padding = const EdgeInsets.fromLTRB(
      AppSpace.xs,
      AppSpace.xl,
      AppSpace.xs,
      AppSpace.sm,
    ),
  });

  final String text;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Text(
        text,
        style: TextStyle(
          fontSize: AppType.footnote,
          fontWeight: FontWeight.w600,
          color: context.palette.textSecondary,
        ),
      ),
    );
  }
}

/// 小标签：状态、来源、类型（「已截止」「必修」「本周」）。
///
/// 之前 4 份 `_tag` 用了两种内边距（8,3 与 6,2）和两种字号（caption1 /
/// caption2），grades 的 `_chip` 又是灰底 + 彩色字。统一成：8/3 内边距、
/// caption1、10% 主色底。
class AppTag extends StatelessWidget {
  const AppTag(
    this.text, {
    super.key,
    this.color,
    this.background,
    this.dense = false,
  });

  final String text;

  /// 文字色；不传就用当前主题的次要文字色。底色默认由它派生（10% 透明度）。
  final Color? color;

  /// 显式底色。状态类标签用四族语义色对（如 `successText` + `successFaint`），
  /// 这时不要再让底色从文字色派生——10% 的成功绿在浅色卡片上几乎看不见。
  final Color? background;

  /// 紧凑档：卡片内的元信息（标签、来源）用它，比默认档小一号。
  ///
  /// 论坛卡片里原来的 `TagPill` 用的是 (4,2) 内边距 + caption2 + `AppRadius.micro`，
  /// 直接套默认档会宽 8px、高 1px 并放大字号，一排标签会把卡片撑开。
  final bool dense;

  /// 竖直内边距取 3 而不是网格上的 4：标签基本都和小字正文同排，多 1px 会把
  /// 24px 的行顶成 26px，密集列表里直接溢出。这是 4pt 网格的唯一例外。
  static const EdgeInsetsGeometry padding = EdgeInsets.symmetric(
    horizontal: AppSpace.sm,
    vertical: 3,
  );

  static const EdgeInsetsGeometry densePadding = EdgeInsets.symmetric(
    horizontal: AppSpace.xs,
    vertical: AppSpace.xxs,
  );

  @override
  Widget build(BuildContext context) {
    final tint = color ?? context.palette.textSecondary;
    return Container(
      padding: dense ? densePadding : padding,
      decoration: BoxDecoration(
        color: background ?? tint.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(
          dense ? AppRadius.micro : AppRadius.xs,
        ),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: dense ? AppType.caption2 : AppType.caption1,
          color: tint,
        ),
      ),
    );
  }
}

/// iOS 分组列表的行间细线：0.6px、向左内缩 52（对齐图标列，不切到圆角）。
///
/// 之前各页手写 `Divider(height: 0.6, thickness: 0.6, indent: 52, …)`，
/// 也有 0.5 / 1 和完全裸的 `Divider()`（默认 1px 全宽）混在一起。
class AppInsetDivider extends StatelessWidget {
  const AppInsetDivider({super.key, this.indent = 52});

  final double indent;

  @override
  Widget build(BuildContext context) {
    return Divider(
      height: 0.6,
      thickness: 0.6,
      indent: indent,
      color: context.palette.divider,
    );
  }
}
