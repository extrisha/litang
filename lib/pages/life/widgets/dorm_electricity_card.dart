import 'package:flutter/material.dart';

import '../../../app_palette.dart';
import '../../../app_tokens.dart';
import '../../../data/date_format.dart';
import '../../../services/dorm_electricity_service.dart';
import '../../../widgets/app_spinner.dart';
import '../../../widgets/app_surfaces.dart';

/// 宿舍电费状态与余量卡片
///
/// 已登录时没有自己的刷新按钮（页面下拉即可）；未登录时右上角留一个「登录」，
/// 那是这张卡片唯一的入口，不能跟着刷新一起删。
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

    return GestureDetector(
      // 未登录时整卡可点去登录；已登录的刷新统一走页面下拉
      onTap: canFetch ? null : onLogin,
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                CircleAvatar(
                  radius: 22,
                  backgroundColor: p.redTint,
                  child: Icon(Icons.bolt, color: p.usstRed),
                ),
                const SizedBox(width: AppSpace.lg),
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
                  TextButton(
                    onPressed: onLogin,
                    style: TextButton.styleFrom(
                      foregroundColor: p.usstRed,
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpace.sm,
                      ),
                      minimumSize: const Size(0, 32),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text('登录'),
                  ),
              ],
            ),
            if (info != null) ...<Widget>[
              const SizedBox(height: 12),
              _electricityRow(
                context,
                '照明',
                info!.zmKwh,
                info!.zmMoney,
                info!.zmMoneyValue,
              ),
              if (info!.hasAirConditioner) ...<Widget>[
                const SizedBox(height: 6),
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
              const SizedBox(height: AppSpace.sm),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpace.xxs),
                    child: Icon(Icons.info_outline, size: 13, color: p.usstRed),
                  ),
                  const SizedBox(width: AppSpace.xs),
                  Expanded(
                    child: Text(
                      error!.contains('校园网') || error!.contains('登录')
                          ? error!
                          : '$error（请使用校园网访问）',
                      style: TextStyle(
                        fontSize: AppType.caption1,
                        color: p.usstRed,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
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
    final color = arrears ? p.usstRed : p.textPrimary;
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
              color: color,
            ),
          ),
        ),
        Text(
          money,
          style: TextStyle(
            fontSize: AppType.subhead,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
        if (arrears)
          Padding(
            padding: const EdgeInsets.only(left: AppRadius.xs),
            child: Text(
              '欠费',
              style: TextStyle(fontSize: AppType.caption2, color: p.usstRed),
            ),
          ),
      ],
    );
  }
}
