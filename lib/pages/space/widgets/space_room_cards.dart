import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../app_palette.dart';
import '../../../app_tokens.dart';
import '../../../data/jwc/space_booking_api.dart';
import '../../../widgets/app_notice.dart';
import '../../../widgets/app_surfaces.dart';

/// 房间状态徽章的样式（房间名右侧那颗）。由页面按「当天真实时段」算出来，
/// 卡片只负责画——详情接口返回的房间里没有 `spaceTime`，不能直接用
/// `statusDesc`，否则永远是「已约满」。
typedef SpaceRoomStatusStyle = ({String text, Color bg, Color fg});

/// 「房间概览」卡：名称 / 位置 / 状态徽章 + 一排元信息标签。
class SpaceRoomOverviewCard extends StatelessWidget {
  const SpaceRoomOverviewCard({
    super.key,
    required this.room,
    required this.status,
    required this.freeHourCount,
    required this.loading,
    required this.detailLoaded,
  });

  final SpaceRoom room;
  final SpaceRoomStatusStyle status;

  /// 当天还剩几个整点可约（0 时显示「当天无可约时段」）
  final int freeHourCount;

  final bool loading;

  /// 时段数据是否已取到（没取到时显示「时段加载中」而不是「无可约时段」）
  final bool detailLoaded;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      room.name,
                      style: TextStyle(
                        fontSize: AppType.title3,
                        fontWeight: FontWeight.bold,
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: AppSpace.xs),
                    Text(
                      room.locationDesc.isNotEmpty
                          ? room.locationDesc
                          : (room.buildingName.isNotEmpty
                                ? room.buildingName
                                : '校内研讨室'),
                      style: TextStyle(
                        fontSize: AppType.subhead,
                        color: p.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              AppTag(
                status.text,
                color: status.fg,
                background: status.bg,
                emphasis: true,
              ),
            ],
          ),
          const SizedBox(height: 14),
          const AppInsetDivider(indent: 0, height: 1),
          const SizedBox(height: AppSpace.md),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              _metaTag(context, PhosphorIconsRegular.users, room.capacityDesc),
              _metaTag(context, PhosphorIconsRegular.doorOpen, room.roomType),
              _metaTag(
                context,
                room.verify == 1
                    ? PhosphorIconsRegular.shieldCheck
                    : PhosphorIconsRegular.lockOpen,
                room.verify == 1 ? '须审核' : '免审核',
              ),
              if (detailLoaded && !loading)
                _metaTag(
                  context,
                  PhosphorIconsRegular.hourglassMedium,
                  freeHourCount > 0 ? '当天可约 $freeHourCount 小时' : '当天无可约时段',
                )
              else if (loading)
                _metaTag(context, PhosphorIconsRegular.hourglass, '时段加载中'),
            ],
          ),
        ],
      ),
    );
  }

  /// 元信息小标签（人数 / 类型 / 审核 / 可约时长）。
  ///
  /// 之前是手拼的 `Container` + 图标 + 文字；`AppTag` 支持 `leading` 之后
  /// 直接用，和别处的小标签同一张脸。
  Widget _metaTag(BuildContext context, IconData icon, String label) {
    final p = context.palette;
    return AppTag(
      label,
      leading: icon,
      color: p.textPrimary,
      background: p.surfaceSubtle,
      borderColor: p.border,
      dense: true,
    );
  }
}

/// 「设施与配置」卡：把房间的 `devices` 拆成标签。
class SpaceDevicesCard extends StatelessWidget {
  const SpaceDevicesCard({super.key, required this.room});

  final SpaceRoom room;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _CardHeading(icon: PhosphorIconsRegular.devices, text: '设施与配置'),
          const SizedBox(height: AppSpace.snug),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: room.deviceList.map((dev) {
              return AppTag(
                dev,
                color: p.textPrimary,
                background: p.surfaceMuted,
                dense: true,
              );
            }).toList(),
          ),
        ],
      ),
    );
  }
}

/// 「预约与使用规则」卡：开放时段 / 时长 / 签到 / 暂离，外加房间备注。
class SpaceRulesCard extends StatelessWidget {
  const SpaceRulesCard({super.key, required this.room});

  final SpaceRoom room;

  /// 分钟 → 小时文案（整点不带小数：240 → "4"、90 → "1.5"）
  static String _hours(int minutes) =>
      (minutes / 60).toStringAsFixed(minutes % 60 == 0 ? 0 : 1);

  @override
  Widget build(BuildContext context) {
    final minHours = _hours(room.reservationMinTime);
    final maxHours = _hours(room.reservationMaxTime);

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _CardHeading(icon: PhosphorIconsRegular.listChecks, text: '预约与使用规则'),
          const SizedBox(height: AppSpace.md),
          _RuleRow(
            PhosphorIconsRegular.clock,
            '开放时段',
            '${room.openStartTime} - ${room.openEndTime}',
          ),
          const SizedBox(height: AppSpace.sm),
          _RuleRow(
            PhosphorIconsRegular.hourglassMedium,
            '预约时长',
            '单次 $minHours ~ $maxHours 小时（按小时整点预约）',
          ),
          const SizedBox(height: AppSpace.sm),
          _RuleRow(
            PhosphorIconsRegular.pushPin,
            '签到规则',
            '开场前 ${room.minSignTime} 分钟至开场后 ${room.maxSignTime} 分钟内须签到',
          ),
          const SizedBox(height: AppSpace.sm),
          _RuleRow(
            PhosphorIconsRegular.pauseCircle,
            '暂离规则',
            '使用中暂离最长 ${room.leaveMaxTime} 分钟，超时将自动释放',
          ),
          if (room.label.isNotEmpty || room.remark.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpace.snug),
            AppNoticeBlock(
              tone: AppNoticeTone.warning,
              dense: true,
              message: room.label.isNotEmpty ? room.label : room.remark,
            ),
          ],
        ],
      ),
    );
  }
}

/// 卡片小标题：`16 图标（品牌红）+ 15/w700 文案`
class _CardHeading extends StatelessWidget {
  const _CardHeading({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Row(
      children: <Widget>[
        Icon(icon, size: 16, color: p.usstRedText),
        const SizedBox(width: AppSpace.tight),
        Text(
          text,
          style: TextStyle(
            fontSize: AppType.body,
            fontWeight: FontWeight.bold,
            color: p.textPrimary,
          ),
        ),
      ],
    );
  }
}

/// 规则行：`图标 + 68 宽的标签列 + 值`
class _RuleRow extends StatelessWidget {
  const _RuleRow(this.icon, this.label, this.value);

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Icon(icon, size: 14, color: p.textSecondary),
        const SizedBox(width: AppSpace.tight),
        SizedBox(
          width: 68,
          child: Text(
            label,
            style: TextStyle(
              fontSize: AppType.footnote,
              color: p.textSecondary,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: TextStyle(
              fontSize: AppType.footnote,
              fontWeight: FontWeight.w500,
              color: p.textPrimary,
            ),
          ),
        ),
      ],
    );
  }
}
