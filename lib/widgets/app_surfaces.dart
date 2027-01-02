import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../app_palette.dart';
import '../app_skin.dart';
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
/// 需要点击反馈时传 [onTap] / [onLongPress]：内部走 [PressableCard]——
/// 整块叠跟手的径向柔光、内容缩到 0.97（不是水波纹，全局关了 `NoSplash`）。
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpace.lg),
    this.bordered = false,
    this.borderColor,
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

  /// 描边色；传了就按这一色描边（自动带 1px 边框，不用再传 [bordered]）。
  ///
  /// 「我的帖子」那种"自己是作者"的红框卡原来是一整个手写 `Container` +
  /// `BoxDecoration`，只为了换个描边色——卡片壳其实是同一个。
  final Color? borderColor;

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
    final skin = context.skin;
    // 底色用 Material 而不是 Container：卡片里经常放 ListTile / InkWell，
    // ListTile 会把背景和水波画在**最近的 Material 祖先**上。如果卡片是带
    // `BoxDecoration` 的 Container，ListTile 就会在 debug 下抛
    // 「ListTile background color or ink splashes may be invisible」，
    // release 下则是点击反馈直接消失（AppTile 早先踩过同一个坑，它自己套了
    // 一层 Material 绕开——那说明问题出在卡片本身）。
    final Color? borderCol =
        borderColor ??
        (skin.cardBordered
            ? palette.border
            : (bordered ? palette.divider : null));
    if (onTap != null || onLongPress != null) {
      // 可点卡片统一走 PressableCard：底色改成 Material 表面（卡片里放 ListTile
      // 才不会有 ink 报错），按下整块柔光 + 内容内收。
      return PressableCard(
        color: color ?? palette.card,
        borderColor: borderCol,
        borderRadius: radius,
        padding: padding,
        margin: margin,
        width: width,
        clipBehavior: clipBehavior,
        onTap: onTap,
        onLongPress: onLongPress,
        child: child,
      );
    }
    final side = borderCol == null
        ? BorderSide.none
        : BorderSide(color: borderCol);
    return Container(
      width: width,
      margin: margin,
      child: Material(
        color: color ?? palette.card,
        elevation: 0,
        clipBehavior: clipBehavior,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: side,
        ),
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// iOS 分组列表：一张白底圆角卡片包住若干行，行之间是内缩细线。
///
/// 「我的」「设置」「关于」三个页面各自写过一份 `_group()`（连注释都一样），
/// 圆角还分成了 16 和 14 两档。收成这一个组件后，卡片脸、分隔线、水波纹的
/// 处理都只有一处。
///
/// 用 `Material` 而不是 `Container` 铺底：行里常有 `ListTile` / `InkWell`，
/// 水波画在最近的 `Material` 上；带背景色的 `Container` 会把它盖掉
/// （debug 下直接 assert）。
class AppListGroup extends StatelessWidget {
  const AppListGroup({
    super.key,
    required this.children,
    this.dividerIndent = 52,
    this.radius = AppRadius.card,
    this.bordered = false,
    this.flat = false,
  });

  final List<Widget> children;

  /// 分隔线左内缩（对齐图标列）
  final double dividerIndent;

  final double radius;

  /// 需要和同色底分开时加 1px [AppColors.divider] 描边（如白底 Sheet 内）
  final bool bordered;

  /// 扁平模式：用于白底弹层（`showAppSheet`）内部，不套外层卡片壳与描边，
  /// 直接靠 `AppInsetDivider` 分隔行，避免白底套白卡。
  final bool flat;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final skin = context.skin;
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) rows.add(AppInsetDivider(indent: dividerIndent));
      rows.add(children[i]);
    }
    if (flat) {
      return Column(mainAxisSize: MainAxisSize.min, children: rows);
    }
    final side = skin.cardBordered
        ? BorderSide(color: palette.border)
        : (bordered ? BorderSide(color: palette.divider) : BorderSide.none);
    return Material(
      color: palette.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radius),
        side: side,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(children: rows),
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

