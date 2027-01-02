import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../app_palette.dart';
import '../../../app_skin.dart';
import '../../../app_tokens.dart';
import '../../../widgets/app_chevron.dart';
import '../../../widgets/app_motion.dart';
import '../../../widgets/app_pressable.dart';

/// 「今日」页头：周次标题（可下拉选周）+ 学期说明 + 右侧两个动作。
///
/// 从 `today_page._appBar` 抽出。它只是一块"有底色的页头"（不是真的
/// `AppBar`）：页面用 `Column` 排它 + 内容，好让课表自己处理滚动。
class TodayHeaderBar extends StatelessWidget {
  const TodayHeaderBar({
    super.key,
    required this.selectedWeek,
    required this.currentWeek,
    required this.termLabel,
    required this.weekMenuOpen,
    required this.weekAnchorKey,
    required this.onOpenWeekMenu,
    required this.onBackToCurrentWeek,
    this.isCurrentTerm = true,
    this.termMenuOpen = false,
    this.termAnchorKey,
    this.onOpenTermMenu,
    this.onBackToCurrentTerm,
    this.onOpenMap,
    this.onExportSchedule,
    this.maxWeek = 20,
    this.onPrevWeek,
    this.onNextWeek,
  });

  final int selectedWeek;
  final int currentWeek;

  /// 「2025-2026 第1学期」这类；空串时页面会兜底成「本学期」
  final String termLabel;
  final bool isCurrentTerm;
  final bool termMenuOpen;
  final GlobalKey? termAnchorKey;
  final VoidCallback? onOpenTermMenu;
  final VoidCallback? onBackToCurrentTerm;

  /// 周次面板是否展开（尾部箭头跟着翻）
  final bool weekMenuOpen;

  /// 周次标题的锚点：`showFilterPanel` 靠它算面板位置
  final GlobalKey weekAnchorKey;

  final VoidCallback onOpenWeekMenu;
  final VoidCallback onBackToCurrentWeek;
  final VoidCallback? onOpenMap;
  final VoidCallback? onExportSchedule;
  final int maxWeek;
  final VoidCallback? onPrevWeek;
  final VoidCallback? onNextWeek;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final todayRole = context.skin.roleOf(AppAccentRole.scheduleToday);
    final isCur = selectedWeek == currentWeek;
    final subtitle = Text(
      termLabel,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: AppType.caption1, color: p.textSecondary),
    );

    return Container(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.pageH,
        AppSpace.sm,
        AppSpace.md,
        AppSpace.sm,
      ),
      color: p.bg,
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Flexible(
                      child: AppPressable(
                        // 面板要锚在这个控件下面，所以必须是它拿 key——
                        // `showFilterPanel` 靠 `anchorKey.currentContext` 算位置，
                        // key 没挂上会直接返回 null（点了什么都不发生）。
                        key: weekAnchorKey,
                        tooltip: '选择周次',
                        // 高亮条只包住文字和箭头（Row 用 min 宽度），
                        // 不然整块 Expanded 的宽度都会亮起来，像一根长条
                        borderRadius: BorderRadius.circular(AppRadius.sm),
                        onTap: onOpenWeekMenu,
                        builder: (context, pressed) => Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: AppSpace.xxs,
                            horizontal: AppSpace.xs,
                          ),
                          child: PressScaleContent(
                            pressed: pressed,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Flexible(
                                  child: AnimatedSwitcher(
                                    duration: AppMotion.of(
                                      context,
                                      AppMotion.quick,
                                    ),
                                    switchInCurve: AppMotion.standard,
                                    switchOutCurve: AppMotion.exit,
                                    layoutBuilder: (current, previous) => Stack(
                                      alignment: Alignment.centerLeft,
                                      children: <Widget>[...previous, ?current],
                                    ),
                                    child: Text(
                                      '第$selectedWeek周${isCurrentTerm && isCur ? ' (本周)' : ''}',
                                      key: ValueKey<String>(
                                        '$selectedWeek-$isCur',
                                      ),
                                      style: TextStyle(
                                        fontSize: AppType.title3,
                                        fontWeight: FontWeight.w700,
                                        color: p.textPrimary,
                                        height: AppType.lineSnug,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: AppSpace.xs),
                                // 箭头跟着面板开合翻 180°。和待办卡、各下拉 chip
                                // 用同一颗 AppChevronFlip（同一时长/曲线）。
                                AppChevronFlip(
                                  open: weekMenuOpen,
                                  size: 20,
                                  color: todayRole?.fg ?? p.textSecondary,
                                  icon: PhosphorIconsRegular.caretDown,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (AppMotion.isDesktop &&
                        onPrevWeek != null &&
                        onNextWeek != null) ...<Widget>[
                      const SizedBox(width: AppSpace.xs),
                      _WeekStepButton(
                        icon: PhosphorIconsRegular.caretLeft,
                        tooltip: '上一周',
                        enabled: selectedWeek > 1,
                        onTap: onPrevWeek!,
                      ),
                      const SizedBox(width: AppSpace.xxs),
                      _WeekStepButton(
                        icon: PhosphorIconsRegular.caretRight,
                        tooltip: '下一周',
                        enabled: selectedWeek < maxWeek,
                        onTap: onNextWeek!,
                      ),
                    ],
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(left: AppSpace.xs),
                  child: onOpenTermMenu == null
                      ? subtitle
                      : AppPressable(
                          key: termAnchorKey,
                          tooltip: '选择学期',
                          borderRadius: BorderRadius.circular(AppRadius.sm),
                          onTap: onOpenTermMenu!,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(child: subtitle),
                              const SizedBox(width: AppSpace.xs),
                              AppChevronFlip(
                                open: termMenuOpen,
                                size: 15,
                                color: p.textSecondary,
                                icon: PhosphorIconsRegular.caretDown,
                              ),
                            ],
                          ),
                        ),
                ),
              ],
            ),
          ),
          AnimatedSwitcher(
            duration: AppMotion.of(context, AppMotion.quick),
            switchInCurve: AppMotion.standard,
            switchOutCurve: AppMotion.exit,
            transitionBuilder: (child, anim) => FadeTransition(
              opacity: anim,
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.92, end: 1).animate(anim),
                child: child,
              ),
            ),
            child: !isCurrentTerm && onBackToCurrentTerm != null
                ? TodayHeaderAction(
                    key: const ValueKey('back-to-current-term'),
                    icon: PhosphorIconsRegular.calendarCheck,
                    label: '回到本学期',
                    tooltip: '回到当前学期',
                    accentRole: AppAccentRole.scheduleToday,
                    onTap: onBackToCurrentTerm!,
                  )
                : !isCur
                ? TodayHeaderAction(
                    key: const ValueKey<String>('back-to-current'),
                    icon: PhosphorIconsRegular.calendarCheck,
                    label: '回到本周',
                    tooltip: '回到本周（第$currentWeek周）',
                    accentRole: AppAccentRole.scheduleToday,
                    onTap: onBackToCurrentWeek,
                  )
                : const SizedBox.shrink(key: ValueKey<String>('no-back')),
          ),
          if (onExportSchedule != null) ...<Widget>[
            const SizedBox(width: AppSpace.sm),
            TodayHeaderAction(
              icon: PhosphorIconsRegular.calendarCheck,
              tooltip: '导出日程',
              onTap: onExportSchedule!,
            ),
          ],
          if (onOpenMap != null) ...<Widget>[
            const SizedBox(width: AppSpace.sm),
            TodayHeaderAction(
              icon: PhosphorIconsRegular.mapTrifold,
              tooltip: '校园地图',
              onTap: onOpenMap!,
            ),
          ],
        ],
      ),
    );
  }
}

