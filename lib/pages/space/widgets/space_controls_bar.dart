import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../app_tokens.dart';
import '../../../widgets/app_choice_chip.dart';
import '../../../widgets/space_date_bar.dart';

/// 研修空间列表顶部的控制条：**两行，选法统一成"点开选一个"**。
///
///   * 第一行：日期（3 个 chip，一次点中——它就三天，下拉反而多一步）+ 人数下拉；
///   * 第二行：场馆下拉（名字长，独占一行，值里带当前场馆的间数）。
///
/// 场馆不做横向滚动：滚动条和这一页的分组列表风格不搭，滚到边缘还会露出半颗
/// chip；下拉里一次看全，也和首页/课表那些筛选是同一套选法。
///
/// 从 `space_booking_page._buildControlsBar` 抽出来。它不持有任何状态：
/// 选中值、「面板是否展开」（箭头翻转）、锚点 key 都由页面传进来——页面负责
/// 数据与手势，这里只负责长什么样。
class SpaceControlsBar extends StatelessWidget {
  const SpaceControlsBar({
    super.key,
    required this.date,
    required this.onDateChanged,
    required this.capacityLabel,
    required this.capacityFiltered,
    required this.capacityOpen,
    required this.capacityAnchorKey,
    required this.onCapacityTap,
    required this.buildingLabel,
    required this.buildingFiltered,
    required this.buildingOpen,
    required this.buildingAnchorKey,
    required this.onBuildingTap,
  });

  final DateTime date;
  final ValueChanged<DateTime> onDateChanged;

  /// 人数 chip 上的短文案（含"人数"这种未选状态）
  final String capacityLabel;

  /// 是否处于"已筛选"状态（选中态是浅红底）
  final bool capacityFiltered;

  /// 人数下拉是否展开（尾部箭头跟着翻）
  final bool capacityOpen;

  /// 人数下拉的锚点（`showFilterPanel` 靠它算面板位置）
  final GlobalKey capacityAnchorKey;

  final VoidCallback onCapacityTap;

  /// 场馆 chip 上的文案，形如「334号南校区 · 12 间」
  final String buildingLabel;

  final bool buildingFiltered;
  final bool buildingOpen;
  final GlobalKey buildingAnchorKey;
  final VoidCallback onBuildingTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.md,
        AppSpace.lg,
        AppSpace.sm,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // 第一行：日期三颗**等分占满**（原来是横向滚动条 + 内容宽度，
          // 右边永远空一块，看着像少放了一个控件）。
          Row(
            children: <Widget>[
              Expanded(
                child: SpaceDateBar(
                  date: date,
                  onChanged: onDateChanged,
                  expanded: true,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.sm),
          // 第二行：场馆 / 人数 两个下拉等分。
          //
          // 人数原来挤在第一行右端：左边是"点一下就选中"的段选、右边是"点开
          // 面板再选"的下拉，同一行两种手势，看着和用着都别扭。现在把两个
          // **同类控件**（都是下拉）放一行，日期单独一行做段选——每行内部手势一致。
          Row(
            children: <Widget>[
              Expanded(
                child: AppChoiceChip(
                  key: buildingAnchorKey,
                  label: buildingLabel,
                  icon: PhosphorIconsFill.buildings,
                  trailingIcon: PhosphorIconsRegular.caretDown,
                  selected: buildingFiltered,
                  open: buildingOpen,
                  centered: true,
                  fitLabel: true,
                  dense: true,
                  minHeight: 34,
                  onTap: onBuildingTap,
                ),
              ),
              const SizedBox(width: AppSpace.sm),
              Expanded(
                child: AppChoiceChip(
                  key: capacityAnchorKey,
                  label: capacityLabel,
                  icon: PhosphorIconsRegular.usersThree,
                  trailingIcon: PhosphorIconsRegular.caretDown,
                  selected: capacityFiltered,
                  open: capacityOpen,
                  centered: true,
                  fitLabel: true,
                  dense: true,
                  minHeight: 34,
                  padding: const EdgeInsets.symmetric(horizontal: AppSpace.sm),
                  onTap: onCapacityTap,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