/// 卡片内的标题行：`图标 + 标题 + 右侧（计数/切换/动作）`。
///
/// 「校园服务」的四张卡（签到 / 待办 / 课程 / 考试）原本各写一份：图标 18 或 20、
/// 间距 8 或 10、字号 callout/caption1、右侧计数的写法也各不相同。
class AppCardTitle extends StatelessWidget {
  const AppCardTitle(
    this.text, {
    super.key,
    this.icon,
    this.iconColor,
    this.iconTone = AppIconTone.brand,
    this.iconRole,
    this.subtitle,
    this.trailing,
    this.count,
    this.padding = EdgeInsets.zero,
  });

  final String text;
  final IconData? icon;
  final Color? iconColor;
  final AppIconTone iconTone;
  final AppAccentRole? iconRole;
  final String? subtitle;
  final Widget? trailing;

  /// 标题右侧的计数（「12 项」「5 门」）。
  ///
  /// 放在标题旁边而不是右上角：右上角留给**动作**（展开、切源），
  /// 计数是标题的注解，跟它一起读才顺。
  final String? count;

  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final hasSubtitle = subtitle != null && subtitle!.isNotEmpty;
    return Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            AppIconBadge(icon: icon, tone: iconTone, role: iconRole, size: 36),
            const SizedBox(width: AppSpace.md),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: <Widget>[
                    Expanded(
                      child: Row(
                        children: <Widget>[
                          Flexible(
                            child: Text(
                              text,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: AppType.callout,
                                fontWeight: FontWeight.w700,
                                color: p.textPrimary,
                                height: AppType.lineSnug,
                              ),
                            ),
                          ),
                          if (count != null) ...<Widget>[
                            const SizedBox(width: AppSpace.sm),
                            Text(
                              count!,
                              style: TextStyle(
                                fontSize: AppType.caption1,
                                color: p.textSecondary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    ?trailing,
                  ],
                ),
                if (hasSubtitle) ...<Widget>[
                  const SizedBox(height: AppSpace.xxs),
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: AppType.caption1,
                      color: p.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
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
///
/// 需要"可删标签"（成员列表、已选筛选条件）时传 [onDeleted]——它比裸 `Chip`
/// 更省事：`Chip` 会把主题 chip 皮肤整块盖掉（背景色、内边距、圆角各写一遍），
/// 而这个标签和别处的标签长得一模一样。
class AppTag extends StatelessWidget {
  const AppTag(
    this.text, {
    super.key,
    this.color,
    this.background,
    this.dense = false,
    this.emphasis = false,
    this.numeric = false,
    this.borderColor,
    this.leading,
    this.onDeleted,
    this.deleteTooltip,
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

  /// 加粗一档（w600）。通知类型标签这种"分类色 + 需要压过正文"的场合用。
  final bool emphasis;

  /// 等宽数字特性（评分徽标 `4.8 ★` 等对齐数字用）。
  final bool numeric;

  /// 描边色；不传则不画边框。可删标签用 `dangerBorder` 之类和底色配套。
  final Color? borderColor;

  /// 前置图标（成员标签的"本人"头像位）。
  final IconData? leading;

  /// 传了就在文字后面加一个删除键；null = 只读标签。
  final VoidCallback? onDeleted;

  /// 删除键的读屏文案，默认「移除」。
  final String? deleteTooltip;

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
    final iconSize = dense ? 12.0 : 13.0;
    final label = Text(
      text,
      style: TextStyle(
        fontSize: dense ? AppType.caption2 : AppType.caption1,
        color: tint,
        fontWeight: emphasis ? FontWeight.w600 : FontWeight.w400,
        fontFeatures: numeric ? AppType.numeric : null,
      ),
    );
    final children = <Widget>[
      if (leading != null) ...<Widget>[
        Icon(leading, size: iconSize, color: tint),
        const SizedBox(width: AppSpace.xxs + 1),
      ],
      label,
      if (onDeleted != null) ...<Widget>[
        const SizedBox(width: AppSpace.xxs),
        AppPressable(
          tooltip: deleteTooltip ?? '移除',
          onTap: onDeleted,
          borderRadius: BorderRadius.circular(AppRadius.micro),
          child: Padding(
            padding: const EdgeInsets.all(AppSpace.xs),
            child: Icon(
              PhosphorIconsRegular.x,
              size: iconSize - 1,
              color: tint,
            ),
          ),
        ),
      ],
    ];
    return Container(
      padding: dense ? densePadding : padding,
      decoration: BoxDecoration(
        color: background ?? tint.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(
          dense ? AppRadius.micro : AppRadius.xs,
        ),
        border: borderColor == null ? null : Border.all(color: borderColor!),
      ),
      // 只读标签不套 Row：`Row` 会多一层布局，列表里成百上千个标签时没必要
      child: children.length == 1
          ? label
          : Row(mainAxisSize: MainAxisSize.min, children: children),
    );
  }
}

/// 方形图标底块：卡片/列表左侧那个 36×36 的圆角方块。
///
/// 迁移前四处各写一遍，尺寸 30 / 36 / 38 / 40、圆角 `sm` / `md`、图标 19 / 20，
/// 底色是 `redTint`+`usstRedText`、`infoBg`+`info` 或 `surfaceMuted` 各一档——
/// 同一个"这是一份文件 / 一个地点"的标识块，在四个页面大小都不一样。
///
/// [label] 给"文件类型"这类三个字母的短文字（PDF / PPT），会等比缩到方块内。
class AppIconBadge extends StatelessWidget {
  const AppIconBadge({
    super.key,
    this.icon,
    this.label,
    this.tone = AppIconTone.brand,
    this.role,
    this.size = 36,
  }) : assert(icon != null || label != null, '图标块至少要有个图标或文字');

  final IconData? icon;

  /// 替代图标的短文字（最多 4~5 个字符）
  final String? label;

  final AppIconTone tone;

  /// 可选的多强调色语义角色：当当前皮肤启用多强调色时优先使用该角色的色对。
  final AppAccentRole? role;

  /// 边长；默认 36（列表行/卡片左标识位）。地图那张地点卡用 38 也无所谓，
  /// 差别在 2px 以内，统一到 36 反而和全站一致。
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final roleColors = context.skin.roleOf(role);
    final (Color bg, Color fg, Color? border) = roleColors != null
        ? (roleColors.bg, roleColors.fg, roleColors.border)
        : switch (tone) {
            AppIconTone.brand => (p.redTint, p.usstRedText, null),
            AppIconTone.info => (p.infoBg, p.info, null),
            AppIconTone.success => (p.successFaint, p.successText, null),
            AppIconTone.warning => (p.warningFaint, p.warningText, null),
            AppIconTone.danger => (p.dangerBg, p.danger, null),
            AppIconTone.neutral => (p.surfaceMuted, p.textSecondary, null),
          };
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        border: border == null ? null : Border.all(color: border, width: 0.8),
      ),
      child: icon != null
          ? Icon(icon, size: size / 2, color: fg)
          : FittedBox(
              fit: BoxFit.scaleDown,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpace.xxs + 1,
                ),
                child: Text(
                  label!,
                  style: TextStyle(
                    fontSize: AppType.micro,
                    fontWeight: FontWeight.w600,
                    color: fg,
                  ),
                ),
              ),
            ),
    );
  }
}

/// 图标块的配色语气（底 + 前景成对，别在页面里分别挑）。
enum AppIconTone { brand, info, success, warning, danger, neutral }

/// iOS 分组列表的行间细线：0.6px、向左内缩 52（对齐图标列，不切到圆角）。
///
/// 之前各页手写 `Divider(height: 0.6, thickness: 0.6, indent: 52, …)`，
/// 也有 0.5 / 1 和完全裸的 `Divider()`（默认 1px 全宽）混在一起。
class AppInsetDivider extends StatelessWidget {
  const AppInsetDivider({
    super.key,
    this.indent = 52,
    this.endIndent = 0,
    this.height = 0.6,
    this.color,
  });

  final double indent;

  /// 右侧留白（树形列表用）
  final double endIndent;

  /// 占位高度（`Divider.height`）：`0.6` 是行间细线，`16`/`20` 这类是
  /// "带留白的分隔"。线本身始终是 0.6px。
  final double height;

  /// 默认 `palette.divider`；分组里想更淡可以用 `palette.surfaceMuted`。
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Divider(
      height: height,
      thickness: 0.6,
      indent: indent,
      endIndent: endIndent,
      color: color ?? context.palette.divider,
    );
  }
}
