import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../app_palette.dart';
import '../../../app_tokens.dart';
import '../../../data/jwc/classroom_api.dart';
import '../../../widgets/app_surfaces.dart';

/// 单个教室状态卡片。
///
/// 三态（空闲 / 有课 / 待确认）用同一张 [AppCard] + [AppTag]，边框和图标底色
/// 分别是绿 / 红 / 灰。之前「待确认」那支用的是框架的 `Card`：M3 的
/// `Card` 底色来自 `surfaceContainerLow`，而本站配色是从上理红 seed 出来的，
/// 于是"还没取到数据"的教室整排显示成**粉色卡片**，比"有课"还刺眼。
class ClassroomCard extends StatelessWidget {
  const ClassroomCard({super.key, required this.room, this.slotLabel = '全天'});

  final ClassroomInfo room;

  /// 当前筛选的时段名（「第1-2节」「全天」），空闲那行写成「{时段}空闲」
  final String slotLabel;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final known = room.isKnown;
    final free = room.isFree == true;

    final IconData icon;
    final AppIconTone iconTone;
    final String statusLine;
    final String statusLabel;
    final Color statusBackground;
    final Color statusColor;

    if (!known) {
      icon = PhosphorIconsRegular.question;
      iconTone = AppIconTone.neutral;
      statusLine = '尚未取得排课数据，无法确认是否空闲';
      statusLabel = '待确认';
      statusBackground = p.surfaceMuted;
      statusColor = p.textSecondary;
    } else if (free) {
      icon = PhosphorIconsRegular.doorOpen;
      iconTone = AppIconTone.success;
      // 「当前时段空闲」→「第1-2节空闲」：右侧已有「可自习」标签，不重复表述
      statusLine = '$slotLabel空闲';
      statusLabel = '可自习';
      statusBackground = p.successBg;
      statusColor = p.successText;
    } else {
      icon = PhosphorIconsRegular.clock;
      iconTone = AppIconTone.brand;
      statusLine = room.occupiedCount > 1
          ? '共 ${room.occupiedCount} 节有课 · 首节 ${room.occupiedCourse} · ${room.timeRange}'
          : '占用：${room.occupiedCourse} (${room.occupiedTeacher}) · ${room.timeRange}';
      statusLabel = '有课';
      statusBackground = p.dangerBg;
      statusColor = p.danger;
    }

    return AppCard(
      margin: const EdgeInsets.only(bottom: AppSpace.sm),
      padding: const EdgeInsets.all(AppSpace.md),
      child: Row(
        children: <Widget>[
          AppIconBadge(icon: icon, tone: iconTone, size: 36),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Wrap(
                  spacing: AppSpace.sm,
                  runSpacing: AppSpace.xxs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    Text(
                      room.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: AppType.callout,
                        fontWeight: FontWeight.bold,
                        color: p.textPrimary,
                      ),
                    ),
                    AppTag(
                      room.building,
                      color: p.textSecondary,
                      background: p.surfaceMuted,
                      dense: true,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpace.xs),
                Text(
                  statusLine,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppType.footnote,
                    color: known
                        ? (free ? p.successText : p.usstRedText)
                        : p.textSecondary,
                    fontWeight: known ? FontWeight.w500 : FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpace.sm),
          AppTag(
            statusLabel,
            color: statusColor,
            background: statusBackground,
            emphasis: true,
          ),
        ],
      ),
    );
  }
}
