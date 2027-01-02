import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../app_palette.dart';
import '../../../app_tokens.dart';
import '../../../data/jwc/space_booking_api.dart';
import '../../../widgets/app_surfaces.dart';

/// 研修空间列表里的**一张房间卡**。
///
/// 从 `space_booking_page` 里抽出来的纯展示组件：状态徽章配色、三行信息
/// （名称/位置人数/开放时段）、设备标签都由 [room] 决定，页面只传一个
/// 「点开详情」的回调。
///
/// 拆分前这张卡是 `_SpaceBookingPageState._buildRoomCard`，110 行的 `Widget`
/// 方法夹在 1800 行的 State 里——既没法单独测（要造登录态），也没法在别处
/// 复用（房间详情页的同名卡片只能另写一份）。
class SpaceRoomCard extends StatelessWidget {
  const SpaceRoomCard({super.key, required this.room, required this.onTap});

  final SpaceRoom room;

  /// 点整张卡进房间详情（时段选择）
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;

    // 状态徽章：可用=绿、维护/关闭=中性灰、其余（待确认/审核中）=琥珀
    final Color badgeBg;
    final Color badgeText;
    if (room.isAvailable) {
      badgeBg = p.successBg;
      badgeText = p.successText;
    } else if (room.status == 2 || room.status == 1) {
      badgeBg = p.surfaceMuted;
      badgeText = p.textSecondary;
    } else {
      badgeBg = p.warningBg;
      badgeText = p.warningText;
    }

    final devList = room.deviceList;

    return AppCard(
      margin: const EdgeInsets.only(bottom: AppSpace.snug),
      // 内边距直接交给 AppCard：卡片自带跟手柔光 + 内容内收，
      // 不用再套 Material/InkWell（那层水波被卡片底色盖住，等于没有反馈）。
      onTap: onTap,
      padding: const EdgeInsets.symmetric(
        horizontal: 14,
        vertical: AppSpace.md,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                // 第一行：房间名称与状态
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        room.name,
                        style: TextStyle(
                          fontSize: AppType.callout,
                          fontWeight: FontWeight.bold,
                          color: p.textPrimary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: AppSpace.sm),
                    // 状态徽章：走 AppTag，和别的页面的「已截止/必修」同一张脸
                    AppTag(
                      room.statusDesc,
                      color: badgeText,
                      background: badgeBg,
                      emphasis: true,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpace.tight),
                // 第二行：位置与容量
                Row(
                  children: <Widget>[
                    if (room.locationDesc.isNotEmpty) ...<Widget>[
                      Icon(
                        PhosphorIconsRegular.mapPin,
                        size: 13.5,
                        color: p.textSecondary,
                      ),
                      const SizedBox(width: 2.5),
                      Text(
                        room.locationDesc,
                        style: TextStyle(
                          fontSize: AppType.footnote,
                          color: p.textSecondary,
                        ),
                      ),
                      const SizedBox(width: AppSpace.snug),
                    ],
                    Icon(
                      PhosphorIconsRegular.users,
                      size: 13.5,
                      color: p.textSecondary,
                    ),
                    const SizedBox(width: 2.5),
                    Text(
                      room.capacityDesc,
                      style: TextStyle(
                        fontSize: AppType.footnote,
                        color: p.textSecondary,
                      ),
                    ),
                    if (room.roomType.isNotEmpty) ...<Widget>[
                      const SizedBox(width: AppSpace.sm),
                      AppTag(
                        room.roomType,
                        color: p.textSecondary,
                        background: p.surfaceMuted,
                        dense: true,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: AppSpace.tight),
                // 第三行：开放时段与空闲时长
                Row(
                  children: <Widget>[
                    Icon(
                      PhosphorIconsRegular.clock,
                      size: 13.5,
                      color: p.textSecondary,
                    ),
                    const SizedBox(width: 3),
                    Text(
                      '${room.openStartTime} - ${room.openEndTime}',
                      style: TextStyle(
                        fontSize: AppType.caption1,
                        color: p.textSecondary,
                      ),
                    ),
                    if (room.isAvailable && room.spaceTime > 0) ...<Widget>[
                      const SizedBox(width: AppSpace.sm),
                      AppTag(
                        room.freeTimeDesc,
                        color: p.successText,
                        background: p.successFaint,
                        borderColor: p.successBorderSoft,
                        dense: true,
                        emphasis: true,
                      ),
                    ],
                    if (room.verify == 1) ...<Widget>[
                      const SizedBox(width: AppSpace.tight),
                      AppTag(
                        '须审核',
                        color: p.warningText,
                        background: p.warningBg,
                        dense: true,
                      ),
                    ],
                  ],
                ),
                if (devList.isNotEmpty) ...<Widget>[
                  const SizedBox(height: AppSpace.tight),
                  Wrap(
                    spacing: 5,
                    runSpacing: 4,
                    children: devList.take(3).map((d) {
                      return AppTag(
                        d,
                        color: p.textSecondary,
                        background: p.surfaceSubtle,
                        borderColor: p.border,
                        dense: true,
                      );
                    }).toList(),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: AppSpace.sm),
          // 右侧箭头指示符
          Icon(
            PhosphorIconsRegular.caretRight,
            size: 22,
            color: p.borderStrong,
          ),
        ],
      ),
    );
  }
}