class _WeekStepButton extends StatelessWidget {
  const _WeekStepButton({
    required this.icon,
    required this.tooltip,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AppPressable(
      tooltip: tooltip,
      enabled: enabled,
      borderRadius: BorderRadius.circular(AppRadius.xs),
      onTap: enabled ? onTap : null,
      child: SizedBox(
        width: 32,
        height: 32,
        child: Icon(
          icon,
          size: 18,
          color: enabled ? p.textSecondary : p.textMuted.withValues(alpha: 0.4),
        ),
      ),
    );
  }
}

/// 页头右上角的动作：**同一个组件**渲染「回到本周」和「地图」。
///
/// 之前一个是 `TextButton.icon`（红字、无底）、一个是裸 `IconButton`（48 热区、
/// 主文字色），并排放着高度、颜色、形状三处都不一样。现在统一成轻量圆角操作键：
/// 浅灰底、标准控件圆角（`AppRadius.md`）、最小高度 32、图标 16/19，带文字时多 4 的间距。
class TodayHeaderAction extends StatelessWidget {
  const TodayHeaderAction({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.label,
    this.accentRole,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  /// 带文字时是「回到本周」那种宽按钮；不带文字就是图标键
  final String? label;

  /// 多强调色皮肤下使用的功能域色角色
  final AppAccentRole? accentRole;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final roleColors = context.skin.roleOf(accentRole);
    final fg = roleColors?.fg ?? p.textPrimary;
    final bg = roleColors?.bg ?? p.card;
    final border = roleColors?.border ?? p.border;
    return AppPressable(
      tooltip: tooltip,
      borderRadius: BorderRadius.circular(AppRadius.md),
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 32, minWidth: 32),
        padding: EdgeInsets.symmetric(
          horizontal: label == null ? AppSpace.tight : AppSpace.snug,
        ),
        decoration: BoxDecoration(
          color: bg,
          border: Border.all(color: border, width: 0.8),
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: label == null ? 19 : 15, color: fg),
            if (label != null) ...<Widget>[
              const SizedBox(width: AppSpace.xs + 1),
              Text(
                label!,
                style: TextStyle(
                  fontSize: AppType.footnote,
                  fontWeight: FontWeight.w600,
                  color: fg,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
