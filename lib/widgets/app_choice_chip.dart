import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../app_palette.dart';
import '../app_skin.dart';
import '../app_tokens.dart';
import 'app_chevron.dart';
import 'app_motion.dart';
import 'app_pressable.dart';

/// 选中态的配色语气。
enum AppChoiceTone {
  /// 品牌红：筛选值、日期、场馆、状态这类"选中即生效"的 chip
  brand,

  /// 成功绿：开关型 chip（「隐藏占用」这种"打开就是绿灯"的）
  success,

  /// 分段控件：选中=白色滑块 + 投影，未选中=透明
  segment,
}

/// 「可点选的 chip」的唯一实现。
///
/// 之前同一个东西在 10 个页面里各写了一遍：`AppPressable` + `AnimatedContainer`
/// + `AnimatedDefaultTextStyle`，然后各自决定
/// 底色（`dangerBg` / `redTint` / `redTintBg` / `successFaint` / `surfaceMuted` /
/// `surfaceSubtle` / `segmentSelected`）、圆角（`sm`/`md`/`xl`/`pill`）、
/// 最小高度（34/38/40）、字号（caption1/footnote/subhead）和选中字重。
///
/// 现在只留两档尺寸、一种选中外观：
///
/// | 参数 | 作用 |
/// |---|---|
/// | `tone` | 选中配色（品牌红 / 成功绿 / 分段滑块） |
/// | `dense` | 紧凑档：footnote + 最小高度 34 + 上下 5；默认档 subhead + 40 |
/// | `radius` / `padding` / `minHeight` | 个别场景的几何微调，默认 `AppRadius.md` |
/// | `muted` | 未选中时用弱化文字色（占位型 chip，如「学院」「全部」） |
/// | `icon` / `trailingIcon` | 前置图标 / 尾部箭头（下拉、展开） |
/// | `secondary` | 行内第二段小字（日期 chip 的「今天」） |
/// | `centered` | 撑满父级并居中（放在 `Expanded` 里的等分 chip） |
/// | `fitLabel` | 文字等比缩小而不是溢出（等分格子里放长文案） |
class AppChoiceChip extends StatelessWidget {
  const AppChoiceChip({
    super.key,
    required this.label,
    required this.selected,
    this.onTap,
    this.secondary,
    this.icon,
    this.trailingIcon,
    this.tone = AppChoiceTone.brand,
    this.dense = false,
    this.muted = false,
    this.radius,
    this.padding,
    this.minHeight,
    this.centered = false,
    this.fitLabel = false,
    this.open = false,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  /// 「筛选选项块」：图标 + 文案 +（可选）尾部箭头的紧凑档。
  ///
  /// 这套几何（dense + 最小高 34 + 圆角 md + 内边距 8 + 居中 + 长文案缩放）
  /// 原来在四个页面各写一遍：两个 classroom tab 是逐字重复的
  /// `_buildFilterPill`，搜索页和教务论坛又各自挑了 `AppRadius.xl`——
  /// 同一类控件，圆角已经漂成 12 和 16 两档。
  ///
  /// 需要"占满父级并等分"时用 [AppFilterPill]（它套了 `Expanded`）。
  const AppChoiceChip.filter({
    super.key,
    required this.label,
    required this.selected,
    this.onTap,
    this.secondary,
    this.icon,
    this.trailingIcon,
    this.open = false,
    this.muted = false,
    this.centered = true,
    this.fitLabel = true,
  }) : tone = AppChoiceTone.brand,
       dense = true,
       radius = AppRadius.md,
       padding = const EdgeInsets.symmetric(horizontal: AppSpace.sm),
       minHeight = 34;

  /// 行内第二段小字（日期 chip：`11-15` + `今天`）
  final String? secondary;

  final IconData? icon;
  final IconData? trailingIcon;

  /// 下拉面板是否正开着：开着时尾部箭头翻 180°（[AppChevronFlip]）
  final bool open;

  final AppChoiceTone tone;

  /// 紧凑档：footnote(12)、最小高度 34、内边距 10/5
  final bool dense;

  /// 未选中时文字用 `textMuted`（表示"还没选"的占位 chip）
  final bool muted;

  /// 覆盖圆角；默认 `AppRadius.md`
  final double? radius;

  final EdgeInsetsGeometry? padding;
  final double? minHeight;

  /// 撑满父级并把内容居中（放在 `Expanded` 里的等分 chip）
  final bool centered;

  /// 文字等比缩小而不是换行/溢出（等分小格子里）
  final bool fitLabel;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final filledControl = context.skin.searchFilled;
    final quick = AppMotion.of(context, AppMotion.quick);

    final (
      Color bg,
      Color? border,
      Color fg,
      FontWeight weight,
    ) = switch (tone) {
      AppChoiceTone.brand =>
        selected
            ? (p.redTintBg, p.usstRed, p.usstRedText, FontWeight.w600)
            : (
                filledControl ? p.surfaceMuted : p.card,
                filledControl ? p.borderStrong : p.border,
                muted ? p.textMuted : p.textPrimary,
                FontWeight.w500,
              ),
      AppChoiceTone.success =>
        selected
            ? (
                p.successFaint,
                p.successBorderSoft,
                p.successText,
                FontWeight.w600,
              )
            : (
                filledControl ? p.surfaceMuted : p.card,
                filledControl ? p.borderStrong : p.border,
                p.textPrimary,
                FontWeight.w500,
              ),
      AppChoiceTone.segment =>
        selected
            ? (p.segmentSelected, null, p.textPrimary, FontWeight.w700)
            : (Colors.transparent, null, p.textSecondary, FontWeight.w500),
    };

    final textSize = dense ? AppType.footnote : AppType.subhead;
    final secondarySize = dense ? AppType.caption2 : AppType.caption1;

    final baseStyle = DefaultTextStyle.of(context).style;
    Widget animatedText(String text, TextStyle style) =>
        AnimatedDefaultTextStyle(
          duration: quick,
          curve: AppMotion.standard,
          style: baseStyle.merge(style),
          child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
        );

    final labelText = animatedText(
      label,
      TextStyle(fontSize: textSize, fontWeight: weight, color: fg),
    );
    Widget labelBlock = secondary == null
        ? labelText
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Flexible(child: labelText),
              const SizedBox(width: AppSpace.xs),
              animatedText(
                secondary!,
                TextStyle(
                  fontSize: secondarySize,
                  fontWeight: weight,
                  color: fg.withValues(alpha: 0.72),
                ),
              ),
            ],
          );
    if (fitLabel) {
      labelBlock = FittedBox(fit: BoxFit.scaleDown, child: labelBlock);
    }

