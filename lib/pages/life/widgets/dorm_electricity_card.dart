import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../app_palette.dart';
import '../../../app_skin.dart';
import '../../../app_tokens.dart';
import '../../../data/date_format.dart';
import '../../../services/dorm_electricity_service.dart';
import '../../../widgets/app_spinner.dart';
import '../../../widgets/app_notice.dart';
import '../../../widgets/app_surfaces.dart';

/// 宿舍电费状态与余量卡片
///
/// 已登录时没有自己的刷新按钮（页面下拉即可）；未登录时整卡可点去登录，右上角放轻量右箭头提示。
class DormElectricityCard extends StatelessWidget {
  const DormElectricityCard({
    super.key,
    required this.info,
    required this.fetchedAt,
    required this.loading,
    required this.error,
    required this.canFetch,
    required this.onLogin,
  });

  final DormElectricity? info;
  final DateTime? fetchedAt;
  final bool loading;
  final String? error;
  final bool canFetch;
  final VoidCallback onLogin;

  String _formatDormTime(DateTime time) => DateFmt.mdHm(time);

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final title = fetchedAt == null
        ? '宿舍电费 · 未刷新'
        : '宿舍电费 · ${_formatDormTime(fetchedAt!)} 更新';
    final subtitle = info != null
        ? info!.dormAddress
        : canFetch
        ? '下拉可刷新余量'
        : '登录后可查询照明 / 空调余量';

    return AppCard(
      // 未登录时整卡可点去登录；已登录的刷新统一走页面下拉
      onTap: canFetch ? null : onLogin,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const AppIconBadge(
                icon: PhosphorIconsRegular.lightning,
                tone: AppIconTone.brand,
                role: AppAccentRole.dorm,
                size: 36,
              ),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: AppType.callout,
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary,
                        height: AppType.lineSnug,
                      ),
                    ),
                    const SizedBox(height: AppSpace.xs),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: AppType.caption1,
                        color: p.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpace.xs),
              if (loading)
                const Padding(
                  padding: EdgeInsets.only(
                    top: AppSpace.xs,
                    right: AppSpace.xs,
                  ),
                  child: AppSpinner(),
                )
              else if (!canFetch)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpace.xs),
                  child: Icon(
                    PhosphorIconsRegular.caretRight,
                    size: 18,
                    color: p.textMuted,
                  ),
                ),
            ],
          ),
          if (info != null) ...<Widget>[
            const SizedBox(height: AppSpace.md),
            _electricityRow(
              context,
              '照明',
              info!.zmKwh,
              info!.zmMoney,
              info!.zmMoneyValue,
            ),
            if (info!.hasAirConditioner) ...<Widget>[
              const SizedBox(height: AppSpace.tight),
              _electricityRow(
                context,
                '空调',
                info!.ktKwh,
                info!.ktMoney,
                info!.ktMoneyValue,
              ),
            ],
          ],
          if (error != null) ...<Widget>[
            const SizedBox(height: AppSpace.snug),
            // 和全站提示块同一套（浅底 + 图标 + 文案），不再是裸的红字
            AppNoticeBlock(
              tone: AppNoticeTone.danger,
              dense: true,
              message: error!.contains('校园网') || error!.contains('登录')
                  ? error!
                  : '$error（请使用校园网访问）',
            ),
          ],
        ],
      ),
    );
  }

  Widget _electricityRow(
    BuildContext context,
    String label,
    String kwh,
    String money,
    double? moneyValue,
  ) {
    final p = context.palette;
    final arrears = moneyValue != null && moneyValue < 0;
    final color = arrears ? p.danger : p.textPrimary;
    return Row(
      children: <Widget>[
        SizedBox(
          width: 40,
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
            kwh,
            style: TextStyle(
              fontSize: AppType.subhead,
              fontWeight: FontWeight.w600,
              fontFeatures: AppType.numeric,
              color: color,
            ),
          ),
        ),
        Text(
          money,
          style: TextStyle(
            fontSize: AppType.subhead,
            fontWeight: FontWeight.w700,
            fontFeatures: AppType.numeric,
            color: color,
          ),
        ),
        if (arrears)
          Padding(
            padding: const EdgeInsets.only(left: AppSpace.tight),
            child: Text(
              '欠费',
              style: TextStyle(
                fontSize: AppType.caption2,
                color: p.usstRedText,
              ),
            ),
          ),
      ],
    );
  }
}
