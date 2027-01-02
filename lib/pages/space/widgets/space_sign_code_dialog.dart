import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';
import 'package:flutter/services.dart';

import '../../../app_palette.dart';
import '../../../app_tokens.dart';
import '../../../data/jwc/space_booking_api.dart';
import '../../../widgets/app_alert.dart';
import '../../../widgets/app_overlays.dart';
import '../../../widgets/app_toast.dart';

/// 「签到凭证与核验码」弹窗。
///
/// 从 `space_booking_page._showSignCodeDialog` 抽成顶层函数：内容是纯展示
/// （房间 / 日期时段 / 核销码 / 复制按钮 / 使用提示），页面只需要给一条预约。
Future<void> showSpaceSignCodeDialog(
  BuildContext context,
  SpaceReservation res,
) {
  final p = context.palette;
  return showAppDialog<void>(
    context: context,
    builder: (_) => AppAlertDialog<void>(
      titleWidget: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Icon(PhosphorIconsFill.qrCode, color: p.usstRedText, size: 24),
          const SizedBox(width: AppSpace.sm),
          const Text(
            '签到凭证与核验码',
            style: TextStyle(
              fontSize: AppType.headline,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
      width: 300,
      body: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            res.roomName,
            style: const TextStyle(
              fontSize: AppType.callout,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: AppSpace.xs),
          Text(
            '${res.date} ${res.timeRange}',
            style: TextStyle(
              fontSize: AppType.footnote,
              color: p.textSecondary,
            ),
          ),
          const SizedBox(height: AppSpace.lg),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.xl,
              vertical: 14,
            ),
            decoration: BoxDecoration(
              color: p.surfaceSubtle,
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(color: p.border),
            ),
            child: Column(
              children: <Widget>[
                Text(
                  '签到核销码',
                  style: TextStyle(
                    fontSize: AppType.footnote,
                    color: p.textSecondary,
                  ),
                ),
                const SizedBox(height: AppSpace.tight),
                SelectableText(
                  res.qrCode.isNotEmpty ? res.qrCode : '可在研讨室门口刷校园卡直接签到',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: res.qrCode.isNotEmpty
                        ? AppType.title2
                        : AppType.subhead,
                    fontWeight: FontWeight.bold,
                    letterSpacing: res.qrCode.isNotEmpty ? 2.5 : 0,
                    color: p.usstRedText,
                  ),
                ),
              ],
            ),
          ),
          if (res.qrCode.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpace.snug),
            TextButton.icon(
              icon: const Icon(PhosphorIconsRegular.copy, size: 14),
              label: const Text(
                '复制核销码',
                style: TextStyle(fontSize: AppType.footnote),
              ),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: res.qrCode));
                AppToast.show(context, '已复制签到核销码');
              },
            ),
          ],
          const SizedBox(height: AppSpace.sm),
          Text(
            '提示：到达研修室门口平板时，输入此核验码或直接刷实体校园卡即可完成快速签到。',
            style: TextStyle(
              fontSize: AppType.caption1,
              color: p.textSecondary,
              height: AppType.lineSnug,
            ),
          ),
        ],
      ),
      actions: const <AppAlertAction<void>>[AppAlertAction<void>(label: '关闭')],
    ),
  );
}