    return Semantics(
      selected: selected,
      child: AppPressable(
        onTap: onTap,
        borderRadius: BorderRadius.circular(radius ?? AppRadius.md),
        builder: (context, pressed) => AnimatedContainer(
          duration: quick,
          curve: AppMotion.standard,
          constraints: BoxConstraints(
            minHeight: minHeight ?? (dense ? 34 : 40),
          ),
          padding:
              padding ??
              EdgeInsets.symmetric(
                horizontal: dense ? AppSpace.snug : AppSpace.md,
                vertical: dense ? AppSpace.xs + 1 : AppSpace.tight,
              ),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(radius ?? AppRadius.md),
            border: border == null ? null : Border.all(color: border),
            boxShadow: tone == AppChoiceTone.segment && selected
                ? <BoxShadow>[
                    BoxShadow(
                      color: p.shadow,
                      blurRadius: 4,
                      offset: const Offset(0, 1),
                    ),
                  ]
                : null,
          ),
          child: PressScaleContent(
            pressed: pressed,
            child: TweenAnimationBuilder<Color?>(
              tween: ColorTween(end: fg),
              duration: quick,
              curve: AppMotion.standard,
              builder: (context, animatedFg, _) {
                final effectiveFg = animatedFg ?? fg;
                return Row(
                  mainAxisSize: centered ? MainAxisSize.max : MainAxisSize.min,
                  mainAxisAlignment: centered
                      ? MainAxisAlignment.center
                      : MainAxisAlignment.start,
                  children: <Widget>[
                    if (icon != null) ...<Widget>[
                      Icon(icon, size: dense ? 14 : 15, color: effectiveFg),
                      SizedBox(width: dense ? AppSpace.xs : AppSpace.tight),
                    ],
                    if (centered || fitLabel)
                      Flexible(child: labelBlock)
                    else
                      labelBlock,
                    if (trailingIcon != null) ...<Widget>[
                      const SizedBox(width: AppSpace.xs),
                      // 下拉箭头：面板开着时翻 180°，和「课表周次」「待办展开」同一颗
                      // 动画（AppChevronFlip）。调用方点开面板时把 open 置 true 即可。
                      AppChevronFlip(
                        open: open,
                        size: 20,
                        color: effectiveFg,
                        icon: trailingIcon!,
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// 等分的「筛选选项块」：`Expanded` + [AppChoiceChip.filter] + 下拉箭头。
///
/// 存在的理由是「空教室」和「全校课表」两个 tab 里那份**逐字相同**的
/// `_buildFilterPill`（8 个同名参数、同一串几何值）。两行代码一个 key 的变化
/// 不该被抄两遍——抄的代价已经出现过一次：圆角和别处的 chip 漂成了两档。
class AppFilterPill extends StatelessWidget {
  const AppFilterPill({
    super.key,
    required this.label,
    required this.isFiltered,
    required this.onTap,
    this.icon,
    this.open = false,
  });

  final String label;

  /// 是否是"已筛选"状态（选中态用品牌色浅底）
  final bool isFiltered;

  final VoidCallback onTap;
  final IconData? icon;

  /// 下拉面板正开着：尾部箭头翻 180°
  final bool open;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: AppChoiceChip.filter(
        label: label,
        selected: isFiltered,
        icon: icon,
        trailingIcon: PhosphorIconsRegular.caretDown,
        open: open,
        onTap: onTap,
      ),
    );
  }
}
