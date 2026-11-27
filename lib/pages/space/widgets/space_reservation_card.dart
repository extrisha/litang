import 'package:flutter/material.dart';

import '../../../app_palette.dart';
import '../../../app_tokens.dart';
import '../../../data/jwc/space_booking_api.dart';
import '../../../widgets/app_pressable.dart';
import '../../../widgets/app_surfaces.dart';

/// 「我的预约」里的一张预约卡。
///
/// 卡片只承载**看**的信息（房间/状态/日期时段/签到窗口/签到记录/用途），
/// 底部只留**一个**主操作——这一条现在最该做的事。暂离、签退、取消这些
/// 次要动作都收在点开卡片的操作面板里（[showSpaceReservationActions]），
/// 不再四个按钮并排（那样破坏性操作会和只读操作挨在一起）。
///
/// 从 `space_booking_page._buildReservationCard` 抽出，状态配色与三个回调
/// 都由页面传入。
class SpaceReservationCard extends StatelessWidget {
  const SpaceReservationCard({
    super.key,
    required this.reservation,
    required this.onTap,
    required this.onShowSignCode,
    required this.onSignOut,
  });

  final SpaceReservation reservation;

  /// 点整张卡打开操作面板
  final VoidCallback onTap;

  /// 主操作：出示签到凭证（待使用 / 使用中）
  final VoidCallback onShowSignCode;

  /// 主操作：立即签退（已在使用的，且没到能出示凭证的状态）
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final res = reservation;

    // 状态徽章配色：待审核=琥珀、进行中=绿、已结束=中性灰、其余（已取消）=红
    final Color badgeBg;
    final Color badgeText;
    switch (res.status) {
      case 0:
        badgeBg = p.warningBg;
        badgeText = p.warningText;
        break;
      case 1:
        badgeBg = p.successBg;
        badgeText = p.successText;
        break;
      case 2:
        badgeBg = p.surfaceMuted;
        badgeText = p.textSecondary;
        break;
      default:
        badgeBg = p.dangerBg;
        badgeText = p.danger;
    }

    final canShowTicket = res.isUpcoming || res.isInProgress;
    final hasSignRecord =
        res.signInTime.isNotEmpty || res.signOutTime.isNotEmpty;

    return AppCard(
      margin: const EdgeInsets.only(bottom: AppSpace.md),
      padding: const EdgeInsets.all(AppSpace.md),
      bordered: true,
      // 整块可点开操作面板：卡片只承载"看"，动作在面板里
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          // 房间名与状态徽章
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  res.roomName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppType.callout,
                    fontWeight: FontWeight.bold,
                    color: p.textPrimary,
                  ),
                ),
              ),
              if (!res.isLeader) ...<Widget>[
                const SizedBox(width: AppSpace.tight),
                AppTag(
                  '同行成员',
                  color: p.textSecondary,
                  background: p.surfaceMuted,
                  dense: true,
                ),
              ],
              const SizedBox(width: AppSpace.tight),
              AppTag(
                res.statusDesc,
                color: badgeText,
                background: badgeBg,
                emphasis: true,
              ),
            ],
          ),
          const SizedBox(height: AppSpace.sm),
          // 日期与时段
          Row(
            children: <Widget>[
              Icon(Icons.date_range_outlined, size: 14, color: p.textSecondary),
              const SizedBox(width: AppSpace.xs),
              Text(
                res.date,
                style: TextStyle(
                  fontSize: AppType.footnote,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(width: AppSpace.md),
              Icon(
                Icons.access_time_outlined,
                size: 14,
                color: p.textSecondary,
              ),
              const SizedBox(width: AppSpace.xs),
              Text(
                res.timeRange,
                style: TextStyle(
                  fontSize: AppType.footnote,
                  color: p.textPrimary,
                ),
              ),
            ],
          ),
          // 签到窗口只对「还没结束」的预约有意义；已完成的预约再提示签到
          // 只会让历史记录看起来像待办。
          if (canShowTicket &&
              res.minSignTime.isNotEmpty &&
              res.maxSignTime.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpace.tight),
            Row(
              children: <Widget>[
                Icon(Icons.pin_outlined, size: 14, color: p.warning),
                const SizedBox(width: AppSpace.xs),
                Text(
                  '签到窗口：${res.minSignTime} - ${res.maxSignTime}',
                  style: TextStyle(
                    fontSize: AppType.caption1,
                    color: p.warningText,
                  ),
                ),
              ],
            ),
          ],
          if (hasSignRecord) ...<Widget>[
            const SizedBox(height: AppSpace.tight),
            Row(
              children: <Widget>[
                Icon(
                  Icons.how_to_reg_outlined,
                  size: 14,
                  color: p.textSecondary,
                ),
                const SizedBox(width: AppSpace.xs),
                Expanded(
                  child: Text(
                    <String>[
                      if (res.signInTime.isNotEmpty) '签到 ${res.signInTime}',
                      if (res.signOutTime.isNotEmpty) '签退 ${res.signOutTime}',
                    ].join(' · '),
                    style: TextStyle(
                      fontSize: AppType.caption1,
                      color: p.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (res.dictName.isNotEmpty || res.remark.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpace.tight),
            Text(
              '用途：${res.dictName.isNotEmpty ? res.dictName : '自习研习'}'
              '${res.remark.isNotEmpty ? ' (${res.remark})' : ''}',
              style: TextStyle(
                fontSize: AppType.caption1,
                color: p.textSecondary,
              ),
            ),
          ],
          const SizedBox(height: AppSpace.md),
          const AppInsetDivider(indent: 0, height: 1),
          const SizedBox(height: AppSpace.snug),
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  '点开查看凭证与操作',
                  style: TextStyle(
                    fontSize: AppType.caption1,
                    color: p.textMuted,
                  ),
                ),
              ),
              if (canShowTicket)
                _PrimaryAction(
                  label: '签到凭证',
                  icon: Icons.qr_code,
                  background: p.usstRed,
                  onPressed: onShowSignCode,
                )
              else if (res.canSignOut)
                _PrimaryAction(
                  label: '立即签退',
                  icon: Icons.logout,
                  background: p.success,
                  onPressed: onSignOut,
                )
              else
                Icon(Icons.chevron_right, size: 18, color: p.textMuted),
            ],
          ),
        ],
      ),
    );
  }
}

/// 卡片上唯一的实心小按钮（避免一排在彩色描边里挑）
class _PrimaryAction extends StatelessWidget {
  const _PrimaryAction({
    required this.label,
    required this.icon,
    required this.background,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final Color background;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return AppPressable.isolateParent(
      child: ElevatedButton.icon(
        style: ElevatedButton.styleFrom(
          backgroundColor: background,
          foregroundColor: Colors.white,
          elevation: 0,
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.md,
            vertical: AppSpace.sm,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.sm),
          ),
        ),
        icon: Icon(icon, size: 14),
        label: Text(label, style: const TextStyle(fontSize: AppType.footnote)),
        onPressed: onPressed,
      ),
    );
  }
}
