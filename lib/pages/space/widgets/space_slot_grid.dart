import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../app_palette.dart';
import '../../../app_tokens.dart';
import '../../../data/jwc/space_booking_api.dart';
import '../../../data/jwc/space_booking_rules.dart';
import '../../../widgets/app_choice_chip.dart';
import '../../../widgets/app_motion.dart';
import '../../../widgets/app_pressable.dart';
import '../../../widgets/app_surfaces.dart';
import '../../../widgets/async_state.dart';

/// 「当日时段预约」卡：图例 + 用途选择 + 整点网格 + 已选区间 + 占用明细。
///
/// 原来这是 `space_room_detail_page._buildSlicesCard`——**315 行、依赖 12 个页面
/// 状态**（时段、选中区间、用途、加载/错误、占用明细…），既没法单测，也没法和
/// 页面一起演进。
///
/// 拆的时候做了两个取舍：
///
///   1. **不把状态塞进参数表**：`date`、`selection`、`slots`、`bookedSegments`
///      都是"当天的事实"，直接给；页面只多传 `loading` / `error` / 两个回调。
///   2. **用途选择器用 slot 组合**：它自己有锚点 key、下拉回调、上限文案，
///      硬塞进来会让这张卡变成 15 个参数。页面传一个
///      [SpacePurposeSelector]，没用途时传 null。
class SpaceSlotGridCard extends StatelessWidget {
  const SpaceSlotGridCard({
    super.key,
    required this.allDayOpen,
    required this.slots,
    required this.date,
    required this.selection,
    required this.bookedSegments,
    required this.loading,
    required this.error,
    required this.onRetry,
    required this.onTapSlot,
    required this.onResetSelection,
    this.purposeSelector,
  });

  /// 房间是否"全天开放"（没有时段数据时用它决定空态文案）
  final bool allDayOpen;

  final List<SpaceHourSlot> slots;

  /// 当前日期：判断某个整点是否已经过去
  final DateTime date;

  /// 已选区间（含 `startLabel` / `durationHours` 等文案），null = 还没选
  final SpaceSlotSelection? selection;

  final List<SpaceBookedSegment> bookedSegments;

  final bool loading;

  /// 时段加载失败的原因
  final String? error;

  final VoidCallback onRetry;

  /// 点一个整点（页面负责"选中 / 延长 / 取消"的规则）
  final ValueChanged<SpaceHourSlot> onTapSlot;

  /// 「重置」已选区间
  final VoidCallback onResetSelection;

