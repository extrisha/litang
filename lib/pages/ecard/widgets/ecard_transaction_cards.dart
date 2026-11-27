import 'package:flutter/material.dart';

import '../../../app_palette.dart';
import '../../../app_tokens.dart';
import '../../../data/ecard/ecard_models.dart';
import '../../../widgets/app_overlays.dart';
import '../../../widgets/app_pressable.dart';
import '../../../widgets/app_scroll_list.dart';
import '../../../widgets/app_surfaces.dart';

/// 弹出月份选择面板（近 36 个月）。
Future<DateTime?> showEcardMonthPicker({
  required BuildContext context,
  required List<DateTime> months,
  required DateTime selectedMonth,
}) {
  return showAppSheet<DateTime>(
    context: context,
    builder: (sheetCtx) {
      final p = sheetCtx.palette;
      return ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpace.lg,
                vertical: AppSpace.md,
              ),
              child: Text(
                '选择月份',
                style: TextStyle(
                  fontSize: AppType.headline,
                  fontWeight: FontWeight.w700,
                  color: p.textPrimary,
                ),
              ),
            ),
            Divider(height: 1, color: p.divider),
            Flexible(
              child: AppScrollList(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                separator: const SizedBox.shrink(),
                itemCount: months.length,
                itemBuilder: (ctx, i) {
                  final m = months[i];
                  final selected =
                      m.year == selectedMonth.year &&
                      m.month == selectedMonth.month;
                  return AppPressable(
                    onTap: () => Navigator.of(sheetCtx).pop(m),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 44),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpace.lg,
                          vertical: AppSpace.md,
                        ),
                        child: Row(
                          children: <Widget>[
                            Expanded(
                              child: Text(
                                '${m.year}年${m.month}月',
                                style: TextStyle(
                                  fontSize: AppType.body,
                                  fontWeight: selected
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: selected
                                      ? p.usstRedText
                                      : p.textPrimary,
                                ),
                              ),
                            ),
                            if (selected)
                              Icon(Icons.check, color: p.usstRedText, size: 18),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// 月度消费收支汇总卡片。
class EcardMonthlySummaryCard extends StatelessWidget {
  const EcardMonthlySummaryCard({super.key, required this.data});

  final EcardMonthlyTransactions data;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AppCard(
      child: Row(
        children: <Widget>[
          Expanded(
            child: _SummaryMetric(
              label: '本月支出',
              value: '¥${data.totalExpense.toStringAsFixed(2)}',
              valueColor: p.textPrimary,
            ),
          ),
          Container(width: 1, height: 28, color: p.divider),
          Expanded(
            child: _SummaryMetric(
              label: '充值 / 收入',
              value: '¥${data.totalIncome.toStringAsFixed(2)}',
              valueColor: p.successText,
            ),
          ),
          Container(width: 1, height: 28, color: p.divider),
          Expanded(
            child: _SummaryMetric(
              label: '交易笔数',
              value: '${data.items.length}',
              valueColor: p.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryMetric extends StatelessWidget {
  const _SummaryMetric({
    required this.label,
    required this.value,
    required this.valueColor,
  });

  final String label;
  final String value;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          label,
          style: TextStyle(fontSize: AppType.caption1, color: p.textSecondary),
        ),
        const SizedBox(height: AppSpace.xs),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            style: TextStyle(
              fontSize: AppType.callout,
              fontWeight: FontWeight.w700,
              color: valueColor,
              fontFeatures: AppType.numeric,
            ),
          ),
        ),
      ],
    );
  }
}

/// 单条消费流水卡片。
class EcardTransactionItemCard extends StatelessWidget {
  const EcardTransactionItemCard({super.key, required this.item});

  final EcardTransaction item;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final amountColor = item.isIncome ? p.successText : p.textPrimary;
    return AppCard(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.lg,
        vertical: AppSpace.md,
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  item.transName.isEmpty ? '校园卡交易' : item.transName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppType.body,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: AppSpace.xs),
                Text(
                  item.termName.isEmpty
                      ? item.transTime
                      : '${item.termName} · ${item.transTime}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppType.caption1,
                    color: p.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpace.md),
          Text(
            item.formattedAmount,
            style: TextStyle(
              fontSize: AppType.callout,
              fontWeight: FontWeight.w700,
              color: amountColor,
              fontFeatures: AppType.numeric,
            ),
          ),
        ],
      ),
    );
  }
}
