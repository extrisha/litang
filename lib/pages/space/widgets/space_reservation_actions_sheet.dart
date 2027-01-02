import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../app_palette.dart';
import '../../../app_tokens.dart';
import '../../../data/jwc/space_booking_api.dart';
import '../../../widgets/app_overlays.dart';
import '../../../widgets/app_surfaces.dart';
import '../../../widgets/app_tile.dart';

/// 点开一条预约：**详情 + 这个状态下可用的全部动作**。
///
/// 以前这些动作直接铺在列表卡片里（签到凭证 / 暂离 / 签退 / 取消四个按钮、
/// 四种描边色，破坏性操作和只读操作挨在一起）。现在列表只留一个主操作，
/// 其余都收进这里，且每个动作各带一行说明。
///
/// 从 `space_booking_page._openReservationActions` 抽成顶层函数：它不读页面
/// 的任何字段，只吃一条预约 + 四个回调，放在 `widgets/` 里别的页面也能直接调。
Future<void> showSpaceReservationActions(
  BuildContext context, {
  required SpaceReservation reservation,
  required VoidCallback onShowSignCode,
  required VoidCallback onAfk,
  required VoidCallback onSignOut,
  required VoidCallback onCancel,
}) {
  final res = reservation;
  return showAppSheet<void>(
    context: context,
    builder: (sheetCtx) {
      // 先关面板再执行：动作自己会弹确认框/遮罩，不该叠在这层上面
      void run(VoidCallback action) {
        Navigator.of(sheetCtx).pop();
        action();
      }

      final hasAction =
          res.isUpcoming ||
          res.isInProgress ||
          res.canAfk ||
          res.canSignOut ||
          res.canCancel;

      return SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.xl,
                AppSpace.lg,
                AppSpace.lg,
                AppSpace.sm,
              ),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      res.roomName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: AppType.title3,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpace.sm),
                  AppTag(res.statusDesc, color: sheetCtx.palette.textPrimary),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpace.xl),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  _SheetDetailRow(PhosphorIconsRegular.calendar, res.date),
                  _SheetDetailRow(PhosphorIconsRegular.clock, res.timeRange),
                  if (res.dictName.isNotEmpty)
                    _SheetDetailRow(PhosphorIconsRegular.tag, res.dictName),
                  if (res.minSignTime.isNotEmpty)
                    _SheetDetailRow(
                      PhosphorIconsRegular.pushPin,
                      '签到窗口 ${res.minSignTime} - ${res.maxSignTime}',
                    ),
                  if (res.signInTime.isNotEmpty || res.signOutTime.isNotEmpty)
                    _SheetDetailRow(
                      PhosphorIconsRegular.userCheck,
                      <String>[
                        if (res.signInTime.isNotEmpty) '签到 ${res.signInTime}',
                        if (res.signOutTime.isNotEmpty) '签退 ${res.signOutTime}',
                      ].join(' · '),
                    ),
                ],
              ),
            ),
            const SizedBox(height: AppSpace.sm),
            const AppInsetDivider(indent: 0, height: 12),
            if (res.isUpcoming || res.isInProgress)
              AppTile(
                icon: PhosphorIconsRegular.qrCode,
                title: '签到凭证',
                subtitle: '出示二维码 / 核验码',
                onTap: () => run(onShowSignCode),
              ),
            if (res.canAfk)
              AppTile(
                icon: PhosphorIconsRegular.pauseCircle,
                title: '暂离',
                subtitle: '临时离开，座位保留一段时间',
                onTap: () => run(onAfk),
              ),
            if (res.canSignOut)
              AppTile(
                icon: PhosphorIconsRegular.signOut,
                title: '立即签退',
                subtitle: '结束本次使用',
                onTap: () => run(onSignOut),
              ),
            if (res.canCancel)
              AppTile(
                icon: PhosphorIconsRegular.xCircle,
                title: '取消预约',
                subtitle: '名额释放，频繁取消会影响信用',
                destructive: true,
                onTap: () => run(onCancel),
              ),
            if (!hasAction)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpace.xl,
                  AppSpace.sm,
                  AppSpace.xl,
                  AppSpace.xl,
                ),
                child: Text(
                  '这条预约已经结束，没有可执行的操作',
                  style: TextStyle(
                    fontSize: AppType.footnote,
                    color: sheetCtx.palette.textSecondary,
                  ),
                ),
              ),
            const SizedBox(height: AppSpace.md),
          ],
        ),
      );
    },
  );
}

/// 面板里的一行「图标 + 说明」
class _SheetDetailRow extends StatelessWidget {
  const _SheetDetailRow(this.icon, this.text);

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.tight),
      child: Row(
        children: <Widget>[
          Icon(icon, size: 14, color: p.textSecondary),
          const SizedBox(width: AppSpace.tight),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: AppType.footnote,
                color: p.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