  /// 用途选择器（页面组合：`SpacePurposeSelector(...)`）
  final Widget? purposeSelector;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    // 大字号下格子要跟着长高：`childAspectRatio` 是"宽/高"的定值，
    // 字号 2x 时两行文字放不进原来那格（实测溢出 172px）。
    // 用文本缩放系数反向缩放比例，1x 时仍是 2.7（观感不变）。
    final textScale =
        MediaQuery.textScalerOf(context).scale(AppType.footnote) /
        AppType.footnote;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                PhosphorIconsRegular.calendarBlank,
                size: 16,
                color: p.usstRedText,
              ),
              const SizedBox(width: AppSpace.tight),
              Text(
                '当日时段预约',
                style: TextStyle(
                  fontSize: AppType.body,
                  fontWeight: FontWeight.bold,
                  color: p.textPrimary,
                ),
              ),
              // 三个图例放不下时换行，而不是把标题挤出去（2x 字号 + 320dp
              // 实测横向溢出 140px）
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    spacing: AppSpace.sm,
                    runSpacing: AppSpace.xs,
                    children: <Widget>[
                      _Legend(
                        bg: p.successBg,
                        text: p.successText,
                        label: '可预约',
                      ),
                      _Legend(
                        bg: p.redTintBg,
                        text: p.usstRedText,
                        label: '已选',
                      ),
                      _Legend(
                        bg: p.surfaceMuted,
                        text: p.textMuted,
                        label: '不可约',
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          // 用途要在选时段**之前**定：它决定这次预约最多能选几小时。
          // 以前它藏在提交表单里，用户选完时段进表单才被告知"超时长、请返回重选"。
          if (purposeSelector != null) ...<Widget>[
            const SizedBox(height: AppSpace.snug),
            purposeSelector!,
          ],
          const SizedBox(height: AppSpace.md),
          if (loading)
            const AsyncStateView(loading: true, compact: true)
          else if (error != null)
            AsyncStateView(error: error, onRetry: onRetry, compact: true)
          else if (slots.isNotEmpty) ...<Widget>[
            // 1 小时整点颗粒度时段网格。
            //
            // 两件事不能写死：
            //   * **列数**：2x 字号下两列时每格只有 ~93px 宽，「08:00 - 09:00」
            //     会被折成 4 行（实测纵向溢出 100px）。字号放大到 1.5x 以上
            //     就退成一列，让时段字符串整行显示。
            //   * **高度**：只按 `childAspectRatio` 算放不下加高后的两行文字，
            //     取「比例算出的高度」与「按字号缩放的最低高度」中的较大者。
            //     1x 时完全等于原来的比例结果。
            LayoutBuilder(
              builder: (ctx, constraints) {
                final columns = textScale >= 1.5 ? 1 : 2;
                final spacing = AppSpace.sm * (columns - 1);
                final cellWidth = (constraints.maxWidth - spacing) / columns;
                final byRatio = cellWidth / 2.7;
                final byText = 62 * textScale;
                final cellHeight = math.max(byRatio, byText);
                return GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    mainAxisSpacing: AppSpace.sm,
                    crossAxisSpacing: AppSpace.sm,
                    mainAxisExtent: cellHeight,
                  ),
                  itemCount: slots.length,
                  itemBuilder: (ctx, idx) {
                    final slot = slots[idx];
                    final isSelected =
                        selection != null &&
                        slot.startHour.compareTo(selection!.startLabel) >= 0 &&
                        slot.endHour.compareTo(selection!.endLabel) <= 0;
                    return _HourSlotTile(
                      slot: slot,
                      selected: isSelected,
                      past: slot.isPastFor(date),
                      onTap: onTapSlot,
                    );
                  },
                );
              },
            ),
            if (selection != null) ...<Widget>[
              const SizedBox(height: AppSpace.md),
              _SelectionBar(selection: selection!, onReset: onResetSelection),
            ] else ...<Widget>[
              const SizedBox(height: AppSpace.snug),
              Row(
                children: <Widget>[
                  Icon(
                    PhosphorIconsRegular.handTap,
                    size: 14,
                    color: p.textSecondary,
                  ),
                  const SizedBox(width: AppSpace.tight),
                  Expanded(
                    child: Text(
                      '点选时段开始预约；再点一次已选中的时段可取消',
                      style: TextStyle(
                        fontSize: AppType.caption1,
                        color: p.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            if (bookedSegments.isNotEmpty) ...<Widget>[
              const SizedBox(height: AppSpace.md),
              const AppInsetDivider(indent: 0),
              const SizedBox(height: AppSpace.md),
              Text(
                '已被占用时段',
                style: TextStyle(
                  fontSize: AppType.footnote,
                  fontWeight: FontWeight.w600,
                  color: p.textSecondary,
                ),
              ),
              const SizedBox(height: AppSpace.xs),
              Column(
                children: <Widget>[
                  for (var i = 0; i < bookedSegments.length; i++) ...<Widget>[
                    if (i > 0) const AppInsetDivider(indent: 0),
                    _BookedSegmentRow(bookedSegments[i]),
                  ],
                ],
              ),
            ],
          ] else
            Container(
              padding: const EdgeInsets.symmetric(vertical: AppSpace.lg),
              alignment: Alignment.center,
              child: Text(
                allDayOpen ? '该空间当天全天开放可预约' : '当天暂无开放时段信息',
                style: TextStyle(
                  fontSize: AppType.subhead,
                  color: p.textSecondary,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 用途选择器：一颗下拉 chip + 「最多 N 小时」。
///
/// 单独抽出来的原因：它自己的锚点 key、下拉回调、上限文案都属于页面，
/// 但排版（等宽 chip + 右侧小字）属于卡内。页面组合它，卡片只负责留位置。
class SpacePurposeSelector extends StatelessWidget {
  const SpacePurposeSelector({
    super.key,
    required this.anchorKey,
    required this.label,
    required this.selected,
    required this.maxHours,
    required this.onTap,
    this.open = false,
  });

  /// `showFilterPanel` 的锚点
  final GlobalKey anchorKey;

  /// 已选用途名；未选时传「选择用途」
  final String label;

  final bool selected;

  /// 该用途允许的最长时长（小时）；null = 不限制，不显示
  final int? maxHours;

  final VoidCallback onTap;

  /// 下拉面板是否正开着：尾部箭头跟着翻 180°
  final bool open;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Row(
      children: <Widget>[
        Expanded(
          child: AppChoiceChip(
            key: anchorKey,
            label: label,
            icon: PhosphorIconsRegular.tag,
            trailingIcon: PhosphorIconsRegular.caretDown,
            selected: selected,
            open: open,
            centered: true,
            minHeight: 36,
            padding: const EdgeInsets.symmetric(horizontal: AppSpace.snug),
            onTap: onTap,
          ),
        ),
        if (maxHours != null) ...<Widget>[
          const SizedBox(width: AppSpace.sm),
          Text(
            '最多 $maxHours 小时',
            style: TextStyle(
              fontSize: AppType.caption1,
              color: p.textSecondary,
            ),
          ),
        ],
      ],
    );
  }
}

/// 一个整点格子：可预约 / 已选 / 已被约 / 已过时 四态。
class _HourSlotTile extends StatelessWidget {
  const _HourSlotTile({
    required this.slot,
    required this.selected,
    required this.past,
    required this.onTap,
  });

  final SpaceHourSlot slot;
  final bool selected;
  final bool past;
  final ValueChanged<SpaceHourSlot> onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final occupied = slot.isOccupied;
    final isAvailable = !occupied && !past;

    final Color bg;
    final Color border;
    final Color textColor;
    final String statusText;
    final IconData icon;

    if (selected) {
      bg = p.redTintBg;
      border = p.usstRed;
      textColor = p.usstRedText;
      statusText = '已选中';
      icon = PhosphorIconsFill.checkCircle;
    } else if (occupied) {
      bg = p.surfaceMuted;
      border = p.border;
      textColor = p.textMuted;
      statusText = slot.occupantDesc.isNotEmpty ? slot.occupantDesc : '已被约';
      icon = PhosphorIconsRegular.lock;
    } else if (past) {
      bg = p.surfaceSubtle;
      border = p.border;
      textColor = p.textMuted;
      statusText = '已过时';
      icon = PhosphorIconsRegular.clockCounterClockwise;
    } else {
      bg = p.successFaint;
      border = p.successBorderSoft;
      textColor = p.successText;
      statusText = '可预约';
      icon = PhosphorIconsRegular.circle;
    }

    final quick = AppMotion.of(context, AppMotion.quick);
    final baseStyle = DefaultTextStyle.of(context).style;

    return AppPressable(
      // 不可约的格子不响应点击，但要能读出状态（tooltip 兼作读屏文案）
      tooltip: '${slot.timeRange} $statusText',
      onTap: isAvailable ? () => onTap(slot) : null,
      borderRadius: BorderRadius.circular(AppRadius.sm),
      child: AnimatedContainer(
        duration: quick,
        curve: AppMotion.standard,
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.snug,
          vertical: AppSpace.sm,
        ),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(AppRadius.sm),
          border: Border.all(color: border, width: selected ? 1.4 : 0.8),
        ),
        child: Row(
          children: <Widget>[
            Icon(icon, size: 16, color: textColor),
            const SizedBox(width: AppSpace.sm),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  AnimatedDefaultTextStyle(
                    duration: quick,
                    curve: AppMotion.standard,
                    style: baseStyle.merge(
                      TextStyle(
                        fontSize: AppType.footnote,
                        fontWeight: selected
                            ? FontWeight.bold
                            : FontWeight.w600,
                        color: textColor,
                      ),
                    ),
                    child: Text(slot.timeRange),
                  ),
                  const SizedBox(height: 1),
                  AnimatedDefaultTextStyle(
                    duration: quick,
                    curve: AppMotion.standard,
                    style: baseStyle.merge(
                      TextStyle(
                        fontSize: AppType.caption2,
                        color: textColor.withValues(alpha: 0.85),
                      ),
                    ),
                    child: Text(
                      statusText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 已选区间摘要 + 「重置」
class _SelectionBar extends StatelessWidget {
  const _SelectionBar({required this.selection, required this.onReset});

  final SpaceSlotSelection selection;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        const AppInsetDivider(indent: 0),
        Padding(
          padding: const EdgeInsets.only(top: AppSpace.sm),
          child: Row(
            children: <Widget>[
              Icon(
                PhosphorIconsRegular.handTap,
                size: 16,
                color: p.usstRedText,
              ),
              const SizedBox(width: AppSpace.tight),
              Expanded(
                child: Text(
                  '已选：${selection.startLabel} - ${selection.endLabel}'
                  '（共 ${selection.durationHours} 小时）',
                  style: TextStyle(
                    fontSize: AppType.footnote,
                    fontWeight: FontWeight.bold,
                    color: p.textPrimary,
                  ),
                ),
              ),
              TextButton(
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(40, 24),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: onReset,
                child: Text(
                  '重置',
                  style: TextStyle(
                    fontSize: AppType.footnote,
                    color: p.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 「已被占用时段明细」里的一行
class _BookedSegmentRow extends StatelessWidget {
  const _BookedSegmentRow(this.segment);

  final SpaceBookedSegment segment;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.sm),
      child: Row(
        children: <Widget>[
          Icon(PhosphorIconsRegular.calendarX, size: 14, color: p.danger),
          const SizedBox(width: AppSpace.tight),
          // 时长文本可压缩：大字号下「08:00 - 10:00 + 状态标签」放不下一行时，
          // 优先让时间省略，而不是整行溢出（实测 2x 溢出 117px）
          Expanded(
            child: Text(
              segment.timeRange,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: AppType.footnote,
                color: p.textPrimary,
              ),
            ),
          ),
          const SizedBox(width: AppSpace.sm),
          AppTag(
            segment.statusDesc,
            color: p.danger,
            background: p.dangerBg,
            dense: true,
          ),
        ],
      ),
    );
  }
}

/// 图例上的一个小色块 + 文字
class _Legend extends StatelessWidget {
  const _Legend({required this.bg, required this.text, required this.label});

  final Color bg;
  final Color text;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(AppRadius.hairline),
            border: Border.all(color: text.withValues(alpha: 0.4), width: 0.5),
          ),
        ),
        const SizedBox(width: AppSpace.xs),
        Text(
          label,
          style: TextStyle(fontSize: AppType.caption1, color: text),
        ),
      ],
    );
  }
}
